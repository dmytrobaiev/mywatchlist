import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/domain/capabilities/entry_patch.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/use_cases/plan_entry_write.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';

/// Outcome of [RecordListEdit.call].
@immutable
class RecordListEditResult {
  final int workId;
  final bool primaryQueued;
  final List<AccountType> mirroredTargets;
  final Map<AccountType, PlannedWrite> plans;

  const RecordListEditResult({
    required this.workId,
    required this.primaryQueued,
    required this.mirroredTargets,
    required this.plans,
  });
}

/// Unified Domain Use Case for recording any list edit (`+1/-1`, Edit sheet,
/// Quick update, Delete):
/// 1. Applies immediate optimistic feedback to [ListStatusCache].
/// 2. Ensures canonical `work_id` in [WorkIdentityRepository].
/// 3. Enqueues a coalesced primary write in [EntryWriteQueueRepository].
/// 4. Fans out capability-planned diffs to opt-in connected secondary trackers.
/// 5. Triggers a non-blocking drain.
class RecordListEdit {
  RecordListEdit({
    required this.queue,
    required this.identity,
    this.planner = const PlanEntryWrite(),
    ListStatusCache? statusCache,
    bool Function(AccountType tracker)? isConnected,
  })  : _statusCache = statusCache,
        _isConnected = isConnected;

  static RecordListEdit? _instance;
  static RecordListEdit? get instanceOrNull => _instance;
  static void setInstance(RecordListEdit? value) => _instance = value;

  final EntryWriteQueueRepository queue;
  final WorkIdentityRepository identity;
  final PlanEntryWrite planner;
  final ListStatusCache? _statusCache;
  final bool Function(AccountType tracker)? _isConnected;

  ListStatusCache get _cache => _statusCache ?? ListStatusCache.instance;
  bool _connected(AccountType tracker) =>
      _isConnected?.call(tracker) ?? UserManager.instance.isAuthenticated(tracker);

  Future<RecordListEditResult> call({
    required AccountType activeTracker,
    required MediaKind kind,
    required String siteId,
    required EntryPatch patch,
    bool isAdd = false,
    bool isDelete = false,
    int? numericId,
    CachedListStatus? optimisticStatus,
    bool drainImmediately = true,
  }) async {
    // 1. Optimistic UI cache update (synchronous -> 120 Hz zero-jank badges).
    final parsedId = numericId ?? int.tryParse(siteId);
    if (parsedId != null) {
      if (isDelete) {
        _cache.remove(parsedId, category: kind.categoryName, tracker: activeTracker);
      } else if (optimisticStatus != null) {
        _cache.put(
          parsedId,
          optimisticStatus,
          category: kind.categoryName,
          tracker: activeTracker,
        );
      }
    }

    // 2. Canonical work identity.
    final workId = await identity.ensureWork(
      activeTracker,
      kind,
      siteId,
      origin: activeTracker == AccountType.myanimelist
          ? LinkOrigin.autoMal
          : LinkOrigin.autoMapping,
    );

    // 3. Plan & enqueue primary tracker write.
    final plans = <AccountType, PlannedWrite>{};
    var primaryQueued = false;
    if (isDelete) {
      final enqueued = await queue.enqueue(
        provider: activeTracker,
        workId: workId,
        externalId: siteId,
        kind: kind,
        patch: EntryPatch.empty,
        isDelete: true,
      );
      primaryQueued = enqueued != null;
    } else {
      final primaryPlan = planner(target: activeTracker, kind: kind, patch: patch);
      plans[activeTracker] = primaryPlan;
      if (primaryPlan.canExecute) {
        final enqueued = await queue.enqueue(
          provider: activeTracker,
          workId: workId,
          externalId: siteId,
          kind: kind,
          patch: primaryPlan.adaptedPatch,
          isAdd: isAdd,
        );
        primaryQueued = enqueued != null;
      }
    }

    // 4. Opt-in secondary tracker fan-out.
    final mirroredTargets = <AccountType>[];
    final targets = await queue.enabledMirrorTargets(activeTracker);
    for (final target in targets) {
      if (target == activeTracker || !_connected(target)) continue;

      // Never fan out to a tracker the user explicitly unlinked from this work.
      if (await identity.isUnlinked(workId, target, kind)) continue;

      final existingTargetId = await identity.getSiteId(workId, target, kind);

      if (isDelete) {
        // Only mirror deletes when already linked.
        if (existingTargetId == null) continue;
        final enqueued = await queue.enqueue(
          provider: target,
          workId: workId,
          externalId: existingTargetId,
          kind: kind,
          patch: EntryPatch.empty,
          isDelete: true,
        );
        if (enqueued != null) mirroredTargets.add(target);
        continue;
      }

      final secondaryPlan = planner(target: target, kind: kind, patch: patch);
      plans[target] = secondaryPlan;
      if (!secondaryPlan.canExecute) continue;

      // If unlinked & miss-cached, skip enqueuing noise.
      if (existingTargetId == null &&
          await identity.isMissCached(workId, target, kind)) {
        continue;
      }

      final enqueued = await queue.enqueue(
        provider: target,
        workId: workId,
        externalId: existingTargetId,
        kind: kind,
        patch: secondaryPlan.adaptedPatch,
        isAdd: isAdd,
      );
      if (enqueued != null) {
        mirroredTargets.add(target);
      }
    }

    // 5. Kick off background drain.
    if (drainImmediately) {
      unawaited(queue.drainAll());
    }

    return RecordListEditResult(
      workId: workId,
      primaryQueued: primaryQueued,
      mirroredTargets: List.unmodifiable(mirroredTargets),
      plans: Map.unmodifiable(plans),
    );
  }
}
