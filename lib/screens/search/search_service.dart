import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:mwl_commons/mwl_commons.dart' show MalSearchPageHtml, MalSearchQuery, Paging;
import 'package:http/http.dart' as http;
import 'package:mywatchlist/screens/search/search_filters.dart';
import 'package:mywatchlist/screens/search/search_queries.dart';
import 'package:mywatchlist/screens/search/search_sources.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime.dart' as jikan_model;
import 'package:mywatchlist/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart'
    show jikanBestImage, jikanInt, jikanStr;
import 'package:mywatchlist/services/api/jikan_source.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/services/api/MAL/mal_forum_api.dart';
import 'package:mywatchlist/services/api/MAL/models/all_search_result.dart';
import 'package:mywatchlist/services/api/MAL/models/forum/forum_models.dart';
import 'package:mywatchlist/services/api/MAL/models/mal_user_search.dart';
import 'package:mywatchlist/services/api/MAL/models/search_result.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/anime_news_featured.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/html_parsers.dart';
import 'package:mywatchlist/services/api/MAL/mal_connect.dart';
import 'package:mywatchlist/screens/search/search_articles_parser.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_api.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_response.dart';
import 'package:mywatchlist/services/api/mwl_api.dart';

/// What one search asks for.
@immutable
class SearchRequest {
  final String category;
  final String query;
  final SearchFilters filters;

  const SearchRequest({
    required this.category,
    required this.query,
    this.filters = SearchFilters.empty,
  });
}

/// The results of one search and what is needed to ask for the next page. One object per
/// search; the screen replaces it on every new search.
class SearchPage {
  /// The category that was searched. A special query may change it (`#all@manga` is a manga
  /// search whatever the picker said).
  String category;

  /// Anime, manga, characters and people.
  List<Anime> media = [];
  AllSearchResult? all;
  List<ForumTopicsData> forum = [];
  List<MalUserNode> users = [];
  List<Map<String, dynamic>> clubs = [];
  List<AnimeNewsOrFeaturedItem> articles = [];
  List<Map<String, dynamic>> stacks = [];

  /// MyAnimeList paging of the last anime / manga page.
  SearchResult? paged;

  /// The user name to offer as "User found as …" when MyAnimeList knows a profile of that name
  /// that the user list does not show.
  String? foundUser;

  bool hasMore = false;

  /// Where the anime, manga, character or person rows came from; the next pages ask the same
  /// source.
  MediaSource? source;
  int _jikanPage = 1;
  int _malPage = 1;
  int _userOffset = 0;
  int _forumOffset = 0;
  int _clubPage = 1;
  int _stackPage = 1;
  int _articlePage = 1;

  SearchPage(this.category);

  bool get hasResults {
    switch (category) {
      case SearchCategory.all:
        return all != null && all!.categories.values.any((l) => l.isNotEmpty);
      case SearchCategory.forum:
        return forum.isNotEmpty;
      case SearchCategory.user:
        return users.isNotEmpty || foundUser != null;
      case SearchCategory.club:
        return clubs.isNotEmpty;
      case SearchCategory.interestStack:
        return stacks.isNotEmpty;
      case SearchCategory.news:
      case SearchCategory.featured:
        return articles.isNotEmpty;
      default:
        return media.isNotEmpty;
    }
  }
}

/// Runs searches. Everything here is network and parsing, no widget: the screen only keeps the
/// [SearchPage] it gets back.
///
/// Anime and manga text without filters goes to MyAnimeList's API. Filters (MyAnimeList's API
/// has none), characters and people go to Jikan and, at the same time, to MyAnimeList's own
/// search page (`anime.php`, `manga.php`, `character.php`, `people.php` through the mwl-api
/// `search/content` route): the first source with rows wins, so a network where Jikan is
/// unreachable still gets results. "Jikan" here is Jikan or, when Jikan is down, Tenrai (same
/// schema, chosen by `JikanSource` inside `JikanClient`); it is skipped while `JikanClient`
/// knows both are down. Text
/// of one or two characters can only go to Jikan (MyAnimeList refuses it). Every search is
/// bounded by [searchBudget]; a failure is thrown as is and the screen asks [SearchFailures]
/// whether the network or the source failed.
class SearchService {
  const SearchService();

  /// Longest wait for one search or one next page, every source included.
  static const Duration searchBudget = Duration(seconds: 30);

  /// Rows of MyAnimeList's search page.
  static const int malPageSize = MalSearchQuery.pageSize;

  /// MyAnimeList's search page (replaceable in tests).
  static Future<MalSearchPageHtml?> Function({
    required String category,
    String query,
    Map<String, Object?> filters,
    int page,
  }) malSearchPage = _malSearchPage;

  /// One page of news or featured articles (replaceable in tests). With no text and no tag it
  /// reads MyAnimeList's own `/news` or `/featured` list (newest first); otherwise the mwl-api.
  static Future<AnimeNewsOrFeaturedResult?> Function({
    required String category,
    required String query,
    String? tag,
    required int page,
  }) articleFetch = _articleFetch;

  /// Converts Tenrai's `GET /news` or `GET /articles` response into
  /// [AnimeNewsOrFeaturedResult].
  @visibleForTesting
  static AnimeNewsOrFeaturedResult tenraiArticlesToSearchResult(
    TenraiResponse res, {
    required int page,
  }) {
    final items = <AnimeNewsOrFeaturedItem>[];
    for (final m in res.items) {
      final id = jikanInt(m['mal_id']);
      final title = jikanStr(m['title']) ?? '';
      if (id == null || title.isEmpty) continue;
      final tags = (m['tags'] is List)
          ? [for (final t in m['tags'] as List) if (t is String && t.isNotEmpty) t].join(', ')
          : '';
      items.add(AnimeNewsOrFeaturedItem(
        id: id,
        title: title,
        text: jikanStr(m['excerpt'] ?? m['summary']) ?? '',
        tags: tags,
        imageUrl: jikanBestImage(m) ?? '',
        url: jikanStr(m['url']) ?? '',
      ));
    }
    final hasNext = res.pagination?.hasNextPage == true;
    return AnimeNewsOrFeaturedResult(
      newsorfeatured: items,
      paging: Paging(next: hasNext ? 'p=${page + 1}' : null),
    );
  }

  static Future<AnimeNewsOrFeaturedResult?> _articleFetch({
    required String category,
    required String query,
    String? tag,
    required int page,
  }) async {
    final news = category == SearchCategory.news;
    final hasTag = tag != null && tag.isNotEmpty;
    final text = query.isEmpty ? null : query;
    final key = hasTag ? tag : null;

    try {
      final res = news
          ? await TenraiApi().searchNews(q: text, tag: key, page: page)
          : await TenraiApi().searchArticles(q: text, tag: key, page: page);
      final mapped = tenraiArticlesToSearchResult(res, page: page);
      // If a legacy MAL tag slug produced zero hits on page 1, let MAL HTML try.
      if (!hasTag || mapped.newsorfeatured.isNotEmpty || page > 1) {
        return mapped;
      }
    } catch (e) {
      if (kDebugMode) {
        if (kDebugMode) debugPrint('Tenrai ${news ? 'news' : 'articles'} search failed, falling back to MAL HTML: $e');
      }
    }

    if (query.isEmpty && !hasTag) {
      return _latestArticles(news ? 'news' : 'featured', page);
    }
    return news
        ? MwlApi.i.searchNews(text ?? '', tag: key, page: page)
        : MwlApi.i.searchFeatured(text ?? '', tag: key, page: page);
  }

  /// MyAnimeList's `/news` or `/featured` page [page], newest first. A failure is thrown (the
  /// screen shows it) rather than shown as an empty list.
  static Future<AnimeNewsOrFeaturedResult?> _latestArticles(String category, int page) async {
    final response = await MalConnect.retryGet(
      'https://myanimelist.net/$category?p=$page',
      const {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
        'Accept-Language': 'en-US,en;q=0.9',
      },
    );
    if (response.statusCode != 200) throw Exception('Failed to load $category (${response.statusCode})');
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    return parseLatestArticles(body);
  }

  /// Whether Jikan is tried at all (tests turn it off).
  static bool Function() jikanAllowed = () => !JikanClient.instance.isUnreachable;

  /// GET of a MyAnimeList profile page for the "user found" shortcut (replaceable in tests).
  static Future<http.Response> Function(Uri url) profileGet = http.get;

  /// Longest wait for the profile probe (the user results wait for it).
  static const Duration profileProbeTimeout = Duration(seconds: 8);

  @visibleForTesting
  static void reset() {
    malSearchPage = _malSearchPage;
    profileGet = http.get;
    articleFetch = _articleFetch;
    jikanAllowed = () => !JikanClient.instance.isUnreachable;
  }

  static Future<MalSearchPageHtml?> _malSearchPage({
    required String category,
    String query = '',
    Map<String, Object?> filters = const {},
    int page = 1,
  }) =>
      MwlApi.i.searchContentPage(category: category, query: query, filters: filters, page: page);

  static const int mediaPageSize = 30;
  static const int jikanPageSize = 25;
  static const int _userPageSize = 24;
  static const int _forumPageSize = 30;
  static const int _stackPageSize = 10;

  Future<SearchPage> search(SearchRequest request) => _search(request).timeout(searchBudget);

  Future<void> loadMore(SearchPage page, SearchRequest request) =>
      _loadMore(page, request).timeout(searchBudget);

  Future<SearchPage> _search(SearchRequest request) async {
    final query = request.query.trim();
    if (query.startsWith('#')) {
      final special = SpecialQuery.parse(query.substring(1));
      if (special != null) return _special(special);
    }
    final page = SearchPage(request.category);
    final filters = request.filters.forCategory(request.category);
    switch (request.category) {
      case SearchCategory.all:
        await _all(page, query);
      case SearchCategory.anime:
      case SearchCategory.manga:
        await _media(page, query, filters);
      case SearchCategory.character:
      case SearchCategory.person:
        await _people(page, query);
      case SearchCategory.forum:
        if (!Preferences.content.hideForumsInSearch) await _forum(page, query, filters);
      case SearchCategory.user:
        await _users(page, query, filters);
      case SearchCategory.club:
        if (!Preferences.content.hideClubsInSearch) await _clubs(page, query);
      case SearchCategory.featured:
      case SearchCategory.news:
        await _articles(page, query, filters);
      case SearchCategory.interestStack:
        await _stacks(page, query, filters);
    }
    return page;
  }

  Future<void> _loadMore(SearchPage page, SearchRequest request) async {
    final query = request.query.trim();
    final filters = request.filters.forCategory(page.category);
    switch (page.category) {
      case SearchCategory.forum:
        page._forumOffset += _forumPageSize;
        final result = await _forumTopics(query, filters, page._forumOffset);
        page.forum.addAll(result);
        page.hasMore = result.length >= _forumPageSize;
      case SearchCategory.user:
        page._userOffset += _userPageSize;
        final result = await _userPage(query, filters, page._userOffset);
        page.users.addAll(result);
        page.hasMore = result.length >= _userPageSize;
      case SearchCategory.club:
        page._clubPage++;
        final result = await MwlApi.i.searchClubs(query, page: page._clubPage);
        final clubs = (result?['clubs'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
        page.clubs.addAll(clubs);
        page.hasMore = clubs.isNotEmpty;
      case SearchCategory.interestStack:
        page._stackPage++;
        final stacks = await MwlApi.i.searchInterestStacks(
          query,
          type: filters.text(FilterKey.stackType),
          page: page._stackPage,
        );
        page.stacks.addAll(stacks);
        page.hasMore = stacks.length >= _stackPageSize;
      case SearchCategory.news:
      case SearchCategory.featured:
        page._articlePage++;
        final result = await _articlePage(page.category, query, filters, page._articlePage);
        page.articles.addAll(result?.newsorfeatured ?? []);
        page.hasMore = _hasNext(result);
      default:
        if (page.source == MediaSource.jikan) {
          page._jikanPage++;
          final result = SearchCategory.isMedia(page.category)
              ? await _jikanPageOf(page.category, query, filters, page._jikanPage)
              : await _peoplePage(page.category, query, page._jikanPage);
          page.media.addAll(result.items);
          page.hasMore = result.hasMore;
        } else if (page.source == MediaSource.malPage) {
          page._malPage++;
          final answer = await _malPageOf(page.category, query, filters, page._malPage);
          final known = {for (final a in page.media) a.id};
          page.media.addAll(answer.items.where((a) => known.add(a.id)));
          page.hasMore = answer.hasMore;
        } else {
          final paging = page.paged?.paging;
          if (paging == null || !(page.paged?.hasNextPage ?? false)) {
            page.hasMore = false;
            return;
          }
          final next = await MalApi.getContentListPage(paging, next: true);
          page.media.addAll(next.data);
          page.paged = next;
          page.hasMore = next.hasNextPage;
        }
    }
  }

  // --- Special queries ---------------------------------------------------------------------

  Future<SearchPage> _special(SpecialQuery special) async {
    final String category;
    final SearchResult result;
    switch (special) {
      case RankingQuery():
        category = special.category;
        result = await MalApi.getContentRankingResult(special.type, limit: mediaPageSize, category: category);
      case MangaRankingQuery():
        category = SearchCategory.manga;
        result = await MalApi.getContentRankingResult(special.type, limit: mediaPageSize, category: category);
      case SeasonQuery():
        category = SearchCategory.anime;
        result = await MalApi.getAnimeSeasonalResult(special.season, special.year, limit: mediaPageSize);
      case SuggestedQuery():
        category = special.category;
        result = await MalApi.getContentSuggestionsResult(limit: mediaPageSize, category: category);
    }
    final page = SearchPage(category);
    page.paged = result;
    page.media = List.of(result.data);
    page.hasMore = result.hasNextPage;
    return page;
  }

  // --- All -----------------------------------------------------------------------------------

  Future<void> _all(SearchPage page, String query) async {
    final idHits = isIdQuery(query)
        ? Future.wait([_idHit(SearchCategory.anime, query), _idHit(SearchCategory.manga, query)])
        : null;
    final probe = _probeUser(query);
    final all = await MalApi.searchAllCategories(query);
    final hits = await idHits;
    if (all != null && hits != null) {
      for (final (index, category) in const [SearchCategory.anime, SearchCategory.manga].indexed) {
        final hit = hits[index];
        if (hit == null) continue;
        final list = all.categories[category] ?? [];
        all.categories[category] = [hit, ...list.where((a) => a.id != hit.id)];
      }
    }
    if (all != null) {
      if (Preferences.content.hideForumsInSearch) {
        all.categories.remove(SearchCategory.forum);
      }
      if (Preferences.content.hideClubsInSearch) {
        all.categories.remove(SearchCategory.club);
      }
    }
    page.all = all;
    page.foundUser = await probe;
  }

  // --- Anime and manga -------------------------------------------------------------------------

  Future<void> _media(SearchPage page, String query, SearchFilters filters) async {
    final manga = page.category == SearchCategory.manga;
    if (query.isEmpty && filters.isNotEmpty) {
      SearchResult? preset;
      if (manga) {
        final rank = filters.matchMangaRanking();
        if (rank != null) {
          preset = await MalApi.getContentRankingResult(rank,
              limit: mediaPageSize, category: SearchCategory.manga);
        }
      } else {
        final rank = filters.matchAnimeRanking();
        if (rank != null) {
          preset = await MalApi.getContentRankingResult(rank,
              limit: mediaPageSize, category: SearchCategory.anime);
        } else {
          final season = filters.matchSeason();
          if (season != null) {
            preset = await MalApi.getAnimeSeasonalResult(season.season, season.year,
                limit: mediaPageSize);
          }
        }
      }
      if (preset != null) {
        page.source = MediaSource.malApi;
        page.paged = preset;
        page.media = List.of(preset.data);
        page.hasMore = preset.hasNextPage;
        return;
      }
    }
    final idHit = filters.isEmpty && isIdQuery(query) ? _idHit(page.category, query) : null;
    final official = filters.isEmpty && query.length >= MalSearchQuery.minQueryLength;
    SourceAnswer answer;
    if (official) {
      try {
        final result = manga
            ? await MalApi().searchMangaResult(query, limit: mediaPageSize)
            : await MalApi().searchAnimeResult(query, limit: mediaPageSize);
        page.paged = result;
        answer = SourceAnswer(MediaSource.malApi, List.of(result.data), hasMore: result.hasNextPage);
      } catch (e) {
        if (kDebugMode) debugPrint('MAL API search failed, trying the search page: $e');
        answer = await _malPageOf(page.category, query, filters, 1);
      }
    } else {
      answer = await _jikanOrMalPage(
        page.category,
        query,
        jikan: () => _jikanPageOf(page.category, query, filters, 1),
        malPage: () => _malPageOf(page.category, query, filters, 1),
      );
    }
    page.source = answer.source;
    page.media = answer.items;
    page.hasMore = answer.hasMore;
    final hit = await idHit;
    if (hit != null) {
      page.media = [hit, ...page.media.where((a) => a.id != hit.id)];
    }
  }

  /// Jikan as a fast path next to MyAnimeList's search page (see the class comment). A text
  /// too short for MyAnimeList only asks Jikan and fails as [SearchFailureKind.tooShort].
  Future<SourceAnswer> _jikanOrMalPage(
    String category,
    String query, {
    required Future<({List<Anime> items, bool hasMore})> Function() jikan,
    required Future<SourceAnswer> Function() malPage,
  }) async {
    Future<SourceAnswer> viaJikan() async {
      final result = await jikan();
      return SourceAnswer(MediaSource.jikan, result.items, hasMore: result.hasMore);
    }

    if (MalSearchQuery.isTooShort(query)) {
      if (!jikanAllowed()) throw const SearchFailure(SearchFailureKind.tooShort);
      try {
        return await viaJikan();
      } catch (e) {
        throw SearchFailure(SearchFailureKind.tooShort, e);
      }
    }
    return firstUseful([
      if (jikanAllowed()) viaJikan(),
      malPage(),
    ]);
  }

  /// The most sub-queries one page of results may cost.
  static const int maxBranches = 6;

  /// Splits multi-select filters into single-value sub-queries, because the search
  /// sources take one value per parameter; the pages of the branches are merged.
  ///
  /// Studios, magazines and statuses come first, as MyAnimeList's search page rows
  /// cannot be filtered on them afterwards. An axis is split only while the total stays
  /// within [maxBranches]; the values of an axis left whole are filtered on the rows
  /// (see [_malSinglePageOf] and [_jikanSinglePageOf]). Types are never split, only
  /// filtered on the rows.
  @visibleForTesting
  static List<SearchFilters> expandMultiSelectBranches(SearchFilters filters) {
    final axes = <(String key, List<Object> values)>[
      if (filters.producers.length > 1) (FilterKey.producer, filters.producers),
      if (filters.magazines.length > 1) (FilterKey.magazine, filters.magazines),
      if (filters.statuses.length > 1) (FilterKey.status, filters.statuses),
      if (filters.letters.length > 1) (FilterKey.letter, filters.letters),
      if (filters.ratings.length > 1) (FilterKey.rating, filters.ratings),
    ];
    var branches = <SearchFilters>[filters];
    for (final (key, values) in axes) {
      if (branches.length * values.length > maxBranches) break;
      branches = [
        for (final base in branches)
          for (final v in values) base.set(key, v),
      ];
    }
    return branches;
  }

  /// Runs [single] on every branch of [filters], four at a time, and merges the pages.
  /// Throws the last error when every branch failed.
  static Future<({List<Anime> items, bool hasMore})> _fanOut(
    SearchFilters filters,
    Future<({List<Anime> items, bool hasMore})> Function(SearchFilters branch) single,
  ) async {
    final branches = expandMultiSelectBranches(filters);
    if (branches.length == 1) return single(branches.first);
    final merged = <Anime>[];
    final seen = <int>{};
    var anyMore = false;
    var successes = 0;
    Object? lastError;
    for (var start = 0; start < branches.length; start += 4) {
      final chunk = branches.sublist(start, (start + 4).clamp(0, branches.length));
      final results = await Future.wait([
        for (final branch in chunk)
          single(branch)
              .then<({List<Anime> items, bool hasMore})?>((r) => r)
              .catchError((Object e) {
            lastError = e;
            return null;
          }),
      ]);
      for (final res in results) {
        if (res == null) continue;
        successes++;
        if (res.hasMore) anyMore = true;
        for (final item in res.items) {
          if (seen.add(item.id)) merged.add(item);
        }
      }
    }
    if (successes == 0 && lastError != null) throw lastError!;
    _sortMergedResults(merged, filters);
    return (items: merged, hasMore: anyMore);
  }

  /// One page of MyAnimeList's own search page; throws when it failed.
  Future<SourceAnswer> _malPageOf(
    String category,
    String query,
    SearchFilters filters,
    int pageNumber,
  ) async {
    final result = await _fanOut(filters, (branch) async {
      final page = await _malSinglePageOf(category, query, branch, pageNumber);
      return (items: page.items, hasMore: page.hasMore);
    });
    return SourceAnswer(MediaSource.malPage, result.items, hasMore: result.hasMore);
  }

  /// One branch on MyAnimeList's search page. Its rows carry no studio, magazine or
  /// status, so a branch that still needs one of those filtered (an exclusion, or several
  /// values left whole) is declined and Jikan answers alone.
  Future<SourceAnswer> _malSinglePageOf(
    String category,
    String query,
    SearchFilters filters,
    int pageNumber,
  ) async {
    if (filters.producersOut.isNotEmpty ||
        filters.magazinesOut.isNotEmpty ||
        filters.producers.length > 1 ||
        filters.magazines.length > 1 ||
        filters.statuses.length > 1) {
      throw UnsupportedError('MyAnimeList search page cannot filter these rows');
    }
    final result = await malSearchPage(
      category: category,
      query: query,
      filters: filters.toApiMap(),
      page: pageNumber,
    );
    if (result == null) throw StateError('MyAnimeList search page failed');
    if (result.tooShort) throw const SearchFailure(SearchFailureKind.tooShort);
    final nsfw = Preferences.general.nsfw;
    final types = filters.types;
    final ratings = filters.ratings;
    final letters = filters.letters;
    var items = <Anime>[];
    for (final row in result.items) {
      if (!nsfw && row.rated == 'Rx') continue;
      final normRating = normalizeRating(row.rated);
      if (ratings.length > 1 && !ratings.contains(normRating)) continue;
      final anime = animeFromMalPage(row);
      final normType = normalizeMediaType(anime.mediaType);
      if (types.length > 1 && !types.contains(normType)) continue;
      if (letters.length > 1 && !_matchesAnyLetter(anime.title, letters)) continue;
      items.add(anime);
    }
    return SourceAnswer(MediaSource.malPage, items, hasMore: result.hasNext);
  }

  /// One MyAnimeList entry by id, as a search hit; null when the id does not exist.
  Future<Anime?> _idHit(String category, String query) async {
    final id = int.tryParse(query.trim());
    if (id == null || id <= 0) return null;
    try {
      final result = await MalApi().searchById(id, category: category);
      return result.data.isEmpty ? null : result.data.first;
    } catch (_) {
      return null;
    }
  }

  Future<({List<Anime> items, bool hasMore})> _jikanPageOf(
    String category,
    String query,
    SearchFilters filters,
    int pageNumber,
  ) async {
    final source = JikanClient.instance.source ?? JikanSource.instance;
    await source.ready;
    return _fanOut(filters, (branch) async {
      // jikan-edge answers 400 to genres_exclude and producers; MyAnimeList's search
      // page answers those.
      if (source.active == DataSource.jikan &&
          (branch.genresOut.isNotEmpty || branch.producers.length == 1)) {
        throw UnsupportedError('jikan-edge does not support genres_exclude or producers');
      }
      return _jikanSinglePageOf(category, query, branch, pageNumber);
    });
  }

  Future<({List<Anime> items, bool hasMore})> _jikanSinglePageOf(
    String category,
    String query,
    SearchFilters filters,
    int pageNumber,
  ) async {
    final jikan = JikanApi();
    final manga = category == SearchCategory.manga;
    final text = query.isEmpty ? null : query;
    final minScore = filters.integer(FilterKey.score)?.toDouble();
    final genres = _ids(filters.genresIn);
    final genresExclude = _ids(filters.genresOut);
    final producers = filters.producers.length == 1 ? filters.producers.first.toString() : null;
    final magazines = filters.magazines.length == 1 ? filters.magazines.first.toString() : null;
    final sfw = !Preferences.general.nsfw;
    final sort = filters.text(FilterKey.sort);
    final seasonBounds = filters.seasonDateBounds;
    final startDate = filters.text(FilterKey.startDate) ?? seasonBounds?.start;
    final endDate = filters.text(FilterKey.endDate) ?? seasonBounds?.end;
    final types = filters.types;
    final singleType = types.length == 1 ? types.first : null;
    final statuses = filters.statuses;
    final singleStatus = statuses.length == 1 ? statuses.first : null;
    final ratings = filters.ratings;
    final singleRating = ratings.length == 1 ? ratings.first : null;
    final letters = filters.letters;
    final singleLetter = letters.length == 1 ? letters.first : null;
    final result = manga
        ? await jikan.getMangaSearchPaged(
            q: text,
            page: pageNumber,
            type: singleType,
            status: singleStatus,
            orderBy: filters.text(FilterKey.orderBy),
            sort: sort,
            minScore: minScore,
            letter: singleLetter,
            genres: genres,
            genresExclude: genresExclude,
            magazines: magazines,
            startDate: startDate,
            endDate: endDate,
          )
        : await jikan.getAnimeSearchPaged(
            q: text,
            page: pageNumber,
            type: _enumByValue(AnimeSearchQueryType.values, (e) => e.value, singleType),
            status: _enumByValue(AnimeSearchQueryStatus.values, (e) => e.value, singleStatus),
            rating: _enumByValue(AnimeSearchQueryRating.values, (e) => e.value, singleRating),
            orderBy: _enumByValue(AnimeSearchQueryOrderBy.values, (e) => e.value, filters.text(FilterKey.orderBy)),
            sort: _enumByValue(SearchQuerySort.values, (e) => e.value, sort),
            minScore: minScore,
            letter: singleLetter,
            genres: genres,
            genresExclude: genresExclude,
            producers: producers,
            startDate: startDate,
            endDate: endDate,
          );
    final producersIn = filters.producers;
    final producersOut = filters.producersOut;
    final magazinesIn = filters.magazines;
    final magazinesOut = filters.magazinesOut;
    final items = <Anime>[];
    for (final raw in result.data) {
      final normRating = normalizeRating(raw.rating);
      if (ratings.length > 1 && !ratings.contains(normRating)) continue;
      if (producersIn.length > 1 || producersOut.isNotEmpty) {
        final rawIds = {
          for (final p in raw.studios ?? const []) if (p.malId != null) p.malId!,
          for (final p in raw.producers ?? const []) if (p.malId != null) p.malId!,
        };
        if (producersIn.length > 1 && !producersIn.any(rawIds.contains)) continue;
        if (producersOut.any(rawIds.contains)) continue;
      }
      if (magazinesIn.length > 1 || magazinesOut.isNotEmpty) {
        final rawIds = {
          for (final m in raw.serializations ?? const []) if (m.malId != null) m.malId!,
        };
        if (magazinesIn.length > 1 && !magazinesIn.any(rawIds.contains)) continue;
        if (magazinesOut.any(rawIds.contains)) continue;
      }
      final anime = jikanToAnime(raw);
      if (sfw && anime.isAdult) continue;
      final normType = normalizeMediaType(anime.mediaType);
      if (types.length > 1 && !types.contains(normType)) continue;
      final normStatus = normalizeStatus(anime.status);
      if (statuses.length > 1 && !statuses.contains(normStatus)) continue;
      if (letters.length > 1 && !_matchesAnyLetter(anime.title, letters)) continue;
      items.add(anime);
    }
    return (items: items, hasMore: result.hasNextPage);
  }

  static void _sortMergedResults(List<Anime> items, SearchFilters filters) {
    final orderBy = filters.text(FilterKey.orderBy);
    final asc = filters.text(FilterKey.sort) == 'asc';
    int dir(int cmp) => asc ? cmp : -cmp;
    items.sort((a, b) {
      return switch (orderBy) {
        'title' => dir(a.title.toLowerCase().compareTo(b.title.toLowerCase())),
        'members' => dir(a.members.compareTo(b.members)),
        'popularity' => dir((a.popularity ?? 1 << 30).compareTo(b.popularity ?? 1 << 30)),
        'rank' => dir((a.rank ?? 1 << 30).compareTo(b.rank ?? 1 << 30)),
        'start_date' => dir((a.startDate ?? '').compareTo(b.startDate ?? '')),
        'end_date' => dir((a.endDate ?? '').compareTo(b.endDate ?? '')),
        'episodes' => dir((a.numEpisodes ?? 0).compareTo(b.numEpisodes ?? 0)),
        'score' => dir(a.score.compareTo(b.score)),
        _ => b.score.compareTo(a.score),
      };
    });
  }

  @visibleForTesting
  static String normalizeStatus(String? raw) {
    if (raw == null) return '';
    final lower = raw.trim().toLowerCase();
    if (lower.contains('airing') && !lower.contains('finished')) return 'airing';
    if (lower.contains('finished') || lower == 'complete') return 'complete';
    if (lower.contains('not yet') || lower == 'upcoming') return 'upcoming';
    if (lower.contains('publishing')) return 'publishing';
    if (lower.contains('hiatus')) return 'hiatus';
    if (lower.contains('discontinued')) return 'discontinued';
    return lower;
  }

  @visibleForTesting
  static String normalizeRating(String? raw) {
    if (raw == null) return '';
    final lower = raw.trim().toLowerCase();
    if (lower.startsWith('pg-13') || lower.startsWith('pg13')) return 'pg13';
    if (lower.startsWith('pg')) return 'pg';
    if (lower.startsWith('g')) return 'g';
    if (lower.startsWith('r+') || lower.startsWith('rplus')) return 'r';
    if (lower.startsWith('rx')) return 'rx';
    if (lower.startsWith('r')) return 'r17';
    return lower;
  }

  static bool _matchesAnyLetter(String title, List<String> letters) {
    final trimmed = title.trimLeft();
    if (trimmed.isEmpty) return false;
    final first = trimmed[0].toUpperCase();
    final isAlpha = first.codeUnitAt(0) >= 65 && first.codeUnitAt(0) <= 90;
    for (final letter in letters) {
      if (letter == '.' ? !isAlpha : first == letter.toUpperCase()) return true;
    }
    return false;
  }

  @visibleForTesting
  static String normalizeMediaType(String? raw) {
    if (raw == null) return '';
    final lower = raw.trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
    return switch (lower) {
      'tvspecial' => 'tv_special',
      'doujinshi' => 'doujin',
      'oneshot' => 'oneshot',
      'lightnovel' => 'lightnovel',
      _ => lower,
    };
  }

  static String? _ids(List<int> ids) => ids.isEmpty ? null : ids.join(',');

  static T? _enumByValue<T>(List<T> values, String Function(T) valueOf, String? value) {
    if (value == null) return null;
    for (final candidate in values) {
      if (valueOf(candidate) == value) return candidate;
    }
    return null;
  }

  @visibleForTesting
  static Anime jikanToAnime(jikan_model.JikanAnime j) {
    return Anime(
      id: j.malId ?? 0,
      title: j.title ?? '',
      imageUrl: j.images?.jpg?.largeImageUrl ?? j.images?.jpg?.imageUrl ?? '',
      score: (j.score ?? 0.0).toDouble(),
      members: (j.members ?? 0).toInt(),
      rank: j.rank,
      popularity: j.popularity,
      synopsis: j.synopsis,
      numEpisodes: j.episodes,
      numVolumes: j.volumes,
      startDate: j.aired?.from,
      endDate: j.aired?.to,
      mediaType: j.type,
      status: j.status,
      broadcast: j.broadcast != null && j.broadcast!.day != null
          ? Broadcast(
              dayOfTheWeek: j.broadcast!.day!.toLowerCase(),
              startTime: j.broadcast!.time ?? '',
            )
          : null,
      genres: [
        ...(j.genres ?? []).map((g) => g.name ?? ''),
        ...(j.themes ?? []).map((g) => g.name ?? ''),
      ],
      nsfw: Anime.nsfwFromJikanRating(j.rating),
      alternativeTitles: j.titleEnglish != null || j.titleJapanese != null || (j.titleSynonyms?.isNotEmpty ?? false)
          ? AlternativeTitles(en: j.titleEnglish, ja: j.titleJapanese, synonyms: j.titleSynonyms)
          : null,
      numChapters: j.chapters,
      favorites: j.favorites,
    );
  }

  // --- Characters and people ---------------------------------------------------------------

  Future<void> _people(SearchPage page, String query) async {
    final answer = await _jikanOrMalPage(
      page.category,
      query,
      jikan: () => _peoplePage(page.category, query, 1),
      malPage: () => _malPageOf(page.category, query, SearchFilters.empty, 1),
    );
    page.source = answer.source;
    page.media = answer.items;
    page.hasMore = answer.hasMore;
  }

  Future<({List<Anime> items, bool hasMore})> _peoplePage(
      String category, String query, int pageNumber) async {
    final jikan = JikanApi();
    if (category == SearchCategory.character) {
      final result = await jikan.searchCharactersPaged(q: query, page: pageNumber);
      return (
        items: [
          for (final c in result.data)
            Anime(
              id: c.malId ?? 0,
              title: c.name ?? '',
              imageUrl: c.images?.jpg?.imageUrl ?? '',
              score: (c.favorites ?? 0).toDouble(),
              members: c.favorites ?? 0,
            ),
        ],
        hasMore: result.hasNextPage,
      );
    }
    final result = await jikan.searchPeoplePaged(q: query, page: pageNumber);
    return (
      items: [
        for (final p in result.data)
          Anime(
            id: p.malId ?? 0,
            title: p.name ?? '',
            imageUrl: p.images?.jpg?.imageUrl ?? '',
            score: (p.favorites ?? 0).toDouble(),
            members: p.favorites ?? 0,
          ),
      ],
      hasMore: result.hasNextPage,
    );
  }

  // --- Forum --------------------------------------------------------------------------------

  Future<void> _forum(SearchPage page, String query, SearchFilters filters) async {
    page._forumOffset = 0;
    page.forum = await _forumTopics(query, filters, 0);
    page.hasMore = page.forum.length >= _forumPageSize;
  }

  Future<List<ForumTopicsData>> _forumTopics(String query, SearchFilters filters, int offset) async {
    final result = await MalForumApi().getForumTopics(
      q: query.isEmpty ? null : query,
      boardId: filters.integer(FilterKey.boardId),
      subboardId: filters.integer(FilterKey.subboardId),
      topicUserName: filters.text(FilterKey.topicUser),
      userName: filters.text(FilterKey.user),
      limit: _forumPageSize,
      offset: offset,
    );
    return result?.data ?? [];
  }

  // --- Users ---------------------------------------------------------------------------------

  Future<void> _users(SearchPage page, String query, SearchFilters filters) async {
    page._userOffset = 0;
    final probe = _probeUser(query);
    page.users = await _userPage(query, filters, 0);
    page.hasMore = page.users.length >= _userPageSize;
    final found = await probe;
    final exact = page.users.any((u) => u.username.toLowerCase() == query.trim().toLowerCase());
    page.foundUser = exact ? null : found;
  }

  /// MyAnimeList's user search. Its API has no filters, so with filters on the search page is
  /// read directly (the shared route only takes the text).
  Future<List<MalUserNode>> _userPage(String query, SearchFilters filters, int offset) async {
    if (filters.isEmpty) {
      final result = await MwlApi.i.searchUsers(query, offset: offset);
      return result?.users ?? [];
    }
    final params = <String, String>{
      'cat': 'user',
      if (query.isNotEmpty) 'q': query,
      if (filters.text(FilterKey.location) != null) 'loc': filters.text(FilterKey.location)!,
      if (filters.integer(FilterKey.ageLow) != null) 'agelow': '${filters.integer(FilterKey.ageLow)}',
      if (filters.integer(FilterKey.ageHigh) != null) 'agehigh': '${filters.integer(FilterKey.ageHigh)}',
      if (filters.integer(FilterKey.gender) != null) 'g': '${filters.integer(FilterKey.gender)}',
      'show': '$offset',
    };
    final response = await http.get(Uri.https('myanimelist.net', '/users.php', params));
    if (response.statusCode != 200) throw Exception('User search failed (${response.statusCode})');
    return compute(_parseUsers, response.body);
  }

  /// The profile of [query] when it exists on MyAnimeList, else null: MyAnimeList's own
  /// profile page (`/profile/<name>`, 200 or 404), so the shortcut works without Jikan
  /// (Tenrai has no user endpoints). The name keeps MyAnimeList's casing (`og:url`). Any
  /// failure answers null: the shortcut is a bonus.
  Future<String?> _probeUser(String query) async {
    final name = query.trim();
    if (!looksLikeUsername(name)) return null;
    try {
      final response = await profileGet(
              Uri.https('myanimelist.net', '/profile/${Uri.encodeComponent(name)}'))
          .timeout(profileProbeTimeout);
      if (response.statusCode != 200) return null;
      return canonicalProfileName(response.body, name);
    } catch (_) {
      return null;
    }
  }

  // --- Clubs, articles, stacks ---------------------------------------------------------------

  Future<void> _clubs(SearchPage page, String query) async {
    page._clubPage = 1;
    final result = await MwlApi.i.searchClubs(query, page: 1);
    page.clubs = (result?['clubs'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
    page.hasMore = page.clubs.isNotEmpty;
  }

  Future<void> _articles(SearchPage page, String query, SearchFilters filters) async {
    page._articlePage = 1;
    final result = await _articlePage(page.category, query, filters, 1);
    page.articles = result?.newsorfeatured ?? [];
    page.hasMore = _hasNext(result);
  }

  Future<AnimeNewsOrFeaturedResult?> _articlePage(
    String category,
    String query,
    SearchFilters filters,
    int pageNumber,
  ) {
    return articleFetch(category: category, query: query, tag: filters.text(FilterKey.tag), page: pageNumber);
  }

  static bool _hasNext(AnimeNewsOrFeaturedResult? result) {
    final next = result?.paging.next;
    return next != null && next.isNotEmpty;
  }

  Future<void> _stacks(SearchPage page, String query, SearchFilters filters) async {
    page._stackPage = 1;
    page.stacks = await MwlApi.i.searchInterestStacks(
      query,
      type: filters.text(FilterKey.stackType),
      page: 1,
    );
    page.hasMore = page.stacks.length >= _stackPageSize;
  }

  /// Up to [limit] titles for the autocomplete under the search field. Uses the MyAnimeList
  /// search (one small request) for three letters or more.
  Future<List<Anime>> suggest(String category, String query, {int limit = 6}) async {
    final text = query.trim();
    if (text.length < 3) return const [];
    const fields = ['id', 'title', 'main_picture', 'media_type'];
    final result = category == SearchCategory.manga
        ? await MalApi().searchMangaResult(text, limit: limit, fields: fields)
        : await MalApi().searchAnimeResult(text, limit: limit, fields: fields);
    return result.data;
  }
}

List<MalUserNode> _parseUsers(String body) =>
    HtmlParsers.parseUserSearch(html_parser.parse(body)).users;

final RegExp _ogProfileUrl = RegExp(
    r"""<meta\s+property=["']og:url["']\s+content=["']https?://myanimelist\.net/profile/([^"'/?#]+)""");

/// The user name of a MyAnimeList profile page as MyAnimeList spells it (from its `og:url`
/// meta tag, in the page head), else [typed].
@visibleForTesting
String canonicalProfileName(String body, String typed) {
  final head = body.length > 40000 ? body.substring(0, 40000) : body;
  final match = _ogProfileUrl.firstMatch(head)?.group(1);
  if (match == null || match.isEmpty) return typed;
  try {
    final name = Uri.decodeComponent(match);
    return name.toLowerCase() == typed.toLowerCase() ? name : typed;
  } catch (_) {
    return typed;
  }
}
