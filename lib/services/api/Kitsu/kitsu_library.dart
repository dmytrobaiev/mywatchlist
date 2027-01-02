import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:mywatchlist/services/notifications/notification_models.dart' show AiringCandidate;
import 'package:mywatchlist/services/api/Kitsu/kitsu_viewer.dart';
import 'package:mywatchlist/user/Kitsu/kitsu_list_statuses.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart' show ListPage;

/// Kitsu's word for a [ListEntryStatus] (`current`, `planned`, `completed`, `on_hold`, `dropped`).
String kitsuStatusOf(ListEntryStatus status) => switch (status) {
      ListEntryStatus.current => 'current',
      ListEntryStatus.completed => 'completed',
      ListEntryStatus.onHold => 'on_hold',
      ListEntryStatus.dropped => 'dropped',
      ListEntryStatus.planned => 'planned',
    };

ListEntryStatus? listStatusOfKitsu(Object? value) => switch (value) {
      'current' => ListEntryStatus.current,
      'completed' => ListEntryStatus.completed,
      'on_hold' => ListEntryStatus.onHold,
      'dropped' => ListEntryStatus.dropped,
      'planned' => ListEntryStatus.planned,
      _ => null,
    };

/// What the shared card model does not keep of a Kitsu library entry.
@immutable
class KitsuListExtras {
  /// `ratingTwenty`, 2 to 20; null when not rated.
  final int? twenty;

  /// The user's reaction to the title, null when none.
  final String? reaction;

  const KitsuListExtras({this.twenty, this.reaction});
}

/// A page of the library plus the Kitsu library-entry id of each media on it.
class KitsuLibraryPage {
  final ListPage page;

  /// Library-entry id by media id.
  final Map<int, String> entryIds;

  /// Exact rating and reaction of each entry, by media id.
  final Map<int, KitsuListExtras> extras;

  const KitsuLibraryPage(this.page, this.entryIds, [this.extras = const {}]);
}

/// A title of the Kitsu calendar: a Watching or Plan to watch anime of the library and the
/// date of its next episode (`nextRelease`, Kitsu's only schedule data).
@immutable
class KitsuCalendarItem {
  final ListEntryView entry;
  final DateTime nextRelease;
  const KitsuCalendarItem(this.entry, this.nextRelease);
}

/// The signed-in user's Kitsu library (`/library-entries`), read and written through
/// `sendAuthenticated`.
class KitsuLibrary {
  KitsuLibrary({KitsuHttp? http, KitsuViewer? viewer, ListStatusCache? statuses, String? Function()? owner})
      : _http = http,
        _viewer = viewer,
        _statuses = statuses,
        _owner = owner ?? (() => UserKitsuV2.instance.username);

  static KitsuLibrary instance = KitsuLibrary();

  final KitsuHttp? _http;
  final KitsuViewer? _viewer;
  final ListStatusCache? _statuses;
  final String? Function() _owner;
  KitsuHttp get http => _http ?? KitsuHttp.instance;
  KitsuViewer get viewer => _viewer ?? KitsuViewer.instance;

  /// Largest page asked at once (Kitsu accepts more, but each entry carries its media).
  static const int maxPage = 200;

  /// Kitsu id of the signed-in user, from the shared account read ([KitsuViewer]).
  Future<String> userId() => viewer.id();

  /// Base parameters of a library request of [isAnime] entries.
  Map<String, String> _params(String userId, bool isAnime, ListEntryStatus? status,
      {bool reactions = false}) {
    final kind = isAnime ? 'anime' : 'manga';
    return {
      'filter[userId]': userId,
      'filter[kind]': kind,
      if (status != null) 'filter[status]': kitsuStatusOf(status),
      'include': '$kind,$kind.mappings${reactions ? ',mediaReaction' : ''}',
      if (reactions) 'fields[mediaReactions]': 'reaction',
      'fields[$kind]': KitsuCatalog.fields(isAnime),
      'fields[mappings]': 'externalSite,externalId',
    };
  }

  /// One page of the list. [sort] is a Kitsu sort (`-progressedAt`), null = Kitsu's order.
  Future<KitsuLibraryPage> page({
    required bool isAnime,
    required ListEntryStatus? status,
    required int offset,
    required int limit,
    String? sort,
    bool reactions = false,
  }) async {
    final id = await userId();
    final json = await http.getJson('/library-entries',
        query: {
          ..._params(id, isAnime, status, reactions: reactions),
          if (sort != null) 'sort': sort,
          'page[limit]': '${limit.clamp(1, maxPage)}',
          'page[offset]': '$offset',
        },
        auth: true);
    final result = parsePage(json, isAnime: isAnime, titleLang: Preferences.general.preferredTitle.name);
    // Every card corner follows what the library just said, with no request of its own.
    KitsuListStatuses.putPage(result.page.entries,
        owner: _owner(),
        category: isAnime ? 'anime' : 'manga',
        status: status,
        whole: offset == 0 && !result.page.hasMore,
        cache: _statuses);
    return result;
  }

  /// Entries per status (one cheap request each: only the count is read).
  Future<Map<ListEntryStatus, int>> statusCounts({
    required bool isAnime,
    String? userId,
    bool auth = true,
  }) async {
    final id = userId ?? await this.userId();
    final counts = await Future.wait([
      for (final s in ListEntryStatus.values)
        http
            .getJson('/library-entries',
                query: {
                  'filter[userId]': id,
                  'filter[kind]': isAnime ? 'anime' : 'manga',
                  'filter[status]': kitsuStatusOf(s),
                  'page[limit]': '1',
                  'fields[libraryEntries]': 'status',
                },
                auth: auth)
            .then((json) => ((json['meta'] as Map?)?['count'] as num?)?.toInt() ?? 0),
    ]);
    return {
      for (var i = 0; i < ListEntryStatus.values.length; i++) ListEntryStatus.values[i]: counts[i],
    };
  }

  /// Sends [attributes] to library entry [entryId] (one PATCH, never replayed); answers the
  /// entry's attributes as Kitsu now holds them ([attributes] when the answer has none).
  Future<Map<String, Object?>> update(String entryId, Map<String, Object?> attributes) async {
    final json = await http.patchJson('/library-entries/$entryId', {
      'data': {'id': entryId, 'type': 'libraryEntries', 'attributes': attributes},
    });
    final data = KitsuDocument.from(json).data;
    final answered = data.isEmpty ? const <String, dynamic>{} : kitsuAttrs(data.first);
    return answered.isEmpty ? attributes : {...attributes, ...answered};
  }

  static const Map<String, String> _jsonApi = {'Accept': KitsuHttp.mime, 'Content-Type': KitsuHttp.mime};

  /// Gives every entry of [entryIds] the status [status] in ONE request (Kitsu's
  /// `PATCH /library-entries/_bulk?filter[id]=…`, the site's bulk edit). Sent once: a failure
  /// is never replayed.
  Future<void> bulkStatus(List<String> entryIds, ListEntryStatus status) async {
    if (entryIds.isEmpty) return;
    final response = await http.transport.send(
      'PATCH',
      http.uri('/library-entries/_bulk', {'filter[id]': entryIds.join(',')}),
      headers: _jsonApi,
      body: jsonEncode({
        'data': {
          'attributes': {'status': kitsuStatusOf(status)},
        },
      }),
      auth: true,
      write: true,
      label: '/library-entries/_bulk',
    );
    if (response.statusCode < 200 || response.statusCode >= 300) throw KitsuHttpError(response.statusCode);
  }

  /// Removes every entry of [entryIds] from the library in ONE request
  /// (`DELETE /library-entries/_bulk?filter[id]=…`). Sent once.
  Future<void> bulkRemove(List<String> entryIds) async {
    if (entryIds.isEmpty) return;
    final response = await http.transport.send(
      'DELETE',
      http.uri('/library-entries/_bulk', {'filter[id]': entryIds.join(',')}),
      headers: _jsonApi,
      auth: true,
      write: true,
      label: '/library-entries/_bulk',
    );
    if (response.statusCode < 200 || response.statusCode >= 300) throw KitsuHttpError(response.statusCode);
  }

  /// Removes library entry [entryId]. Sent once.
  Future<void> remove(String entryId) => http.deleteJson('/library-entries/$entryId');

  /// The library-entry id of media [mediaId], null when it is not on the list.
  Future<String?> entryIdOf(int mediaId, {required bool isAnime}) async {
    final id = await userId();
    final json = await http.getJson('/library-entries',
        query: {
          'filter[userId]': id,
          'filter[${isAnime ? 'animeId' : 'mangaId'}]': '$mediaId',
          'fields[libraryEntries]': 'status',
          'page[limit]': '1',
        },
        auth: true);
    final data = KitsuDocument.from(json).data;
    return data.isEmpty ? null : '${data.first['id']}';
  }

  /// The user's airing (or soon airing) anime of the Watching and Plan to watch lists with
  /// their MyAnimeList id, for the airing notifications. Entries Kitsu maps to no MAL id are
  /// left out (the schedule is keyed by MAL id).
  Future<List<AiringCandidate>> airingCandidates() {
    final kept = _airing;
    if (kept != null && DateTime.now().difference(kept.at) < airingKeptFor) return kept.future;
    final future = _loadAiringCandidates();
    _airing = (at: DateTime.now(), future: future);
    future.catchError((Object _) {
      if (identical(_airing?.future, future)) _airing = null;
      return const <AiringCandidate>[];
    }).ignore();
    return future;
  }

  /// How long the reminders' candidates are reused: they are asked at startup by several
  /// callers (reminders, home widget) and their list barely moves in an hour.
  static const Duration airingKeptFor = Duration(hours: 1);
  ({DateTime at, Future<List<AiringCandidate>> future})? _airing;

  /// Library entries allow 500 per page (titles only 20).
  static const int libraryPage = 500;

  Future<List<AiringCandidate>> _loadAiringCandidates() async {
    final out = <AiringCandidate>[];
    final id = await userId();
    var offset = 0;
    // Watching and Plan to watch in one list, 500 entries a page.
    for (var i = 0; i < 4; i++) {
      final json = await http.getJson('/library-entries',
          query: {
            ..._params(id, true, null),
            'filter[status]': 'current,planned',
            'page[limit]': '$libraryPage',
            'page[offset]': '$offset',
          },
          auth: true);
      final result = parsePage(json, isAnime: true, titleLang: Preferences.general.preferredTitle.name);
      for (final e in result.page.entries) {
        final mal = e.malId;
        if (mal == null || e.releaseState == ReleaseState.finished) continue;
        out.add(AiringCandidate(
          malId: mal,
          title: e.title,
          status: e.status == ListEntryStatus.current ? 'watching' : 'plan_to_watch',
          imageUrl: e.imageUrl,
          numEpisodes: e.total,
          airingStatus: switch (e.releaseState) {
            ReleaseState.releasing => 'currently_airing',
            ReleaseState.notYetReleased => 'not_yet_aired',
            _ => null,
          },
        ));
      }
      if (!result.page.hasMore) break;
      offset += result.page.entries.length;
    }
    return out;
  }

  /// The Watching and Plan to watch anime of the library that have a next episode date,
  /// soonest first. Kitsu has no schedule endpoint: `nextRelease` is the one date it gives.
  Future<List<KitsuCalendarItem>> calendar() async {
    final id = await userId();
    final out = <KitsuCalendarItem>[];
    for (final status in [ListEntryStatus.current, ListEntryStatus.planned]) {
      var offset = 0;
      for (var i = 0; i < 3; i++) {
        final json = await http.getJson('/library-entries',
            query: {
              ..._params(id, true, status),
              'fields[anime]': '${KitsuCatalog.fields(true)},nextRelease',
              'page[limit]': '$maxPage',
              'page[offset]': '$offset',
            },
            auth: true);
        final page = parseCalendarPage(json, titleLang: Preferences.general.preferredTitle.name);
        out.addAll(page.$1);
        if (!page.$2) break;
        offset += page.$3;
      }
    }
    return out..sort((a, b) => a.nextRelease.compareTo(b.nextRelease));
  }

  /// The calendar items of a `/library-entries` answer, whether it has a next page, and how many
  /// entries it held.
  @visibleForTesting
  static (List<KitsuCalendarItem>, bool, int) parseCalendarPage(Map<String, dynamic> json,
      {required String titleLang}) {
    final doc = KitsuDocument.from(json);
    final items = <KitsuCalendarItem>[];
    for (final r in doc.data) {
      final mediaRes = doc.related(r, 'anime');
      if (mediaRes == null) continue;
      final next = DateTime.tryParse('${kitsuAttrs(mediaRes)['nextRelease'] ?? ''}');
      if (next == null) continue;
      final media = KitsuMedia.fromResource(mediaRes, doc, titleLang: titleLang, isAnime: true);
      if (media.id == 0) continue;
      items.add(KitsuCalendarItem(entryView(media, kitsuAttrs(r)), next.toUtc()));
    }
    return (items, doc.hasNext, doc.data.length);
  }

  /// Parses a `/library-entries` answer that included the media and their mappings.
  @visibleForTesting
  static KitsuLibraryPage parsePage(Map<String, dynamic> json,
      {required bool isAnime, required String titleLang}) {
    final doc = KitsuDocument.from(json);
    final relation = isAnime ? 'anime' : 'manga';
    final entries = <ListEntryView>[];
    final ids = <int, String>{};
    final extras = <int, KitsuListExtras>{};
    for (final r in doc.data) {
      final mediaRes = doc.related(r, relation);
      if (mediaRes == null) continue;
      final media = KitsuMedia.fromResource(mediaRes, doc, titleLang: titleLang, isAnime: isAnime);
      if (media.id == 0) continue;
      entries.add(entryView(media, kitsuAttrs(r)));
      ids[media.id] = '${r['id']}';
      final rating = kitsuAttrs(r)['ratingTwenty'];
      final reactionRes = doc.related(r, 'mediaReaction');
      final text = reactionRes == null ? null : kitsuAttrs(reactionRes)['reaction'];
      extras[media.id] = KitsuListExtras(
        twenty: rating is num && rating > 0 ? rating.toInt() : null,
        reaction: text is String && text.trim().isNotEmpty ? text.trim() : null,
      );
    }
    return KitsuLibraryPage(ListPage(entries, hasMore: doc.hasNext), ids, extras);
  }

  /// The card model of [media] with the library attributes [a] of its entry.
  @visibleForTesting
  static ListEntryView entryView(KitsuMedia media, Map<String, dynamic> a) {
    String? date(Object? v) =>
        v is String && v.length >= 10 ? v.substring(0, 10) : null;
    final rating = a['ratingTwenty'];
    return ListEntryView(
      id: media.id,
      malId: media.malId,
      category: media.category,
      title: media.title,
      otherTitles: media.otherTitles,
      imageUrl: media.posterUrl,
      largeImageUrl: media.largePosterUrl,
      mediaType: media.malMediaType,
      releaseState: media.releaseState,
      meanScore: media.meanScore,
      members: media.userCount,
      popularity: media.popularityRank,
      total: media.total,
      totalVolumes: media.totalVolumes,
      releaseStart: media.startDate,
      releaseEnd: media.endDate,
      status: listStatusOfKitsu(a['status']),
      score: rating is num ? scoreOfTwenty(rating.toInt()) : 0,
      progress: (a['progress'] as num?)?.toInt() ?? 0,
      repeating: a['reconsuming'] == true,
      updatedAt: DateTime.tryParse('${a['progressedAt'] ?? a['updatedAt'] ?? ''}'),
      listStartDate: date(a['startedAt']),
      listFinishDate: date(a['finishedAt']),
    );
  }

  /// Kitsu's 2-20 rating on the 0-10 scale of the cards (half points round up).
  static int scoreOfTwenty(int twenty) => twenty <= 0 ? 0 : ((twenty + 1) ~/ 2).clamp(1, 10);
}
