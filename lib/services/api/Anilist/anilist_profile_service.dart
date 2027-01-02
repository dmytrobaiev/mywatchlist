import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Anilist/anilist_actions.dart' show AnilistFavouriteKind;
import 'package:mywatchlist/services/api/Anilist/anilist_disk_cache.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_settings_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_viewer.dart';
import 'package:mywatchlist/user/base_user.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/user/user_anilist_v2.dart';

/// AniList has no user by that name (or hides it).
class AnilistUserNotFound implements Exception {
  final String username;
  const AnilistUserNotFound(this.username);

  @override
  String toString() => 'AnilistUserNotFound($username)';
}

/// One bar of a distribution (a format, a length, a release year, a country…).
@immutable
class AnilistStatCount {
  final String label;
  final int count;

  /// Mean score (0-10) of the entries in this bucket, 0 when unknown.
  final double mean;

  /// Minutes watched (anime) or chapters read (manga) of the entries of this bucket.
  final int amount;
  const AnilistStatCount(this.label, this.count, {this.mean = 0, this.amount = 0});
}

/// The list numbers of one category (`anime` | `manga`), in the order of the status charts:
/// current, completed, paused, dropped, planning.
@immutable
class AnilistListStats {
  /// 0-10, null when nothing is scored.
  final double? meanScore;
  final int totalEntries;

  /// Days watched (anime), null for manga.
  final double? days;

  /// Episodes watched or chapters read.
  final int progress;
  final int volumes;
  final int current;
  final int completed;
  final int onHold;
  final int dropped;
  final int planned;

  const AnilistListStats({
    this.meanScore,
    this.totalEntries = 0,
    this.days,
    this.progress = 0,
    this.volumes = 0,
    this.current = 0,
    this.completed = 0,
    this.onHold = 0,
    this.dropped = 0,
    this.planned = 0,
  });

  List<int> get statusCounts => [current, completed, onHold, dropped, planned];

  bool get isEmpty => totalEntries == 0 && statusCounts.every((c) => c == 0);
}

/// The numbers of one category of a profile, all from AniList's `statistics`.
@immutable
class AnilistCategoryStats {
  final AnilistListStats list;

  /// Standard deviation of the scores, 0-10 scale.
  final double standardDeviation;

  /// Minutes watched (anime) or chapters read (manga) per status, in [AnilistListStats]
  /// order.
  final List<int> statusAmounts;
  final List<AnilistStatCount> genres;
  final List<AnilistStatCount> formats;
  final List<AnilistStatCount> lengths;
  final List<AnilistStatCount> releaseYears;
  final List<AnilistStatCount> startYears;
  final List<AnilistStatCount> countries;

  /// Entries per score 1-10 (AniList's 0-100 scale folded to tens).
  final Map<int, int> scores;

  /// Entries per AniList score value (0-100 scale as AniList stores it), 0 left out.
  final Map<int, int> rawScores;

  const AnilistCategoryStats({
    this.list = const AnilistListStats(),
    this.standardDeviation = 0,
    this.statusAmounts = const [0, 0, 0, 0, 0],
    this.genres = const [],
    this.formats = const [],
    this.lengths = const [],
    this.releaseYears = const [],
    this.startYears = const [],
    this.countries = const [],
    this.scores = const {},
    this.rawScores = const {},
  });

  /// Minutes (anime) or chapters (manga) of the Planning list.
  int get plannedAmount => statusAmounts.length > 4 ? statusAmounts[4] : 0;
}

/// A favorite title, character, person or studio.
@immutable
class AnilistFavorite {
  final int id;
  final int? malId;
  final String title;
  final String? imageUrl;

  /// anilist.co page.
  final String url;
  const AnilistFavorite({
    required this.id,
    this.malId,
    required this.title,
    this.imageUrl,
    required this.url,
  });
}

@immutable
class AnilistFavorites {
  final List<AnilistFavorite> anime;
  final List<AnilistFavorite> manga;
  final List<AnilistFavorite> characters;
  final List<AnilistFavorite> staff;
  final List<AnilistFavorite> studios;

  const AnilistFavorites({
    this.anime = const [],
    this.manga = const [],
    this.characters = const [],
    this.staff = const [],
    this.studios = const [],
  });

  bool get isEmpty => anime.isEmpty && manga.isEmpty && characters.isEmpty && staff.isEmpty && studios.isEmpty;
}

/// Who the profile belongs to: what the header draws.
@immutable
class AnilistProfileUser {
  final int id;
  final String username;
  final String? pictureUrl;
  final DateTime? joined;

  const AnilistProfileUser({
    required this.id,
    required this.username,
    this.pictureUrl,
    this.joined,
  });
}

/// A user's AniList profile: the header data, the about text, the per-category numbers and
/// the first favourites, all from one `User` (or `Viewer`) read.
@immutable
class AnilistProfile {
  final AnilistProfileUser data;
  final String? about;

  /// The user's own AniList banner (`bannerImage`), null when they have none.
  final String? bannerUrl;
  final AnilistCategoryStats anime;
  final AnilistCategoryStats manga;
  final AnilistFavorites favorites;

  /// `options.profileColor`: one of AniList's colour names (`blue`, `purple`, `pink`, `orange`,
  /// `red`, `green`, `gray`) or a `#rrggbb` hex; null = AniList's default blue.
  final String? profileColor;

  /// The supporter badge text ("Donator", a custom one) and tier; null for no badge.
  final String? donatorBadge;
  final int donatorTier;
  final List<String> moderatorRoles;
  final List<String> previousNames;

  /// The signed-in user follows this user / this user follows the signed-in user.
  final bool isFollowing;
  final bool isFollower;
  final bool isBlocked;

  /// The user's own score format (`POINT_100`, `POINT_10_DECIMAL`, `POINT_10`, `POINT_5`,
  /// `POINT_3`).
  final String scoreFormat;

  const AnilistProfile({
    required this.data,
    this.about,
    this.bannerUrl,
    this.anime = const AnilistCategoryStats(),
    this.manga = const AnilistCategoryStats(),
    this.favorites = const AnilistFavorites(),
    this.profileColor,
    this.donatorBadge,
    this.donatorTier = 0,
    this.moderatorRoles = const [],
    this.previousNames = const [],
    this.isFollowing = false,
    this.isFollower = false,
    this.isBlocked = false,
    this.scoreFormat = 'POINT_10',
  });

  String get url => 'https://anilist.co/user/${data.username}';

  AnilistCategoryStats of(String category) => category == 'manga' ? manga : anime;
}

/// A ranked statistic read apart from the profile (with the ids of the titles it counted).
enum AnilistStatsPart { genres, tags, voiceActors, staff, studios }

/// One row of a ranked statistic (a genre, tag, voice actor, staff member or studio).
@immutable
class AnilistRankedStat {
  /// The tag / person / studio id, null for a genre.
  final int? id;
  final String name;
  final String? imageUrl;
  final int count;

  /// Mean score 0-10, 0 when unknown.
  final double mean;

  /// Minutes watched (anime) of the entries counted here.
  final int minutes;

  /// Chapters read (manga) of the entries counted here.
  final int chapters;

  /// AniList ids of the titles counted here.
  final List<int> mediaIds;

  const AnilistRankedStat({
    this.id,
    required this.name,
    this.imageUrl,
    required this.count,
    this.mean = 0,
    this.minutes = 0,
    this.chapters = 0,
    this.mediaIds = const [],
  });
}

/// The ranked statistics of one category, read in one request when the Stats tab first
/// needs them (a part AniList did not give is empty).
@immutable
class AnilistStatsExtras {
  final Map<AnilistStatsPart, List<AnilistRankedStat>> parts;
  const AnilistStatsExtras(this.parts);

  List<AnilistRankedStat> operator [](AnilistStatsPart part) => parts[part] ?? const [];
}

/// One day of the activity heatmap.
@immutable
class AnilistActivityDay {
  final DateTime date;
  final int amount;

  /// 0-10, AniList's own intensity.
  final int level;
  const AnilistActivityDay(this.date, this.amount, this.level);
}

/// One page of a user's favourites of one kind.
@immutable
class AnilistFavouritePage {
  final List<AnilistFavorite> items;
  final bool hasNext;
  const AnilistFavouritePage(this.items, {required this.hasNext});
}

/// The score buckets of a profile in the user's own score format: the 1-based bucket and the
/// number of entries. `POINT_5` = stars 1-5, `POINT_3` = frown / neutral / smile, every other
/// format = tens 1-10.
List<({int bucket, int count})> foldScores(Map<int, int> raw, String format) {
  final out = <int, int>{};
  for (final e in raw.entries) {
    if (e.key <= 0) continue;
    final bucket = switch (format) {
      'POINT_5' => (e.key / 20).round().clamp(1, 5).toInt(),
      'POINT_3' => e.key <= 35 ? 1 : (e.key <= 60 ? 2 : 3),
      _ => (e.key / 10).round().clamp(1, 10).toInt(),
    };
    out[bucket] = (out[bucket] ?? 0) + e.value;
  }
  final size = switch (format) { 'POINT_5' => 5, 'POINT_3' => 3, _ => 10 };
  return [for (var b = 1; b <= size; b++) (bucket: b, count: out[b] ?? 0)];
}

/// `en` | `ja` | `ro` (a `TitleLang` name) for an AniList title language.
String titleLangOf(AnilistTitleLanguage language) => switch (language) {
      AnilistTitleLanguage.english || AnilistTitleLanguage.englishStylised => 'en',
      AnilistTitleLanguage.native || AnilistTitleLanguage.nativeStylised => 'ja',
      _ => 'ro',
    };

/// Reads profiles from AniList (`Viewer` for the signed-in user, `User(name:)` for others).
///
/// Requests (AniList allows 30 a minute): one for the profile (header, both categories'
/// numbers and distributions, the first favourites), one per category for the ranked
/// statistics when the Stats tab scrolls to them, one for the heatmap when the History tab
/// opens. Each is kept in memory for a few minutes.
///
/// Everything read is kept [keepFor] (30 minutes) per user, so coming back to a profile
/// sends nothing; concurrent asks share one request; the pull to refresh forgets it all; a
/// sign-out or an account switch empties it.
class AnilistProfileService {
  AnilistProfileService({
    AnilistGraphql? client,
    bool? signedIn,
    DateTime Function()? clock,
    AnilistDiskCache? disk,
  })  : _client = client,
        _signedIn = signedIn,
        _disk = disk,
        _clock = clock ?? DateTime.now {
    SessionScopedCaches.register(AccountType.anilist, _clearInstance);
  }

  static AnilistProfileService instance = AnilistProfileService();

  static void _clearInstance() => instance.clear();

  final DateTime Function() _clock;

  /// How long a read stays kept.
  static const Duration keepFor = Duration(minutes: 30);

  /// Requests this service sent.
  @visibleForTesting
  int requests = 0;

  final AnilistGraphql? _client;
  final bool? _signedIn;
  final AnilistDiskCache? _disk;
  AnilistGraphql get _gql => _client ?? AnilistGraphql.instance;
  AnilistDiskCache get _store => _disk ?? AnilistDiskCache.instance;

  /// Who reads: the answers carry the reader's follow flags and title language.
  String get _reader =>
      signedIn ? 'u:${(UserAnilistV2.instance.username ?? '').toLowerCase()}' : 'anon';

  /// [query]'s answer: AniList's raw answer saved on the device [keepFor] under [key] (and
  /// the reader) when [keep] accepts it, else a request. [force] asks AniList again.
  Future<({Map<String, dynamic> data, DateTime at})> _read(
    String key,
    String query, {
    Map<String, dynamic> variables = const {},
    required bool auth,
    bool force = false,
    Duration maxAge = keepFor,
    bool Function(Map<dynamic, dynamic> data)? keep,
  }) async {
    final read = await _store.rawOr(
      'profile:$key|$_reader',
      maxAge: maxAge,
      force: force,
      clock: _clock,
      keep: (json) => json is Map && (keep?.call(json) ?? true),
      fetch: () {
        requests++;
        return _gql.query(query, variables: variables, auth: auth);
      },
    );
    final json = read.json;
    return (data: json is Map<String, dynamic> ? json : const <String, dynamic>{}, at: read.at);
  }

  /// Reads that can use the account do (titles follow its title language, the follow flags
  /// exist only then).
  bool get signedIn => _signedIn ?? UserAnilistV2.instance.status == AuthStatus.AUTHENTICATED;

  static String _stats(String amount) => '''
    count meanScore standardDeviation
    statuses { status count $amount }
    scores { score count }
    formats { format count meanScore $amount }
    lengths { length count meanScore $amount }
    releaseYears { releaseYear count meanScore $amount }
    startYears { startYear count meanScore $amount }
    countries { country count meanScore $amount }
    genres(limit: 40, sort: COUNT_DESC) { genre count meanScore $amount }
  ''';

  static final String _fields = '''
    id name about(asHtml: true) bannerImage createdAt
    avatar { large }
    options { profileColor }
    mediaListOptions { scoreFormat }
    donatorBadge donatorTier moderatorRoles previousNames { name }
    isFollowing isFollower isBlocked
    statistics {
      anime { ${_stats('minutesWatched')} minutesWatched episodesWatched }
      manga { ${_stats('chaptersRead')} chaptersRead volumesRead }
    }
    favourites {
      anime(perPage: 12) { nodes { id idMal title { userPreferred } coverImage { large } } }
      manga(perPage: 12) { nodes { id idMal title { userPreferred } coverImage { large } } }
      characters(perPage: 12) { nodes { id name { userPreferred } image { large } } }
      staff(perPage: 12) { nodes { id name { userPreferred } image { large } } }
      studios(perPage: 12) { nodes { id name } }
    }
  ''';

  final Map<String, ({DateTime at, AnilistProfile profile})> _kept = {};
  final Map<String, Future<AnilistProfile>> _loading = {};
  final Map<String, ({DateTime at, Future<AnilistStatsExtras> future})> _extras = {};
  final Map<int, ({DateTime at, Future<List<AnilistActivityDay>> future})> _history = {};
  final Map<String, ({DateTime at, Future<AnilistFavouritePage> future})> _favourites = {};

  static const Duration _keep = keepFor;

  /// [username] null = the signed-in user (needs the session, throws
  /// [AnilistSessionExpired] without it). A profile read in the last [maxAge] comes from
  /// memory (coming back to the tab is instant); [force] asks AniList again.
  Future<AnilistProfile> load({
    String? username,
    bool force = false,
    Duration maxAge = keepFor,
  }) {
    final key = (username ?? '').toLowerCase();
    final kept = _kept[key];
    if (!force) {
      if (kept != null && _clock().difference(kept.at) < maxAge) return Future.value(kept.profile);
      final running = _loading[key];
      if (running != null) return running;
    }
    final future = _fetch(username, force: force, maxAge: maxAge).then((read) {
      final profile = read.profile;
      _kept[key] = (at: read.at, profile: profile);
      // The own profile is also the profile of its name.
      if (key.isEmpty) _kept[profile.data.username.toLowerCase()] = (at: read.at, profile: profile);
      return profile;
    });
    _loading[key] = future;
    future.whenComplete(() {
      if (identical(_loading[key], future)) _loading.remove(key);
    }).ignore();
    return future;
  }

  /// The profile kept in memory, if any.
  AnilistProfile? kept(String? username) => _kept[(username ?? '').toLowerCase()]?.profile;

  /// Forgets the kept profiles and statistics (sign out, pull to refresh).
  void clear() {
    _kept.clear();
    _loading.clear();
    _extras.clear();
    _history.clear();
    _favourites.clear();
    _accountTitleLang = null;
    unawaited(_store.forgetPrefix('profile:'));
  }

  Future<({AnilistProfile profile, DateTime at})> _fetch(String? username,
      {bool force = false, Duration maxAge = keepFor}) async {
    final self = username == null;
    final root = self ? 'Viewer' : 'User';
    final read = await _read(
      self ? 'self' : 'user:${username.toLowerCase()}',
      self ? 'query { Viewer { $_fields } }' : 'query (\$name: String) { User(name: \$name) { $_fields } }',
      variables: self ? const {} : {'name': username},
      auth: self || signedIn,
      force: force,
      maxAge: maxAge,
      keep: (data) => data[root] is Map,
    );
    final user = read.data[root];
    if (user is! Map<String, dynamic>) throw AnilistUserNotFound(username ?? '');
    return (profile: parseProfile(user), at: read.at);
  }

  // Ranked statistics -------------------------------------------------------------------

  static String _rankedFields(bool manga) => 'count meanScore ${manga ? 'chaptersRead' : 'minutesWatched'} mediaIds';

  static String _partSelection(AnilistStatsPart part, {required bool manga}) {
    final f = _rankedFields(manga);
    return switch (part) {
      AnilistStatsPart.genres => 'genres(limit: 40, sort: COUNT_DESC) { genre $f }',
      AnilistStatsPart.tags => 'tags(limit: 40, sort: COUNT_DESC) { tag { id name } $f }',
      AnilistStatsPart.voiceActors =>
        'voiceActors(limit: 25, sort: COUNT_DESC) { voiceActor { id name { userPreferred } '
            'image { large } } $f }',
      AnilistStatsPart.staff => 'staff(limit: 25, sort: COUNT_DESC) { staff { id name { userPreferred } '
          'image { large } } $f }',
      AnilistStatsPart.studios => 'studios(limit: 25, sort: COUNT_DESC) { studio { id name } $f }',
    };
  }

  /// The parts read for [category]: manga has no voice actors nor studios on AniList.
  static List<AnilistStatsPart> partsOf(String category) => category == 'manga'
      ? const [AnilistStatsPart.genres, AnilistStatsPart.tags, AnilistStatsPart.staff]
      : AnilistStatsPart.values;

  /// The ranked statistics (genres and tags with their titles, studios, voice actors, staff)
  /// of [username]'s [category], in one request, kept ten minutes.
  Future<AnilistStatsExtras> loadStatsExtras(String username, String category, {bool force = false}) {
    final key = '${username.toLowerCase()}/$category';
    final kept = _extras[key];
    if (!force && kept != null && _clock().difference(kept.at) < _keep) {
      return kept.future;
    }
    final future = _readExtras(username, category, force: force);
    _extras[key] = (at: _clock(), future: future);
    // A failed read is not kept: the next ask tries again.
    future.catchError((Object _) {
      if (identical(_extras[key]?.future, future)) _extras.remove(key);
      return const AnilistStatsExtras({});
    });
    return future;
  }

  Future<AnilistStatsExtras> _readExtras(String username, String category, {bool force = false}) async {
    final manga = category == 'manga';
    final selection = [for (final p in partsOf(category)) _partSelection(p, manga: manga)];
    final data = (await _read(
      'extras:${username.toLowerCase()}/$category',
      'query (\$name: String) { User(name: \$name) { statistics { $category { '
      '${selection.join(' ')} } } } }',
      variables: {'name': username},
      auth: signedIn,
      force: force,
      keep: (data) => data['User'] is Map,
    ))
        .data;
    final stats = (data['User'] as Map?)?['statistics'];
    final block = stats is Map ? stats[category] : null;
    if (block is! Map) throw AnilistUserNotFound(username);
    return parseStatsExtras(block, category);
  }

  @visibleForTesting
  static AnilistStatsExtras parseStatsExtras(Map<dynamic, dynamic> raw, String category) =>
      AnilistStatsExtras({for (final p in partsOf(category)) p: parseRanked(raw, p)});

  @visibleForTesting
  static List<AnilistRankedStat> parseRanked(Map<dynamic, dynamic> raw, AnilistStatsPart part) {
    final key = switch (part) {
      AnilistStatsPart.genres => 'genres',
      AnilistStatsPart.tags => 'tags',
      AnilistStatsPart.voiceActors => 'voiceActors',
      AnilistStatsPart.staff => 'staff',
      AnilistStatsPart.studios => 'studios',
    };
    int count(Object? v) => (v as num?)?.toInt() ?? 0;
    final out = <AnilistRankedStat>[];
    for (final e in (raw[key] as List? ?? const [])) {
      if (e is! Map) continue;
      final String? name;
      int? id;
      String? image;
      switch (part) {
        case AnilistStatsPart.genres:
          name = e['genre'] as String?;
        case AnilistStatsPart.tags:
          final t = e['tag'];
          name = t is Map ? t['name'] as String? : null;
          id = t is Map ? count(t['id']) : null;
        case AnilistStatsPart.studios:
          final t = e['studio'];
          name = t is Map ? t['name'] as String? : null;
          id = t is Map ? count(t['id']) : null;
        case AnilistStatsPart.staff || AnilistStatsPart.voiceActors:
          final t = e[part == AnilistStatsPart.staff ? 'staff' : 'voiceActor'];
          name = t is Map ? ((t['name'] as Map?)?['userPreferred'] as String?) : null;
          id = t is Map ? count(t['id']) : null;
          image = t is Map ? ((t['image'] as Map?)?['large'] as String?) : null;
      }
      if (name == null || name.isEmpty) continue;
      out.add(AnilistRankedStat(
        id: id == 0 ? null : id,
        name: name,
        imageUrl: image,
        count: count(e['count']),
        mean: ((e['meanScore'] as num?)?.toDouble() ?? 0) / 10,
        minutes: count(e['minutesWatched']),
        chapters: count(e['chaptersRead']),
        mediaIds: [
          for (final m in (e['mediaIds'] as List? ?? const []))
            if (m is num) m.toInt(),
        ],
      ));
    }
    return out;
  }

  /// The activity heatmap of user [userId]: AniList's `activityHistory` (a deprecated block
  /// that still answers), one entry per active day. Kept ten minutes.
  Future<List<AnilistActivityDay>> loadActivityHistory(int userId) {
    final kept = _history[userId];
    if (kept != null && _clock().difference(kept.at) < _keep) return kept.future;
    final future = () async {
      final data = (await _read(
        'history:$userId',
        'query (\$id: Int) { User(id: \$id) { stats { activityHistory { date amount level } } } }',
        variables: {'id': userId},
        auth: signedIn,
        keep: (data) => data['User'] is Map,
      ))
          .data;
      return parseActivityHistory(((data['User'] as Map?)?['stats'] as Map?)?['activityHistory']);
    }();
    _history[userId] = (at: _clock(), future: future);
    future.catchError((Object _) {
      if (identical(_history[userId]?.future, future)) _history.remove(userId);
      return const <AnilistActivityDay>[];
    });
    return future;
  }

  @visibleForTesting
  static List<AnilistActivityDay> parseActivityHistory(Object? raw) => [
        if (raw is List)
          for (final e in raw)
            if (e is Map && e['date'] is num)
              AnilistActivityDay(
                DateTime.fromMillisecondsSinceEpoch((e['date'] as num).toInt() * 1000, isUtc: true),
                (e['amount'] as num?)?.toInt() ?? 0,
                (e['level'] as num?)?.toInt() ?? 0,
              ),
      ];

  /// The titles with [ids] (the ones a statistic counted), most popular first.
  Future<List<AnilistFavorite>> titlesById(List<int> ids, {int limit = 50}) async {
    if (ids.isEmpty) return const [];
    final data = await _gql.query('''
      query (\$ids: [Int], \$perPage: Int) {
        Page(perPage: \$perPage) {
          media(id_in: \$ids, sort: POPULARITY_DESC) {
            id idMal type title { userPreferred } coverImage { large }
          }
        }
      }
    ''', variables: {'ids': ids.take(500).toList(), 'perPage': limit}, auth: signedIn);
    return _nodes((data['Page'] as Map?)?['media'], 'media');
  }

  // Favourites ------------------------------------------------------------------------

  static String _favouriteSelection(AnilistFavouriteKind kind) => switch (kind) {
        AnilistFavouriteKind.anime ||
        AnilistFavouriteKind.manga =>
          'nodes { id idMal title { userPreferred } coverImage { large } }',
        AnilistFavouriteKind.character ||
        AnilistFavouriteKind.staff =>
          'nodes { id name { userPreferred } image { large } }',
        AnilistFavouriteKind.studio => 'nodes { id name }',
      };

  static String _favouriteKey(AnilistFavouriteKind kind) => switch (kind) {
        AnilistFavouriteKind.anime => 'anime',
        AnilistFavouriteKind.manga => 'manga',
        AnilistFavouriteKind.character => 'characters',
        AnilistFavouriteKind.staff => 'staff',
        AnilistFavouriteKind.studio => 'studios',
      };

  /// One page of [username]'s favourites of [kind], in their favourite order; kept like the
  /// profile (a reorder drops them: [saveFavouriteOrder]).
  Future<AnilistFavouritePage> loadFavourites(
    String username,
    AnilistFavouriteKind kind, {
    int page = 1,
    int perPage = 50,
  }) {
    final key = '${username.toLowerCase()}/${kind.name}/$page/$perPage';
    final kept = _favourites[key];
    if (kept != null && _clock().difference(kept.at) < _keep) return kept.future;
    final future = _readFavourites(username, kind, page: page, perPage: perPage);
    _favourites[key] = (at: _clock(), future: future);
    future.catchError((Object _) {
      if (identical(_favourites[key]?.future, future)) _favourites.remove(key);
      return const AnilistFavouritePage([], hasNext: false);
    });
    return future;
  }

  Future<AnilistFavouritePage> _readFavourites(
    String username,
    AnilistFavouriteKind kind, {
    required int page,
    required int perPage,
  }) async {
    final key = _favouriteKey(kind);
    final data = (await _read(
      'favourites:${username.toLowerCase()}/${kind.name}/$page/$perPage',
      '''
      query (\$name: String, \$page: Int, \$perPage: Int) {
        User(name: \$name) {
          favourites { $key(page: \$page, perPage: \$perPage) {
            pageInfo { hasNextPage } ${_favouriteSelection(kind)} } }
        }
      }
    ''',
      variables: {'name': username, 'page': page, 'perPage': perPage},
      auth: signedIn,
      keep: (data) => data['User'] is Map,
    ))
        .data;
    final block = ((data['User'] as Map?)?['favourites'] as Map?)?[key];
    if (block is! Map) return const AnilistFavouritePage([], hasNext: false);
    final info = block['pageInfo'];
    return AnilistFavouritePage(
      _nodes(block['nodes'], kind.name),
      hasNext: info is Map && info['hasNextPage'] == true,
    );
  }

  static List<AnilistFavorite> _nodes(Object? nodes, String kind) {
    if (nodes is! List) return const [];
    final media = kind == 'anime' || kind == 'manga' || kind == 'media';
    final studio = kind == 'studio';
    final out = <AnilistFavorite>[];
    for (final n in nodes) {
      if (n is! Map || n['id'] is! num) continue;
      final id = (n['id'] as num).toInt();
      final path = media
          ? (n['type'] == 'MANGA' || kind == 'manga' ? 'manga' : 'anime')
          : studio
              ? 'studio'
              : kind == 'character'
                  ? 'character'
                  : 'staff';
      out.add(AnilistFavorite(
        id: id,
        malId: media ? (n['idMal'] as num?)?.toInt() : null,
        title: studio
            ? (n['name'] as String? ?? '')
            : media
                ? ((n['title'] as Map?)?['userPreferred'] as String? ?? '')
                : ((n['name'] as Map?)?['userPreferred'] as String? ?? ''),
        imageUrl: ((media ? n['coverImage'] : n['image']) as Map?)?['large'] as String?,
        url: 'https://anilist.co/$path/$id',
      ));
    }
    return out;
  }

  /// Saves the favourite order of [kind] to [ids] (every favourite of that kind, first to
  /// last): AniList numbers them 1..n. A write, run only from the viewer's own reorder.
  Future<void> saveFavouriteOrder(AnilistFavouriteKind kind, List<int> ids) async {
    _favourites.removeWhere((k, _) => k.contains('/${kind.name}/'));
    _kept.clear(); // the profile's favourite shelves follow the new order on the next read
    unawaited(_store.forgetPrefix('profile:'));
    final prefix = kind.name;
    await _gql.mutate(
      'mutation (\$ids: [Int], \$order: [Int]) { '
      'UpdateFavouriteOrder(${prefix}Ids: \$ids, ${prefix}Order: \$order) { __typename } }',
      variables: {
        'ids': ids,
        'order': [for (var i = 1; i <= ids.length; i++) i],
      },
    );
  }

  // Account title language ---------------------------------------------------------------

  static String? _accountTitleLang;

  /// The title language of the signed-in AniList account (`en` | `ja` | `ro`, a `TitleLang`
  /// name), read once from the shared [AnilistViewer]; the app's own title preference when signed out or
  /// when the settings cannot be read.
  Future<String> accountTitleLang() async {
    final kept = _accountTitleLang;
    if (kept != null) return kept;
    final fallback = Preferences.general.preferredTitle.name;
    if (!signedIn) return fallback;
    // Saved on the device too: a cold start parses the saved list without asking the settings.
    final diskKey = 'titlelang|$_reader';
    final saved = (await _store.read(diskKey, maxAge: titleLangKeptFor))?.json;
    if (saved is String && saved.isNotEmpty) return _accountTitleLang = saved;
    try {
      final since = AnilistDiskCache.epoch;
      final viewer = await AnilistViewer.instance.get(maxAge: null);
      final lang = _accountTitleLang = titleLangOf(viewer.titleLanguage);
      unawaited(_store.write(diskKey, lang, maxAge: titleLangKeptFor, since: since));
      return lang;
    } catch (_) {
      return fallback;
    }
  }

  /// How long the account's title language is kept on the device: a change made on
  /// anilist.co shows the next day at the latest (a restart read the settings each time).
  static const Duration titleLangKeptFor = Duration(days: 1);

  /// Forgets the kept title language, in memory and on the device (the account changed it).
  static void forgetTitleLang() {
    _accountTitleLang = null;
    unawaited(AnilistDiskCache.instance.forgetPrefix('titlelang|'));
  }

  @visibleForTesting
  static AnilistProfile parseProfile(Map<String, dynamic> user) {
    final stats = user['statistics'];
    final anime = _category(stats is Map ? stats['anime'] : null, manga: false);
    final manga = _category(stats is Map ? stats['manga'] : null, manga: true);
    final created = user['createdAt'];
    final avatar = user['avatar'];
    final about = user['about'];
    final banner = user['bannerImage'];
    return AnilistProfile(
      data: AnilistProfileUser(
        id: (user['id'] as num?)?.toInt() ?? 0,
        username: user['name'] as String? ?? '',
        pictureUrl: avatar is Map ? _text(avatar['large']) : null,
        joined: created is num && created > 0
            ? DateTime.fromMillisecondsSinceEpoch(created.toInt() * 1000, isUtc: true)
            : null,
      ),
      about: about is String && about.trim().isNotEmpty ? about : null,
      bannerUrl: banner is String && banner.isNotEmpty ? banner : null,
      anime: anime,
      manga: manga,
      favorites: _favorites(user['favourites']),
      profileColor: _text((user['options'] as Map?)?['profileColor']),
      donatorBadge: _text(user['donatorBadge']),
      donatorTier: (user['donatorTier'] as num?)?.toInt() ?? 0,
      moderatorRoles: _strings(user['moderatorRoles']),
      previousNames: _strings(user['previousNames']),
      isFollowing: user['isFollowing'] == true,
      isFollower: user['isFollower'] == true,
      isBlocked: user['isBlocked'] == true,
      scoreFormat: _text((user['mediaListOptions'] as Map?)?['scoreFormat']) ?? 'POINT_10',
    );
  }

  static String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

  static List<String> _strings(Object? v) => v is List
      ? [
          for (final e in v)
            if ((e is Map ? e['name'] : e) case final String s when s.trim().isNotEmpty) s.trim(),
        ]
      : const [];

  static AnilistCategoryStats _category(Object? raw, {required bool manga}) {
    if (raw is! Map) return const AnilistCategoryStats();
    int count(Object? v) => (v as num?)?.toInt() ?? 0;
    final amountKey = manga ? 'chaptersRead' : 'minutesWatched';
    final counts = [0, 0, 0, 0, 0];
    final amounts = [0, 0, 0, 0, 0];
    for (final s in (raw['statuses'] as List? ?? const [])) {
      if (s is! Map) continue;
      final slot = switch (s['status']) {
        'CURRENT' || 'REPEATING' => 0,
        'COMPLETED' => 1,
        'PAUSED' => 2,
        'DROPPED' => 3,
        'PLANNING' => 4,
        _ => -1,
      };
      if (slot < 0) continue;
      counts[slot] += count(s['count']);
      amounts[slot] += count(s[amountKey]);
    }
    final mean = (raw['meanScore'] as num?)?.toDouble() ?? 0;
    final minutes = count(raw['minutesWatched']);
    final scores = <int, int>{};
    final rawScores = <int, int>{};
    for (final s in (raw['scores'] as List? ?? const [])) {
      if (s is! Map) continue;
      final score = count(s['score']);
      if (score > 0) rawScores[score] = (rawScores[score] ?? 0) + count(s['count']);
      // AniList buckets 0-100 scores by tens (10, 20…100); 0 = unscored.
      final bucket = (score / 10).round().clamp(0, 10).toInt();
      if (bucket == 0) continue;
      scores[bucket] = (scores[bucket] ?? 0) + count(s['count']);
    }
    List<AnilistStatCount> buckets(String key, String label) => [
          for (final e in (raw[key] as List? ?? const []))
            if (e is Map && e[label] != null && '${e[label]}'.isNotEmpty)
              AnilistStatCount('${e[label]}', count(e['count']),
                  mean: ((e['meanScore'] as num?)?.toDouble() ?? 0) / 10, amount: count(e[amountKey])),
        ];
    int byLabel(AnilistStatCount a, AnilistStatCount b) => a.label.compareTo(b.label);
    return AnilistCategoryStats(
      list: AnilistListStats(
        meanScore: mean > 0 ? mean / 10 : null,
        totalEntries: count(raw['count']),
        days: manga ? null : minutes / 1440,
        progress: count(manga ? raw['chaptersRead'] : raw['episodesWatched']),
        volumes: manga ? count(raw['volumesRead']) : 0,
        current: counts[0],
        completed: counts[1],
        onHold: counts[2],
        dropped: counts[3],
        planned: counts[4],
      ),
      standardDeviation: ((raw['standardDeviation'] as num?)?.toDouble() ?? 0) / 10,
      statusAmounts: List.unmodifiable(amounts),
      genres: buckets('genres', 'genre'),
      formats: buckets('formats', 'format'),
      lengths: _sortedLengths(buckets('lengths', 'length')),
      releaseYears: buckets('releaseYears', 'releaseYear')..sort(byLabel),
      startYears: buckets('startYears', 'startYear')..sort(byLabel),
      countries: buckets('countries', 'country')..sort((a, b) => b.count.compareTo(a.count)),
      scores: scores,
      rawScores: rawScores,
    );
  }

  /// AniList's length buckets (`1`, `2-6`, `7-16`, `17-28`, `29-55`, `56-100`, `101+`, or for
  /// manga `1-10`… ) in their numeric order.
  static List<AnilistStatCount> _sortedLengths(List<AnilistStatCount> lengths) {
    int start(String label) => int.tryParse(RegExp(r'\d+').stringMatch(label) ?? '') ?? 1 << 30;
    return lengths..sort((a, b) => start(a.label).compareTo(start(b.label)));
  }

  static AnilistFavorites _favorites(Object? raw) {
    if (raw is! Map) return const AnilistFavorites();
    List<AnilistFavorite> read(String key, String path, {bool media = false, bool studio = false}) {
      final block = raw[key];
      final nodes = block is Map ? block['nodes'] : null;
      if (nodes is! List) return const [];
      return [
        for (final n in nodes)
          if (n is Map && n['id'] is num)
            AnilistFavorite(
              id: (n['id'] as num).toInt(),
              malId: media ? ((n['idMal'] as num?)?.toInt()) : null,
              title: studio
                  ? (n['name'] as String? ?? '')
                  : media
                      ? ((n['title'] as Map?)?['userPreferred'] as String? ?? '')
                      : ((n['name'] as Map?)?['userPreferred'] as String? ?? ''),
              imageUrl: ((media ? n['coverImage'] : n['image']) as Map?)?['large'] as String?,
              url: 'https://anilist.co/$path/${(n['id'] as num).toInt()}',
            ),
      ];
    }

    return AnilistFavorites(
      anime: read('anime', 'anime', media: true),
      manga: read('manga', 'manga', media: true),
      characters: read('characters', 'character'),
      staff: read('staff', 'staff'),
      studios: read('studios', 'studio', studio: true),
    );
  }
}
