import 'dart:async';

import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/api/MAL/models/my_anime_list_status.dart';
import 'package:mywatchlist/data/services/api/MAL/models/my_manga_list_status.dart';
import 'package:mywatchlist/data/services/tracker_sync_service.dart';
import 'package:mywatchlist/data/services/user/accounts/active_tracker_session.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/domain/capabilities/entry_patch.dart' as domain_patch;
import 'package:mywatchlist/domain/capabilities/tracker_capabilities.dart'
    show EntryField;
import 'package:mywatchlist/domain/identity/work_identity.dart' show MediaKind;
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/use_cases/list_mutation_bridge.dart';
import 'package:mywatchlist/ui/core/haptics/app_haptics.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_memory.dart';
import 'package:mywatchlist/ui/features/explore/views/explore_data.dart';
import 'package:mywatchlist/ui/features/home/widgets/home_sections.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_rules.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry_service.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_session.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_entry.dart';

/// Tracker-agnostic [ListEntryService] implementing Catalogue.moe's **Main List**
/// write semantics from the canonical Detail / Quick Edit UI:
///
/// - When Main List is **MyAnimeList**, delegates directly to [MalListEntryService].
/// - When Main List is **AniList**, **Kitsu**, or **Simkl**, resolves the
///   canonical MAL id to the Main List tracker's id via [TrackerSyncService]
///   (`WorkIdentityRepository` + remote lookup), reads/writes/deletes on the
///   Main List tracker first (with offline queue fallback), updates shared
///   status caches, and mirrors to connected secondary trackers via
///   [ListMutationBridge].
class UnifiedListEntryService implements ListEntryService {
  const UnifiedListEntryService({
    AccountType? activeTrackerOverride,
    MalListEntryService? malService,
    TrackerSyncService? syncService,
    ListStatusCache? cache,
    bool Function(AccountType tracker)? isAuthenticated,
  })  : _activeTrackerOverride = activeTrackerOverride,
        _malService = malService,
        _syncService = syncService,
        _cache = cache,
        _isAuthenticated = isAuthenticated;

  final AccountType? _activeTrackerOverride;
  final MalListEntryService? _malService;
  final TrackerSyncService? _syncService;
  final ListStatusCache? _cache;
  final bool Function(AccountType tracker)? _isAuthenticated;

  AccountType get _active =>
      _activeTrackerOverride ?? ActiveTrackerSession.current.active;
  MalListEntryService get _mal => _malService ?? const MalListEntryService();
  TrackerSyncService get _sync => _syncService ?? TrackerSyncService.instance;
  ListStatusCache get _statusCache => _cache ?? ListStatusCache.instance;

  bool _trackerAuthed(AccountType tracker) =>
      _isAuthenticated?.call(tracker) ??
      UserManager.instance.isAuthenticated(tracker);

  @override
  bool get canEdit {
    final active = _active;
    if (active == AccountType.myanimelist) return _mal.canEdit;
    if (active == AccountType.none) return false;
    return _trackerAuthed(active);
  }

  static ListEntry? _fromSyncEntry(SyncEntry? s) {
    if (s == null || s.isRemoved) return null;
    final status = s.status?.trim() ?? '';
    if (status.isEmpty) return null;
    return ListEntry(
      status: status,
      score: s.score?.round() ?? 0,
      progress: s.progress ?? 0,
      volumes: s.volumes ?? 0,
      timesRepeated: s.repeat ?? 0,
      startDate: s.startDate,
      finishDate: s.finishDate,
      comments: s.notes ?? '',
    );
  }

  static domain_patch.EntryPatch _toDomainPatch(EntryPatch patch) {
    final cleared = <EntryField>{
      if (patch.clearStartDate) EntryField.startDate,
      if (patch.clearFinishDate) EntryField.finishDate,
    };
    return domain_patch.EntryPatch(
      status: patch.status,
      score: patch.score?.toDouble(),
      progress: patch.progress,
      volumes: patch.volumes,
      rewatches: patch.timesRepeated,
      isRewatching: patch.isRepeating,
      priority: patch.priority,
      rewatchValue: patch.repeatValue,
      startDate: patch.clearStartDate ? null : patch.startDate,
      finishDate: patch.clearFinishDate ? null : patch.finishDate,
      notes: patch.comments,
      clearedFields: cleared,
    );
  }

  static Object _toTypedStatus(ListEntry entry, {required bool isAnime}) {
    final nowIso = (entry.updatedAt ?? DateTime.now().toUtc()).toIso8601String();
    final raw = MyListStatus(
      status: entry.status,
      score: entry.score,
      numEpisodesWatched: isAnime ? entry.progress : 0,
      numChaptersRead: isAnime ? null : entry.progress,
      numVolumesRead: isAnime ? null : entry.volumes,
      isRewatching: isAnime ? entry.isRepeating : false,
      isRereading: isAnime ? false : entry.isRepeating,
      updatedAt: nowIso,
      numTimesRewatched: isAnime ? entry.timesRepeated : 0,
      numTimesReread: isAnime ? 0 : entry.timesRepeated,
      rewatchValue: isAnime ? entry.repeatValue : 0,
      rereadValue: isAnime ? 0 : entry.repeatValue,
      priority: entry.priority,
      startDate: entry.startDate,
      finishDate: entry.finishDate,
      tags: entry.tags,
      comments: entry.comments,
    );
    return isAnime
        ? MyAnimeListStatus.fromListStatus(raw)
        : MyMangaListStatus.fromListStatus(raw);
  }

  @override
  Future<EditableContent> load(int id, {required bool isAnime}) async {
    final active = _active;
    if (active == AccountType.myanimelist) {
      return _mal.load(id, isAnime: isAnime);
    }
    final category = isAnime ? 'anime' : 'manga';
    final client = _sync.clientFor(active);
    if (client == null || !client.supports(isAnime: isAnime)) {
      return EditableContent(id: id, isAnime: isAnime);
    }
    final trackerId = await _sync.resolveLink(id, category, active);
    if (trackerId == null || trackerId.isEmpty) {
      return EditableContent(id: id, isAnime: isAnime);
    }
    final existing = await _sync.readTracker(
      active,
      trackerId,
      category,
      malId: id,
    );
    return EditableContent(
      id: id,
      isAnime: isAnime,
      entry: _fromSyncEntry(existing),
    );
  }

  @override
  Future<EntryUpdate> update(
    int id, {
    required bool isAnime,
    required EntryPatch patch,
    ListEntry? previous,
  }) async {
    final active = _active;
    if (active == AccountType.myanimelist) {
      return _mal.update(id, isAnime: isAnime, patch: patch, previous: previous);
    }
    final category = isAnime ? 'anime' : 'manga';
    final kind = isAnime ? MediaKind.anime : MediaKind.manga;
    final trackerId = await _sync.resolveLink(id, category, active);
    if (trackerId == null || trackerId.isEmpty) {
      throw EntryLoadFailed('Unmapped title #$id on ${active.name}');
    }
    final domainPatch = _toDomainPatch(patch);
    final payload = SyncEntry(
      status: patch.status ?? previous?.status,
      score: (patch.score ?? previous?.score)?.toDouble(),
      progress: patch.progress ?? previous?.progress,
      volumes: isAnime ? null : (patch.volumes ?? previous?.volumes),
      startDate: patch.clearStartDate
          ? ''
          : (patch.startDate ?? previous?.startDate),
      finishDate: patch.clearFinishDate
          ? ''
          : (patch.finishDate ?? previous?.finishDate),
      repeat: patch.timesRepeated ?? previous?.timesRepeated,
      notes: patch.comments ?? previous?.comments,
    );

    SyncEntry saved;
    var queuedOffline = false;
    try {
      saved = await _sync.saveTracker(
        active,
        trackerId,
        category,
        payload,
        malId: id,
      );
    } catch (e) {
      if (ListMutationBridge.isTransientNetworkError(e)) {
        final optimistic = CachedListStatus(
          status: payload.status ?? '',
          score: payload.score?.round() ?? 0,
          progress: payload.progress ?? 0,
          repeating: patch.isRepeating ?? previous?.isRepeating ?? false,
        );
        queuedOffline = await ListMutationBridge.enqueueOfflineFallback(
          activeTracker: active,
          kind: kind,
          siteId: trackerId,
          patch: domainPatch,
          isAdd: previous == null || previous.status.isEmpty,
          numericId: id,
          optimisticStatus: optimistic.status.isNotEmpty ? optimistic : null,
        );
        if (!queuedOffline) rethrow;
        saved = payload;
      } else {
        rethrow;
      }
    }

    final entry = ListEntry(
      status: saved.status ?? payload.status ?? previous?.status ?? '',
      score: saved.score?.round() ?? patch.score ?? previous?.score ?? 0,
      progress: saved.progress ?? patch.progress ?? previous?.progress ?? 0,
      volumes: isAnime
          ? 0
          : (saved.volumes ?? patch.volumes ?? previous?.volumes ?? 0),
      isRepeating: patch.isRepeating ?? previous?.isRepeating ?? false,
      timesRepeated:
          saved.repeat ?? patch.timesRepeated ?? previous?.timesRepeated ?? 0,
      startDate: patch.clearStartDate
          ? null
          : (saved.startDate ?? patch.startDate ?? previous?.startDate),
      finishDate: patch.clearFinishDate
          ? null
          : (saved.finishDate ?? patch.finishDate ?? previous?.finishDate),
      comments: saved.notes ?? patch.comments ?? previous?.comments ?? '',
      updatedAt: DateTime.now().toUtc(),
    );

    if (entry.status.isNotEmpty) {
      _statusCache.put(
        id,
        CachedListStatus(
          status: entry.status,
          score: entry.score,
          progress: entry.progress,
          repeating: entry.isRepeating,
        ),
        category: category,
      );
    }
    HomeSectionCache.clearPrefix(HomeUserListSection.cachePrefix);
    AppHaptics.success();
    if (!queuedOffline) {
      unawaited(
        ListMutationBridge.mirrorAfterPrimaryWrite(
          activeTracker: active,
          kind: kind,
          siteId: trackerId,
          patch: domainPatch,
          isAdd: previous == null || previous.status.isEmpty,
        ),
      );
    }
    return EntryUpdate(entry, _toTypedStatus(entry, isAnime: isAnime));
  }

  @override
  Future<void> delete(int id, {required bool isAnime}) async {
    final active = _active;
    if (active == AccountType.myanimelist) {
      return _mal.delete(id, isAnime: isAnime);
    }
    final category = isAnime ? 'anime' : 'manga';
    final kind = isAnime ? MediaKind.anime : MediaKind.manga;
    final trackerId = await _sync.resolveLink(id, category, active);
    if (trackerId == null || trackerId.isEmpty) return;

    var queuedOffline = false;
    try {
      await _sync.deleteTracker(active, trackerId, category, malId: id);
    } catch (e) {
      if (ListMutationBridge.isTransientNetworkError(e)) {
        queuedOffline = await ListMutationBridge.enqueueOfflineFallback(
          activeTracker: active,
          kind: kind,
          siteId: trackerId,
          patch: domain_patch.EntryPatch.empty,
          isDelete: true,
          numericId: id,
        );
        if (!queuedOffline) rethrow;
      } else {
        rethrow;
      }
    }

    AppHaptics.warning();
    _statusCache.remove(id, category: category);
    final parsedTrackerId = int.tryParse(trackerId);
    if (parsedTrackerId != null) {
      ListSession.instance.removeForTracker(active, category, parsedTrackerId);
    }
    DetailMemory.instance.evict(category, id);
    HomeSectionCache.clearPrefix(HomeUserListSection.cachePrefix);
    ExploreCache.instance.clear();
    if (!queuedOffline) {
      unawaited(
        ListMutationBridge.mirrorAfterPrimaryWrite(
          activeTracker: active,
          kind: kind,
          siteId: trackerId,
          patch: domain_patch.EntryPatch.empty,
          isDelete: true,
        ),
      );
    }
  }
}
