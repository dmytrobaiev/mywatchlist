import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_disk_cache.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_json.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_people_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/user/user_anilist_v2.dart';

/// A title AniList's daily trends put up: how many users moved it [trending] on the last
/// day, and the episode that drove it (null when the day had no episode).
@immutable
class AnilistTrend {
  final AnilistMedia media;
  final int trending;
  final int? episode;
  const AnilistTrend({required this.media, required this.trending, this.episode});
}

/// A user recommendation: people who liked [from] recommend [to]; [rating] is the sum of
/// the votes. [onMyList] is the signed-in user's status of [to] (only when read signed in).
@immutable
class AnilistRecommendationPair {
  final int id;
  final AnilistMediaRef? from;
  final AnilistMedia to;
  final int rating;
  final String? onMyList;
  const AnilistRecommendationPair({
    required this.id,
    required this.to,
    this.from,
    this.rating = 0,
    this.onMyList,
  });
}

/// A character or staff member born today (or among the most favourited).
@immutable
class AnilistPersonCard {
  final AnilistPersonRef person;

  /// True for a staff member (voice actor, author…), false for a character.
  final bool isStaff;
  const AnilistPersonCard(this.person, {required this.isStaff});
}

/// The answer of one feed request (several rows read in one [AnilistGraphql.batch]), with
/// typed readers per alias. A reader returns null when its alias failed (the row shows its
/// own error) and an empty list when AniList had nothing.
@immutable
class AnilistFeed {
  const AnilistFeed(this.batch, {required this.at, this.titleLang = 'ro', this.adult = false});

  final AnilistBatch batch;
  final DateTime at;
  final String titleLang;

  /// Adult titles allowed (rows that cannot filter on the server are filtered here).
  final bool adult;

  /// The alias failed or was not asked.
  bool failed(String alias) => batch[alias] == null;

  List<Map<String, dynamic>>? _rows(String alias, String field) {
    final page = batch[alias];
    if (page == null) return null;
    final rows = page[field];
    return [
      if (rows is List)
        for (final r in rows)
          if (r is Map<String, dynamic>) r,
    ];
  }

  bool _allowed(Map<String, dynamic> media) => adult || media['isAdult'] != true;

  /// `Page.media` rows.
  List<AnilistMedia>? media(String alias) {
    final rows = _rows(alias, 'media');
    if (rows == null) return null;
    return [
      for (final m in rows)
        if (m['id'] is num && _allowed(m)) AnilistMedia.fromJson(m, titleLang: titleLang),
    ];
  }

  /// `Page.airingSchedules` rows as cards carrying the episode (one card per title).
  List<AnilistMedia>? airing(String alias) {
    final rows = _rows(alias, 'airingSchedules');
    if (rows == null) return null;
    final seen = <int>{};
    final out = <AnilistMedia>[];
    for (final r in rows) {
      final m = r['media'];
      final at = r['airingAt'];
      if (m is! Map<String, dynamic> || m['id'] is! num || at is! num || !_allowed(m)) continue;
      if (!seen.add((m['id'] as num).toInt())) continue;
      out.add(AnilistMedia.fromJson(m, titleLang: titleLang).withEpisode(
        (r['episode'] as num?)?.toInt() ?? 0,
        DateTime.fromMillisecondsSinceEpoch(at.toInt() * 1000, isUtc: true),
      ));
    }
    return out;
  }

  /// `Page.airingSchedules` rows as cards carrying the episode, every episode (a title airing
  /// twice is there twice), soonest first as AniList sorted them.
  List<AnilistMedia>? schedule(String alias) {
    final rows = _rows(alias, 'airingSchedules');
    if (rows == null) return null;
    return [
      for (final r in rows)
        if (r['media'] case final Map<String, dynamic> m when m['id'] is num && r['airingAt'] is num && _allowed(m))
          AnilistMedia.fromJson(m, titleLang: titleLang).withEpisode(
            (r['episode'] as num?)?.toInt() ?? 0,
            DateTime.fromMillisecondsSinceEpoch((r['airingAt'] as num).toInt() * 1000, isUtc: true),
          ),
    ];
  }

  /// `Page.mediaTrends` rows, one per title (its strongest day), of [category] only.
  List<AnilistTrend>? trends(String alias, {String category = 'anime'}) {
    final rows = _rows(alias, 'mediaTrends');
    if (rows == null) return null;
    final seen = <int>{};
    final out = <AnilistTrend>[];
    for (final r in rows) {
      final m = r['media'];
      if (m is! Map<String, dynamic> || m['id'] is! num || !_allowed(m)) continue;
      final media = AnilistMedia.fromJson(m, titleLang: titleLang);
      if (media.category != category || !seen.add(media.id)) continue;
      out.add(AnilistTrend(
        media: media,
        trending: (r['trending'] as num?)?.toInt() ?? 0,
        episode: (r['episode'] as num?)?.toInt(),
      ));
    }
    return out;
  }

  /// `Page.recommendations` rows. [notOnList] keeps only titles the user does not have yet
  /// (recommendations from the user's own list), each recommended title once, best voted
  /// first as AniList sorted them.
  List<AnilistRecommendationPair>? recommendations(String alias, {bool notOnList = false}) {
    final rows = _rows(alias, 'recommendations');
    if (rows == null) return null;
    final seen = <int>{};
    final out = <AnilistRecommendationPair>[];
    for (final r in rows) {
      final to = r['mediaRecommendation'];
      if (to is! Map<String, dynamic> || to['id'] is! num || !_allowed(to)) continue;
      final entry = to['mediaListEntry'];
      final status = entry is Map ? entry['status'] as String? : null;
      if (notOnList && status != null) continue;
      final rating = (r['rating'] as num?)?.toInt() ?? 0;
      if (notOnList && rating <= 0) continue;
      final media = AnilistMedia.fromJson(to, titleLang: titleLang);
      if (!seen.add(media.id)) continue;
      out.add(AnilistRecommendationPair(
        id: (r['id'] as num?)?.toInt() ?? 0,
        from: AnilistMediaRef.fromJson(r['media']),
        to: media,
        rating: rating,
        onMyList: status,
      ));
    }
    return out;
  }

  /// `Page.activities` rows.
  List<AnilistActivity>? activities(String alias) {
    final rows = _rows(alias, 'activities');
    if (rows == null) return null;
    return [
      for (final a in rows)
        if (AnilistActivity.fromJson(a) case final activity?) activity,
    ];
  }

  /// `Page.characters` ([isStaff] false) or `Page.staff` rows.
  List<AnilistPersonCard>? people(String alias, {required bool isStaff}) {
    final rows = _rows(alias, isStaff ? 'staff' : 'characters');
    if (rows == null) return null;
    return [
      for (final p in rows)
        if (AnilistPersonRef.fromJson(p) case final person?) AnilistPersonCard(person, isStaff: isStaff),
    ];
  }

  /// `Page.reviews` rows.
  List<AnilistReview>? reviews(String alias) {
    final rows = _rows(alias, 'reviews');
    if (rows == null) return null;
    return [
      for (final r in rows)
        if (AnilistReview.fromJson(r) case final review?) review,
    ];
  }

  /// `Page.threads` rows.
  List<AnilistThread>? threads(String alias) {
    final rows = _rows(alias, 'threads');
    if (rows == null) return null;
    return [
      for (final t in rows)
        if (t['id'] is num) AnilistThread.fromJson(t),
    ];
  }

  /// `Page.pageInfo.hasNextPage` of [alias].
  bool hasNext(String alias) => anilistHasNextPage(batch[alias]);
}

/// One media row of the home: what to ask and how many.
@immutable
class AnilistRowRequest {
  final AnilistMediaQuery query;
  final int count;
  const AnilistRowRequest(this.query, this.count);

  String get key => '${query.key}#$count';
}

/// The tabs of the season page (AniList's and AniChart's season view).
enum AnilistSeasonTab {
  tv(['TV']),
  short(['TV_SHORT']),
  movie(['MOVIE']),
  other(['OVA', 'ONA', 'SPECIAL', 'MUSIC']),

  /// Still airing from earlier seasons.
  leftovers([]);

  const AnilistSeasonTab(this.formats);
  final List<String> formats;
}

/// The aliases of [AnilistFeedsService.explore].
abstract final class AnilistExploreRows {
  static const String trendsToday = 'trendsToday';
  static const String airing = 'airing';
  static const String trending = 'trending';
  static const String season = 'season';
  static const String nextSeason = 'nextSeason';
  static const String publishing = 'publishing';
  static const String top = 'top';
  static const String popular = 'popular';
  static const String manhwa = 'manhwa';
  static const String reviews = 'reviews';
  static const String recommendations = 'recommendations';
  static const String topCharacters = 'topCharacters';
  static const String topStaff = 'topStaff';
}

/// The alias of the one part of a feed answered by [AnilistFeedsService.homePart].
abstract final class AnilistHomeParts {
  static const String one = 'part';
}

/// A home part waiting for the next batch of [AnilistFeedsService.homePart].
class _PendingPart {
  _PendingPart(this.key, this.build, this.auth, this.epoch, {required this.maxAge, required this.diskKey})
      : since = AnilistDiskCache.epoch;

  final String key;
  final String Function(bool adult) build;
  final bool auth;
  final int epoch;
  final Duration maxAge;

  /// Where its answer is saved on the device, and the disk epoch when it was asked.
  final String diskKey;
  final int since;
  final Completer<AnilistFeed> completer = Completer<AnilistFeed>();

  /// What [AnilistFeedsService.homePart] handed out for it.
  Future<AnilistFeed>? future;

  /// The sections waiting for it; at 0 before it is sent, it is not sent.
  int waiters = 0;
}

/// A home part dropped before it was sent: every section that asked for it left the screen.
class AnilistPartDropped implements Exception {
  const AnilistPartDropped();
}

/// The AniList home and Explore feeds: every row of a screen in one request
/// ([AnilistGraphql.batch], one rate-limit token instead of one per row), kept in memory for
/// a while so coming back to the tab asks nothing. The home asks part by part as its sections
/// come near the screen ([homePart]): the parts asked within [batchWindow] of each other go out
/// together, so a screenful of sections is one request.
///
/// Arguments are written into the request (GraphQL literals, see [inlineArguments]) because
/// the rows of one batch cannot share variables.
class AnilistFeedsService {
  AnilistFeedsService({
    AnilistGraphql? client,
    AnilistDiscoverService? discover,
    bool Function()? signedIn,
    String Function()? userScope,
    String Function()? titleLang,
    bool Function()? adultHint,
    int maxCacheEntries = defaultMaxCacheEntries,
    DateTime Function()? clock,
    AnilistDiskCache? disk,
    this.batchWindow = const Duration(milliseconds: 50),
    this.scrollHold = const Duration(milliseconds: 150),
  })  : _client = client,
        _disk = disk,
        _discover = discover,
        _signedIn = signedIn,
        _userScope = userScope,
        _titleLang = titleLang ?? (() => Preferences.general.preferredTitle.name),
        _adultHint = adultHint ?? (() => Preferences.general.nsfw),
        _maxCacheEntries = maxCacheEntries,
        _clock = clock ?? DateTime.now {
    _ensureRegistered();
  }

  static const int defaultMaxCacheEntries = 24;

  /// At most this many home parts in one request (AniList limits the cost of a query).
  static const int maxPartsPerRequest = 10;

  /// How long [homePart] waits for other parts to send with.
  final Duration batchWindow;

  /// While the home scrolls ([holdParts]), the parts wait until it has not moved for this
  /// long: a fling sends one request for the sections it stops on, none for those it passed.
  final Duration scrollHold;

  /// The service the AniList home and Explore use; tests replace it.
  static AnilistFeedsService instance = AnilistFeedsService();

  static void _clearSingleton() => instance.clear();

  static void _ensureRegistered() =>
      SessionScopedCaches.register(AccountType.anilist, _clearSingleton);

  final AnilistGraphql? _client;
  final AnilistDiscoverService? _discover;
  final bool Function()? _signedIn;
  final String Function()? _userScope;
  final String Function() _titleLang;
  final bool Function() _adultHint;
  final int _maxCacheEntries;
  final DateTime Function() _clock;
  final AnilistDiskCache? _disk;

  AnilistGraphql get _gql => _client ?? AnilistGraphql.instance;
  AnilistDiskCache get _store => _disk ?? AnilistDiskCache.instance;

  /// Requests this service sent.
  @visibleForTesting
  int requests = 0;

  /// [feed] as saved on the device: AniList's raw answer and what it was read for.
  static Map<String, dynamic> _feedJson(AnilistFeed feed) =>
      {'data': feed.batch.data, 'lang': feed.titleLang, 'adult': feed.adult};

  /// A feed saved by [_feedJson], read at [AnilistDiskHit.at]; null when unreadable.
  static AnilistFeed? _feedOf(AnilistDiskHit? hit) {
    final json = hit?.json;
    if (hit == null || json is! Map || json['data'] is! Map<String, dynamic>) return null;
    return AnilistFeed(
      AnilistBatch(json['data'] as Map<String, dynamic>, const {}),
      at: hit.at,
      titleLang: json['lang'] is String ? json['lang'] as String : 'ro',
      adult: json['adult'] == true,
    );
  }

  /// Whether [feed] is whole: no alias failed, and the signed-in parts were sent.
  bool _whole(AnilistFeed feed, Iterable<String> authAliases) =>
      feed.batch.errors.isEmpty && (!signedIn || authAliases.every((a) => feed.batch.data.containsKey(a)));
  AnilistDiscoverService get discover => _discover ?? AnilistDiscoverService.instance;

  /// An AniList session can send `auth: true` reads now.
  bool get signedIn => _signedIn?.call() ?? discover.signedIn;

  String _resolveUserScope() {
    final custom = _userScope;
    if (custom != null) return custom();
    if (!signedIn) return 'anon';
    return 'u:${(UserAnilistV2.instance.username ?? '').toLowerCase()}';
  }

  /// What the answers of a screen depend on, read without waiting: the account, the title
  /// language and the app's adult switch. The keys of the screens' shared cache carry it, so
  /// another account or setting never reads these answers.
  String homeScope() => '${_resolveUserScope()}|${_titleLang()}|${_adultHint() ? 'adult' : 'safe'}';

  final Map<String, ({AnilistFeed feed, DateTime at})> _kept = {};
  final Map<String, Future<AnilistFeed>> _loading = {};
  int _epoch = 0;

  final Map<String, ({AnilistFeed feed, DateTime at})> _parts = {};
  final Map<String, Future<AnilistFeed>> _partsLoading = {};
  final List<_PendingPart> _pending = [];
  final Map<String, _PendingPart> _pendingByKey = {};
  Timer? _flush;
  Timer? _hold;

  bool get _holding => _hold?.isActive ?? false;

  void _scheduleFlush() {
    if (_pending.isEmpty || _holding) return;
    _flush ??= Timer(batchWindow, _sendPending);
  }

  /// The home is scrolling: the parts asked now wait until it has stopped for [scrollHold].
  void holdParts() {
    _hold?.cancel();
    _flush?.cancel();
    _flush = null;
    _hold = Timer(scrollHold, _scheduleFlush);
  }

  /// The scroll ended: the waiting parts go now (after [batchWindow]).
  void releaseHold() {
    _hold?.cancel();
    _hold = null;
    _scheduleFlush();
  }

  /// A section that asked the home part [key] left the screen before the answer: when no
  /// other section waits for it and it was not sent yet, it is not sent (its future fails with
  /// [AnilistPartDropped]).
  void releasePart(String key) {
    final full = _partKey(key);
    final reading = _diskWaiters[full];
    if (reading != null) {
      _diskWaiters[full] = reading - 1;
      return;
    }
    final pending = _pendingByKey[full];
    if (pending == null) return;
    if (--pending.waiters > 0) return;
    _pending.remove(pending);
    _pendingByKey.remove(full);
    if (!pending.completer.isCompleted) pending.completer.completeError(const AnilistPartDropped());
  }

  /// Forgets every kept feed (pull to refresh, account change).
  void clear() {
    _epoch++;
    _kept.clear();
    _loading.clear();
    _parts.clear();
    _partsLoading.clear();
    _diskWaiters.clear();
  }

  /// Tests: no timer left behind.
  @visibleForTesting
  void dispose() {
    _hold?.cancel();
    _flush?.cancel();
  }

  // ------------------------------------------------------------------ parts

  static final RegExp _enumValue = RegExp(r'^[A-Z][A-Z0-9_]*$');

  /// Arguments AniList types as enums (written bare); every other string is quoted.
  static const Set<String> _enumArguments = {
    'type', 'sort', 'season', 'status', 'status_in', 'format_in', 'countryOfOrigin_in', 'source_in',
  };

  /// [variables] written as GraphQL arguments (`type: ANIME, sort: [TRENDING_DESC], …`):
  /// enum values bare (checked to be enum names), strings as JSON strings, lists in brackets.
  @visibleForTesting
  static String inlineArguments(Map<String, dynamic> variables) {
    String literal(String name, Object? value) {
      if (value is List) return '[${value.map((v) => literal(name, v)).join(', ')}]';
      if (value is String) {
        if (_enumArguments.contains(name)) {
          if (!_enumValue.hasMatch(value)) throw ArgumentError.value(value, name, 'Not an enum value');
          return value;
        }
        return jsonEncode(value);
      }
      if (value is bool || value is int) return '$value';
      if (value is num) return value.toInt().toString();
      throw ArgumentError.value(value, name, 'Unsupported argument');
    }

    return [
      for (final e in variables.entries)
        if (e.value != null) '${e.key}: ${literal(e.key, e.value)}',
    ].join(', ');
  }

  static String _page(int perPage, String field, String args, String selection, {bool info = false}) =>
      'Page(perPage: ${perPage.clamp(1, 50)}) { ${info ? 'pageInfo { hasNextPage } ' : ''}'
      '$field${args.isEmpty ? '' : '($args)'} { $selection } }';

  /// The titles of [q] (a media row).
  static String mediaPart(AnilistMediaQuery q, int perPage,
          {required bool adult, bool info = false, String fields = AnilistMedia.fields}) =>
      _page(perPage, 'media', inlineArguments(q.variables(adultAllowed: adult)), fields, info: info);

  /// What a title card shows (cover, title in the three languages, format and length for the
  /// editor, score, popularity, next episode, adult flag): the home rows ask only this, not
  /// the genres, banner, year or MAL id of [AnilistMedia.fields].
  static const String cardFields = '''
    id type format status episodes chapters popularity weightedScore isAdult
    title { romaji english native }
    coverImage { large }
    nextAiringEpisode { episode airingAt }
  ''';

  /// The episodes airing between [from] and [to], soonest first; of the titles [mediaIds]
  /// only when given.
  static String airingPart(DateTime from, DateTime to,
          {int perPage = 50, List<int>? mediaIds, String fields = AnilistMedia.fields}) =>
      _page(
        perPage,
        'airingSchedules',
        '${mediaIds == null ? '' : 'mediaId_in: [${mediaIds.join(', ')}], '}'
            'airingAt_greater: ${from.millisecondsSinceEpoch ~/ 1000}, '
            'airingAt_lesser: ${to.millisecondsSinceEpoch ~/ 1000}, sort: [TIME]',
        'episode airingAt media { $fields }',
      );

  /// The daily trends of releasing titles since [since], most trending first.
  static String trendsPart(DateTime since, {int perPage = 30}) => _page(
        perPage,
        'mediaTrends',
        'date_greater: ${since.millisecondsSinceEpoch ~/ 1000}, releasing: true, sort: [TRENDING_DESC]',
        'trending episode date media { ${AnilistMedia.fields} }',
      );

  /// Recommendations: [fromMyList] = of the titles on the signed-in user's list, best voted
  /// first (with the user's status of the recommended title); else the latest of everyone.
  static String recommendationsPart({bool fromMyList = false, int perPage = 20, String fields = AnilistMedia.fields}) =>
      _page(
        perPage,
        'recommendations',
        fromMyList ? 'onList: true, sort: [RATING_DESC]' : 'sort: [ID_DESC]',
        'id rating media { ${AnilistMediaRef.fields} } '
            'mediaRecommendation { $fields${fromMyList ? ' mediaListEntry { status }' : ''} }',
      );

  /// What the people the user follows did lately (list updates and status posts).
  static String followingPart({int perPage = 10}) => _page(
        perPage,
        'activities',
        'isFollowing: true, type_in: [ANIME_LIST, MANGA_LIST, TEXT], sort: [ID_DESC]',
        AnilistActivity.fields(),
      );

  /// Characters ([staff] false) or staff born today ([birthday]) or of all time, the most
  /// favourited first.
  static String peoplePart({required bool staff, bool birthday = false, int perPage = 20}) => _page(
        perPage,
        staff ? 'staff' : 'characters',
        '${birthday ? 'isBirthday: true, ' : ''}sort: [FAVOURITES_DESC]',
        // `languageV2` (in AnilistPersonRef.fields) exists on Staff only: a Character asking
        // it fails the whole request.
        staff ? AnilistPersonRef.fields : characterFields,
      );

  /// What a character card needs ([AnilistPersonRef.fromJson] reads it).
  static const String characterFields = 'id name { userPreferred full native } image { medium } favourites';

  /// The latest reviews of [mediaType] (`ANIME` | `MANGA`).
  static String reviewsPart(String mediaType, {int perPage = 12}) => _page(
        perPage,
        'reviews',
        'mediaType: ${mediaType == 'MANGA' ? 'MANGA' : 'ANIME'}, sort: [ID_DESC]',
        AnilistReview.listFields,
      );

  /// The forum threads replied to last.
  static String threadsPart({int perPage = 8}) => _page(
        perPage,
        'threads',
        'sort: [REPLIED_AT_DESC]',
        'id title replyCount viewCount likeCount isSticky isLocked repliedAt createdAt '
            'user { name avatar { medium } } categories { name }',
      );

  /// AniList's first day of [season] [year] as a FuzzyDateInt (`YYYYMMDD`); winter starts in
  /// December of the year before, as AniList files it.
  @visibleForTesting
  static int seasonStart(String season, int year) => switch (season) {
        'WINTER' => (year - 1) * 10000 + 1201,
        'SPRING' => year * 10000 + 301,
        'SUMMER' => year * 10000 + 601,
        _ => year * 10000 + 901,
      };

  /// The season after [season] [year].
  static (String, int) nextSeason(String season, int year) => switch (season) {
        'WINTER' => ('SPRING', year),
        'SPRING' => ('SUMMER', year),
        'SUMMER' => ('FALL', year),
        _ => ('WINTER', year + 1),
      };

  /// The season before [season] [year].
  static (String, int) previousSeason(String season, int year) => switch (season) {
        'WINTER' => ('FALL', year - 1),
        'SPRING' => ('WINTER', year),
        'SUMMER' => ('SPRING', year),
        _ => ('SUMMER', year),
      };

  /// One tab of the season page. Leftovers = anime still airing that started before the
  /// season (AniList's `status: RELEASING, startDate_lesser`).
  static String seasonPart(AnilistSeasonTab tab, String season, int year,
      {required bool adult, int page = 1, int perPage = 50}) {
    final args = <String, dynamic>{
      'type': 'ANIME',
      if (tab == AnilistSeasonTab.leftovers) ...{
        'status': 'RELEASING',
        'startDate_lesser': seasonStart(season, year),
      } else ...{
        'season': season,
        'seasonYear': year,
        'format_in': tab.formats,
      },
      'sort': ['POPULARITY_DESC'],
      if (!adult) 'isAdult': false,
    };
    return 'Page(page: $page, perPage: ${perPage.clamp(1, 50)}) { pageInfo { hasNextPage } '
        'media(${inlineArguments(args)}) { ${AnilistMedia.fields} } }';
  }

  // ------------------------------------------------------------------ loads

  /// Runs [parts] in one request, kept under [key] for [maxAge] (shared while loading).
  /// [auth] parts are only sent signed in; a dead session drops them and sends the rest
  /// anonymously. Throws only when the whole request fails.
  Future<AnilistFeed> load(
    String key,
    Map<String, String> parts, {
    Map<String, String> authParts = const {},
    Duration maxAge = const Duration(minutes: 10),
    bool force = false,
  }) {
    final kept = _kept[key];
    if (!force && kept != null && _clock().difference(kept.at) < maxAge) {
      _kept.remove(key);
      _kept[key] = kept;
      return Future.value(kept.feed);
    }
    final running = _loading[key];
    if (running != null && !force) return running;
    final epoch = _epoch;
    final since = AnilistDiskCache.epoch;
    // The account, title language and adult switch too: a key given without them (a page
    // of recommendations) is not read back by another account or setting after a restart.
    final diskKey = 'feed:$key|${homeScope()}';
    Future<AnilistFeed> read() async {
      // The raw answer saved on the device while younger than [maxAge]: no request.
      if (!force) {
        final saved = _feedOf(await _store.read(diskKey, maxAge: maxAge));
        if (saved != null) return saved;
      }
      final feed = await _fetch(parts, authParts);
      if (_whole(feed, authParts.keys)) {
        unawaited(_store.write(diskKey, _feedJson(feed), maxAge: maxAge, at: feed.at, since: since));
      }
      return feed;
    }

    late final Future<AnilistFeed> future;
    future = read().then((feed) {
      if (epoch == _epoch) {
        _ensureRegistered();
        _kept.remove(key);
        _kept[key] = (feed: feed, at: feed.at);
        while (_kept.length > _maxCacheEntries) {
          _kept.remove(_kept.keys.first);
        }
      }
      return feed;
    }).whenComplete(() {
      if (identical(_loading[key], future)) _loading.remove(key);
    });
    return _loading[key] = future;
  }

  Future<AnilistFeed> _fetch(Map<String, String> parts, Map<String, String> authParts) async {
    final adult = await discover.adultAllowed();
    final lang = _titleLang();
    final auth = signedIn && authParts.isNotEmpty;
    AnilistBatch batch;
    try {
      requests++;
      batch = await _gql.batch({...parts, if (auth) ...authParts}, auth: auth);
    } on AnilistSessionExpired {
      if (!auth) rethrow;
      requests++;
      batch = await _gql.batch(parts);
    }
    return AnilistFeed(batch, at: _clock(), titleLang: lang, adult: adult);
  }

  /// The key a home part is kept under: [key] for the current account and title language.
  String _partKey(String key) => '$key|${_resolveUserScope()}|${_titleLang()}';

  /// The kept answer of the home part [key] when it is younger than [maxAge], without asking.
  AnilistFeed? peekHomePart(String key, {required Duration maxAge}) {
    final kept = _parts[_partKey(key)];
    if (kept == null || _clock().difference(kept.at) >= maxAge) return null;
    return kept.feed;
  }

  /// One part of the home ([build] writes it for whether adult titles are allowed), read
  /// under the alias [AnilistHomeParts.one] of the answer. The parts asked within
  /// [batchWindow] go out in one request (at most [maxPartsPerRequest] a request); [auth]
  /// parts only signed in (else their alias fails). Kept under [key] for [maxAge]; the same
  /// part asked twice is asked once.
  Future<AnilistFeed> homePart(
    String key,
    String Function(bool adult) build, {
    bool auth = false,
    Duration maxAge = const Duration(minutes: 30),
    bool force = false,
  }) {
    final full = _partKey(key);
    if (!force) {
      final kept = _parts[full];
      if (kept != null && _clock().difference(kept.at) < maxAge) return Future.value(kept.feed);
    }
    final running = _partsLoading[full];
    if (running != null) {
      final pending = _pendingByKey[full];
      if (pending != null) {
        pending.waiters++;
      } else if (_diskWaiters.containsKey(full)) {
        _diskWaiters[full] = _diskWaiters[full]! + 1;
      }
      return running;
    }
    final diskKey = 'part:$full|${_adultHint() ? 'adult' : 'safe'}';
    final epoch = _epoch;
    Future<AnilistFeed> read() async {
      if (!force) {
        // The raw answer saved on the device while younger than [maxAge]: no request.
        _diskWaiters[full] = 1;
        final saved = _feedOf(await _store.read(diskKey, maxAge: maxAge));
        final waiters = _diskWaiters.remove(full) ?? 0;
        if (saved != null) {
          if (epoch == _epoch) _keepPart(full, saved);
          return saved;
        }
        // Every section that asked left the screen meanwhile: nothing is sent.
        if (waiters <= 0) throw const AnilistPartDropped();
        return _queuePart(full, build, auth, maxAge, diskKey, waiters);
      }
      return _queuePart(full, build, auth, maxAge, diskKey, 1);
    }

    late final Future<AnilistFeed> future;
    future = read().whenComplete(() {
      if (identical(_partsLoading[full], future)) _partsLoading.remove(full);
    });
    return _partsLoading[full] = future;
  }

  /// Sections waiting for a home part being read from the device.
  final Map<String, int> _diskWaiters = {};

  Future<AnilistFeed> _queuePart(
      String full, String Function(bool adult) build, bool auth, Duration maxAge, String diskKey, int waiters) {
    final pending = _PendingPart(full, build, auth, _epoch, maxAge: maxAge, diskKey: diskKey)..waiters = waiters;
    _pending.add(pending);
    _pendingByKey[full] = pending;
    _scheduleFlush();
    pending.future = pending.completer.future;
    return pending.completer.future;
  }

  void _keepPart(String full, AnilistFeed feed) {
    _ensureRegistered();
    _parts.remove(full);
    _parts[full] = (feed: feed, at: feed.at);
    while (_parts.length > _maxCacheEntries * 4) {
      _parts.remove(_parts.keys.first);
    }
  }

  void _sendPending() {
    _flush = null;
    final all = List.of(_pending);
    _pending.clear();
    _pendingByKey.clear();
    if (all.isEmpty) return;
    for (var i = 0; i < all.length; i += maxPartsPerRequest) {
      _sendParts(all.sublist(i, (i + maxPartsPerRequest).clamp(0, all.length)));
    }
  }

  Future<void> _sendParts(List<_PendingPart> group) async {
    try {
      final adult = await discover.adultAllowed();
      final parts = <String, String>{};
      final authParts = <String, String>{};
      for (var i = 0; i < group.length; i++) {
        (group[i].auth ? authParts : parts)['p$i'] = group[i].build(adult);
      }
      final answer = await _fetch(parts, authParts);
      for (var i = 0; i < group.length; i++) {
        final p = group[i];
        final error = answer.batch.errors['p$i'];
        final feed = AnilistFeed(
          AnilistBatch(
            {AnilistHomeParts.one: answer.batch.data['p$i']},
            {if (error != null) AnilistHomeParts.one: error},
          ),
          at: answer.at,
          titleLang: answer.titleLang,
          adult: answer.adult,
        );
        if (p.epoch == _epoch) {
          _keepPart(p.key, feed);
          if (error == null && (!p.auth || !signedIn || answer.batch.data.containsKey('p$i'))) {
            unawaited(_store.write(p.diskKey, _feedJson(feed), maxAge: p.maxAge, at: feed.at, since: p.since));
          }
        }
        p.completer.complete(feed);
      }
    } catch (e, st) {
      for (final p in group) {
        if (!p.completer.isCompleted) p.completer.completeError(e, st);
      }
    }
  }

  /// The Explore tab of [category] (`anime` | `manga`): trends with their episode (anime),
  /// what airs in the next 24 hours, trending, this and next season, top, popular, the
  /// latest reviews and recommendations, the most favourited characters and staff. One
  /// request, kept ten minutes.
  Future<AnilistFeed> explore(String category, {bool force = false, int count = 15}) async {
    final adult = await discover.adultAllowed();
    final user = _resolveUserScope();
    final lang = _titleLang();
    final now = _clock();
    final manga = category == 'manga';
    final (season, year) = AnilistDiscoverService.seasonOf(now);
    final (next, nextYear) = nextSeason(season, year);
    String row(AnilistMediaQuery q) => mediaPart(q, count, adult: adult);
    final parts = <String, String>{
      if (!manga) ...{
        AnilistExploreRows.trendsToday: trendsPart(now.subtract(const Duration(days: 1))),
        AnilistExploreRows.airing: airingPart(now, now.add(const Duration(hours: 24))),
      },
      AnilistExploreRows.trending: row(AnilistMediaQuery(category: category, sort: 'TRENDING_DESC')),
      if (manga) ...{
        AnilistExploreRows.publishing: row(const AnilistMediaQuery(
            category: 'manga', sort: 'POPULARITY_DESC', status: 'RELEASING')),
        AnilistExploreRows.manhwa:
            row(const AnilistMediaQuery(category: 'manga', sort: 'POPULARITY_DESC', country: 'KR')),
      } else ...{
        AnilistExploreRows.season: row(AnilistMediaQuery(
            category: 'anime', sort: 'POPULARITY_DESC', season: season, seasonYear: year)),
        AnilistExploreRows.nextSeason: row(AnilistMediaQuery(
            category: 'anime', sort: 'POPULARITY_DESC', season: next, seasonYear: nextYear)),
      },
      AnilistExploreRows.top: row(AnilistMediaQuery(category: category, sort: 'SCORE_DESC')),
      AnilistExploreRows.popular: row(AnilistMediaQuery(category: category, sort: 'POPULARITY_DESC')),
      AnilistExploreRows.reviews: reviewsPart(manga ? 'MANGA' : 'ANIME'),
      AnilistExploreRows.recommendations: recommendationsPart(),
      AnilistExploreRows.topCharacters: peoplePart(staff: false),
      AnilistExploreRows.topStaff: peoplePart(staff: true),
    };
    return load('explore|$category|$user|$adult|$lang|$count|$year$season', parts, force: force);
  }

  /// The first page of every tab of [season] [year] in one request (aliases = tab names).
  Future<AnilistFeed> season(String season, int year, {bool force = false}) async {
    final adult = await discover.adultAllowed();
    final user = _resolveUserScope();
    final lang = _titleLang();
    return load(
      'season|$season|$year|$user|$adult|$lang',
      {
        for (final tab in AnilistSeasonTab.values)
          tab.name: seasonPart(tab, season, year, adult: adult),
      },
      maxAge: const Duration(minutes: 30),
      force: force,
    );
  }

  /// Page [page] (2 and more) of one tab of the season page.
  Future<AnilistMediaPage> seasonPage(AnilistSeasonTab tab, String season, int year, int page) async {
    final adult = await discover.adultAllowed();
    final batch = await _gql.batch({'p': seasonPart(tab, season, year, adult: adult, page: page)});
    final feed = AnilistFeed(batch, at: _clock(), titleLang: _titleLang(), adult: adult);
    return AnilistMediaPage(feed.media('p') ?? (throw batch.errors['p'] ?? const AnilistError(404)),
        hasNext: feed.hasNext('p'));
  }
}
