import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/domain/capabilities/entry_patch.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/services/tracker_sync_service.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/user/sync/sync_errors.dart';
import 'package:sqflite/sqflite.dart';

/// Lifecycle state of one queued mutation in `pending_writes`.
enum PendingWriteState {
  pending('pending'),
  pausedAuth('paused_auth'),
  pausedRate('paused_rate'),
  failed('failed');

  const PendingWriteState(this.dbValue);
  final String dbValue;

  static PendingWriteState fromDb(String raw) =>
      values.where((v) => v.dbValue == raw).firstOrNull ?? PendingWriteState.pending;
}

/// Optional exception carrying a tracker's `Retry-After` pause duration.
class SyncRateLimitedException implements Exception {
  final AccountType tracker;
  final Duration retryAfter;
  final String detail;

  const SyncRateLimitedException(
    this.tracker, {
    this.retryAfter = const Duration(seconds: 60),
    this.detail = 'Rate limited (429)',
  });

  @override
  String toString() =>
      'SyncRateLimitedException(${tracker.name}, retryAfter: ${retryAfter.inSeconds}s)';
}

/// One coalesced pending mutation stored in `pending_writes`.
@immutable
class PendingWrite {
  final AccountType provider;
  final int workId;
  final String? externalId;
  final MediaKind kind;
  final EntryPatch patch;
  final bool isAdd;
  final bool isDelete;
  final PendingWriteState state;
  final int attempts;
  final String? lastError;
  final DateTime nextRetryAt;
  final DateTime updatedAt;

  const PendingWrite({
    required this.provider,
    required this.workId,
    required this.externalId,
    required this.kind,
    required this.patch,
    required this.isAdd,
    required this.isDelete,
    required this.state,
    required this.attempts,
    required this.lastError,
    required this.nextRetryAt,
    required this.updatedAt,
  });

  factory PendingWrite.fromRow(Map<String, Object?> row) {
    EntryPatch parsedPatch = EntryPatch.empty;
    final rawJson = row['changes_json'];
    if (rawJson is String && rawJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map<String, dynamic>) {
          parsedPatch = EntryPatch.fromJson(decoded);
        }
      } catch (_) {
        parsedPatch = EntryPatch.empty;
      }
    }
    return PendingWrite(
      provider: accountTypeFromName('${row['provider']}'),
      workId: row['work_id'] as int,
      externalId: row['external_id'] is String ? row['external_id'] as String : null,
      kind: MediaKind.fromCategory('${row['kind']}'),
      patch: parsedPatch,
      isAdd: (row['is_add'] as int? ?? 0) != 0,
      isDelete: (row['is_delete'] as int? ?? 0) != 0,
      state: PendingWriteState.fromDb('${row['state']}'),
      attempts: row['attempts'] as int? ?? 0,
      lastError: row['last_error'] is String ? row['last_error'] as String : null,
      nextRetryAt: DateTime.fromMillisecondsSinceEpoch(row['next_retry_at'] as int? ?? 0),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int? ?? 0),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PendingWrite &&
      other.provider == provider &&
      other.workId == workId &&
      other.externalId == externalId &&
      other.kind == kind &&
      other.patch == patch &&
      other.isAdd == isAdd &&
      other.isDelete == isDelete &&
      other.state == state &&
      other.attempts == attempts &&
      other.lastError == lastError &&
      other.nextRetryAt == nextRetryAt &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(
        provider,
        workId,
        externalId,
        kind,
        patch,
        isAdd,
        isDelete,
        state,
        attempts,
        lastError,
        nextRetryAt,
        updatedAt,
      );
}

/// Abstract network executor for draining queued writes to a tracker.
abstract class EntryWriteExecutor {
  Future<void> write({
    required AccountType provider,
    required String externalId,
    required MediaKind kind,
    required EntryPatch patch,
    int? malId,
  });

  Future<void> delete({
    required AccountType provider,
    required String externalId,
    required MediaKind kind,
    int? malId,
  });

  /// Attempts to look up [target]'s native ID from a known sibling link in [work].
  Future<String?> resolveExternalId({
    required AccountType target,
    required MediaKind kind,
    required WorkRecord work,
  });

  /// When the entry was last changed on the tracker itself (another device, the website),
  /// or null when unknown or not on the list.
  Future<DateTime?> remoteUpdatedAt({
    required AccountType provider,
    required String externalId,
    required MediaKind kind,
  });
}

/// Production [EntryWriteExecutor] delegating to [TrackerSyncService].
class TrackerSyncWriteExecutor implements EntryWriteExecutor {
  TrackerSyncWriteExecutor({TrackerSyncService? syncService})
      : _syncService = syncService;

  final TrackerSyncService? _syncService;
  TrackerSyncService get _service => _syncService ?? TrackerSyncService.instance;

  @override
  Future<void> write({
    required AccountType provider,
    required String externalId,
    required MediaKind kind,
    required EntryPatch patch,
    int? malId,
  }) async {
    final entry = patch.toSyncEntry();
    if (provider == AccountType.myanimelist) {
      final id = int.tryParse(externalId);
      if (id == null) throw const SyncUnsupported(AccountType.myanimelist);
      if (!_service.mal.connected) {
        throw const SyncAuthRequired(AccountType.myanimelist);
      }
      await _service.mal.write(id, entry, isAnime: kind.isAnime);
      return;
    }
    await _service.saveTracker(
      provider,
      externalId,
      kind.categoryName,
      entry,
      malId: malId,
    );
  }

  @override
  Future<void> delete({
    required AccountType provider,
    required String externalId,
    required MediaKind kind,
    int? malId,
  }) async {
    if (provider == AccountType.myanimelist) {
      // MAL delete goes through existing MAL delete path; unsupported via MalEntrySide.
      throw const SyncUnsupported(AccountType.myanimelist);
    }
    await _service.deleteTracker(
      provider,
      externalId,
      kind.categoryName,
      malId: malId,
    );
  }

  @override
  Future<String?> resolveExternalId({
    required AccountType target,
    required MediaKind kind,
    required WorkRecord work,
  }) async {
    final malId = work.malId;
    if (malId == null) return null;
    if (target == AccountType.myanimelist) return '$malId';
    final client = _service.clientFor(target);
    if (client == null || !client.supports(isAnime: kind.isAnime)) return null;
    return client.findByMalId(malId, isAnime: kind.isAnime);
  }

  @override
  Future<DateTime?> remoteUpdatedAt({
    required AccountType provider,
    required String externalId,
    required MediaKind kind,
  }) async {
    // MyAnimeList gives the entry's `updated_at`; the other trackers are not checked.
    if (provider != AccountType.myanimelist) return null;
    final id = int.tryParse(externalId);
    if (id == null) return null;
    try {
      final entry = await MalApi().getListEntry(kind == MediaKind.manga ? 'manga' : 'anime', id);
      return entry == null ? null : DateTime.tryParse(entry.updatedAt);
    } catch (_) {
      return null;
    }
  }
}

/// Summary of one [EntryWriteQueueRepository.drainProvider] pass.
@immutable
class DrainSummary {
  final int succeeded;
  final int droppedUnmapped;
  final int deferred;
  final int paused;
  final int failed;

  const DrainSummary({
    this.succeeded = 0,
    this.droppedUnmapped = 0,
    this.deferred = 0,
    this.paused = 0,
    this.failed = 0,
  });
}

/// SQLite-backed offline coalesced write outbox (`pending_writes`) and opt-in
/// secondary mirror rule store (`sync_mirror_rules`).
class EntryWriteQueueRepository {
  EntryWriteQueueRepository({
    required this.database,
    required this.identity,
    EntryWriteExecutor? executor,
    DateTime Function()? clock,
    this.maxAutoRetries = 5,
    this.backoffSteps = const <Duration>[
      Duration(seconds: 10),
      Duration(seconds: 30),
      Duration(minutes: 2),
      Duration(minutes: 10),
    ],
  })  : _executor = executor ?? TrackerSyncWriteExecutor(),
        _clock = clock ?? DateTime.now;

  static EntryWriteQueueRepository? _instance;
  static EntryWriteQueueRepository? get instanceOrNull => _instance;
  static EntryWriteQueueRepository get instance {
    final repo = _instance;
    if (repo == null) {
      throw StateError('EntryWriteQueueRepository has not been initialized.');
    }
    return repo;
  }

  static void setInstance(EntryWriteQueueRepository? repo) {
    _instance = repo;
  }

  final AppDatabase database;
  final WorkIdentityRepository identity;
  final EntryWriteExecutor _executor;
  final DateTime Function() _clock;
  final int maxAutoRetries;
  final List<Duration> backoffSteps;

  final StreamController<void> _changes = StreamController<void>.broadcast();
  final Set<AccountType> _draining = <AccountType>{};

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  Listenable? _authListenable;
  VoidCallback? _authListener;

  /// A queued edit older than this is checked against the tracker before it is sent.
  static const Duration conflictCheckAfter = Duration(minutes: 1);

  /// `last_error` of an edit held back because the entry changed on the tracker.
  static const String conflictError = 'changed_on_tracker';

  /// Emits whenever queued rows, drain states, or mirror rules change.
  Stream<void> get changes => _changes.stream;

  /// True while any provider is actively draining.
  bool get isDraining => _draining.isNotEmpty;

  bool isDrainingProvider(AccountType provider) => _draining.contains(provider);

  void _emitChange() {
    if (!_changes.isClosed) _changes.add(null);
  }

  // ---------------------------------------------------------------------------
  // Opt-in secondary mirror rules (`sync_mirror_rules`)
  // ---------------------------------------------------------------------------

  Future<bool> isMirrorEnabled(AccountType source, AccountType target) async {
    if (source == AccountType.none ||
        target == AccountType.none ||
        source == target) {
      return false;
    }
    final rows = await database.raw.query(
      'sync_mirror_rules',
      columns: const ['enabled'],
      where: 'source_tracker = ? AND target_tracker = ?',
      whereArgs: <Object>[source.name, target.name],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    return (rows.first['enabled'] as int) != 0;
  }

  Future<List<AccountType>> enabledMirrorTargets(AccountType source) async {
    if (source == AccountType.none) return const <AccountType>[];
    final rows = await database.raw.query(
      'sync_mirror_rules',
      columns: const ['target_tracker'],
      where: 'source_tracker = ? AND enabled = 1',
      whereArgs: <Object>[source.name],
    );
    return <AccountType>[
      for (final row in rows)
        if (accountTypeFromName('${row['target_tracker']}') case final t
            when t != AccountType.none && t != source)
          t,
    ];
  }

  Future<Map<AccountType, bool>> mirrorMapFor(AccountType source) async {
    final enabled = (await enabledMirrorTargets(source)).toSet();
    return <AccountType, bool>{
      for (final t in const <AccountType>[
        AccountType.myanimelist,
        AccountType.anilist,
        AccountType.kitsu,
        AccountType.simkl,
      ])
        if (t != source) t: enabled.contains(t),
    };
  }

  Future<void> setMirrorEnabled(
    AccountType source,
    AccountType target,
    bool enabled,
  ) async {
    if (source == AccountType.none ||
        target == AccountType.none ||
        source == target) {
      return;
    }
    await database.raw.insert(
      'sync_mirror_rules',
      <String, Object?>{
        'source_tracker': source.name,
        'target_tracker': target.name,
        'enabled': enabled ? 1 : 0,
        'updated_at': _clock().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    _emitChange();
  }

  Future<List<Map<String, Object?>>> exportMirrorRules() async {
    final rows = await database.raw.query(
      'sync_mirror_rules',
      where: 'enabled = 1',
    );
    return <Map<String, Object?>>[
      for (final r in rows)
        <String, Object?>{
          'source': r['source_tracker'],
          'target': r['target_tracker'],
          'enabled': true,
        },
    ];
  }

  Future<int> importMirrorRules(
    List<Object?> raw, {
    bool replace = false,
  }) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    var count = 0;
    await database.raw.transaction((txn) async {
      if (replace) {
        await txn.delete('sync_mirror_rules');
      }
      for (final item in raw) {
        if (item is! Map) continue;
        final src = accountTypeFromName('${item['source']}');
        final dst = accountTypeFromName('${item['target']}');
        final enabled = item['enabled'] == true;
        if (src == AccountType.none || dst == AccountType.none || src == dst) {
          continue;
        }
        await txn.insert(
          'sync_mirror_rules',
          <String, Object?>{
            'source_tracker': src.name,
            'target_tracker': dst.name,
            'enabled': enabled ? 1 : 0,
            'updated_at': nowMs,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        count++;
      }
    });
    _emitChange();
    return count;
  }

  // ---------------------------------------------------------------------------
  // Enqueue & coalescing (`pending_writes`)
  // ---------------------------------------------------------------------------

  /// Queues a field-level diff for `(provider, workId)`, coalescing with any
  /// existing queued write for the same entry.
  ///
  /// Returns `null` if an offline `isAdd` was subsequently cancelled by an
  /// offline `isDelete` (nothing left to transmit).
  Future<PendingWrite?> enqueue({
    required AccountType provider,
    required int workId,
    String? externalId,
    required MediaKind kind,
    required EntryPatch patch,
    bool isAdd = false,
    bool isDelete = false,
  }) async {
    if (provider == AccountType.none) return null;
    if (!isDelete && patch.isEmpty) return null;

    final nowMs = _clock().millisecondsSinceEpoch;
    PendingWrite? result;

    await database.raw.transaction((txn) async {
      final existingRows = await txn.query(
        'pending_writes',
        where: 'provider = ? AND work_id = ?',
        whereArgs: <Object>[provider.name, workId],
        limit: 1,
      );

      if (existingRows.isNotEmpty) {
        final existing = PendingWrite.fromRow(existingRows.first);

        // Added and deleted while still offline -> cancel out completely.
        if (existing.isAdd && isDelete) {
          await txn.delete(
            'pending_writes',
            where: 'provider = ? AND work_id = ?',
            whereArgs: <Object>[provider.name, workId],
          );
          result = null;
          return;
        }

        final mergedPatch = isDelete ? EntryPatch.empty : existing.patch.merge(patch);
        final mergedAdd = isDelete ? false : (existing.isAdd || isAdd);
        final mergedExternalId =
            (externalId != null && externalId.isNotEmpty) ? externalId : existing.externalId;

        final row = <String, Object?>{
          'provider': provider.name,
          'work_id': workId,
          'external_id': mergedExternalId,
          'kind': kind.name,
          'changes_json': jsonEncode(mergedPatch.toJson()),
          'is_add': mergedAdd ? 1 : 0,
          'is_delete': isDelete ? 1 : 0,
          'state': PendingWriteState.pending.dbValue,
          'attempts': 0,
          'last_error': null,
          'next_retry_at': 0,
          'updated_at': nowMs,
        };
        await txn.insert(
          'pending_writes',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        result = PendingWrite.fromRow(row);
        return;
      }

      final row = <String, Object?>{
        'provider': provider.name,
        'work_id': workId,
        'external_id': externalId,
        'kind': kind.name,
        'changes_json': jsonEncode((isDelete ? EntryPatch.empty : patch).toJson()),
        'is_add': isDelete ? 0 : (isAdd ? 1 : 0),
        'is_delete': isDelete ? 1 : 0,
        'state': PendingWriteState.pending.dbValue,
        'attempts': 0,
        'last_error': null,
        'next_retry_at': 0,
        'updated_at': nowMs,
      };
      await txn.insert(
        'pending_writes',
        row,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      result = PendingWrite.fromRow(row);
    });

    _emitChange();
    return result;
  }

  Future<List<PendingWrite>> listAll({AccountType? provider}) async {
    final rows = await database.raw.query(
      'pending_writes',
      where: provider == null ? null : 'provider = ?',
      whereArgs: provider == null ? null : <Object>[provider.name],
      orderBy: 'updated_at ASC',
    );
    return rows.map(PendingWrite.fromRow).toList(growable: false);
  }

  Future<int> countPending({AccountType? provider}) async {
    final rows = await database.raw.rawQuery(
      provider == null
          ? 'SELECT COUNT(*) FROM pending_writes'
          : 'SELECT COUNT(*) FROM pending_writes WHERE provider = ?',
      provider == null ? null : <Object>[provider.name],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<void> discard(AccountType provider, int workId) async {
    await database.raw.delete(
      'pending_writes',
      where: 'provider = ? AND work_id = ?',
      whereArgs: <Object>[provider.name, workId],
    );
    _emitChange();
  }

  Future<void> retryOne(AccountType provider, int workId) async {
    await database.raw.update(
      'pending_writes',
      <String, Object?>{
        'state': PendingWriteState.pending.dbValue,
        'attempts': 0,
        'last_error': null,
        'next_retry_at': 0,
        // Retrying is a choice: an edit held back by a newer tracker change is sent now.
        'updated_at': _clock().millisecondsSinceEpoch,
      },
      where: 'provider = ? AND work_id = ?',
      whereArgs: <Object>[provider.name, workId],
    );
    _emitChange();
  }

  Future<void> retryAll({AccountType? provider}) async {
    await database.raw.update(
      'pending_writes',
      <String, Object?>{
        'state': PendingWriteState.pending.dbValue,
        'attempts': 0,
        'last_error': null,
        'next_retry_at': 0,
        'updated_at': _clock().millisecondsSinceEpoch,
      },
      where: provider == null ? null : 'provider = ?',
      whereArgs: provider == null ? null : <Object>[provider.name],
    );
    _emitChange();
  }

  /// Unpauses writes halted for `401 / needsReLogin` once [provider] signs back in.
  Future<void> resumeAfterAuth(AccountType provider) async {
    final updated = await database.raw.update(
      'pending_writes',
      <String, Object?>{
        'state': PendingWriteState.pending.dbValue,
        'attempts': 0,
        'last_error': null,
        'next_retry_at': 0,
      },
      where: 'provider = ? AND state = ?',
      whereArgs: <Object>[provider.name, PendingWriteState.pausedAuth.dbValue],
    );
    if (updated > 0) {
      _emitChange();
      unawaited(drainProvider(provider));
    }
  }

  // ---------------------------------------------------------------------------
  // Drain Engine
  // ---------------------------------------------------------------------------

  Future<Map<AccountType, DrainSummary>> drainAll() async {
    final rows = await database.raw.rawQuery(
      'SELECT DISTINCT provider FROM pending_writes',
    );
    final providers = <AccountType>[
      for (final r in rows)
        if (accountTypeFromName('${r['provider']}') case final p
            when p != AccountType.none)
          p,
    ];
    final summaries = <AccountType, DrainSummary>{};
    await Future.wait(<Future<void>>[
      for (final p in providers)
        drainProvider(p).then((s) => summaries[p] = s),
    ]);
    return summaries;
  }

  Future<DrainSummary> drainProvider(AccountType provider) async {
    if (provider == AccountType.none) return const DrainSummary();
    if (!_draining.add(provider)) return const DrainSummary();
    _emitChange();

    var succeeded = 0;
    var droppedUnmapped = 0;
    var deferred = 0;
    var paused = 0;
    var failed = 0;

    try {
      while (true) {
        final nowMs = _clock().millisecondsSinceEpoch;
        final nextRows = await database.raw.query(
          'pending_writes',
          where:
              'provider = ? AND (state = ? OR (state = ? AND next_retry_at <= ?)) AND next_retry_at <= ?',
          whereArgs: <Object>[
            provider.name,
            PendingWriteState.pending.dbValue,
            PendingWriteState.pausedRate.dbValue,
            nowMs,
            nowMs,
          ],
          orderBy: 'updated_at ASC',
          limit: 1,
        );
        if (nextRows.isEmpty) break;

        final item = PendingWrite.fromRow(nextRows.first);
        final work = await identity.getWork(item.workId);
        var externalId = item.externalId ?? work?.siteIdFor(provider);

        // Lazily auto-resolve externalId via WorkIdentityRepository (with link_misses backoff).
        if (externalId == null && work != null) {
          externalId = await identity.resolveSiteId(
            workId: item.workId,
            target: provider,
            kind: item.kind,
            lookup: (w) => _executor.resolveExternalId(
              target: provider,
              kind: item.kind,
              work: w,
            ),
          );
          if (externalId != null) {
            await database.raw.update(
              'pending_writes',
              <String, Object?>{'external_id': externalId},
              where: 'provider = ? AND work_id = ?',
              whereArgs: <Object>[provider.name, item.workId],
            );
          }
        }

        if (externalId == null) {
          // Unmapped or explicitly unlinked -> drop silently (link_misses handles retry window).
          await _deleteIfUnchanged(item);
          droppedUnmapped++;
          _emitChange();
          continue;
        }

        // An edit that waited (offline, rate limit) is not sent over a newer change made on
        // the tracker meanwhile: it stops as failed, and Retry in the queue sends it anyway.
        if (_clock().difference(item.updatedAt) >= conflictCheckAfter) {
          final remote = await _executor.remoteUpdatedAt(
            provider: provider,
            externalId: externalId,
            kind: item.kind,
          );
          if (remote != null && remote.isAfter(item.updatedAt)) {
            await _markState(item, state: PendingWriteState.failed, lastError: conflictError);
            failed++;
            _emitChange();
            continue;
          }
        }

        try {
          if (item.isDelete) {
            await _executor.delete(
              provider: provider,
              externalId: externalId,
              kind: item.kind,
              malId: work?.malId,
            );
          } else {
            await _executor.write(
              provider: provider,
              externalId: externalId,
              kind: item.kind,
              patch: item.patch,
              malId: work?.malId,
            );
          }
          await _deleteIfUnchanged(item);
          succeeded++;
          _emitChange();
        } on SyncAuthRequired catch (e) {
          await _markState(
            item,
            state: PendingWriteState.pausedAuth,
            lastError: e.toString(),
          );
          paused++;
          _emitChange();
          break; // Pause remaining writes for this provider until re-login.
        } on SyncRateLimitedException catch (e) {
          final resumeAt = _clock().add(e.retryAfter).millisecondsSinceEpoch;
          await _markState(
            item,
            state: PendingWriteState.pausedRate,
            lastError: e.detail,
            nextRetryAtMs: resumeAt,
          );
          paused++;
          _emitChange();
          break;
        } on SyncUnsupported {
          await _deleteIfUnchanged(item);
          droppedUnmapped++;
          _emitChange();
        } on SyncRequestFailed catch (e) {
          if (e.statusCode == 429) {
            final resumeAt =
                _clock().add(const Duration(seconds: 60)).millisecondsSinceEpoch;
            await _markState(
              item,
              state: PendingWriteState.pausedRate,
              lastError: 'HTTP 429',
              nextRetryAtMs: resumeAt,
            );
            paused++;
            _emitChange();
            break;
          }
          if (item.isDelete && e.statusCode == 404) {
            await _deleteIfUnchanged(item);
            succeeded++;
            _emitChange();
            continue;
          }
          final reachedLimit = await _scheduleTransientFailure(item, e.toString());
          if (reachedLimit) {
            failed++;
          } else {
            deferred++;
          }
          _emitChange();
          break;
        } catch (e) {
          final reachedLimit = await _scheduleTransientFailure(item, e.toString());
          if (reachedLimit) {
            failed++;
          } else {
            deferred++;
          }
          _emitChange();
          break;
        }
      }
    } finally {
      _draining.remove(provider);
      _emitChange();
    }

    return DrainSummary(
      succeeded: succeeded,
      droppedUnmapped: droppedUnmapped,
      deferred: deferred,
      paused: paused,
      failed: failed,
    );
  }

  /// Deletes the row only if no newer coalesced edit arrived while in flight.
  Future<void> _deleteIfUnchanged(PendingWrite item) async {
    await database.raw.delete(
      'pending_writes',
      where: 'provider = ? AND work_id = ? AND updated_at = ?',
      whereArgs: <Object>[
        item.provider.name,
        item.workId,
        item.updatedAt.millisecondsSinceEpoch,
      ],
    );
  }

  Future<void> _markState(
    PendingWrite item, {
    required PendingWriteState state,
    String? lastError,
    int? attempts,
    int? nextRetryAtMs,
  }) async {
    await database.raw.update(
      'pending_writes',
      <String, Object?>{
        'state': state.dbValue,
        if (lastError != null) 'last_error': lastError,
        if (attempts != null) 'attempts': attempts,
        if (nextRetryAtMs != null) 'next_retry_at': nextRetryAtMs,
      },
      where: 'provider = ? AND work_id = ? AND updated_at = ?',
      whereArgs: <Object>[
        item.provider.name,
        item.workId,
        item.updatedAt.millisecondsSinceEpoch,
      ],
    );
  }

  Future<bool> _scheduleTransientFailure(PendingWrite item, String error) async {
    final nextAttempts = item.attempts + 1;
    if (nextAttempts >= maxAutoRetries) {
      await _markState(
        item,
        state: PendingWriteState.failed,
        attempts: nextAttempts,
        lastError: error,
      );
      return true;
    }
    final stepIndex = (nextAttempts - 1).clamp(0, backoffSteps.length - 1);
    final delay = backoffSteps[stepIndex];
    final nextRetryAt = _clock().add(delay).millisecondsSinceEpoch;
    await _markState(
      item,
      state: PendingWriteState.pending,
      attempts: nextAttempts,
      lastError: error,
      nextRetryAtMs: nextRetryAt,
    );
    return false;
  }

  /// Subscribes to connectivity and auth changes so queued writes resume automatically.
  void startAutoResume({
    Stream<List<ConnectivityResult>>? connectivityStream,
    UserManager? userManager,
  }) {
    _connectivitySub?.cancel();
    final stream = connectivityStream ?? Connectivity().onConnectivityChanged;
    _connectivitySub = stream.listen((results) {
      final online = results.any((r) => r != ConnectivityResult.none);
      if (online) unawaited(drainAll());
    });

    if (_authListenable != null && _authListener != null) {
      _authListenable!.removeListener(_authListener!);
    }
    final manager = userManager ?? UserManager.instance;
    _authListenable = manager;
    _authListener = () {
      for (final tracker in manager.authenticatedTrackers) {
        unawaited(resumeAfterAuth(tracker));
      }
    };
    manager.addListener(_authListener!);
  }

  Future<void> dispose() async {
    await _connectivitySub?.cancel();
    _connectivitySub = null;
    if (_authListenable != null && _authListener != null) {
      _authListenable!.removeListener(_authListener!);
    }
    _authListenable = null;
    _authListener = null;
    await _changes.close();
  }
}
