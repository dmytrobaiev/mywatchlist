import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_cdn.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_store.dart';
import 'package:mywatchlist/user/base_user.dart' show AuthStatus;
import 'package:mywatchlist/user/user_simkl_v2.dart';

export 'package:mywatchlist/services/api/SimKl/simkl_cdn.dart' show SimklTrendingWindow;
export 'package:mywatchlist/services/api/SimKl/simkl_kind.dart' show SimklKind;

/// Anime format filter of the Simkl catalogue calls (`type` of best, premieres and genres).
enum SimklFormat {
  all('all'),
  tv('tv'),
  movies('movies'),
  ovas('ovas'),
  onas('onas');

  const SimklFormat(this.api);
  final String api;
}

/// Bucket of `GET /anime/best/{filter}`.
enum SimklBest { all, year, month, voted, watched }

/// Order of `GET /anime/genres/...`.
enum SimklGenreSort {
  popularMonth('popular-this-month'),
  popularAll('popular-all-time'),
  rank('rank'),
  releaseDate('release-date'),
  voted('voted');

  const SimklGenreSort(this.api);
  final String api;
}

/// The genre slugs of each catalogue (checked against the API on 2026-11-21), `all` first.
List<String> simklGenresOf(SimklKind kind) => switch (kind) {
      SimklKind.anime => simklGenres,
      SimklKind.tv => simklTvGenres,
      SimklKind.movie => simklMovieGenres,
    };

const List<String> simklTvGenres = [
  'all', 'action', 'adventure', 'animation', 'awards-show', 'children', 'comedy', 'crime',
  'documentary', 'drama', 'family', 'fantasy', 'food', 'game-show', 'history', 'home-and-garden',
  'horror', 'indie', 'martial-arts', 'mini-series', 'musical', 'mystery', 'news', 'podcast',
  'reality', 'romance', 'science-fiction', 'soap', 'sport', 'suspense', 'talk-show', 'thriller',
  'travel', 'video-game-play', 'war', 'western',
];

const List<String> simklMovieGenres = [
  'all', 'action', 'adventure', 'animation', 'comedy', 'crime', 'documentary', 'drama', 'erotica',
  'family', 'fantasy', 'history', 'horror', 'music', 'mystery', 'romance', 'science-fiction',
  'thriller', 'tv-movie', 'war', 'western',
];

/// The genre slugs `GET /anime/genres/{genre}/...` accepts (https://api.simkl.org), `all` first.
const List<String> simklGenres = [
  'all', 'action', 'adventure', 'comedy', 'drama', 'ecchi', 'educational', 'fantasy', 'gag-humor',
  'gore', 'harem', 'historical', 'horror', 'idol', 'isekai', 'josei', 'kids', 'magic',
  'martial-arts', 'mecha', 'military', 'music', 'mystery', 'mythology', 'parody', 'psychological',
  'racing', 'reincarnation', 'romance', 'samurai', 'school', 'sci-fi', 'seinen', 'shoujo',
  'shoujo-ai', 'shounen', 'shounen-ai', 'slice-of-life', 'space', 'sports', 'strategy-game',
  'super-power', 'supernatural', 'thriller', 'vampire', 'yaoi', 'yuri',
];

/// One page of a paged Simkl list.
class SimklPage {
  final List<SimklMedia> items;
  final bool hasMore;

  const SimklPage(this.items, {required this.hasMore});
}

/// One title of a Simkl search answer, with what the search filters read beside [media].
@immutable
class SimklSearchHit {
  final SimklMedia media;

  /// Anime format (`tv`, `movie`, `ova`, `ona`, `special`, `music`), null for shows and movies.
  final String? format;

  /// `airing`, `ended` or `tba` (not announced yet).
  final String? status;
  final int? episodes;

  const SimklSearchHit(this.media, {this.format, this.status, this.episodes});

  /// A feed item (genre browse, best...) as a hit: its format is `anime_type`.
  factory SimklSearchHit.ofMedia(SimklMedia media) => SimklSearchHit(
        media,
        format: media.kind == SimklKind.anime ? media.animeType?.toLowerCase() : null,
        episodes: media.totalEpisodes,
      );

  static List<SimklSearchHit> listFrom(Object? data, SimklKind kind) {
    if (data is! List) return const [];
    final seen = <int>{};
    final hits = <SimklSearchHit>[];
    for (final raw in data) {
      final media = SimklMedia.fromJson(raw, kind);
      if (media == null || !seen.add(media.simklId) || raw is! Map) continue;
      final type = raw['anime_type'] ?? (media.kind == SimklKind.anime ? raw['type'] : null);
      final eps = raw['ep_count'] ?? raw['total_episodes'];
      hits.add(SimklSearchHit(
        media,
        format: type is String && type.isNotEmpty ? type.toLowerCase() : null,
        status: raw['status'] is String ? raw['status'] as String : null,
        episodes: eps is num ? eps.toInt() : int.tryParse('${eps ?? ''}'),
      ));
    }
    return hits;
  }
}

/// One page of search hits.
class SimklSearchResults {
  final List<SimklSearchHit> hits;
  final bool hasMore;

  const SimklSearchResults(this.hits, {required this.hasMore});
}

/// Public Simkl catalogue (no session needed).
///
/// - Trending and the airing calendar come from the free CDN files ([SimklCdn]: no quota, no
///   token, they keep working under AUTH V2); when the CDN cannot be reached the API's own
///   `/anime/trending` and `/anime/airing` answer instead.
/// - New premieres, coming soon, best anime, genre browse and search use the API. Under AUTH V2
///   these answer `401 user_token_required` without a user token, so they carry the Simkl
///   session's token when one exists; without a session (or when it is refused) they go out with
///   the client id only, which AUTH V1 still accepts.
class SimklDiscoverService {
  SimklDiscoverService({SimklClient? client, SimklCdn? cdn, bool Function()? signedIn})
      : _client = client ?? SimklClient.instance,
        _cdn = cdn,
        _signedIn = signedIn ?? _hasSession;

  static SimklDiscoverService instance = SimklDiscoverService();

  /// Most items a page of `premieres` and `genres` holds (Simkl's cap).
  static const int pageSize = 60;

  /// Last page Simkl serves for genres (higher pages are clamped).
  static const int maxPage = 20;

  final SimklClient _client;
  final SimklCdn? _cdn;
  final bool Function() _signedIn;

  static bool _hasSession() => UserSimklV2.instance.status == AuthStatus.AUTHENTICATED;

  /// GET of a catalogue path: with the user token when a session exists, else anonymous.
  Future<dynamic> _get(String path, {Map<String, String>? query}) async {
    if (_signedIn()) {
      try {
        return await _client.getAuth(path, query: query);
      } on SimklSessionExpired {
        // Dead or refused session: the anonymous call still works under AUTH V1.
      }
    }
    return _client.getPublic(path, query: query);
  }

  SimklCdn get cdn => _cdn ?? SimklCdn.instance;

  /// How long a saved chart (premieres, coming soon, best) is read again instead of asked: the
  /// home rows' age.
  static const Duration chartsSavedFor = Duration(minutes: 30);

  /// [_get] through the app's database ([SimklStore]): the answer saved for [path] and [query]
  /// when younger than [chartsSavedFor], else asked and saved. After a pull to refresh of the
  /// feeds ([SimklCdn.invalidate]) the saved answers are not read again this run.
  Future<dynamic> _getSaved(String path, {required Map<String, String> query}) async {
    final key = '${SimklStore.prefix}discover:$path?${Uri(queryParameters: query).query}';
    if (!cdn.refreshed) {
      final saved = await SimklStore.readJson(key, maxAge: chartsSavedFor);
      if (saved != null) return saved;
    }
    final data = await _get(path, query: query);
    if (data != null) unawaited(SimklStore.writeJson(key, data, maxAge: chartsSavedFor));
    return data;
  }

  /// Trending titles of [kind] in [window] (CDN), the API's trending list when the CDN fails.
  Future<List<SimklMedia>> trending({
    SimklTrendingWindow window = SimklTrendingWindow.today,
    SimklKind kind = SimklKind.anime,
    int limit = 100,
  }) async {
    List<SimklMedia> items;
    try {
      items = await cdn.trending(window, kind: kind);
    } catch (_) {
      items = SimklMedia.listFrom(await _get('/${kind.api}/trending', query: {'extended': 'overview'}), kind);
    }
    return _take(items, limit);
  }

  /// The episodes (movies: the releases) of [kind] on the local day of [date] (today by
  /// default), by air time: the CDN calendar, the API's `/{tv|anime}/airing` when the CDN fails.
  Future<List<SimklMedia>> airingToday({DateTime? date, SimklKind kind = SimklKind.anime, int limit = 40}) async {
    final day = date ?? DateTime.now();
    try {
      return _take(await cdn.airingOn(day, kind: kind), limit);
    } catch (_) {
      if (kind == SimklKind.movie) rethrow; // the API has no movie airing list
      final text = '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-'
          '${day.day.toString().padLeft(2, '0')}';
      final data = await _get('/${kind.api}/airing', query: {'date': text, 'sort': 'time'});
      return _take(SimklMedia.listFrom(data, kind), limit);
    }
  }

  /// The whole CDN calendar of [kind] (rolling 33 days), by air time.
  Future<List<SimklMedia>> calendar({SimklKind kind = SimklKind.anime}) => cdn.calendar(kind: kind);

  /// `GET /{tv|anime}/premieres/new`: the latest premieres (Simkl has none for movies).
  Future<List<SimklMedia>> premieres({
    SimklFormat format = SimklFormat.all,
    SimklKind kind = SimklKind.anime,
    int limit = pageSize,
  }) =>
      _premieres('new', format, kind, limit);

  /// `GET /{tv|anime}/premieres/soon`: the upcoming titles, soonest first.
  Future<List<SimklMedia>> comingSoon({
    SimklFormat format = SimklFormat.all,
    SimklKind kind = SimklKind.anime,
    int limit = pageSize,
  }) =>
      _premieres('soon', format, kind, limit);

  Future<List<SimklMedia>> _premieres(String which, SimklFormat format, SimklKind kind, int limit) async {
    final data = await _getSaved('/${kind.api}/premieres/$which', query: {
      'type': kind == SimklKind.anime ? format.api : 'all',
      'limit': '${limit.clamp(1, pageSize)}',
    });
    return _take(SimklMedia.listFrom(data, kind), limit);
  }

  /// `GET /{tv|anime}/best/{filter}`: the best rated titles of the bucket (Simkl answers `null`
  /// when the format leaves nothing; it has no such list for movies).
  Future<List<SimklMedia>> best({
    SimklBest filter = SimklBest.all,
    SimklFormat format = SimklFormat.all,
    SimklKind kind = SimklKind.anime,
  }) async {
    final data = await _getSaved('/${kind.api}/best/${filter.name}', query: {
      'type': kind == SimklKind.anime ? format.api : 'all',
    });
    return SimklMedia.listFrom(data, kind);
  }

  /// One page of the genre browse:
  /// - anime `GET /anime/genres/{genre}/{type}/all/all/{sort}`;
  /// - shows `GET /tv/genres/{genre}/all-types/all-countries/all-networks/all-years/{sort}`;
  /// - movies `GET /movies/genres/{genre}/all-types/all-countries/all-years/{sort}`.
  ///
  /// [year] is `all`, `this-year`, a year (`2019`) or a decade (`2010s`); [tvType], [country]
  /// and [network] narrow the shows (checked against the API on 2026-12-31: Simkl ignores them
  /// for movies, so movies only take the genre, the year and the order).
  Future<SimklPage> byGenre({
    String genre = 'all',
    SimklFormat format = SimklFormat.all,
    SimklGenreSort sort = SimklGenreSort.popularMonth,
    SimklKind kind = SimklKind.anime,
    String year = 'all',
    String tvType = 'all',
    String country = 'all',
    String network = 'all',
    int page = 1,
  }) async {
    final type = format == SimklFormat.all ? 'all' : format.api;
    final years = year == 'all' ? 'all-years' : year;
    String or(String value, String all) => value == 'all' ? all : value;
    final path = switch (kind) {
      SimklKind.anime => '/anime/genres/$genre/$type/all/$year/${sort.api}',
      SimklKind.tv => '/tv/genres/$genre/${or(tvType, 'all-types')}/${or(country, 'all-countries')}/'
          '${or(network, 'all-networks')}/$years/${sort.api}',
      SimklKind.movie => '/movies/genres/$genre/all-types/all-countries/$years/${sort.api}',
    };
    final data = await _get(path, query: {
      'page': '$page',
      'limit': '$pageSize',
    });
    final items = SimklMedia.listFrom(data, kind);
    return SimklPage(items, hasMore: items.length >= pageSize && page < maxPage);
  }

  /// `GET /search/{tv|anime|movie}`.
  Future<List<SimklMedia>> search(String query, {SimklKind kind = SimklKind.anime, int limit = 30}) async =>
      [for (final hit in (await searchPage(query, kind: kind, limit: limit)).hits) hit.media];

  /// Most results a page of `GET /search/{type}` holds here.
  static const int searchPageSize = 50;

  /// One page of `GET /search/{tv|anime|movie}` ([page] counts from 1), with the fields the
  /// search filters read (format, status, episodes).
  Future<SimklSearchResults> searchPage(
    String query, {
    SimklKind kind = SimklKind.anime,
    int page = 1,
    int limit = searchPageSize,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const SimklSearchResults([], hasMore: false);
    final data = await _get('/search/${kind.searchKey}', query: {
      'q': q,
      'page': '$page',
      'limit': '$limit',
      'extended': 'full',
    });
    final hits = SimklSearchHit.listFrom(data, kind);
    return SimklSearchResults(hits, hasMore: data is List && data.length >= limit);
  }

  /// The MyAnimeList id of a Simkl title (`GET /anime/{id}`), null when Simkl has none.
  Future<int?> malIdOf(int simklId) async {
    final data = await _get('/anime/$simklId');
    final ids = data is Map ? data['ids'] : null;
    final mal = ids is Map ? ids['mal'] : null;
    return mal is num ? mal.toInt() : int.tryParse('$mal');
  }

  static List<SimklMedia> _take(List<SimklMedia> list, int limit) =>
      list.length > limit ? list.sublist(0, limit) : list;
}
