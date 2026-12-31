import 'dart:async';
import 'dart:convert';

import 'package:mwl_commons/mwl_commons.dart';
import 'package:shelf/shelf.dart';

import '../cache/cache_manager.dart';
import '../client/http_connect.dart';
import '../services/anilist_airing.dart';
import '../services/animeschedule_client.dart';
import '../services/helpers.dart';
import 'environment.dart';

/// Core request router for the MWL backend.
///
/// Routes incoming requests to handler functions via [PathMatcher].
/// Supports both HTTP (Shelf) and in-process (Flutter) invocation.
class HandlerCore {
  final CacheManager _cache;
  late List<PathMatcher> _pathMatchers;

  HandlerCore({CacheManager? cacheManager})
      : _cache = cacheManager ?? CacheManager.instance {
    _pathMatchers = [
      PathMatcher('anime/*id', _handleAnime, ['api']),
      PathMatcher('manga/*id', _handleManga, ['api']),
      PathMatcher('news', _handleNews, ['data']),
      PathMatcher('featured', _handleFeatured, ['data']),
      PathMatcher('reviews', _handleReviews, ['data']),
      PathMatcher('content/characters', _handleAllCharacters, ['data']),
      PathMatcher('content/stats', _handleContentStats, ['data']),
      PathMatcher('content/updates', _handleContentUpdates, ['data']),
      PathMatcher('character/*id', _handleCharacterInfo, ['data']),
      PathMatcher('character/*id/pics', _handleCharacterPics, ['data']),
      PathMatcher('characters', _handleCharacterHome, ['data']),
      PathMatcher('people/*id', _handlePeopleInfo, ['data']),
      PathMatcher('people/*id/pics', _handlePeoplePics, ['data']),
      PathMatcher('people', _handlePeopleHome, ['data']),
      PathMatcher('magazines', _handleMagazines, ['data']),
      PathMatcher('studios', _handleStudios, ['data']),
      PathMatcher('search/all', _handleSearchAll, ['data']),
      PathMatcher('search/content', _handleContentSearch, ['data']),
      PathMatcher('companies', _handleCompanies, ['data']),
      PathMatcher('genres', _handleGenres, ['data']),
      PathMatcher('users/search', _handleUserSearch, ['data']),
      PathMatcher('users/about', _handleUserAbout, ['data']),
      PathMatcher('users/friends', _handleUserFriends, ['data']),
      PathMatcher('users/history', _handleUserHistory, ['data']),
      PathMatcher('users/clubs', _handleUserClubs, ['data']),
      PathMatcher('clubs', _handleClubs, ['data']),
      PathMatcher('clubs/type', _handleClubViewAll, ['data']),
      PathMatcher('schedules', _handleSchedules, ['data']),
      PathMatcher('stacks/detail', _handleStackDetail, ['data']),
      PathMatcher('stacks/content', _handleStackContent, ['data']),
      PathMatcher('stacks/*stackType', _handleContentStack, ['data']),
      PathMatcher('content/featured', _handleContentFeatured, ['data']),
      PathMatcher('recommendations/recent', _handleRecentRecommendations, ['data']),
      PathMatcher('recommendations', _handleRecommendations, ['data']),
    ];
  }

  // ---------------------------------------------------------------------------
  // Entry points
  // ---------------------------------------------------------------------------

  /// In-process entry point — called from Flutter via MalConnect.
  ///
  /// Returns JSON string, the error body of a refused/unknown request, or null
  /// on any other error.
  Future<String?> handleRequestAsString(Uri uri) async {
    try {
      final result = await _handleUri(uri);
      if (result != null) {
        return jsonEncode(result);
      }
    } on _NotFound {
      return jsonEncode({'error': true, 'status': 404, 'message': 'Not found'});
    } on BadRequest catch (e) {
      return jsonEncode(badRequestBody(e.message));
    } catch (e) {
      logMwl('handleRequestAsString error: $e');
    }
    return null;
  }

  /// Shelf HTTP entry point (rejects non-GET verbs with 405).
  Future<Response> handleRequest(Request request) {
    if (request.method != 'GET') {
      return Future.value(Response(
        405,
        body: jsonEncode({
          'error': true,
          'status': 405,
          'message': 'Method Not Allowed',
        }),
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'Allow': 'GET',
        },
      ));
    }
    return respond(request.requestedUri);
  }

  /// Answers [uri]: 200 with the result, 400 when a parameter is missing or
  /// invalid ([BadRequest]), 404 on unknown routes, 500 (sanitized) on any
  /// other error.
  Future<Response> respond(Uri uri) async {
    try {
      final result = await _handleUri(uri);
      if (result == null) {
        return errorResponse('Internal Server Error');
      }
      if ((result['error'] ?? false) == true) {
        logMwl('Handler returned error for ${uri.path}: ${result['message']}');
        return errorResponse('Internal Server Error');
      }
      return okResponse(result);
    } on _NotFound {
      return Response.notFound(
        jsonEncode({'error': true, 'status': 404, 'message': 'Not found'}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } on BadRequest catch (e) {
      return badRequestResponse(e.message);
    } catch (e) {
      logMwl('handleRequest error: $e');
      return errorResponse('Internal Server Error');
    }
  }

  // ---------------------------------------------------------------------------
  // Internal routing
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>?> _handleUri(Uri uri) async {
    final url = _normalizedPath(uri);

    final PathMatcher matcher;
    try {
      matcher = _pathMatchers.firstWhere((m) => m.hasMatch(url));
    } catch (_) {
      logMwl('No route for: $url');
      throw _NotFound(url);
    }

    final fromCache = queryParams<bool>(uri, 'fromCache', true)!;
    final ttlHours = CacheManager.clampTtlHours(
      queryParams<int>(uri, 'ttlHours', CacheManager.defaultTtlHours)!,
    );
    final isHtmlOnlyDetail =
        (matcher.path == 'anime/*id' || matcher.path == 'manga/*id') &&
            queryParams<bool>(uri, 'htmlOnly', false) == true;
    final mandatoryFields =
        isHtmlOnlyDetail ? const ['html'] : matcher.mandatoryCachedFields;

    return _cache.getCachedResult(
      uri,
      matcher,
      fromCache: fromCache,
      ttlHours: ttlHours,
      mandatoryFields: mandatoryFields,
      orElse: () => matcher.handler(matcher, uri, uri.queryParameters),
    );
  }

  // ---------------------------------------------------------------------------
  // Handlers
  // ---------------------------------------------------------------------------

  Map<String, String> get _malHeaders =>
      {Constants.malClientHeader: Environment.i.malClientId ?? ''};

  /// Anime detail: MAL API v2 + HTML scraping in parallel.
  Future<Map<String, dynamic>> _handleAnime(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final id = _positiveIntPathParam(path, uri);
    final htmlOnly = queryParams<bool>(uri, 'htmlOnly', false)!;

    if (htmlOnly) {
      final html = await _getHtmlContent('anime', id);
      return {'url': uri.path, 'html': html, 'fromCache': false};
    }

    final results = await Future.wait([
      HttpConnect.retryGetChecked(
        '${Constants.malEndPoint}anime/$id${Constants.animeFields}',
        _malHeaders,
      ),
      _getHtmlContent('anime', id),
    ]);

    return {
      'url': uri.path,
      'api': results[0],
      'html': results[1],
      'fromCache': false,
    };
  }

  /// Manga detail: MAL API v2 + HTML scraping in parallel.
  Future<Map<String, dynamic>> _handleManga(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final id = _positiveIntPathParam(path, uri);
    final htmlOnly = queryParams<bool>(uri, 'htmlOnly', false)!;

    if (htmlOnly) {
      final html = await _getHtmlContent('manga', id);
      return {'url': uri.path, 'html': html, 'fromCache': false};
    }

    final results = await Future.wait([
      HttpConnect.retryGetChecked(
        '${Constants.malEndPoint}manga/$id${Constants.mangaFields}',
        _malHeaders,
      ),
      _getHtmlContent('manga', id),
    ]);

    return {
      'url': uri.path,
      'api': results[0],
      'html': results[1],
      'fromCache': false,
    };
  }

  /// News articles (HTML scraping).
  Future<Map<String, dynamic>> _handleNews(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final page = _positiveIntParam(uri, 'page', defaultValue: 1);
    final tag = _tagParam(uri);
    final query = queryParams<String>(uri, 'query');

    String url;
    if (tag != null) {
      url = '${Constants.malBaseUrl}/news/tag/${Uri.encodeComponent(tag)}?p=$page';
    } else if (query != null && query.isNotEmpty) {
      url = '${Constants.malBaseUrl}/news/search?q=${Uri.encodeComponent(query)}&cat=news&p=$page';
    } else {
      url = '${Constants.malBaseUrl}/news?p=$page';
    }

    final result = await HttpConnect.htmlPage(url, HtmlParsers.parseAnimeNewsOrFeatured);
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// Featured articles (HTML scraping).
  Future<Map<String, dynamic>> _handleFeatured(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final page = _positiveIntParam(uri, 'page', defaultValue: 1);
    final tag = _tagParam(uri);
    final query = queryParams<String>(uri, 'query');

    String url;
    if (tag != null) {
      url = '${Constants.malBaseUrl}/featured/tag/${Uri.encodeComponent(tag)}?p=$page';
    } else if (query != null && query.isNotEmpty) {
      url = '${Constants.malBaseUrl}/featured/search?q=${Uri.encodeComponent(query)}&cat=featured&p=$page';
    } else {
      url = '${Constants.malBaseUrl}/featured?p=$page';
    }

    final result = await HttpConnect.htmlPage(url, HtmlParsers.parseAnimeNewsOrFeatured);
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// Reviews (HTML scraping), parsed into `ReviewHtml` items.
  ///
  /// With `id`: reviews of that anime/manga using MAL's native `sort`,
  /// `filter_check`, `preliminary`, and `spoiler` parameters; without:
  /// MAL's latest reviews of the `category`.
  Future<Map<String, dynamic>> _handleReviews(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final id = _optionalPositiveIntParam(uri, 'id');
    final category = _category(uri);
    final page = _positiveIntParam(uri, 'page', defaultValue: 1);
    final rawSort = queryParams<String>(uri, 'sort', 'mostvoted')!;
    const allowedSorts = {'mostvoted', 'newest', 'oldest', 'suggested'};
    final sort = allowedSorts.contains(rawSort) ? rawSort : 'mostvoted';
    final filterCheck = queryParams<String>(uri, 'filter_check');
    final preliminary = queryParams<String>(uri, 'preliminary');
    final spoiler = queryParams<String>(uri, 'spoiler');

    final String url;
    if (id != null) {
      final qp = <String, String>{
        'sort': sort,
        'p': '$page',
        if (filterCheck != null && filterCheck.isNotEmpty) 'filter_check': filterCheck,
        if (preliminary != null && preliminary.isNotEmpty) 'preliminary': preliminary,
        if (spoiler != null && spoiler.isNotEmpty) 'spoiler': spoiler,
      };
      url = Uri.parse('${Constants.malBaseUrl}/$category/$id/_/reviews')
          .replace(queryParameters: qp)
          .toString();
    } else {
      url = '${Constants.malBaseUrl}/reviews.php?t=$category&p=$page';
    }

    final result = await HttpConnect.htmlPage(url, PageParsers.getReviews);
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// Every character (with voice actors) and staff member of a content.
  Future<Map<String, dynamic>> _handleAllCharacters(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final id = _positiveIntParam(uri, 'id');
    final category = _category(uri);
    final result = await HttpConnect.htmlPage(
      '${Constants.malBaseUrl}/$category/$id/_/characters',
      (doc) => PageParsers.parseCharacterAllPage(doc, category),
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// Score distribution and status counts of an anime or manga, from
  /// MAL's stats page: `{scores: [{score, votes, percentage}], statuses:
  /// {watching, completed, on_hold, dropped, plan_to_watch, total}}`
  /// (`ContentStatsHtml`). `id` is required and numeric; `category` is
  /// `anime` (default) or `manga`, anything else answers 400.
  Future<Map<String, dynamic>> _handleContentStats(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final id = _positiveIntParam(uri, 'id');
    final category = _category(uri);
    final result = await HttpConnect.htmlPage(
      '${Constants.malBaseUrl}/$category/$id/x/stats',
      PageParsers.parseContentStats,
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  Future<Map<String, dynamic>> _handleCharacterPics(
          PathMatcher path, Uri uri, Map<String, String> params) =>
      _handlePics('character', path, uri);

  Future<Map<String, dynamic>> _handlePeoplePics(
          PathMatcher path, Uri uri, Map<String, String> params) =>
      _handlePics('people', path, uri);

  /// Full-size picture URLs of a character or a person.
  Future<Map<String, dynamic>> _handlePics(
      String type, PathMatcher path, Uri uri) async {
    final id = _positiveIntPathParam(path, uri);
    final result = await HttpConnect.htmlPage(
      '${Constants.malBaseUrl}/$type/$id/_/pics',
      PageParsers.parsePicturesPage,
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  Future<Map<String, dynamic>> _handleCharacterHome(
          PathMatcher path, Uri uri, Map<String, String> params) =>
      _handleRanking('character', uri);

  Future<Map<String, dynamic>> _handlePeopleHome(
          PathMatcher path, Uri uri, Map<String, String> params) =>
      _handleRanking('people', uri);

  /// Top characters / top people by favorites, 50 per page.
  Future<Map<String, dynamic>> _handleRanking(String type, Uri uri) async {
    final page = _positiveIntParam(uri, 'page', defaultValue: 1);
    final offset = (page - 1) * 50;
    final result = await HttpConnect.htmlPage(
      '${Constants.malBaseUrl}/$type.php?limit=$offset',
      (doc) => PageParsers.parseCharacterPeopleHome(doc, type),
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  Future<Map<String, dynamic>> _handleMagazines(
          PathMatcher path, Uri uri, Map<String, String> params) =>
      _handleProducers('manga', uri);

  Future<Map<String, dynamic>> _handleStudios(
          PathMatcher path, Uri uri, Map<String, String> params) =>
      _handleProducers('anime', uri);

  /// Studios (anime) or magazines (manga): `{ "<id>": "<name>" }`.
  Future<Map<String, dynamic>> _handleProducers(
      String category, Uri uri) async {
    final result = await HttpConnect.htmlPage(
      '${Constants.malBaseUrl}/$category.php',
      (doc) => PageParsers.parseMagazines(doc, category),
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// One page of MAL's own search (`anime.php`, `manga.php`, `character.php`,
  /// `people.php`) with the app's filters, translated by [MalSearchQuery]:
  /// `category` (`anime`, `manga`, `character`, `person`), `q`, `page` (from
  /// 1) and the filter keys of [MalSearchQuery.filterKeys] (`genres_in` and
  /// `genres_out` as `1,2,3`). `data` is a [MalSearchPageHtml]; a text of one
  /// or two characters answers `tooShort` without asking MAL. A page that is
  /// not MAL's (challenge, maintenance) is an error, never an empty result.
  Future<Map<String, dynamic>> _handleContentSearch(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final category = params['category'] ?? 'anime';
    if (!MalSearchQuery.categories.contains(category)) {
      throw _missing('category');
    }
    final query = params['q'] ?? '';
    final page = _positiveIntParam(uri, 'page', defaultValue: 1);
    if (MalSearchQuery.isTooShort(query)) {
      return {
        'url': uri.path,
        'data': const MalSearchPageHtml(tooShort: true).toJson(),
        'fromCache': false,
      };
    }
    final filters = <String, Object?>{
      for (final key in MalSearchQuery.filterKeys)
        if ((params[key] ?? '').trim().isNotEmpty) key: params[key],
    };
    final url = MalSearchQuery.url(
        category: category, query: query, filters: filters, page: page);
    final result = await HttpConnect.htmlPage(
      url.toString(),
      (doc) => SearchParsers.parseSearchPage(doc, category),
      okStatuses: const {200, 404},
      options: HttpConnect.quickRetry,
    );
    if (result == null) throw StateError('MyAnimeList search failed: $url');
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// MAL's company directory with logos: without `q`, every company, most
  /// favorited first (`/company?limit=<offset>`); with `q`, the companies
  /// matching it (`/company?q=&p=`). 50 per `page` (from 1); `data` is a
  /// [CompanyPageHtml].
  Future<Map<String, dynamic>> _handleCompanies(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final query = (params['q'] ?? '').trim();
    final page = _positiveIntParam(uri, 'page', defaultValue: 1);
    final url = query.isEmpty
        ? Uri.https('myanimelist.net', '/company',
            {if (page > 1) 'limit': '${(page - 1) * 50}'})
        : Uri.https('myanimelist.net', '/company',
            {'q': query, if (page > 1) 'p': '$page'});
    final result = await HttpConnect.htmlPage(
      url.toString(),
      SearchParsers.parseCompanies,
      okStatuses: const {200, 404},
      options: HttpConnect.quickRetry,
    );
    if (result == null) throw StateError('MyAnimeList companies failed: $url');
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// MAL "all" search, grouped by category.
  Future<Map<String, dynamic>> _handleSearchAll(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final query = queryParams<String>(uri, 'q', '')!;
    if (query.trim().isEmpty) throw _missing('q');
    final result = await HttpConnect.htmlPage(
      '${Constants.malBaseUrl}/search/all?q=${Uri.encodeQueryComponent(query)}&cat=all',
      PageParsers.allSearchResultFromHtml,
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// Members' latest list updates of an anime or manga, from the "Recently
  /// Updated By" table of MAL's stats page (Jikan's `userupdates`, which
  /// Tenrai lacks): `{updates: [ContentUpdateHtml], has_next_page}`
  /// (`ContentUpdatesHtml`). `id` is required and numeric, `category` is
  /// `anime` (default) or `manga`, `page` starts at 1 (75 rows per page).
  Future<Map<String, dynamic>> _handleContentUpdates(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final id = _positiveIntParam(uri, 'id');
    final category = _category(uri);
    final page = _positiveIntParam(uri, 'page', defaultValue: 1);
    final offset = (page - 1) * ContentUpdatesHtml.pageSize;
    final result = await HttpConnect.htmlPage(
      '${Constants.malBaseUrl}/$category/$id/x/stats${offset == 0 ? '' : '?show=$offset'}',
      PageParsers.parseRecentUpdates,
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// Character info from Jikan v4 (Tenrai when Jikan is down).
  Future<Map<String, dynamic>> _handleCharacterInfo(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final id = _positiveIntPathParam(path, uri);
    final result = await HttpConnect.jikanGetChecked('characters/$id/full');
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// Person/seiyuu info from Jikan v4 (Tenrai when Jikan is down).
  Future<Map<String, dynamic>> _handlePeopleInfo(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final id = _positiveIntPathParam(path, uri);
    final result = await HttpConnect.jikanGetChecked('people/$id/full');
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// Genre list (HTML scraping).
  Future<Map<String, dynamic>> _handleGenres(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final category = _category(uri);
    final result = await HttpConnect.htmlPage(
      '${Constants.malBaseUrl}/$category.php',
      HtmlParsers.parseGenres,
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// User search (HTML scraping).
  Future<Map<String, dynamic>> _handleUserSearch(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final query = queryParams<String>(uri, 'q', '')!;
    final offset = _nonNegativeIntParam(uri, 'offset', defaultValue: 0);
    final url =
        '${Constants.malBaseUrl}/users.php?cat=user&q=${Uri.encodeComponent(query)}&show=$offset';
    final result = await HttpConnect.htmlPage(url, HtmlParsers.parseUserSearch);
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// User "about me" (HTML scraping), parsed into `UserAboutHtml`.
  Future<Map<String, dynamic>> _handleUserAbout(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final username = _usernameParam(uri);
    final result = await HttpConnect.htmlPage(
      '${Constants.malBaseUrl}/profile/${Uri.encodeComponent(username)}',
      PageParsers.parseUserAboutPage,
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// User friends. Page 1 comes from MAL's own friends page (`{friends,
  /// hasMore, userId}`, `UserFriendsList`), then Jikan v4 (`{pagination,
  /// data}`) when that page failed; the next pages come from Jikan only (MAL
  /// pages its new friends list with a cursor, which the app follows
  /// itself). Tenrai has no user endpoints, so while Jikan is down the next
  /// pages answer null.
  Future<Map<String, dynamic>> _handleUserFriends(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final username = _usernameParam(uri);
    final page = _positiveIntParam(uri, 'page', defaultValue: 1);
    Map<String, dynamic>? result;
    if (page == 1) {
      final html = await HttpConnect.htmlPage(
        '${Constants.malBaseUrl}/profile/${Uri.encodeComponent(username)}/friends',
        HtmlParsers.parseUserFriends,
      );
      if (html is Map<String, dynamic> && html['friends'] is List) result = html;
    }
    if (result == null) {
      try {
        result = await HttpConnect.jikanGetChecked(
          'users/${Uri.encodeComponent(username)}/friends?page=$page',
          tenrai: false,
        );
      } on Exception catch (e) {
        logMwl('Jikan friends failed: $e');
      }
    }
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// User history (HTML scraping).
  Future<Map<String, dynamic>> _handleUserHistory(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final username = _usernameParam(uri);
    final type = queryParams<String>(uri, 'type', 'anime')!;
    if (type != 'anime' && type != 'manga') {
      throw _missing('type');
    }
    final result = await HttpConnect.htmlPage(
      '${Constants.malBaseUrl}/history/${Uri.encodeComponent(username)}/$type',
      HtmlParsers.parseUserHistory,
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// The clubs a user belongs to (HTML scraping of `/profile/<name>/clubs`).
  Future<Map<String, dynamic>> _handleUserClubs(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final username = _usernameParam(uri);
    final result = await HttpConnect.htmlPage(
      '${Constants.malBaseUrl}/profile/${Uri.encodeComponent(username)}/clubs',
      HtmlParsers.parseUserClubs,
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// Clubs (HTML scraping).
  ///
  /// With `id`: that club's page (`ClubPageHtml`). Without: the club list,
  /// or a club search when `q` is given (MWL behaviour, kept).
  Future<Map<String, dynamic>> _handleClubs(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final id = _optionalPositiveIntParam(uri, 'id');
    if (id != null) {
      final result = await HttpConnect.htmlPage(
        '${Constants.malBaseUrl}/clubs.php?cid=$id',
        PageParsers.parseClubPage,
      );
      return {'url': uri.path, 'data': result, 'fromCache': false};
    }

    final query = queryParams<String>(uri, 'q');
    final page = _positiveIntParam(uri, 'page', defaultValue: 1);

    String url;
    if (query != null && query.isNotEmpty) {
      url = '${Constants.malBaseUrl}/clubs.php?action=find&q=${Uri.encodeComponent(query)}&p=$page';
    } else {
      url = '${Constants.malBaseUrl}/clubs.php?p=$page';
    }

    final result = await HttpConnect.htmlPage(url, HtmlParsers.parseClubList);
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// "See all" pages of a club: `type` is `members`, `forum` or `comments`,
  /// `offset` the MAL `show` offset (36, 50 and 20 items per page).
  Future<Map<String, dynamic>> _handleClubViewAll(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final type = queryParams<String>(uri, 'type');
    final id = _positiveIntParam(uri, 'id');
    if (!const ['members', 'forum', 'comments'].contains(type)) {
      throw _missing('type');
    }
    final offset = _nonNegativeIntParam(uri, 'offset', defaultValue: 0);
    final url = type == 'forum'
        ? '${Constants.malBaseUrl}/forum/?clubid=$id&show=$offset'
        : '${Constants.malBaseUrl}/clubs.php?action=view&t=$type&id=$id&show=$offset';
    final result = await HttpConnect.htmlPage(
      url,
      (doc) => PageParsers.parseClubPageViewAll(doc, type!),
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  static const _allowedJikanScheduleFilters = {
    'all',
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
    'unknown',
    'other',
  };

  static const _allowedLiveChartTypes = {
    'all',
    'tv',
    'movies',
    'ovas',
    'ona',
    'specials',
    'tv_short',
  };

  static const _allowedStackTypes = {
    'anime',
    'manga',
    'myanimelist',
    'challenges',
    'all',
  };

  /// Anime schedules.
  ///
  /// Default source is LiveChart.me (`season`, `year`, `type`).
  /// `source=anilist&ids=21,235` gives the next real episode of those MAL ids
  /// from AniList. `source=animeschedule` queries AnimeSchedule.net API v3 as
  /// an extra fallback. `source=jikan` keeps the former Jikan `/schedules`
  /// proxy.
  Future<Map<String, dynamic>> _handleSchedules(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final source = queryParams<String>(uri, 'source', 'livechart')!;
    if (source != 'livechart' &&
        source != 'anilist' &&
        source != 'animeschedule' &&
        source != 'jikan') {
      throw _missing('source');
    }
    final rawType = queryParams<String>(uri, 'type');

    if (source == 'anilist') {
      final ids = (uri.queryParameters['ids'] ?? '')
          .split(',')
          .map((s) => int.tryParse(s.trim()))
          .whereType<int>()
          .where((id) => id > 0)
          .toList();
      if (ids.isEmpty) throw _missing('ids');
      final result = await AniListAiring.nextEpisodes(ids);
      return {
        'url': uri.path,
        'data': result.map((e) => e.toJson()).toList(),
        'fromCache': false,
      };
    }

    if (source == 'jikan') {
      var jikanPath = 'schedules';
      if (rawType != null && rawType.isNotEmpty) {
        final normalized = rawType.toLowerCase();
        if (!_allowedJikanScheduleFilters.contains(normalized)) {
          throw _missing('type');
        }
        if (normalized != 'all') {
          jikanPath += '?filter=${Uri.encodeQueryComponent(normalized)}';
        }
      }
      final result = await HttpConnect.jikanGetChecked(jikanPath);
      return {'url': uri.path, 'data': result, 'fromCache': false};
    }

    final current = currentSeason(DateTime.now());
    final rawYear = uri.queryParameters['year'];
    final year = rawYear == null ? current.year : int.tryParse(rawYear);
    if (year == null || year < 1900 || year > 2100) throw _missing('year');
    final season = queryParams<String>(uri, 'season', current.season)!;
    if (!seasons.contains(season)) throw _missing('season');
    final normalizedType = (rawType == null || rawType.isEmpty)
        ? 'all'
        : rawType.toLowerCase();
    if (!_allowedLiveChartTypes.contains(normalizedType)) {
      throw _missing('type');
    }

    if (source == 'animeschedule') {
      final result = await AnimeScheduleClient.fetchWeeklySchedule();
      return {'url': uri.path, 'data': result, 'fromCache': false};
    }

    final result = await HttpConnect.htmlPage(
      'https://www.livechart.me/$season-$year/$normalizedType',
      PageParsers.parseLiveChartSchedule,
      headers: const {'user-agent': 'me.livechart.android/6.4.8'},
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// Interest stacks (HTML scraping).
  Future<Map<String, dynamic>> _handleContentStack(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final stackType = path.pathParam<String>(_normalizedPath(uri)).toLowerCase();
    if (!_allowedStackTypes.contains(stackType)) {
      throw _missing('stackType');
    }
    final query = queryParams<String>(uri, 'q');
    final page = _positiveIntParam(uri, 'page', defaultValue: 1);

    String url;
    if (query != null && query.isNotEmpty) {
      url =
          '${Constants.malBaseUrl}/stacks/search?q=${Uri.encodeComponent(query)}&type=${Uri.encodeComponent(stackType)}&p=$page';
    } else {
      // `/stacks?type=` is the hub page (no list); the paged listing is `/stacks/search`.
      url =
          '${Constants.malBaseUrl}/stacks/search?type=${Uri.encodeComponent(stackType)}&p=$page';
    }

    final result = await HttpConnect.htmlPage(url, HtmlParsers.parseInterestStackSearch);
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// Interest stack detail (HTML scraping).
  Future<Map<String, dynamic>> _handleStackDetail(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final id = _positiveIntParam(uri, 'id');

    final url = '${Constants.malBaseUrl}/stacks/$id?view_style=seasonal';
    final result = await HttpConnect.htmlPage(url, HtmlParsers.parseInterestStackDetail);
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// Interest stacks for a specific anime/manga (HTML scraping).
  ///
  /// URL: `/{category}/{id}/_/stacks?offset=N`
  Future<Map<String, dynamic>> _handleStackContent(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final category = _category(uri);
    final categoryId = _positiveIntParam(uri, 'categoryId');
    final page = _positiveIntParam(uri, 'page', defaultValue: 1);

    final offset = (page - 1) * 20;
    final url =
        '${Constants.malBaseUrl}/$category/$categoryId/_/stacks?offset=$offset';
    final result = await HttpConnect.htmlPage(
        url, HtmlParsers.parseInterestStackContent);
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// Featured articles for a specific anime/manga (HTML scraping).
  ///
  /// Accepts optional `name` param for the slug (produces the canonical MAL URL
  /// with more results). Without it, falls back to the short URL.
  Future<Map<String, dynamic>> _handleContentFeatured(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final id = _positiveIntParam(uri, 'id');
    final category = _category(uri);
    final name = _slugParam(uri, 'name');

    final slug = name != null ? '/${Uri.encodeComponent(name)}' : '';
    final url = '${Constants.malBaseUrl}/$category/$id$slug/featured';
    final result = await HttpConnect.htmlPage(url, HtmlParsers.parseAnimeFeaturedArticles);
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// User recommendations for a specific anime/manga (HTML scraping).
  ///
  /// URL: `/{category}/{id}/_/userrecs`
  Future<Map<String, dynamic>> _handleRecommendations(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final category = _category(uri);
    final categoryId = _positiveIntParam(uri, 'id');

    final url = '${Constants.malBaseUrl}/$category/$categoryId/_/userrecs';
    final result =
        await HttpConnect.htmlPage(url, HtmlParsers.getRecommendations);
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  /// MAL's global feed of recommendations
  /// (`recommendations.php?s=recentrecs&t=<category>&show=<offset>`, 100 per page).
  Future<Map<String, dynamic>> _handleRecentRecommendations(
      PathMatcher path, Uri uri, Map<String, String> params) async {
    final category = _category(uri);
    final show = _nonNegativeIntParam(uri, 'show', defaultValue: 0);
    final result = await HttpConnect.htmlPage(
      '${Constants.malBaseUrl}/recommendations.php?s=recentrecs&t=$category&show=$show',
      (doc) => PageParsers.parseRecentRecommendations(doc, category),
    );
    return {'url': uri.path, 'data': result, 'fromCache': false};
  }

  // ---------------------------------------------------------------------------
  // Validation & HTML scraping helpers
  // ---------------------------------------------------------------------------

  static String _normalizedPath(Uri uri) =>
      uri.path.startsWith('/') ? uri.path.substring(1) : uri.path;

  int _positiveIntPathParam(PathMatcher path, Uri uri) {
    final value = path.intPathParam(_normalizedPath(uri));
    if (value <= 0) throw _missing('id');
    return value;
  }

  int _positiveIntParam(Uri uri, String name, {int? defaultValue}) {
    final raw = uri.queryParameters[name];
    if (raw == null || raw.isEmpty) {
      if (defaultValue != null) return defaultValue;
      throw _missing(name);
    }
    final value = int.tryParse(raw);
    if (value == null || value <= 0) throw _missing(name);
    return value;
  }

  int? _optionalPositiveIntParam(Uri uri, String name) {
    final raw = uri.queryParameters[name];
    if (raw == null || raw.isEmpty) return null;
    final value = int.tryParse(raw);
    if (value == null || value <= 0) throw _missing(name);
    return value;
  }

  int _nonNegativeIntParam(Uri uri, String name, {int defaultValue = 0}) {
    final raw = uri.queryParameters[name];
    if (raw == null || raw.isEmpty) return defaultValue;
    final value = int.tryParse(raw);
    if (value == null || value < 0) throw _missing(name);
    return value;
  }

  /// `category` query parameter strictly restricted to `anime` or `manga`.
  String _category(Uri uri) {
    final raw = queryParams<String>(uri, 'category', 'anime')!;
    if (raw != 'anime' && raw != 'manga') {
      throw _missing('category');
    }
    return raw;
  }

  String _usernameParam(Uri uri) {
    final raw = queryParams<String>(uri, 'username', '')!.trim();
    if (raw.isEmpty ||
        raw == '.' ||
        raw == '..' ||
        raw.contains('..') ||
        raw.contains('/') ||
        raw.contains('\\') ||
        raw.contains('?') ||
        raw.contains('#') ||
        RegExp(r'[\x00-\x1f\s]').hasMatch(raw)) {
      throw _missing('username');
    }
    return raw;
  }

  String? _tagParam(Uri uri) {
    final raw = queryParams<String>(uri, 'tag');
    if (raw == null || raw.isEmpty) return null;
    final formatted = raw.trim().toLowerCase().replaceAll(' ', '_');
    if (!RegExp(r'^[a-z0-9_-]+$').hasMatch(formatted)) {
      throw _missing('tag');
    }
    return formatted;
  }

  String? _slugParam(Uri uri, String name) {
    final raw = queryParams<String>(uri, name);
    if (raw == null || raw.isEmpty) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed == '.' ||
        trimmed == '..' ||
        trimmed.contains('..') ||
        trimmed.contains('/') ||
        trimmed.contains('\\') ||
        trimmed.contains('?') ||
        trimmed.contains('#') ||
        RegExp(r'[\x00-\x1f]').hasMatch(trimmed)) {
      throw _missing(name);
    }
    return trimmed;
  }

  /// Refusal of a missing or invalid [param]: thrown, it answers 400.
  BadRequest _missing(String param) =>
      BadRequest('Missing or invalid $param parameter');

  Future<Map<String, dynamic>?> _getHtmlContent(String category, int id) async {
    try {
      final type = category == 'manga' ? ContentType.manga : ContentType.anime;
      return detailPageOrNull(await HttpConnect.htmlPage<Map<String, dynamic>>(
        '${Constants.malBaseUrl}/$category/$id',
        (doc) => HtmlParsers.parseAnimeDetailedHtml(doc, type: type),
      ));
    } catch (e) {
      logMwl('_getHtmlContent error for $category/$id: $e');
      return null;
    }
  }
}

/// [page] when it is a title's page: MAL can answer 200 with another page
/// (maintenance, a check, the mobile layout), which parses to an empty result.
/// That one is a failure, so it is never cached and the next visit asks again.
Map<String, dynamic>? detailPageOrNull(Map<String, dynamic>? page) {
  final title = page?['title'];
  return title is String && title.trim().isNotEmpty ? page : null;
}

class _NotFound implements Exception {
  final String path;
  const _NotFound(this.path);
}

/// LiveChart season names, in calendar order.
const seasons = ['winter', 'spring', 'summer', 'fall'];

/// Current anime season of [date], LiveChart style: a season starts on the
/// 28th of the month before its first month (so 28 Dec is next year's
/// winter). Ported from DailyAL `_getSeason`.
({String season, int year}) currentSeason(DateTime date) {
  final month = date.month;
  final day = date.day;
  if (month == 12 && day >= 28) return (season: 'winter', year: date.year + 1);
  final shifted = day >= 28 && month % 3 == 0 ? month + 1 : month;
  final index = ((shifted - 1) ~/ 3) % 4;
  return (season: seasons[index], year: date.year);
}
