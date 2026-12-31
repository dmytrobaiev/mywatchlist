import 'dart:async';
import 'dart:convert';

import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/domain/capabilities/entry_patch.dart' as domain_patch;
import 'package:mywatchlist/domain/capabilities/tracker_capabilities.dart'
    show EntryField;
import 'package:mywatchlist/domain/identity/work_identity.dart' show MediaKind;
import 'package:mywatchlist/domain/use_cases/list_mutation_bridge.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_memory.dart';
import 'package:mywatchlist/ui/features/explore/views/explore_data.dart';
import 'package:mywatchlist/ui/features/profile/views/user_profile_data.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/data/services/api/MAL/models/my_anime_list_status.dart';
import 'package:mywatchlist/data/services/api/MAL/models/my_manga_list_status.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_connect.dart';
import 'package:mywatchlist/ui/core/haptics/app_haptics.dart';
import 'package:mywatchlist/data/services/user/accounts/provider/account_manager_singleton.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/ui/features/home/widgets/home_sections.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_rules.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_session.dart';

/// The list entry could not be loaded (HTTP error or unreadable answer).
class EntryLoadFailed implements Exception {
  final Object cause;
  const EntryLoadFailed(this.cause);
  @override
  String toString() => 'EntryLoadFailed: $cause';
}

/// Result of a list write: the new entry and the tracker status given as is
/// to `ContentEditWidget.onListStatusChange` (`MyAnimeListStatus` or
/// `MyMangaListStatus` for MAL, dates kept as MAL text).
class EntryUpdate {
  final ListEntry entry;
  final Object status;
  const EntryUpdate(this.entry, this.status);
}

/// Reads and writes the user's list entry on one tracker.
///
/// Every method may throw [MalSessionExpired] when the session is dead.
abstract class ListEntryService {
  /// False when the selected account cannot edit this list.
  bool get canEdit;

  Future<EditableContent> load(int id, {required bool isAnime});

  Future<EntryUpdate> update(int id,
      {required bool isAnime, required EntryPatch patch, ListEntry? previous});

  Future<void> delete(int id, {required bool isAnime});
}

/// [ListEntryService] on MyAnimeList, through [MalApi] (token refresh and
/// session-expired signal included).
class MalListEntryService implements ListEntryService {
  const MalListEntryService({ListStatusCache? cache}) : _cache = cache;

  final ListStatusCache? _cache;

  /// The user's statuses, updated after each write.
  ListStatusCache get statusCache => _cache ?? ListStatusCache.instance;

  // Every list field, so the sheet is pre-filled exactly as on MAL (the detail
  // page's MalAnime keeps only status, score, episodes and rewatching).
  static const String animeFields = 'id,num_episodes,status,start_date,'
      'start_season,my_list_status{status,score,num_episodes_watched,'
      'is_rewatching,num_times_rewatched,rewatch_value,priority,start_date,'
      'finish_date,tags,comments,updated_at}';
  static const String mangaFields = 'id,num_chapters,num_volumes,status,'
      'start_date,my_list_status{status,score,num_chapters_read,'
      'num_volumes_read,is_rereading,num_times_reread,reread_value,priority,'
      'start_date,finish_date,tags,comments,updated_at}';

  @override
  bool get canEdit =>
      AccountManagerSingleton().selectedAcc == AccountType.myanimelist;

  @override
  Future<EditableContent> load(int id, {required bool isAnime}) async {
    final base =
        isAnime ? Constants.malanimeEndPoint : Constants.malmangaEndPoint;
    final fields = isAnime ? animeFields : mangaFields;
    final response = await MalApi.authorizedGet('$base/$id?fields=$fields');
    // A dead session is replayed publicly: the answer then has no list
    // status, which would wrongly read as "not on the list".
    if (MalApi.sessionExpired.value) throw const MalSessionExpired();
    if (response.statusCode != 200) {
      throw EntryLoadFailed('HTTP ${response.statusCode}');
    }
    try {
      final data = json.decode(response.body) as Map<String, dynamic>;
      return EditableContent.fromMalJson(data, isAnime: isAnime);
    } catch (e) {
      throw EntryLoadFailed(e);
    }
  }

  static List<String>? _splitTags(String? raw) {
    if (raw == null) return null;
    return raw
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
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
      tags: _splitTags(patch.tags),
      notes: patch.comments,
      clearedFields: cleared,
    );
  }

  @override
  Future<EntryUpdate> update(int id,
      {required bool isAnime,
      required EntryPatch patch,
      ListEntry? previous}) async {
    final startDate = patch.clearStartDate ? '' : patch.startDate;
    final finishDate = patch.clearFinishDate ? '' : patch.finishDate;
    final domainPatch = _toDomainPatch(patch);
    final kind = isAnime ? MediaKind.anime : MediaKind.manga;
    // save*ListStatus uses MAL API v2 PATCH, which accepts empty date strings
    // (`start_date: ''` / `finish_date: ''`) to clear dates natively and returns
    // the full entry with MAL's text dates so partial dates survive.
    final MyListStatus answer;
    try {
      if (isAnime) {
        answer = await MalApi().saveAnimeListStatus(
          animeId: id,
          status: patch.status,
          score: patch.score,
          numWatchedEpisodes: patch.progress,
          isRewatching: patch.isRepeating,
          numTimesRewatched: patch.timesRepeated,
          rewatchValue: patch.repeatValue,
          priority: patch.priority,
          startDate: startDate,
          finishDate: finishDate,
          tags: patch.tags,
          comments: patch.comments,
        );
      } else {
        answer = await MalApi().saveMangaListStatus(
          mangaId: id,
          status: patch.status,
          score: patch.score,
          numChaptersRead: patch.progress,
          numVolumesRead: patch.volumes,
          isRereading: patch.isRepeating,
          numTimesReread: patch.timesRepeated,
          rereadValue: patch.repeatValue,
          priority: patch.priority,
          startDate: startDate,
          finishDate: finishDate,
          tags: patch.tags,
          comments: patch.comments,
        );
      }
    } catch (e) {
      if (ListMutationBridge.isTransientNetworkError(e)) {
        final optimistic = CachedListStatus(
          status: patch.status ?? previous?.status ?? '',
          score: patch.score ?? previous?.score ?? 0,
          progress: patch.progress ?? previous?.progress ?? 0,
          repeating: patch.isRepeating ?? previous?.isRepeating ?? false,
        );
        final queued = await ListMutationBridge.enqueueOfflineFallback(
          activeTracker: AccountType.myanimelist,
          kind: kind,
          siteId: '$id',
          patch: domainPatch,
          isAdd: previous == null || previous.status.isEmpty,
          numericId: id,
          optimisticStatus: optimistic.status.isNotEmpty ? optimistic : null,
        );
        if (queued) {
          AppHaptics.success();
          final now = DateTime.now().toUtc();
          final fallbackEntry = ListEntry(
            status: optimistic.status,
            score: optimistic.score,
            progress: optimistic.progress,
            volumes: patch.volumes ?? previous?.volumes ?? 0,
            isRepeating: optimistic.repeating,
            timesRepeated: patch.timesRepeated ?? previous?.timesRepeated ?? 0,
            repeatValue: patch.repeatValue ?? previous?.repeatValue ?? 0,
            priority: patch.priority ?? previous?.priority ?? 0,
            startDate: patch.clearStartDate
                ? null
                : (patch.startDate ?? previous?.startDate),
            finishDate: patch.clearFinishDate
                ? null
                : (patch.finishDate ?? previous?.finishDate),
            tags: _splitTags(patch.tags) ?? previous?.tags ?? const [],
            comments: patch.comments ?? previous?.comments ?? '',
            updatedAt: now,
          );
          final fallbackStatus = MyListStatus(
            status: fallbackEntry.status,
            score: fallbackEntry.score,
            numEpisodesWatched: isAnime ? fallbackEntry.progress : 0,
            numChaptersRead: isAnime ? null : fallbackEntry.progress,
            numVolumesRead: isAnime ? null : fallbackEntry.volumes,
            isRewatching: isAnime ? fallbackEntry.isRepeating : false,
            isRereading: isAnime ? false : fallbackEntry.isRepeating,
            updatedAt: now.toIso8601String(),
            numTimesRewatched: isAnime ? fallbackEntry.timesRepeated : 0,
            numTimesReread: isAnime ? 0 : fallbackEntry.timesRepeated,
            rewatchValue: isAnime ? fallbackEntry.repeatValue : 0,
            rereadValue: isAnime ? 0 : fallbackEntry.repeatValue,
            priority: fallbackEntry.priority,
            startDate: fallbackEntry.startDate,
            finishDate: fallbackEntry.finishDate,
            tags: fallbackEntry.tags,
            comments: fallbackEntry.comments,
          );
          return EntryUpdate(
            fallbackEntry,
            isAnime
                ? MyAnimeListStatus.fromListStatus(fallbackStatus)
                : MyMangaListStatus.fromListStatus(fallbackStatus),
          );
        }
      }
      rethrow;
    }
    final entry = ListEntry.fromListStatus(answer, isAnime: isAnime, previous: previous);
    // Every write keeps the user's statuses in step, wherever it comes from (detail page,
    // list, bulk edit): a title changed from its page shows its new status on every card.
    if (entry.status.isNotEmpty) {
      statusCache.put(
        id,
        CachedListStatus(
          status: entry.status,
          score: entry.score,
          progress: entry.progress,
          repeating: entry.isRepeating,
        ),
        category: isAnime ? 'anime' : 'manga',
      );
    }
    AppHaptics.success();
    unawaited(
      ListMutationBridge.mirrorAfterPrimaryWrite(
        activeTracker: AccountType.myanimelist,
        kind: kind,
        siteId: '$id',
        patch: domainPatch,
        isAdd: previous == null || previous.status.isEmpty,
      ),
    );
    return EntryUpdate(
      entry,
      // Callers of onListStatusChange (detail page) expect the typed models.
      isAnime
          ? MyAnimeListStatus.fromListStatus(answer)
          : MyMangaListStatus.fromListStatus(answer),
    );
  }

  @override
  Future<void> delete(int id, {required bool isAnime}) async {
    final kind = isAnime ? MediaKind.anime : MediaKind.manga;
    var queuedOffline = false;
    try {
      await (isAnime
          ? MalApi().deleteAnimeFromList(id)
          : MalApi().deleteMangaFromList(id));
    } catch (e) {
      if (ListMutationBridge.isTransientNetworkError(e)) {
        queuedOffline = await ListMutationBridge.enqueueOfflineFallback(
          activeTracker: AccountType.myanimelist,
          kind: kind,
          siteId: '$id',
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
    final category = isAnime ? 'anime' : 'manga';
    statusCache.remove(id, category: category);
    ListSession.instance.removeForTracker(AccountType.myanimelist, category, id);
    DetailMemory.instance.evict(category, id);
    HomeSectionCache.clearPrefix('userlist:');
    ExploreCache.instance.clear();
    unawaited(UserProfileRepository.instance.invalidateOwn());
    if (!queuedOffline) {
      unawaited(
        ListMutationBridge.mirrorAfterPrimaryWrite(
          activeTracker: AccountType.myanimelist,
          kind: kind,
          siteId: '$id',
          patch: domain_patch.EntryPatch.empty,
          isDelete: true,
        ),
      );
    }
  }
}
