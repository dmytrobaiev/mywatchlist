import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/services/rate_limit_registry.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/settings/views/prefs/pref_widgets.dart';
import 'package:mywatchlist/ui/features/settings/views/storage_settings.dart';
import 'package:mywatchlist/data/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/data/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_client.dart';
import 'package:mywatchlist/data/services/api/jikan_source.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_queue_drawer.dart';

/// Snapshot displayed by [DiagnosticsScreen].
class _DiagnosticsData {
  final int dbBytes;
  final int dbVersion;
  final Map<String, int> tableCounts;
  final QueryCacheStats cacheStats;
  final int queuePending;
  final int queuePaused;
  final int queueFailed;

  const _DiagnosticsData({
    required this.dbBytes,
    required this.dbVersion,
    required this.tableCounts,
    required this.cacheStats,
    required this.queuePending,
    required this.queuePaused,
    required this.queueFailed,
  });
}

/// Settings > About > Diagnostics: inspects SQLite database metrics, QueryCache
/// hit rates & disk usage, pending write outbox, and data source / rate-limiter state.
class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({
    super.key,
    this.database,
    this.queryCache,
    this.writeQueue,
    this.rateLimits,
  });

  final AppDatabase? database;
  final QueryCache? queryCache;
  final EntryWriteQueueRepository? writeQueue;
  final RateLimitRegistry? rateLimits;

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  _DiagnosticsData? _data;
  bool _busy = false;

  AppDatabase? get _db => widget.database ?? AppDatabase.instanceOrNull;
  QueryCache get _cache => widget.queryCache ?? QueryCache.instance;
  EntryWriteQueueRepository? get _queue =>
      widget.writeQueue ?? EntryWriteQueueRepository.instanceOrNull;
  RateLimitRegistry get _rateLimits =>
      widget.rateLimits ?? RateLimitRegistry.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final db = _db;
    final dbBytes = db != null && db.isOpen ? await db.databaseSizeBytes() : 0;
    final dbVersion = db != null && db.isOpen ? await db.readUserVersion() : 0;
    final counts =
        db != null && db.isOpen ? await db.tableRowCounts() : const <String, int>{};
    final cacheStats = await _cache.stats();

    var pending = 0;
    var paused = 0;
    var failed = 0;
    final queue = _queue;
    if (queue != null) {
      final items = await queue.listAll();
      for (final item in items) {
        switch (item.state) {
          case PendingWriteState.pending:
            pending++;
          case PendingWriteState.pausedAuth:
          case PendingWriteState.pausedRate:
            paused++;
          case PendingWriteState.failed:
            failed++;
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _data = _DiagnosticsData(
        dbBytes: dbBytes,
        dbVersion: dbVersion,
        tableCounts: counts,
        cacheStats: cacheStats,
        queuePending: pending,
        queuePaused: paused,
        queueFailed: failed,
      );
    });
  }

  Future<void> _runAction(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final data = _data;
    final jikanSource = JikanSource.instance;
    final anilistPaused = AnilistRateLimiter.shared.pausedUntil;
    final simklRemaining = SimklClient.instance.rateLimitRemaining;

    return SettingsScaffold(
      title: s.Are_Diag_Title,
      children: [
        if (data == null)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          PrefGroup(
            title: s.Are_Diag_Sec_Sqlite,
            children: [
              ListTile(
                contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 4),
                leading: const PrefIcon(Icons.storage_outlined),
                title: Text(s.Are_Diag_Db_Size),
                subtitle: Text(
                  s.Are_Diag_Db_Meta(formatBytes(data.dbBytes), data.dbVersion),
                ),
              ),
              for (final entry in data.tableCounts.entries)
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 0),
                  title: Text(entry.key),
                  trailing: Text('${entry.value}'),
                ),
            ],
          ),
          PrefGroup(
            title: s.Are_Diag_Sec_Cache,
            children: [
              ListTile(
                contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 4),
                leading: const PrefIcon(Icons.memory_outlined),
                title: Text(s.Are_Diag_Cache_Ram(
                  data.cacheStats.memoryEntries,
                  data.cacheStats.maxMemoryEntries,
                )),
                subtitle: Text(s.Are_Diag_Cache_Hits(
                  data.cacheStats.memoryHits,
                  data.cacheStats.diskHits,
                  data.cacheStats.misses,
                  data.cacheStats.inFlightCoalesced,
                )),
              ),
              ListTile(
                contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 4),
                leading: const PrefIcon(Icons.sd_storage_outlined),
                title: Text(s.Are_Diag_Cache_Disk(
                  data.cacheStats.diskEntries,
                  formatBytes(data.cacheStats.diskBytes),
                  formatBytes(data.cacheStats.maxDiskBytes),
                )),
              ),
              SettingsActionTile(
                icon: Icons.cleaning_services_outlined,
                title: s.Are_Diag_Evict_Ram,
                onTap: _busy ? null : () => _runAction(() async => _cache.evictMemory()),
              ),
              SettingsActionTile(
                icon: Icons.delete_sweep_outlined,
                title: s.Are_Diag_Clear_Disk,
                onTap: _busy ? null : () => _runAction(_cache.clearDisk),
              ),
            ],
          ),
          PrefGroup(
            title: s.Are_Diag_Sec_Outbox,
            children: [
              ListTile(
                contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 4),
                leading: const PrefIcon(Icons.sync_alt_rounded),
                title: Text(s.Asq_Title),
                subtitle: Text(s.Asq_Summary(
                  data.queuePending,
                  data.queuePaused,
                  data.queueFailed,
                )),
              ),
              if (_queue != null)
                SettingsActionTile(
                  icon: Icons.play_arrow_outlined,
                  title: s.Are_Diag_Drain_Now,
                  onTap: _busy ? null : () => _runAction(() => _queue!.drainAll()),
                ),
              SettingsActionTile(
                icon: Icons.list_alt_outlined,
                title: s.Asq_Open_Queue,
                onTap: () => showSyncQueueDrawer(context),
              ),
            ],
          ),
          PrefGroup(
            title: s.Are_Diag_Sec_Sources,
            children: [
              ListTile(
                contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 4),
                leading: const PrefIcon(Icons.cloud_outlined),
                title: Text(s.Are_Diag_Active_Source(jikanSource.active.label)),
                subtitle: Text(
                  jikanSource.tenraiMuted
                      ? s.Are_Diag_Tenrai_Muted
                      : s.Are_Diag_Tenrai_Active,
                ),
              ),
              ListTile(
                dense: true,
                contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 0),
                title: const Text('Jikan / Tenrai'),
                trailing: Text(
                  '${JikanClient.instance.isUnreachable ? 'offline' : 'ok'} · '
                  '${TenraiClient.instance.isUnreachable ? 'offline' : 'ok'}',
                ),
              ),
              ListTile(
                dense: true,
                contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 0),
                title: const Text('AniList'),
                trailing: Text(
                  anilistPaused != null ? 'cooldown' : 'ok',
                ),
              ),
              ListTile(
                dense: true,
                contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 0),
                title: const Text('Simkl'),
                trailing: Text(
                  simklRemaining != null ? '$simklRemaining left' : 'ok',
                ),
              ),
            ],
          ),
          ListenableBuilder(
            listenable: _rateLimits,
            builder: (context, _) {
              final snapshots = _rateLimits.snapshots;
              final now = DateTime.now();
              return PrefGroup(
                title: s.Ash_Diag_Rate_Limits,
                children: [
                  if (snapshots.isEmpty)
                    ListTile(
                      dense: true,
                      contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 0),
                      title: Text(s.Ash_Diag_No_Rate_Data),
                    )
                  else
                    for (final snap in snapshots.values)
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 0),
                        title: Text(snap.source),
                        subtitle: snap.total429s > 0
                            ? Text('429s: ${snap.total429s}')
                            : null,
                        trailing: Text(
                          snap.isPausedAt(now)
                              ? 'paused ${snap.remainingPauseAt(now)!.inSeconds}s'
                              : (snap.remaining != null && snap.limit != null
                                  ? '${snap.remaining} / ${snap.limit}'
                                  : (snap.remaining != null
                                      ? '${snap.remaining} left'
                                      : 'ok')),
                        ),
                      ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}
