import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mwl_api/handlers/environment.dart';
import 'package:mwl_commons/mwl_commons.dart' hide Constants, ContentType;

import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/services/api/MAL/mal_connect.dart';

/// Singleton API gateway for MyWatchList.
///
/// Manages remote server config, preferred server selection, and routes
/// requests either in-process (via [MalConnect] + [HandlerCore]) or to
/// a remote backend.
class MwlApi {
  static final MwlApi i = MwlApi._();

  late Future<Servers?> _configFuture;
  late Future<String> _preferredServer;

  Servers? _config;

  MwlApi._() {
    // Initialize the backend environment with MAL credentials.
    Environment.i.initFromValues(malClientId: Constants.malclientId);

    _configFuture = _loadConfig();
    _preferredServer = _getPreferredServer();
  }

  // ---------------------------------------------------------------------------
  // Config loading
  // ---------------------------------------------------------------------------

  Future<Servers?> _loadConfig() async {
    try {
      final configUrl = Constants.appConfigUrl;
      if (configUrl.isEmpty) return null;

      final variant = Constants.buildVariant;
      final url = buildEndpointUrl(configUrl, '$variant/serverConfigV1.json');
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        _config = Servers.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
        return _config;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('MwlApi: config load error: $e');
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Server selection
  // ---------------------------------------------------------------------------

  static const String _fallbackServer = 'http://0.0.0.0:8080/';

  /// Default timeout for [httpGet] requests.
  static const Duration defaultTimeout = Duration(seconds: 15);

  /// Ensures a base server URL ends with a single trailing slash.
  @visibleForTesting
  static String normalizeServerUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return _fallbackServer;
    final withoutTrailing = trimmed.replaceFirst(RegExp(r'/+$'), '');
    return '$withoutTrailing/';
  }

  /// Joins [server] and [endpoint] with exactly one `/` between them.
  @visibleForTesting
  static String buildEndpointUrl(String server, String endpoint) {
    final base = normalizeServerUrl(server);
    final path = endpoint.replaceFirst(RegExp(r'^/+'), '');
    return '$base$path';
  }

  /// Picks a server URL from [config] without mutating [Servers.preferredServers].
  @visibleForTesting
  static String selectPreferredServer(Servers? config) {
    if (config == null) return _fallbackServer;

    final servers = config.preferredServers;
    if (servers == null || servers.isEmpty) return _fallbackServer;

    final strategy = config.strategy ?? 'load';
    final String? chosen;

    switch (strategy) {
      case 'random':
        final copy = List.of(servers)..shuffle();
        chosen = copy.first.url;

      case 'max_load_random':
        final maxLoad = config.maxLoad ?? 100;
        final eligible =
            servers.where((s) => (s.load ?? 0) < maxLoad).toList();
        if (eligible.isEmpty) return _fallbackServer;
        eligible.shuffle();
        chosen = eligible.first.url;

      case 'load':
      default:
        final copy = List.of(servers)
          ..sort((a, b) => (a.load ?? 0).compareTo(b.load ?? 0));
        chosen = copy.first.url;
    }

    if (chosen == null || chosen.trim().isEmpty) return _fallbackServer;
    return normalizeServerUrl(chosen);
  }

  /// Whether the backend runs inside the app: it then reads MAL from this phone, like the
  /// app's own scrapers, so asking both at once fetches the same page twice.
  Future<bool> get runsOnDevice async =>
      MalConnect.isLocalBackend(await _preferredServer);

  Future<String> _getPreferredServer() async {
    try {
      final config = await _configFuture;
      return selectPreferredServer(config);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('MwlApi: server selection error: $e');
      }
    }
    return _fallbackServer;
  }

  // ---------------------------------------------------------------------------
  // HTTP helpers
  // ---------------------------------------------------------------------------

  /// GET request routed through the preferred backend server.
  Future<dynamic> httpGet(
    String endpoint, {
    bool fromCache = true,
    int ttlHours = 1,
    Duration timeout = defaultTimeout,
  }) async {
    final server = await _preferredServer;
    final separator = endpoint.contains('?') ? '&' : '?';
    final url =
        '${buildEndpointUrl(server, endpoint)}${separator}fromCache=$fromCache&ttlHours=$ttlHours';

    final response = await MalConnect.retryGet(url, {}).timeout(timeout);
    if (response.statusCode == 200 && response.body.isNotEmpty) {
      return decodeJson(response.body);
    }
    return null;
  }

  /// Bodies above this size are decoded on a background isolate.
  static const int isolateDecodeThreshold = 32 * 1024;

  /// Decode a JSON body, off the UI isolate when it is large
  /// (`compute` runs inline on web).
  static Future<dynamic> decodeJson(String body) {
    if (body.length < isolateDecodeThreshold) {
      return Future.value(jsonDecode(body));
    }
    return compute(jsonDecode, body);
  }

  /// `data` field of a backend envelope.
  Future<dynamic> _getData(String endpoint, {bool fromCache = true}) async {
    final result = await httpGet(endpoint, fromCache: fromCache);
    return result is Map ? result['data'] : null;
  }

  static List<T> _listOf<T>(
    dynamic data,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (data is! List) return <T>[];
    return data
        .whereType<Map>()
        .map((e) => fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  static Map<String, dynamic>? _mapOf(dynamic data) =>
      data is Map ? Map<String, dynamic>.from(data) : null;

  // ---------------------------------------------------------------------------
  // Content endpoints (Dart backend)
  // ---------------------------------------------------------------------------

  /// Fetch anime/manga detail (MAL API v2 + HTML scraping).
  Future<Map<String, dynamic>?> getContent(
    String category,
    int id, {
    bool fromCache = true,
    int ttlHours = 1,
  }) async {
    final result = await httpGet(
      '${Uri.encodeComponent(category)}/$id',
      fromCache: fromCache,
      ttlHours: ttlHours,
    );
    return result as Map<String, dynamic>?;
  }

  /// Fetch only the HTML-scraped portion of content.
  Future<Map<String, dynamic>?> getContentHtml(
    String category,
    int id, {
    bool fromCache = true,
  }) async {
    final result = await httpGet(
      '${Uri.encodeComponent(category)}/$id?htmlOnly=true',
      fromCache: fromCache,
    );
    return result as Map<String, dynamic>?;
  }

  /// Fetch news articles.
  Future<Map<String, dynamic>?> getNews({
    int page = 1,
    String? tag,
    String? query,
    bool fromCache = true,
  }) async {
    final params = <String, dynamic>{
      'page': page,
      if (tag != null) 'tag': tag,
      if (query != null) 'query': query,
    };
    final qs = _buildQuery(params);
    final result = await httpGet('news?$qs', fromCache: fromCache);
    return result as Map<String, dynamic>?;
  }

  /// Fetch featured articles.
  Future<Map<String, dynamic>?> getFeatured({
    int page = 1,
    String? tag,
    String? query,
    bool fromCache = true,
  }) async {
    final params = <String, dynamic>{
      'page': page,
      if (tag != null) 'tag': tag,
      if (query != null) 'query': query,
    };
    final qs = _buildQuery(params);
    final result = await httpGet('featured?$qs', fromCache: fromCache);
    return result as Map<String, dynamic>?;
  }

  /// Fetch reviews (raw envelope; `data` is a list of [ReviewHtml] JSON).
  /// Prefer the typed [getReviewList].
  Future<Map<String, dynamic>?> getReviews({
    int? id,
    String category = 'anime',
    int page = 1,
    String? sort,
    String? filterCheck,
    String? preliminary,
    String? spoiler,
    bool fromCache = true,
  }) async {
    final params = <String, dynamic>{
      'category': category,
      'page': page,
      if (id != null) 'id': id,
      if (sort != null && sort.isNotEmpty) 'sort': sort,
      if (filterCheck != null && filterCheck.isNotEmpty) 'filter_check': filterCheck,
      if (preliminary != null && preliminary.isNotEmpty) 'preliminary': preliminary,
      if (spoiler != null && spoiler.isNotEmpty) 'spoiler': spoiler,
    };
    final qs = _buildQuery(params);
    final result = await httpGet('reviews?$qs', fromCache: fromCache);
    return result as Map<String, dynamic>?;
  }

  /// Fetch character info.
  Future<Map<String, dynamic>?> getCharacterInfo(
    int id, {
    bool fromCache = true,
  }) async {
    final result = await httpGet('character/$id', fromCache: fromCache);
    return result as Map<String, dynamic>?;
  }

  /// Fetch people/seiyuu info.
  Future<Map<String, dynamic>?> getPeopleInfo(
    int id, {
    bool fromCache = true,
  }) async {
    final result = await httpGet('people/$id', fromCache: fromCache);
    return result as Map<String, dynamic>?;
  }

  /// Fetch genres.
  Future<Map<String, dynamic>?> getGenres({
    String category = 'anime',
    bool fromCache = true,
  }) async {
    final result = await httpGet(
      'genres?${_buildQuery({'category': category})}',
      fromCache: fromCache,
    );
    return result as Map<String, dynamic>?;
  }

  /// Fetch user about/bio (raw envelope; `data` is [UserAboutHtml] JSON).
  /// Prefer the typed [getUserAboutHtml].
  Future<Map<String, dynamic>?> getUserAbout(
    String username, {
    bool fromCache = true,
  }) async {
    final result = await httpGet(
      'users/about?username=${Uri.encodeQueryComponent(username)}',
      fromCache: fromCache,
    );
    return result as Map<String, dynamic>?;
  }

  /// Longest wait for one profile-tab route. The backend retries on its own, so without a
  /// bound a dead Jikan keeps the caller waiting for minutes.
  static const Duration profileTabTimeout = Duration(seconds: 12);

  /// Fetch user friends (Jikan behind the backend). Fails with a `TimeoutException` after
  /// [timeout].
  Future<Map<String, dynamic>?> getUserFriends(
    String username, {
    int page = 1,
    bool fromCache = true,
    Duration timeout = profileTabTimeout,
  }) async {
    final result = await httpGet(
      'users/friends?username=${Uri.encodeQueryComponent(username)}&page=$page',
      fromCache: fromCache,
      timeout: timeout,
    ).timeout(timeout);
    return result as Map<String, dynamic>?;
  }

  /// Fetch user history (MAL page parsed by the backend). Fails with a `TimeoutException`
  /// after [timeout].
  Future<Map<String, dynamic>?> getUserHistory(
    String username, {
    String type = 'anime',
    bool fromCache = true,
    Duration timeout = profileTabTimeout,
  }) async {
    final result = await httpGet(
      'users/history?username=${Uri.encodeQueryComponent(username)}&type=${Uri.encodeQueryComponent(type)}',
      fromCache: fromCache,
      timeout: timeout,
    ).timeout(timeout);
    return result as Map<String, dynamic>?;
  }

  /// Fetch the clubs of a user (MAL page parsed by the backend); `data` is
  /// `{clubs: [{id, name}]}`. Fails with a `TimeoutException` after [timeout].
  Future<Map<String, dynamic>?> getUserClubs(
    String username, {
    bool fromCache = true,
    Duration timeout = profileTabTimeout,
  }) async {
    final result = await httpGet(
      'users/clubs?username=${Uri.encodeQueryComponent(username)}',
      fromCache: fromCache,
      timeout: timeout,
    ).timeout(timeout);
    return result as Map<String, dynamic>?;
  }

  /// Fetch clubs.
  Future<Map<String, dynamic>?> getClubs({
    String? query,
    int page = 1,
    bool fromCache = true,
  }) async {
    final params = <String, dynamic>{
      'page': page,
      if (query != null) 'q': query,
    };
    final qs = _buildQuery(params);
    final result = await httpGet('clubs?$qs', fromCache: fromCache);
    return result as Map<String, dynamic>?;
  }

  /// Fetch anime schedules from Jikan (raw envelope).
  ///
  /// The backend's default source is now LiveChart: use
  /// [getLiveChartSchedule] for DailyAL's episode countdowns.
  Future<Map<String, dynamic>?> getSchedules({
    String? season,
    int? year,
    String type = 'all',
    bool fromCache = true,
  }) async {
    final params = <String, dynamic>{
      'source': 'jikan',
      'type': type,
      if (season != null) 'season': season,
      if (year != null) 'year': year,
    };
    final qs = _buildQuery(params);
    final result = await httpGet('schedules?$qs', fromCache: fromCache);
    return result as Map<String, dynamic>?;
  }

  /// Fetch interest stacks.
  Future<Map<String, dynamic>?> getInterestStacks({
    required String stackType,
    String? query,
    int page = 1,
    bool fromCache = true,
  }) async {
    final params = <String, dynamic>{
      'page': page,
      if (query != null) 'q': query,
    };
    final qs = _buildQuery(params);
    final result = await httpGet(
      'stacks/${Uri.encodeComponent(stackType)}?$qs',
      fromCache: fromCache,
    );
    return result as Map<String, dynamic>?;
  }

  /// How long the explore-page feeds wait before giving up.
  static const Duration feedTimeout = Duration(seconds: 15);

  /// MAL's global recommendations feed (`recommendations.php?s=recentrecs`), newest first,
  /// 100 per page: [category] `anime` or `manga`, [offset] 0, 100, 200…
  /// Null when MAL or the backend does not answer within [feedTimeout]; an empty list is a
  /// page without recommendations.
  Future<List<GlobalRecommendationHtml>?> getGlobalRecommendations({
    String category = 'anime',
    int offset = 0,
    bool fromCache = true,
    Duration timeout = feedTimeout,
  }) async {
    try {
      final data = await _getData(
        'recommendations/recent?category=${Uri.encodeQueryComponent(category)}&show=$offset',
        fromCache: fromCache,
      ).timeout(timeout);
      if (data is! List) return null;
      return _listOf(data, GlobalRecommendationHtml.fromJson);
    } catch (_) {
      return null;
    }
  }

  /// One page of MAL's interest stacks listing (`stacks/search?type=`): [stackType] is
  /// `anime`, `manga`, `myanimelist` or `challenges`; [query] searches by name. Null when
  /// MAL or the backend does not answer within [feedTimeout]; an empty list is an empty page.
  Future<List<InterestStack>?> getInterestStackList({
    String stackType = 'anime',
    String? query,
    int page = 1,
    bool fromCache = true,
    Duration timeout = feedTimeout,
  }) async {
    try {
      final result = await getInterestStacks(
        stackType: stackType,
        query: query,
        page: page,
        fromCache: fromCache,
      ).timeout(timeout);
      final data = result?['data'];
      if (data is! List) return null;
      return _listOf(data, InterestStack.fromJson);
    } catch (_) {
      return null;
    }
  }

  /// Fetch interest stack detail.
  Future<Map<String, dynamic>?> getInterestStackDetail(int id, {bool fromCache = true}) async {
    final result = await httpGet('stacks/detail?id=$id', fromCache: fromCache);
    return (result as Map<String, dynamic>?)?['data'] as Map<String, dynamic>?;
  }

  /// Fetch interest stacks for a specific anime/manga.
  Future<List<InterestStack>> getInterestStacksForContent({
    required String category,
    required int categoryId,
    int page = 1,
    bool fromCache = true,
  }) async {
    final params = <String, dynamic>{
      'category': category,
      'categoryId': categoryId,
      'page': page,
    };
    final qs = _buildQuery(params);
    final result = await httpGet('stacks/content?$qs', fromCache: fromCache);
    final data = (result as Map<String, dynamic>?)?['data'];
    if (data is List) {
      return data
          .map((e) => InterestStack.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    return [];
  }

  // ---------------------------------------------------------------------------
  // Typed convenience methods (unwrap handler_core envelope)
  // ---------------------------------------------------------------------------

  /// Fetch anime/manga detailed HTML data (parsed).
  Future<Map<String, dynamic>?> getAnimeDetailedHtml(
    String category,
    int id, {
    bool fromCache = true,
  }) async {
    final result = await getContentHtml(category, id, fromCache: fromCache);
    return result?['html'] as Map<String, dynamic>?;
  }

  /// Search MAL users.
  Future<MalUserSearchResult?> searchUsers(
    String query, {
    int offset = 0,
    bool fromCache = true,
  }) async {
    final params = <String, dynamic>{
      'q': query,
      'offset': offset,
    };
    final qs = _buildQuery(params);
    final result = await httpGet('users/search?$qs', fromCache: fromCache);
    final data = (result as Map<String, dynamic>?)?['data'];
    if (data is Map<String, dynamic>) {
      return MalUserSearchResult.fromJson(data);
    }
    return null;
  }

  /// Search news articles (typed).
  Future<AnimeNewsOrFeaturedResult?> searchNews(
    String query, {
    String? tag,
    int page = 1,
    bool fromCache = true,
  }) async {
    final result =
        await getNews(query: query, tag: tag, page: page, fromCache: fromCache);
    final data = result?['data'];
    if (data is Map<String, dynamic>) {
      return AnimeNewsOrFeaturedResult.fromJson(data);
    }
    return null;
  }

  /// Search featured articles (typed).
  Future<AnimeNewsOrFeaturedResult?> searchFeatured(
    String query, {
    String? tag,
    int page = 1,
    bool fromCache = true,
  }) async {
    final result = await getFeatured(
        query: query, tag: tag, page: page, fromCache: fromCache);
    final data = result?['data'];
    if (data is Map<String, dynamic>) {
      return AnimeNewsOrFeaturedResult.fromJson(data);
    }
    return null;
  }

  /// Search clubs (typed).
  Future<Map<String, dynamic>?> searchClubs(
    String query, {
    int page = 1,
    bool fromCache = true,
  }) async {
    final result =
        await getClubs(query: query, page: page, fromCache: fromCache);
    return result?['data'] as Map<String, dynamic>?;
  }

  /// Search interest stacks (typed).
  Future<List<Map<String, dynamic>>> searchInterestStacks(
    String query, {
    String? type,
    int page = 1,
    bool fromCache = true,
  }) async {
    final result = await getInterestStacks(
      stackType: type ?? 'anime',
      query: query,
      page: page,
      fromCache: fromCache,
    );
    final data = result?['data'];
    if (data is List) return data.cast<Map<String, dynamic>>();
    return [];
  }

  /// Get featured articles for a specific content (anime/manga).
  ///
  /// Pass [name] (the anime/manga title) to get the full featured page
  /// from MAL (canonical URL with slug).
  Future<Map<String, dynamic>?> getContentFeaturedArticles(
    int id,
    String category, {
    String? name,
    bool fromCache = true,
  }) async {
    final params = <String, dynamic>{
      'id': id,
      'category': category,
      if (name != null) 'name': name,
    };
    final qs = _buildQuery(params);
    final result = await httpGet(
      'content/featured?$qs',
      fromCache: fromCache,
    );
    return (result as Map<String, dynamic>?)?['data'] as Map<String, dynamic>?;
  }

  /// Fetch full recommendation data (with user comments) for a specific content.
  Future<List<Map<String, dynamic>>> getRecommendationData({
    required int id,
    required String category,
    bool fromCache = true,
  }) async {
    final result = await httpGet(
      'recommendations?id=$id&category=${Uri.encodeQueryComponent(category)}',
      fromCache: fromCache,
    );
    final data = (result as Map<String, dynamic>?)?['data'];
    if (data is List) return data.cast<Map<String, dynamic>>();
    return [];
  }

  // ---------------------------------------------------------------------------
  // DailyAL page routes (typed)
  // ---------------------------------------------------------------------------

  /// Every character (with voice actors) and the staff of an anime or manga
  /// (`category` is `anime` or `manga`). Null when the page failed.
  Future<ContentCharactersHtml?> getContentCharacters(
    int id, {
    String category = 'anime',
    bool fromCache = true,
  }) async {
    final data = _mapOf(await _getData(
      'content/characters?${_buildQuery({'id': id, 'category': category})}',
      fromCache: fromCache,
    ));
    return data == null ? null : ContentCharactersHtml.fromJson(data);
  }

  /// Longest wait for [getContentStats] before it gives up (null).
  static const contentStatsTimeout = Duration(seconds: 15);

  /// Score distribution and status counts of an anime or manga from MAL's
  /// stats page (`category` is `anime` or `manga`), so the score stats
  /// work without Jikan. The page is parsed and the JSON decoded off the UI
  /// isolate. Null when the page failed, the parameters were refused or no
  /// answer came within [contentStatsTimeout]; never throws.
  Future<ContentStatsHtml?> getContentStats(
    int id,
    String category, {
    bool fromCache = true,
  }) =>
      fetchContentStats(
        () => _getData(
          'content/stats?${_buildQuery({'id': id, 'category': category})}',
          fromCache: fromCache,
        ),
      );

  /// [getContentStats] around any [getData] source of the `data` field
  /// (exposed so the timeout and failure paths are tested offline).
  @visibleForTesting
  static Future<ContentStatsHtml?> fetchContentStats(
    Future<dynamic> Function() getData, {
    Duration timeout = contentStatsTimeout,
  }) async {
    try {
      final data = _mapOf(await getData().timeout(timeout));
      if (data == null) return null;
      return ContentStatsHtml.fromJson(data);
    } catch (e) {
      if (kDebugMode) debugPrint('MwlApi: content stats error: $e');
      return null;
    }
  }

  /// Longest wait for [getContentUpdates].
  static const contentUpdatesTimeout = Duration(seconds: 12);

  /// Members' latest list updates of an anime or manga (`category`), page
  /// [page] (75 rows), from the "Recently Updated By" table of MAL's stats
  /// page: the source of the user updates section without Jikan (Tenrai has
  /// no `userupdates`). Throws when the page failed or after [timeout], so a
  /// race can try the other source.
  Future<ContentUpdatesHtml> getContentUpdates(
    int id,
    String category, {
    int page = 1,
    bool fromCache = true,
    Duration timeout = contentUpdatesTimeout,
  }) =>
      fetchContentUpdates(
        () => _getData(
          'content/updates?${_buildQuery({'id': id, 'category': category, 'page': page})}',
          fromCache: fromCache,
        ),
        timeout: timeout,
      );

  /// [getContentUpdates] around any [getData] source of the `data` field
  /// (exposed so the failure paths are tested offline).
  @visibleForTesting
  static Future<ContentUpdatesHtml> fetchContentUpdates(
    Future<dynamic> Function() getData, {
    Duration timeout = contentUpdatesTimeout,
  }) async {
    final data = _mapOf(await getData().timeout(timeout));
    if (data == null) throw StateError('MAL stats page unavailable');
    return ContentUpdatesHtml.fromJson(data);
  }

  /// Full-size picture URLs of a character.
  Future<List<String>> getCharacterPictures(int id,
          {bool fromCache = true}) =>
      _pictures('character/$id/pics', fromCache);

  /// Full-size picture URLs of a person.
  Future<List<String>> getPeoplePictures(int id, {bool fromCache = true}) =>
      _pictures('people/$id/pics', fromCache);

  Future<List<String>> _pictures(String endpoint, bool fromCache) async {
    final data = await _getData(endpoint, fromCache: fromCache);
    return data is List ? data.whereType<String>().toList() : <String>[];
  }

  /// Top characters by favorites, 50 per page (page starts at 1).
  Future<List<RankedPersonHtml>> getTopCharacters({
    int page = 1,
    bool fromCache = true,
  }) async =>
      _listOf(await _getData('characters?page=$page', fromCache: fromCache),
          RankedPersonHtml.fromJson);

  /// Top people by favorites, 50 per page (page starts at 1).
  Future<List<RankedPersonHtml>> getTopPeople({
    int page = 1,
    bool fromCache = true,
  }) async =>
      _listOf(await _getData('people?page=$page', fromCache: fromCache),
          RankedPersonHtml.fromJson);

  /// Longest wait for one MAL search page or company page. The backend retries on its own,
  /// so without a bound a dead network keeps the caller waiting for minutes.
  static const Duration searchPageTimeout = Duration(seconds: 15);

  /// One page (50 rows) of MyAnimeList's own search page, the source that works without
  /// Jikan: [category] `anime`, `manga`, `character` or `person`; [filters] use the search
  /// screen's keys and API values (`type: tv`, `producer: 1966`, `genres_in: [1, 2]`…, see
  /// `MalSearchQuery`); [page] starts at 1. Null when MAL or the backend failed or gave no
  /// answer within [timeout]; never throws. A text of one or two characters answers
  /// `tooShort` without asking MAL.
  Future<MalSearchPageHtml?> searchContentPage({
    required String category,
    String query = '',
    Map<String, Object?> filters = const {},
    int page = 1,
    bool fromCache = true,
    Duration timeout = searchPageTimeout,
  }) =>
      fetchSearchPage(
        () => _getData(
          'search/content?${_buildQuery(searchContentParams(
            category: category,
            query: query,
            filters: filters,
            page: page,
          ))}',
          fromCache: fromCache,
        ),
        timeout: timeout,
      );

  /// The query of the `search/content` route (lists as `1,2,3`, empty values dropped).
  @visibleForTesting
  static Map<String, dynamic> searchContentParams({
    required String category,
    String query = '',
    Map<String, Object?> filters = const {},
    int page = 1,
  }) {
    String? text(Object? value) {
      if (value == null) return null;
      final out = value is Iterable ? value.join(',') : '$value';
      return out.trim().isEmpty ? null : out;
    }

    return {
      'category': category,
      'q': query.trim(),
      'page': page,
      for (final key in MalSearchQuery.filterKeys)
        if (text(filters[key]) case final value?) key: value,
    };
  }

  /// [searchContentPage] around any source of the `data` field (tests run it offline).
  @visibleForTesting
  static Future<MalSearchPageHtml?> fetchSearchPage(
    Future<dynamic> Function() getData, {
    Duration timeout = searchPageTimeout,
  }) async {
    try {
      final data = _mapOf(await getData().timeout(timeout));
      return data == null ? null : MalSearchPageHtml.fromJson(data);
    } catch (e) {
      if (kDebugMode) debugPrint('MwlApi: search page error: $e');
      return null;
    }
  }

  /// One page (50) of MyAnimeList's company directory with logos: every company, most
  /// favorited first, or those matching [query]. [page] starts at 1. Null when MAL or the
  /// backend failed or gave no answer within [timeout]; never throws.
  Future<CompanyPageHtml?> getCompanies({
    String query = '',
    int page = 1,
    bool fromCache = true,
    Duration timeout = searchPageTimeout,
  }) async {
    try {
      final data = _mapOf(await _getData(
        'companies?${_buildQuery({'q': query.trim(), 'page': page})}',
        fromCache: fromCache,
      ).timeout(timeout));
      return data == null ? null : CompanyPageHtml.fromJson(data);
    } catch (e) {
      if (kDebugMode) debugPrint('MwlApi: companies error: $e');
      return null;
    }
  }

  /// Manga magazines: MAL id to name, most entries first.
  Future<Map<int, String>> getMagazines({bool fromCache = true}) =>
      _producers('magazines', fromCache);

  /// Anime studios and producers: MAL id to name, most entries first.
  Future<Map<int, String>> getStudios({bool fromCache = true}) =>
      _producers('studios', fromCache);

  Future<Map<int, String>> _producers(String endpoint, bool fromCache) async {
    final data = await _getData(endpoint, fromCache: fromCache);
    final result = <int, String>{};
    if (data is Map) {
      data.forEach((key, value) {
        final id = int.tryParse('$key');
        if (id != null && value is String) result[id] = value;
      });
    }
    return result;
  }

  /// A club page (information, members, pictures, topics, comments, staff,
  /// relations). Null when the page failed.
  Future<ClubPageHtml?> getClubPage(int id, {bool fromCache = true}) async {
    final data = _mapOf(await _getData('clubs?id=$id', fromCache: fromCache));
    return data == null ? null : ClubPageHtml.fromJson(data);
  }

  /// Club members, 36 per page ([offset] is MAL's `show` offset).
  Future<List<MalUserRef>> getClubMembers(
    int id, {
    int offset = 0,
    bool fromCache = true,
  }) async =>
      _listOf(await _clubViewAll(id, 'members', offset, fromCache),
          MalUserRef.fromJson);

  /// Club forum topics, 50 per page ([offset] is MAL's `show` offset).
  Future<List<ForumTopicHtml>> getClubForumTopics(
    int id, {
    int offset = 0,
    bool fromCache = true,
  }) async =>
      _listOf(await _clubViewAll(id, 'forum', offset, fromCache),
          ForumTopicHtml.fromJson);

  /// Club comments, newest first, 20 per page ([offset] is MAL's `show`
  /// offset).
  Future<List<ClubCommentHtml>> getClubComments(
    int id, {
    int offset = 0,
    bool fromCache = true,
  }) async =>
      _listOf(await _clubViewAll(id, 'comments', offset, fromCache),
          ClubCommentHtml.fromJson);

  Future<dynamic> _clubViewAll(
          int id, String type, int offset, bool fromCache) =>
      _getData(
        'clubs/type?${_buildQuery({'id': id, 'type': type, 'offset': offset})}',
        fromCache: fromCache,
      );

  /// Reviews: of one anime/manga when [id] is given, else MAL's latest reviews of [category].
  Future<List<ReviewHtml>> getReviewList({
    int? id,
    String category = 'anime',
    int page = 1,
    String? sort,
    String? filterCheck,
    String? preliminary,
    String? spoiler,
    bool fromCache = true,
  }) async {
    final result = await getReviews(
      id: id,
      category: category,
      page: page,
      sort: sort,
      filterCheck: filterCheck,
      preliminary: preliminary,
      spoiler: spoiler,
      fromCache: fromCache,
    );
    return _listOf(result?['data'], ReviewHtml.fromJson);
  }

  /// [getReviewList] for a race: throws [MwlApiNoAnswer] when the backend gave
  /// no answer (unreachable, error status) instead of an empty list, so an
  /// empty page always means "no reviews" (#361).
  Future<List<ReviewHtml>> requireReviewList({
    int? id,
    String category = 'anime',
    int page = 1,
    String? sort,
    String? filterCheck,
    String? preliminary,
    String? spoiler,
    bool fromCache = true,
  }) async {
    final result = await getReviews(
      id: id,
      category: category,
      page: page,
      sort: sort,
      filterCheck: filterCheck,
      preliminary: preliminary,
      spoiler: spoiler,
      fromCache: fromCache,
    );
    final data = result?['data'];
    if (data is! List) throw MwlApiNoAnswer('reviews', result == null ? 'no answer' : 'no data');
    return _listOf(data, ReviewHtml.fromJson);
  }

  /// "About me" of a MAL profile. Null when the page failed.
  Future<UserAboutHtml?> getUserAboutHtml(
    String username, {
    bool fromCache = true,
  }) async {
    final result = await getUserAbout(
      username,
      fromCache: fromCache,
    );
    final data = _mapOf(result?['data']);
    return data == null ? null : UserAboutHtml.fromJson(data);
  }

  /// Upcoming episodes of a season from LiveChart.me.
  ///
  /// [season] is `winter`, `spring`, `summer` or `fall`; [season] and
  /// [year] default to the current season; [type] is LiveChart's filter
  /// (`all`, `tv`, `movies`, `ovas`, …).
  Future<List<LiveChartEpisode>> getLiveChartSchedule({
    String? season,
    int? year,
    String type = 'all',
    bool fromCache = true,
  }) async {
    final qs = _buildQuery({'season': season, 'year': year, 'type': type});
    return _listOf(await _getData('schedules?$qs', fromCache: fromCache),
        LiveChartEpisode.fromJson);
  }

  /// Next real episode of each anime of [malIds] that has one, from the backend's
  /// AniList source (`schedules?source=anilist`): the fallback for titles the LiveChart
  /// season does not list. A finished or paused title has no entry.
  Future<List<LiveChartEpisode>> getNextEpisodes(
    Iterable<int> malIds, {
    bool fromCache = true,
  }) async {
    final ids = malIds.toSet().toList()..sort();
    if (ids.isEmpty) return const [];
    return _listOf(
        await _getData('schedules?source=anilist&ids=${ids.join(',')}', fromCache: fromCache),
        LiveChartEpisode.fromJson);
  }

  /// Weekly airing schedule from AnimeSchedule.net (`schedules?source=animeschedule`),
  /// used as an extra fallback when LiveChart and AniList miss a title.
  Future<List<LiveChartEpisode>> getAnimeSchedule({
    bool fromCache = true,
  }) async {
    return _listOf(
        await _getData('schedules?source=animeschedule', fromCache: fromCache),
        LiveChartEpisode.fromJson);
  }

  /// MAL "all" search, grouped by category (every category key present).
  /// Null when the page failed.
  Future<SearchAllResult?> searchAll(
    String query, {
    bool fromCache = true,
  }) async {
    final data = _mapOf(await _getData(
      'search/all?${_buildQuery({'q': query})}',
      fromCache: fromCache,
    ));
    return data == null ? null : SearchAllResult.fromJson(data);
  }

  // ---------------------------------------------------------------------------
  // Rust API endpoints
  // ---------------------------------------------------------------------------

  /// Relation graph of an anime from the Rust API (`/anime/{id}/related`); null when the
  /// API is not configured or does not answer (the app then builds the graph itself).
  Future<Map<String, dynamic>?> getAnimeGraph(int id) async {
    final result = await _apiGet('/anime/$id/related');
    return result is Map<String, dynamic> ? result : null;
  }

  Future<dynamic> _apiGet(String endpoint) async {
    final apiUrl = Constants.apiUrl;
    if (apiUrl.isEmpty) return null;
    try {
      final response = await http.get(
        Uri.parse('$apiUrl$endpoint'),
        headers: {
          'Authorization': 'Bearer ${Constants.apiSecret}',
          'Content-Type': 'application/json',
        },
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200 && response.body.isNotEmpty) {
        return jsonDecode(response.body);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('MwlApi: Rust API error: $e');
    }
    return null;
  }

  /// Get AI-generated review summary from Rust API.
  Future<Map<String, dynamic>?> getReviewsSummary(
    int id,
    String category,
    List<String> reviews,
  ) async {
    final apiUrl = Constants.apiUrl;
    if (apiUrl.isEmpty) return null;

    try {
      final response = await http.post(
        Uri.parse(buildEndpointUrl(apiUrl, 'reviews')),
        headers: {
          'Authorization': 'Bearer ${Constants.apiSecret}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'id': id,
          'category': category,
          'reviews': reviews,
        }),
      ).timeout(const Duration(seconds: 30));

      if (response.statusCode == 200 && response.body.isNotEmpty) {
        return await decodeJson(response.body) as Map<String, dynamic>;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('MwlApi: review summary error: $e');
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Feature flags
  // ---------------------------------------------------------------------------

  /// Check if a feature flag is enabled in the remote config.
  bool isFeatureEnabled(FeatureFlag flag) {
    return _config?.featureFlags?[flag.name] ?? false;
  }

  /// Check if a platform is under maintenance per remote config.
  bool isPlatformUnderMaintenance(PlatformType platform) {
    final maintenances = _config?.platformMaintenances;
    if (maintenances == null) return false;
    return maintenances
            .where((m) => m.platform == platform)
            .firstOrNull
            ?.maintenance ??
        false;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  String _buildQuery(Map<String, dynamic> params) {
    final entries = params.entries.where((e) => e.value != null).map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value.toString())}',
        );
    return entries.join('&');
  }
}

/// The mwl-api backend gave no usable answer to [route] (unreachable, error
/// status, or no `data`).
class MwlApiNoAnswer implements Exception {
  final String route;
  final String reason;
  const MwlApiNoAnswer(this.route, this.reason);

  @override
  String toString() => 'MwlApiNoAnswer($route): $reason';
}
