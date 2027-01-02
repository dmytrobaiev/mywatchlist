import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart';
import 'package:mywatchlist/screens/settings/storage_settings.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_client.dart';
import 'package:mywatchlist/services/api/jikan_source.dart';
import 'package:mywatchlist/widgets/user/sync/sync_queue_drawer.dart';

/// Snapshot displayed by [DiagnosticsGroups].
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

/// SQLite database metrics, QueryCache hit rates and disk usage (with the RAM and
/// disk clear actions), the pending write outbox, and data source / rate-limiter
/// state. Shown at the bottom of Settings > Storage.
class DiagnosticsGroups extends StatefulWidget {
  const DiagnosticsGroups({
    super.key,
    this.database,
    this.queryCache,
    this.writeQueue,
  });

  final AppDatabase? database;
  final QueryCache? queryCache;
  final EntryWriteQueueRepository? writeQueue;

  @override
  State<DiagnosticsGroups> createState() => _DiagnosticsGroupsState();
}

class _DiagnosticsGroupsState extends State<DiagnosticsGroups> {
  _DiagnosticsData? _data;
  bool _failed = false;
  bool _busy = false;

  AppDatabase? get _db => widget.database ?? AppDatabase.instanceOrNull;
  QueryCache get _cache => widget.queryCache ?? QueryCache.instance;
  EntryWriteQueueRepository? get _queue =>
      widget.writeQueue ?? EntryWriteQueueRepository.instanceOrNull;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final _DiagnosticsData data;
    try {
      data = await _read();
    } catch (e) {
      if (kDebugMode) debugPrint('Diagnostics read failed: $e');
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (!mounted) return;
    setState(() {
      _data = data;
      _failed = false;
    });
  }

  Future<_DiagnosticsData> _read() async {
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
    return _DiagnosticsData(
      dbBytes: dbBytes,
      dbVersion: dbVersion,
      tableCounts: counts,
      cacheStats: cacheStats,
      queuePending: pending,
      queuePaused: paused,
      queueFailed: failed,
    );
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
    String reach(bool unreachable) => unreachable ? s.Diag_Source_Offline : s.Diag_Source_Ok;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (data == null && _failed)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Center(child: Text(s.Diag_Load_Failed, textAlign: TextAlign.center)),
          )
        else if (data == null)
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
                  '${reach(JikanClient.instance.isUnreachable)} · '
                  '${reach(TenraiClient.instance.isUnreachable)}',
                ),
              ),
              ListTile(
                dense: true,
                contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 0),
                title: const Text('AniList'),
                trailing: Text(
                  anilistPaused != null ? s.Diag_Source_Cooldown : s.Diag_Source_Ok,
                ),
              ),
              ListTile(
                dense: true,
                contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 0),
                title: const Text('Simkl'),
                trailing: Text(
                  simklRemaining != null ? s.Diag_Requests_Left(simklRemaining) : s.Diag_Source_Ok,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
