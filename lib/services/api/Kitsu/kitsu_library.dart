import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart'
    show KitsuConnection, KitsuGraphql, KitsuImage, KitsuPageArgs, KitsuTitles;
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:mywatchlist/services/notifications/notification_models.dart' show AiringCandidate;
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/widgets/calendar/airing_schedule.dart' show AiringSchedule;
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
      'current' || 'CURRENT' => ListEntryStatus.current,
      'completed' || 'COMPLETED' => ListEntryStatus.completed,
      'on_hold' || 'ON_HOLD' => ListEntryStatus.onHold,
      'dropped' || 'DROPPED' => ListEntryStatus.dropped,
      'planned' || 'PLANNED' => ListEntryStatus.planned,
      _ => null,
    };

/// One anime from the user's Kitsu library (`CURRENT` or `PLANNED`) for the Kitsu calendar,
/// carrying Kitsu's `Anime.nextRelease` (or an optional LiveChart fallback via [malId]).
@immutable
class KitsuCalendarEntry {
  final String mediaId;
  final String? slug;
  final String title;
  final String? posterUrl;
  final ListEntryStatus status;
  final int progress;
  final int? episodeCount;

  /// Upcoming episode number when known (e.g. from LiveChart enrichment).
  final int? nextEpisodeNumber;

  /// UTC release timestamp from Kitsu `Anime.nextRelease` or LiveChart fallback.
  final DateTime? nextRelease;

  /// Community approval percentage on Kitsu (0–100), null when unrated.
  final double? averageRating;
  final String? subtype;

  /// Kitsu release status (`CURRENT`, `UPCOMING`, `UNRELEASED`, `TBA`, `FINISHED`).
  final String? releaseStatus;
  final int? malId;

  /// True when [nextRelease] came from optional LiveChart enrichment instead of Kitsu directly.
  final bool fromLiveChart;

  const KitsuCalendarEntry({
    required this.mediaId,
    required this.title,
    required this.status,
    this.slug,
    this.posterUrl,
    this.progress = 0,
    this.episodeCount,
    this.nextEpisodeNumber,
    this.nextRelease,
    this.averageRating,
    this.subtype,
    this.releaseStatus,
    this.malId,
    this.fromLiveChart = false,
  });

  KitsuCalendarEntry copyWith({
    int? nextEpisodeNumber,
    DateTime? nextRelease,
    bool? fromLiveChart,
  }) =>
      KitsuCalendarEntry(
        mediaId: mediaId,
        slug: slug,
        title: title,
        posterUrl: posterUrl,
        status: status,
        progress: progress,
        episodeCount: episodeCount,
        nextEpisodeNumber: nextEpisodeNumber ?? this.nextEpisodeNumber,
        nextRelease: nextRelease ?? this.nextRelease,
        averageRating: averageRating,
        subtype: subtype,
        releaseStatus: releaseStatus,
        malId: malId,
        fromLiveChart: fromLiveChart ?? this.fromLiveChart,
      );

  static String? _str(Object? v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }

  static int? _int(Object? v) => v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);

  static double? _dbl(Object? v) =>
      v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

  static String _pickTitle(KitsuTitles titles, String titleLang) {
    final chosen = switch (titleLang) {
      'en' => titles.translated ?? titles.canonical ?? titles.romanized ?? titles.original,
      'ja' => titles.original ?? titles.canonical ?? titles.romanized ?? titles.translated,
      _ => titles.romanized ?? titles.canonical ?? titles.translated ?? titles.original,
    };
    return chosen ?? '';
  }

  static int? _parseMalId(Object? mappings) {
    final nodes = mappings is Map ? mappings['nodes'] : null;
    if (nodes is! List) return null;
    for (final node in nodes) {
      if (node is! Map) continue;
      final site = _str(node['externalSite'])?.toUpperCase();
      if (site == 'MYANIMELIST_ANIME' || site == 'MYANIMELIST/ANIME') {
        final id = _int(node['externalId']);
        if (id != null) return id;
      }
    }
    return null;
  }

  /// Parses one GraphQL `LibraryEntry` node from [KitsuLibrary.calendarLibraryDocument].
  static KitsuCalendarEntry? parse(Map<String, dynamic> node, {String titleLang = 'ro'}) {
    final status = listStatusOfKitsu(node['status']);
    if (status == null) return null;
    final media = node['media'];
    if (media is! Map<String, dynamic>) return null;
    final typename = _str(media['__typename']);
    if (typename != null && typename != 'Anime') return null;
    final mediaId = _str(media['id']);
    if (mediaId == null) return null;

    final titles = KitsuTitles.parse(media['titles']);
    final title = _pickTitle(titles, titleLang);
    if (title.isEmpty) return null;

    final rawNext = _str(media['nextRelease']);
    final parsedNext = rawNext == null ? null : DateTime.tryParse(rawNext)?.toUtc();
    final rating = _dbl(media['averageRating']);

    return KitsuCalendarEntry(
      mediaId: mediaId,
      slug: _str(media['slug']),
      title: title,
      posterUrl: KitsuImage.parse(media['posterImage'])?.url,
      status: status,
      progress: _int(node['progress']) ?? 0,
      episodeCount: _int(media['episodeCount']),
      nextRelease: parsedNext,
      averageRating: rating != null && rating > 0 ? rating : null,
      subtype: _str(media['subtype']),
      releaseStatus: _str(media['status']),
      malId: _parseMalId(media['mappings']),
    );
  }
}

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

/// The signed-in user's Kitsu library (`/library-entries`), read and written through
/// `sendAuthenticated`.
class KitsuLibrary {
  KitsuLibrary({KitsuHttp? http, KitsuGraphql? graphql, String? Function()? owner})
      : _http = http,
        _graphql = graphql,
        _owner = owner ?? (() => UserKitsuV2.instance.username);

  static KitsuLibrary instance = KitsuLibrary();

  final KitsuHttp? _http;
  final KitsuGraphql? _graphql;
  final String? Function() _owner;
  KitsuHttp get http => _http ?? KitsuHttp.instance;
  KitsuGraphql get graphql => _graphql ?? KitsuGraphql.instance;

  String? _userId;
  String? _userIdOwner;

  /// Largest page asked at once (Kitsu accepts more, but each entry carries its media).
  static const int maxPage = 200;

  /// Kitsu id of the signed-in user.
  Future<String> userId() async {
    final owner = _owner();
    final cached = _userId;
    if (cached != null && _userIdOwner == owner) return cached;
    final json = await http.getJson('/users',
        query: {'filter[self]': 'true', 'fields[users]': 'name'}, auth: true);
    final data = KitsuDocument.from(json).data;
    if (data.isEmpty) throw const KitsuSessionExpired();
    _userIdOwner = owner;
    return _userId = '${data.first['id']}';
  }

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
    return parsePage(json, isAnime: isAnime, titleLang: Preferences.general.preferredTitle.name);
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

  /// Sends [attributes] to library entry [entryId].
  Future<void> update(String entryId, Map<String, Object?> attributes) async {
    await http.patchJson('/library-entries/$entryId', {
      'data': {'id': entryId, 'type': 'libraryEntries', 'attributes': attributes},
    });
  }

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
  Future<List<AiringCandidate>> airingCandidates() async {
    final out = <AiringCandidate>[];
    for (final status in [ListEntryStatus.current, ListEntryStatus.planned]) {
      var offset = 0;
      // Three pages of 200 per list is far more than anyone watches at once.
      for (var i = 0; i < 3; i++) {
        final result = await page(isAnime: true, status: status, offset: offset, limit: maxPage);
        for (final e in result.page.entries) {
          final mal = e.malId;
          if (mal == null || e.releaseState == ReleaseState.finished) continue;
          out.add(AiringCandidate(
            malId: mal,
            title: e.title,
            status: status == ListEntryStatus.current ? 'watching' : 'plan_to_watch',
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
    }
    return out;
  }

  /// GraphQL query for the signed-in user's Currently watching and Want to watch anime entries,
  /// including `Anime.nextRelease` and external mappings (for optional LiveChart enrichment).
  @visibleForTesting
  static const String calendarLibraryDocument = r'''
query KitsuCalendarLibrary($status: [LibraryEntryStatusEnum!], $first: Int!, $after: String) {
  currentProfile {
    library {
      all(
        mediaType: ANIME
        status: $status
        first: $first
        after: $after
        sort: [{ on: UPDATED_AT, direction: DESCENDING }]
      ) {
        pageInfo { hasNextPage endCursor }
        nodes {
          id
          status
          progress
          media {
            __typename
            id
            slug
            titles { canonical romanized translated original }
            posterImage { original { url width height } }
            status
            averageRating
            mappings(first: 20) { nodes { externalSite externalId } }
            ... on Anime {
              nextRelease
              subtype
              episodeCount
            }
          }
        }
      }
    }
  }
}''';

  /// Fetches the signed-in user's Watching (`CURRENT`) and Want to watch (`PLANNED`) anime
  /// entries via GraphQL (`Anime.nextRelease`).
  ///
  /// When [enrichWithLiveChart] is true, entries that have a MAL mapping but no Kitsu
  /// `nextRelease` (and are not finished) are optionally enriched from [schedule] (defaults to
  /// [AiringSchedule.instance]). LiveChart failures are ignored so the Kitsu calendar never fails
  /// when LiveChart is unreachable.
  Future<List<KitsuCalendarEntry>> calendarEntries({
    bool enrichWithLiveChart = true,
    bool refreshSchedule = false,
    AiringSchedule? schedule,
    DateTime? now,
    String? titleLang,
    int maxPages = 6,
  }) async {
    final lang =
        titleLang ?? KitsuCatalog.instance.account?.titleLang ?? Preferences.general.preferredTitle.name;
    final seen = <String>{};
    final out = <KitsuCalendarEntry>[];
    String? after;
    for (var i = 0; i < maxPages; i++) {
      final response = await graphql.execute(
        calendarLibraryDocument,
        variables: {
          'status': const ['CURRENT', 'PLANNED'],
          'first': KitsuPageArgs.maxSize,
          'after': after,
        },
        auth: true,
      );
      if (response.data['currentProfile'] is! Map) {
        throw const KitsuSessionExpired();
      }
      final page = parseCalendarPage(response.data, titleLang: lang);
      for (final entry in page.nodes) {
        if (seen.add(entry.mediaId)) out.add(entry);
      }
      if (!page.hasNextPage || page.endCursor == null) break;
      after = page.endCursor;
    }

    if (!enrichWithLiveChart || out.isEmpty) return out;
    final needsSchedule = out.any((e) =>
        e.malId != null &&
        e.releaseStatus?.toUpperCase() != 'FINISHED' &&
        (e.nextRelease == null || e.nextEpisodeNumber == null));
    if (!needsSchedule) return out;

    final liveChart = schedule ?? AiringSchedule.instance;
    try {
      await liveChart.ensureLoaded(refresh: refreshSchedule, now: now);
    } catch (_) {
      // Optional enrichment: never fail the Kitsu calendar if LiveChart is unreachable.
      return out;
    }
    return enrichCalendarEntries(out, liveChart, now: now);
  }

  /// Parses one GraphQL `data` payload from [calendarLibraryDocument].
  @visibleForTesting
  static KitsuConnection<KitsuCalendarEntry> parseCalendarPage(
    Map<String, dynamic> data, {
    String titleLang = 'ro',
  }) {
    final profile = data['currentProfile'];
    final library = profile is Map ? profile['library'] : null;
    final all = library is Map ? library['all'] : null;
    return KitsuConnection.parse(
      all,
      (node) => KitsuCalendarEntry.parse(node, titleLang: titleLang),
    );
  }

  /// Enriches [entries] with LiveChart's [schedule] using each entry's MAL mapping.
  ///
  /// Entries without a Kitsu `nextRelease` (and not finished) adopt LiveChart's `airingAt` and
  /// `episode` (`fromLiveChart: true`). Entries that already carry a Kitsu `nextRelease` keep
  /// Kitsu's timestamp and only adopt LiveChart's `episode` number when it matches within 24 hours.
  static List<KitsuCalendarEntry> enrichCalendarEntries(
    List<KitsuCalendarEntry> entries,
    AiringSchedule schedule, {
    DateTime? now,
  }) {
    return [
      for (final entry in entries)
        () {
          final malId = entry.malId;
          if (malId == null || entry.releaseStatus?.toUpperCase() == 'FINISHED') {
            return entry;
          }
          final ep = schedule.nextEpisode(malId, now: now);
          if (ep == null) return entry;
          final kitsuRelease = entry.nextRelease;
          if (kitsuRelease == null) {
            return entry.copyWith(
              nextRelease: ep.airingAt.toUtc(),
              nextEpisodeNumber: ep.episode,
              fromLiveChart: true,
            );
          }
          if (entry.nextEpisodeNumber == null &&
              ep.airingAt.toUtc().difference(kitsuRelease.toUtc()).abs() <=
                  const Duration(hours: 24)) {
            return entry.copyWith(nextEpisodeNumber: ep.episode);
          }
          return entry;
        }(),
    ];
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
