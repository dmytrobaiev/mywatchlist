import 'dart:async';
import 'dart:io' show SocketException;

import 'package:http/http.dart' as http;
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/domain/capabilities/entry_patch.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/use_cases/plan_entry_write.dart';
import 'package:mywatchlist/domain/use_cases/record_list_edit.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';

/// Bridges tracker list mutations (`+1/-1`, Quick Edit, Delete) to the
/// Outbox-First [RecordListEdit] + [EntryWriteQueueRepository] pipeline:
///
/// 1. When an online primary write succeeds, fans out opt-in capability-planned
///    diffs to connected secondary trackers in the background.
/// 2. When a primary write fails due to a transient connectivity error, enqueues
///    the mutation into SQLite `pending_writes` with optimistic [ListStatusCache]
///    updates so the edit never drops and drains automatically on reconnect.
abstract final class ListMutationBridge {
  static bool isTransientNetworkError(Object error) =>
      error is SocketException ||
      error is http.ClientException ||
      error is TimeoutException;

  /// Enqueues an offline/fallback primary write + secondary mirror fan-out
  /// through [RecordListEdit]. Returns `true` if queued, `false` if the SQLite
  /// outbox is unavailable (e.g. web or isolated unit tests).
  static Future<bool> enqueueOfflineFallback({
    required AccountType activeTracker,
    required MediaKind kind,
    required String siteId,
    required EntryPatch patch,
    bool isAdd = false,
    bool isDelete = false,
    int? numericId,
    CachedListStatus? optimisticStatus,
    RecordListEdit? recorder,
  }) async {
    final useCase = recorder ?? RecordListEdit.instanceOrNull;
    if (useCase == null) return false;
    await useCase(
      activeTracker: activeTracker,
      kind: kind,
      siteId: siteId,
      patch: patch,
      isAdd: isAdd,
      isDelete: isDelete,
      numericId: numericId,
      optimisticStatus: optimisticStatus,
      drainImmediately: false,
    );
    return true;
  }

  /// Fans out a completed primary write to opt-in enabled secondary trackers
  /// without re-queuing the already-succeeded primary tracker.
  static Future<List<AccountType>> mirrorAfterPrimaryWrite({
    required AccountType activeTracker,
    required MediaKind kind,
    required String siteId,
    required EntryPatch patch,
    bool isAdd = false,
    bool isDelete = false,
    EntryWriteQueueRepository? queue,
    WorkIdentityRepository? identity,
    PlanEntryWrite planner = const PlanEntryWrite(),
    bool Function(AccountType tracker)? isConnected,
  }) async {
    final q = queue ?? EntryWriteQueueRepository.instanceOrNull;
    final idRepo = identity ?? WorkIdentityRepository.instanceOrNull;
    if (q == null || idRepo == null) return const <AccountType>[];

    final targets = await q.enabledMirrorTargets(activeTracker);
    if (targets.isEmpty) return const <AccountType>[];

    final connected = isConnected ?? UserManager.instance.isAuthenticated;
    final workId = await idRepo.ensureWork(
      activeTracker,
      kind,
      siteId,
      origin: activeTracker == AccountType.myanimelist
          ? LinkOrigin.autoMal
          : LinkOrigin.autoMapping,
    );

    final mirrored = <AccountType>[];
    for (final target in targets) {
      if (target == activeTracker || !connected(target)) continue;
      if (await idRepo.isUnlinked(workId, target, kind)) continue;
      final existingTargetId = await idRepo.getSiteId(workId, target, kind);

      if (isDelete) {
        if (existingTargetId == null) continue;
        final enqueued = await q.enqueue(
          provider: target,
          workId: workId,
          externalId: existingTargetId,
          kind: kind,
          patch: EntryPatch.empty,
          isDelete: true,
        );
        if (enqueued != null) mirrored.add(target);
        continue;
      }

      final plan = planner(target: target, kind: kind, patch: patch);
      if (!plan.canExecute) continue;
      if (existingTargetId == null &&
          await idRepo.isMissCached(workId, target, kind)) {
        continue;
      }
      final enqueued = await q.enqueue(
        provider: target,
        workId: workId,
        externalId: existingTargetId,
        kind: kind,
        patch: plan.adaptedPatch,
        isAdd: isAdd,
      );
      if (enqueued != null) mirrored.add(target);
    }

    if (mirrored.isNotEmpty) {
      unawaited(q.drainAll());
    }
    return mirrored;
  }
}
