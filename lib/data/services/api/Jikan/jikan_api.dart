import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_client.dart';
import 'dart:convert';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_character.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_episode.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_forum.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_news.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_picture.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_staff.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_statistics.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_videos.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_animeuserupdate.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_characterfull.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_fallbacks.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_genre.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_json.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_personfull.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_producer.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_producerfull.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/api/MAL/models/paging.dart';
import 'package:mywatchlist/data/services/api/MAL/models/search_result.dart';
import 'package:mywatchlist/data/services/api/jikan_source.dart';

enum AnimeForumFilter {
  all,
  episode,
  other,
}

String getAnimeForumFilterValue(AnimeForumFilter filter) {
  switch (filter) {
    case AnimeForumFilter.all:
      return 'all';
    case AnimeForumFilter.episode:
      return 'episode';
    case AnimeForumFilter.other:
      return 'other';
  }
}

enum AnimeSearchQueryType {
  tv,
  movie,
  ova,
  special,
  ona,
  music,
  cm,
  pv,
  tvSpecial
}

extension AnimeSearchQueryTypeExtension on AnimeSearchQueryType {
  String get value {
    switch (this) {
      case AnimeSearchQueryType.tv:
        return "tv";
      case AnimeSearchQueryType.movie:
        return "movie";
      case AnimeSearchQueryType.ova:
        return "ova";
      case AnimeSearchQueryType.special:
        return "special";
      case AnimeSearchQueryType.ona:
        return "ona";
      case AnimeSearchQueryType.music:
        return "music";
      case AnimeSearchQueryType.cm:
        return "cm";
      case AnimeSearchQueryType.pv:
        return "pv";
      case AnimeSearchQueryType.tvSpecial:
        return "tv_special";
    }
  }
}

enum AnimeSearchQueryStatus { airing, complete, upcoming }

extension AnimeSearchQueryStatusExtension on AnimeSearchQueryStatus {
  String get value {
    switch (this) {
      case AnimeSearchQueryStatus.airing:
        return "airing";
      case AnimeSearchQueryStatus.complete:
        return "complete";
      case AnimeSearchQueryStatus.upcoming:
        return "upcoming";
    }
  }
}

enum AnimeSearchQueryRating { g, pg, pg13, r17, r, rx }

extension AnimeSearchQueryRatingExtension on AnimeSearchQueryRating {
  String get value {
    switch (this) {
      case AnimeSearchQueryRating.g:
        return "g";
      case AnimeSearchQueryRating.pg:
        return "pg";
      case AnimeSearchQueryRating.pg13:
        return "pg13";
      case AnimeSearchQueryRating.r17:
        return "r17";
      case AnimeSearchQueryRating.r:
        return "r";
      case AnimeSearchQueryRating.rx:
        return "rx";
    }
  }
}

enum AnimeSearchQueryOrderBy {
  malId,
  title,
  startDate,
  endDate,
  episodes,
  score,
  scoredBy,
  rank,
  popularity,
  members,
  favorites
}

extension AnimeSearchQueryOrderByExtension on AnimeSearchQueryOrderBy {
  String get value {
    switch (this) {
      case AnimeSearchQueryOrderBy.malId:
        return "mal_id";
      case AnimeSearchQueryOrderBy.title:
        return "title";
      case AnimeSearchQueryOrderBy.startDate:
        return "start_date";
      case AnimeSearchQueryOrderBy.endDate:
        return "end_date";
      case AnimeSearchQueryOrderBy.episodes:
        return "episodes";
      case AnimeSearchQueryOrderBy.score:
        return "score";
      case AnimeSearchQueryOrderBy.scoredBy:
        return "scored_by";
      case AnimeSearchQueryOrderBy.rank:
        return "rank";
      case AnimeSearchQueryOrderBy.popularity:
        return "popularity";
      case AnimeSearchQueryOrderBy.members:
        return "members";
      case AnimeSearchQueryOrderBy.favorites:
        return "favorites";
    }
  }
}

enum SearchQuerySort { desc, asc }

extension SearchQuerySortExtension on SearchQuerySort {
  String get value {
    switch (this) {
      case SearchQuerySort.desc:
        return "desc";
      case SearchQuerySort.asc:
        return "asc";
    }
  }
}

enum GenreCategory { anime, manga }

extension GenreCategoryExtension on GenreCategory {
  String get value {
    switch (this) {
      case GenreCategory.anime:
        return "anime";
      case GenreCategory.manga:
        return "manga";
    }
  }
}

enum GenreQueryFilter { genres, explicitGenres, themes, demographics }

extension GenreQueryFilterExtension on GenreQueryFilter {
  String get value {
    switch (this) {
      case GenreQueryFilter.genres:
        return "genres";
      case GenreQueryFilter.explicitGenres:
        return "explicit_genres";
      case GenreQueryFilter.themes:
        return "themes";
      case GenreQueryFilter.demographics:
        return "demographics";
    }
  }
}

enum ProducersQueryOrderBy { malId, count, favorites, established }

extension ProducersQueryOrderByExtension on ProducersQueryOrderBy {
  String get value {
    switch (this) {
      case ProducersQueryOrderBy.malId:
        return "mal_id";
      case ProducersQueryOrderBy.count:
        return "count";
      case ProducersQueryOrderBy.favorites:
        return "favorites";
      case ProducersQueryOrderBy.established:
        return "established";
    }
  }
}

class JikanApi {
  static const String _baseUrl = Constants.jikanV4anime;
  static const String _jikanv4 = Constants.jikanV4;
  Future<List<Anime>> getSeasonNow(
      {String filter = 'tv', int limit = 25}) async {
    const String baseUrl = Constants.jikanSeasonGetNow;
    final response = await JikanClient.instance.get(Uri.parse(baseUrl));

    if (response.statusCode == 200) {
      var data = (json.decode(response.body)['data'] as List<dynamic>? ?? const []);
      var list = data
          .whereType<Map>()
          .map((anime) => Anime.fromJikanJson(Map<String, dynamic>.from(anime)))
          .toList();
      if (filter.isNotEmpty) {
        final f = filter.toLowerCase();
        final filtered = list.where((a) => (a.mediaType ?? '').toLowerCase() == f).toList();
        if (filtered.isNotEmpty) list = filtered;
      }
      return limit > 0 ? list.take(limit).toList() : list;
    } else {
      throw Exception('Failed to load current season data');
    }
  }

  Future<List<Anime>> getSeasonUpcoming(
      {String filter = 'tv', int limit = 25}) async {
    const String baseUrl = Constants.jikanSeasonUpcoming;
    final response = await JikanClient.instance.get(Uri.parse(baseUrl));

    if (response.statusCode == 200) {
      var data = (json.decode(response.body)['data'] as List<dynamic>? ?? const []);
      var list = data
          .whereType<Map>()
          .map((anime) => Anime.fromJikanJson(Map<String, dynamic>.from(anime)))
          .toList();
      if (filter.isNotEmpty) {
        final f = filter.toLowerCase();
        final filtered = list.where((a) => (a.mediaType ?? '').toLowerCase() == f).toList();
        if (filtered.isNotEmpty) list = filtered;
      }
      return limit > 0 ? list.take(limit).toList() : list;
    } else {
      throw Exception('Failed to load current season data');
    }
  }

  static const Set<String> _validTopAnimeFilters = {
    'airing',
    'upcoming',
    'bypopularity',
    'favorite',
  };

  static const Set<String> _validTopMangaFilters = {
    'publishing',
    'upcoming',
    'bypopularity',
    'favorite',
  };

  Future<List<Anime>> getTopAnime(
      {String type = 'tv', required String filter, int limit = 25}) async {
    const String baseUrl = Constants.jikanTopAnime;
    final uri = _validTopAnimeFilters.contains(filter)
        ? Uri.parse('$baseUrl?filter=$filter')
        : Uri.parse(baseUrl);
    final response = await JikanClient.instance.get(uri);

    if (response.statusCode == 200) {
      var data = (json.decode(response.body)['data'] as List<dynamic>? ?? const []);
      var list = data
          .whereType<Map>()
          .map((anime) => Anime.fromJikanJson(Map<String, dynamic>.from(anime)))
          .toList();
      if (type.isNotEmpty) {
        final t = type.toLowerCase();
        final filtered = list.where((a) => (a.mediaType ?? '').toLowerCase() == t).toList();
        if (filtered.isNotEmpty) list = filtered;
      }
      return limit > 0 ? list.take(limit).toList() : list;
    } else {
      throw Exception('Failed to load current season data');
    }
  }

  /// Largest page Tenrai's anime search/ranking serves (25; `jikan-edge` serves 50).
  static const int topPageSize = 25;

  /// `GET /v1/anime?type=<type>&order_by=score&sort=desc&page=<page>`
  /// (`jikan-edge`'s `/top/anime` does not accept `type`, `limit`, or `sfw`).
  static Uri topAnimeUrl({required String type, required int limit, required int page, bool sfw = false}) =>
      Uri.parse('${Constants.jikanV4anime}?type=$type&order_by=score&sort=desc&page=$page');

  /// One page of top anime by [type] as a [SearchResult] (the shape of a MAL
  /// ranking), paged by [offset]. `paging.next` is the URL of the following
  /// page, loaded by `MalApi.getContentListPage`.
  /// Goes through [JikanClient], so Tenrai answers when Jikan is down.
  ///
  /// [sfw] filters out adult entries (`Rx`) client-side (`jikan-edge` refuses `sfw=true`).
  Future<SearchResult> getTopAnimeResult({
    required String type,
    int limit = topPageSize,
    int offset = 0,
    bool sfw = false,
  }) async {
    final maxPageSize = JikanClient.instance.source?.active == DataSource.jikan ? 50 : topPageSize;
    final size = limit.clamp(1, maxPageSize);
    final page = offset ~/ size + 1;
    final url = topAnimeUrl(type: type, limit: size, page: page, sfw: sfw);
    final response = await JikanClient.instance.get(url);
    if (response.statusCode != 200) {
      throw Exception('Failed to load top anime ($type)');
    }
    final body = json.decode(response.body) as Map<String, dynamic>;
    var data = (body['data'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((a) => Anime.fromJikanJson(Map<String, dynamic>.from(a)))
        .toList();
    if (sfw) {
      data = data.where((a) => !a.isAdult).toList();
    }
    final hasNext = jikanHasNextPage(jikanPagination(body)) == true;
    final next = topAnimeUrl(type: type, limit: size, page: page + 1, sfw: sfw);
    return SearchResult(
      data: data,
      paging: hasNext ? Paging(next: next.toString()) : Paging(),
      url: url.toString(),
    );
  }

  Future<List<Anime>> getTopManga(
      {String type = 'manga',
      String filter = 'favorite',
      int limit = 25}) async {
    const String baseUrl = Constants.jikanTopManga;
    final uri = _validTopMangaFilters.contains(filter)
        ? Uri.parse('$baseUrl?filter=$filter')
        : Uri.parse(baseUrl);
    final response = await JikanClient.instance.get(uri);

    if (response.statusCode == 200) {
      var data = (json.decode(response.body)['data'] as List<dynamic>? ?? const []);
      var list = data
          .whereType<Map>()
          .map((anime) => Anime.fromJikanJson(Map<String, dynamic>.from(anime)))
          .toList();
      if (type.isNotEmpty) {
        final t = type.toLowerCase();
        final filtered = list.where((a) => (a.mediaType ?? '').toLowerCase() == t).toList();
        if (filtered.isNotEmpty) list = filtered;
      }
      return limit > 0 ? list.take(limit).toList() : list;
    } else {
      throw Exception('Failed to load current season data');
    }
  }

  Future<JikanAnime> getAnimeFullById(int malId) async {
    final response =
        await JikanClient.instance.get(Uri.parse('$_baseUrl/$malId/full'));

    if (response.statusCode == 200) {
      var data = json.decode(response.body)['data'] as Map<String, dynamic>;
      return JikanAnime.fromJson(data);
    } else {
      throw Exception('Failed to load anime data');
    }
  }

  Future<List<AnimeCharacter>> getAnimeCharacters(int animeId) async {
    final url = Uri.parse('$_baseUrl/$animeId/characters');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      final List charactersJson = jsonData['data'];
      return charactersJson.map((e) => AnimeCharacter.fromJson(e)).toList();
    } else {
      throw Exception('Failed to load anime characters');
    }
  }

  Future<List<AnimeStaff>> getAnimeStaff(int animeId) async {
    final url = Uri.parse('$_baseUrl/$animeId/staff');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      final List staffJson = jsonData['data'];
      return staffJson.map((e) => AnimeStaff.fromJson(e)).toList();
    } else {
      throw Exception('Failed to load anime staff');
    }
  }

  Future<AnimeEpisodesResponse> getAnimeEpisodes(int animeId,
      {int page = 1}) async {
    final url = Uri.parse('$_baseUrl/$animeId/episodes?page=$page');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return AnimeEpisodesResponse.fromJson(jsonData);
    } else {
      throw Exception('Failed to load anime episodes');
    }
  }

  Future<AnimeNewsResponse> getAnimeNews(int animeId,
      {int page = 1, String category = "anime"}) async {
    final base = category == "manga" ? '$_jikanv4/manga' : _baseUrl;
    final query = page > 1 ? '?page=$page' : '';
    final url = Uri.parse('$base/$animeId/news$query');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return AnimeNewsResponse.fromJson(jsonData);
    } else {
      throw Exception('Failed to load $category news');
    }
  }

  /// Forum topics of a title. Prefers MyAnimeList's live forum HTML
  /// ([JikanFallbacks.forum]) because Tenrai only serves episode threads and
  /// `jikan-edge` drops `>= 1,000` reply counts (`null`) and omits
  /// `lastComment.date`, falling back to `jikan-edge` only if MAL HTML fails.
  Future<AnimeForumResponse> getAnimeForum(int animeId, AnimeForumFilter filter,
      {String category = "anime"}) async {
    if (filter != AnimeForumFilter.all) {
      return _getAnimeForum(animeId, filter, category: category);
    }
    try {
      final mal = await JikanFallbacks.forum(animeId, category);
      return AnimeForumResponse(data: mal);
    } catch (_) {
      return _getAnimeForum(animeId, filter, category: category);
    }
  }

  Future<AnimeForumResponse> _getAnimeForum(int animeId, AnimeForumFilter filter,
      {String category = "anime"}) async {
    final base = category == "manga" ? '$_jikanv4/manga' : _baseUrl;
    final query = filter == AnimeForumFilter.all
        ? ''
        : '?filter=${getAnimeForumFilterValue(filter)}';
    final url = Uri.parse('$base/$animeId/forum$query');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return AnimeForumResponse.fromJson(jsonData);
    } else {
      throw Exception('Failed to load $category forum');
    }
  }

  Future<AnimeVideos> getAnimeVideos(int animeId) async {
    final url = Uri.parse('$_baseUrl/$animeId/videos');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return AnimeVideos.fromJson(jsonData['data']);
    } else {
      debugPrint('Jikan API error: ${response.statusCode} for $url');
      throw Exception('Failed to load anime videos (${response.statusCode})');
    }
  }

  Future<AnimePicturesResponse> getAnimePictures(int animeId,
      {String category = "anime"}) async {
    final base = category == "manga" ? '$_jikanv4/manga' : _baseUrl;
    final url = Uri.parse('$base/$animeId/pictures');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return AnimePicturesResponse.fromJson(jsonData);
    } else {
      throw Exception('Failed to load $category pictures');
    }
  }

  /// Recommendations from Jikan / Tenrai (`/{anime|manga}/{id}/recommendations`),
  /// normalized across both `jikan-edge` and Tenrai / Jikan v4 shapes.
  Future<List<({int id, String title, String? imageUrl, int votes})>>
      getAnimeRecommendations(int id, {String category = "anime"}) async {
    final base = category == "manga" ? '$_jikanv4/manga' : _baseUrl;
    final url = Uri.parse('$base/$id/recommendations');
    final response = await JikanClient.instance.get(url);
    if (response.statusCode != 200) {
      throw Exception('Failed to load $category recommendations (${response.statusCode})');
    }
    final decoded = jsonDecode(response.body);
    final rawList = decoded is Map ? (decoded['data'] as List?) : null;
    if (rawList == null) return const [];
    final out = <({int id, String title, String? imageUrl, int votes})>[];
    for (final item in rawList) {
      final row = jikanMap(item);
      if (row == null) continue;
      final entry = jikanMap(row['entry']) ?? row;
      final malId = jikanInt(entry['malId'] ?? entry['mal_id'] ?? entry['id']);
      final title = jikanStr(entry['title']) ?? '';
      if (malId == null || title.isEmpty) continue;
      final img = jikanBestImage(entry, preferLarge: true);
      final votes = jikanInt(row['votes']) ?? 0;
      out.add((id: malId, title: title, imageUrl: img, votes: votes));
    }
    return out;
  }

  /// Episode synopsis from Jikan / Tenrai (`/anime/{id}/episodes/{number}`).
  /// Returns null when the source does not expose a synopsis or fails.
  Future<String?> getAnimeEpisodeSynopsis(int animeId, int number) async {
    final url = Uri.parse('$_baseUrl/$animeId/episodes/$number');
    final response = await JikanClient.instance.get(url);
    if (response.statusCode != 200) return null;
    final decoded = jsonDecode(response.body);
    final data = decoded is Map ? jikanMap(decoded['data']) : null;
    return jikanStr(data?['synopsis']);
  }

  static Future<AnimeStatistics> getAnimeStatistics(int animeId,
      {String category = "anime"}) async {
    final base = category == "manga" ? '$_jikanv4/manga' : _baseUrl;
    final url = Uri.parse('$base/$animeId/statistics');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return AnimeStatistics.fromJson(jsonData['data']);
    } else {
      throw Exception('Failed to load $category statistics');
    }
  }

  static Future<AnimeUserUpdatesResponse> getAnimeUserUpdates(int animeId,
      {int page = 1, String category = "anime"}) async {
    final base = category == "manga" ? '$_jikanv4/manga' : _baseUrl;
    final query = page > 1 ? '?page=$page' : '';
    final url = Uri.parse('$base/$animeId/userupdates$query');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return AnimeUserUpdatesResponse.fromJson(jsonData);
    } else {
      throw Exception('Failed to load $category user updates');
    }
  }

  Future<AnimeReviewsResponse> getAnimeReviews(int animeId,
      {int page = 1,
      bool? preliminary,
      bool? spoilers,
      String category = "anime"}) async {
    final queryParameters = {
      'page': page.toString(),
      if (preliminary != null) 'preliminary': preliminary.toString(),
      if (spoilers != null) 'spoilers': spoilers.toString(),
    };

    final base = category == "manga" ? '$_jikanv4/manga' : _baseUrl;
    final url = Uri.parse('$base/$animeId/reviews')
        .replace(queryParameters: queryParameters);
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return AnimeReviewsResponse.fromJson(jsonData);
    } else {
      throw Exception('Failed to load $category reviews');
    }
  }

  Future<({List<JikanAnime> data, bool hasNextPage})> getAnimeSearchPaged({
    int? page,
    String? q,
    AnimeSearchQueryType? type,
    double? score,
    double? minScore,
    AnimeSearchQueryStatus? status,
    AnimeSearchQueryRating? rating,
    String? genres,
    String? genresExclude,
    String? producers,
    AnimeSearchQueryOrderBy? orderBy,
    SearchQuerySort? sort,
    String? letter,
    String? startDate,
    String? endDate,
  }) async {
    final queryParameters = <String, String>{
      if (page != null) 'page': page.toString(),
      if (q != null) 'q': q,
      if (type != null) 'type': type.value,
      if (score != null) 'score': score.toString(),
      if (minScore != null) 'min_score': minScore.toString(),
      if (status != null) 'status': status.value,
      if (rating != null) 'rating': rating.value,
      if (genres != null) 'genres': genres,
      if (genresExclude != null) 'genres_exclude': genresExclude,
      if (producers != null) 'producers': producers,
      if (orderBy != null) 'order_by': orderBy.value,
      if (sort != null) 'sort': sort.value,
      if (letter != null) 'letter': letter,
      if (startDate != null) 'start_date': startDate,
      if (endDate != null) 'end_date': endDate,
    };

    final url = Uri.parse(_baseUrl).replace(
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
    );
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body) as Map<String, dynamic>;
      final list = ((jsonData['data'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => JikanAnime.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final hasNext = jikanHasNextPage(jikanPagination(jsonData)) ?? false;
      return (data: list, hasNextPage: hasNext);
    } else {
      throw Exception('Failed to search anime (${response.statusCode})');
    }
  }

  Future<List<JikanAnime>> getAnimeSearch({
    bool? unapproved,
    int? page,
    int? limit,
    String? q,
    AnimeSearchQueryType? type,
    double? score,
    double? minScore,
    double? maxScore,
    AnimeSearchQueryStatus? status,
    AnimeSearchQueryRating? rating,
    bool? sfw,
    String? genres,
    String? genresExclude,
    AnimeSearchQueryOrderBy? orderBy,
    SearchQuerySort? sort,
    String? letter,
    String? producers,
    String? startDate,
    String? endDate,
  }) async {
    final result = await getAnimeSearchPaged(
      page: page,
      q: q,
      type: type,
      score: score,
      minScore: minScore,
      status: status,
      rating: rating,
      genres: genres,
      genresExclude: genresExclude,
      producers: producers,
      orderBy: orderBy,
      sort: sort,
      letter: letter,
      startDate: startDate,
      endDate: endDate,
    );
    return result.data;
  }

  Future<GenreResponse> getGenre(GenreCategory category,
      {GenreQueryFilter? filter}) async {
    final queryParameters = {
      if (filter != null) 'filter': filter.value,
    };

    final url = Uri.parse('$_jikanv4/genres/${category.value}')
        .replace(queryParameters: queryParameters);
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return GenreResponse.fromJson(jsonData);
    } else {
      throw Exception('Failed to load genres');
    }
  }

  Future<CharacterFull> getCharacterFullById(int id) async {
    final url = Uri.parse('$_jikanv4/characters/$id/full');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return CharacterFull.fromJson(jsonData['data']);
    } else {
      throw Exception('Failed to load character details');
    }
  }

  Future<PersonFull> getPersonFullById(int id) async {
    final url = Uri.parse('$_jikanv4/people/$id/full');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return PersonFull.fromJson(jsonData['data']);
    } else {
      throw Exception('Failed to load person details');
    }
  }

  Future<ProducerFull> getProducerFullById(int id) async {
    final url = Uri.parse('$_jikanv4/producers/$id/full');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return ProducerFull.fromJson(jsonData['data']);
    } else {
      throw Exception('Failed to load producer details');
    }
  }

  Future<ProducersResponse> getProducers({
    int? page,
    int? limit,
    String? q,
    ProducersQueryOrderBy? orderBy,
    SearchQuerySort? sort,
    String? letter,
  }) async {
    final queryParameters = <String, String>{
      if (q != null) 'q': q,
      if (page != null) 'page': page.toString(),
      if (limit != null) 'limit': limit.toString(),
      if (orderBy != null) 'order_by': orderBy.value,
      if (sort != null) 'sort': sort.value,
      if (letter != null) 'letter': letter,
    };

    final url = Uri.parse('$_jikanv4/producers').replace(
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
    );
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return ProducersResponse.fromJson(jsonData);
    } else {
      throw Exception('Failed to load producers');
    }
  }

  // ---- Manga endpoints ----

  Future<({List<JikanAnime> data, bool hasNextPage})> getMangaSearchPaged({
    int? page,
    String? q,
    String? type,
    double? score,
    double? minScore,
    String? status,
    String? genres,
    String? genresExclude,
    String? orderBy,
    String? sort,
    String? letter,
    String? magazines,
    String? startDate,
    String? endDate,
  }) async {
    final queryParameters = <String, String>{
      if (page != null) 'page': page.toString(),
      if (q != null) 'q': q,
      if (type != null) 'type': type,
      if (score != null) 'score': score.toString(),
      if (minScore != null) 'min_score': minScore.toString(),
      if (status != null) 'status': status,
      if (genres != null) 'genres': genres,
      if (genresExclude != null) 'genres_exclude': genresExclude,
      if (orderBy != null) 'order_by': orderBy,
      if (sort != null) 'sort': sort,
      if (letter != null) 'letter': letter,
      if (magazines != null) 'magazines': magazines,
      if (startDate != null) 'start_date': startDate,
      if (endDate != null) 'end_date': endDate,
    };

    final url = Uri.parse('$_jikanv4/manga').replace(
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
    );
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body) as Map<String, dynamic>;
      final list = ((jsonData['data'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => JikanAnime.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final hasNext = jikanHasNextPage(jikanPagination(jsonData)) ?? false;
      return (data: list, hasNextPage: hasNext);
    } else {
      throw Exception('Failed to search manga (${response.statusCode})');
    }
  }

  Future<List<JikanAnime>> getMangaSearch({
    bool? unapproved,
    int? page,
    int? limit,
    String? q,
    String? type,
    double? score,
    double? minScore,
    double? maxScore,
    String? status,
    bool? sfw,
    String? genres,
    String? genresExclude,
    String? orderBy,
    String? sort,
    String? letter,
    String? magazines,
    String? startDate,
    String? endDate,
  }) async {
    final result = await getMangaSearchPaged(
      page: page,
      q: q,
      type: type,
      score: score,
      minScore: minScore,
      status: status,
      genres: genres,
      genresExclude: genresExclude,
      orderBy: orderBy,
      sort: sort,
      letter: letter,
      magazines: magazines,
      startDate: startDate,
      endDate: endDate,
    );
    return result.data;
  }

  Future<JikanAnime> getMangaFullById(int id) async {
    final url = Uri.parse('$_jikanv4/manga/$id/full');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return JikanAnime.fromJson(jsonData['data']);
    } else {
      throw Exception('Failed to load manga data');
    }
  }

  Future<List<Map<String, dynamic>>> getMangaCharacters(int id) async {
    final url = Uri.parse('$_jikanv4/manga/$id/characters');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return (jsonData['data'] as List).cast<Map<String, dynamic>>();
    } else {
      throw Exception('Failed to load manga characters');
    }
  }

  /// Use [getAnimePictures] with `category: "manga"` instead.
  @Deprecated('Use getAnimePictures(id, category: "manga") instead')
  Future<AnimePicturesResponse> getMangaPictures(int id) async {
    return getAnimePictures(id, category: "manga");
  }

  /// Use [getAnimeStatistics] with `category: "manga"` instead.
  @Deprecated('Use getAnimeStatistics(id, category: "manga") instead')
  static Future<AnimeStatistics> getMangaStatistics(int id) async {
    return getAnimeStatistics(id, category: "manga");
  }

  /// Use [getAnimeReviews] with `category: "manga"` instead.
  @Deprecated('Use getAnimeReviews(id, category: "manga") instead')
  Future<AnimeReviewsResponse> getMangaReviews(int id, {int page = 1}) async {
    return getAnimeReviews(id, page: page, category: "manga");
  }

  // ---- Seasons & Schedule endpoints ----

  Future<List<Anime>> getSeasonByYearAndSeason(int year, String season,
      {String? filter, int? limit, int? page, bool? continuing}) async {
    final queryParameters = <String, String>{
      if (page != null) 'page': page.toString(),
      if (continuing != null) 'continuing': continuing.toString(),
    };

    final url = Uri.parse('$_jikanv4/seasons/$year/$season').replace(
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
    );
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      var list = ((jsonData['data'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Anime.fromJikanJson(Map<String, dynamic>.from(e)))
          .toList();
      if (filter != null && filter.isNotEmpty) {
        final f = filter.toLowerCase();
        final filtered = list.where((a) => (a.mediaType ?? '').toLowerCase() == f).toList();
        if (filtered.isNotEmpty) list = filtered;
      }
      if (limit != null && limit > 0) list = list.take(limit).toList();
      return list;
    } else {
      throw Exception('Failed to load season data for $season $year');
    }
  }

  Future<Map<String, dynamic>> getSeasonsList() async {
    final url = Uri.parse('$_jikanv4/seasons');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return jsonData as Map<String, dynamic>;
    } else {
      throw Exception('Failed to load seasons list');
    }
  }

  Future<List<Anime>> getSchedules(
      {String? filter, int? page, int? limit}) async {
    final queryParameters = <String, String>{
      if (filter != null) 'filter': filter,
      if (page != null) 'page': page.toString(),
    };

    final url = Uri.parse('$_jikanv4/schedules').replace(
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
    );
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      var list = ((jsonData['data'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Anime.fromJikanJson(Map<String, dynamic>.from(e)))
          .toList();
      if (limit != null && limit > 0) list = list.take(limit).toList();
      return list;
    } else {
      throw Exception('Failed to load schedules');
    }
  }

  // ---- Search endpoints ----

  Future<({List<CharacterFull> data, bool hasNextPage})> searchCharactersPaged({
    String? q,
    int? page,
  }) async {
    final queryParameters = <String, String>{
      if (q != null) 'q': q,
      if (page != null) 'page': page.toString(),
    };

    final url = Uri.parse('$_jikanv4/characters').replace(
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
    );
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body) as Map<String, dynamic>;
      final list = ((jsonData['data'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => CharacterFull.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final hasNext = jikanHasNextPage(jikanPagination(jsonData)) ?? false;
      return (data: list, hasNextPage: hasNext);
    } else {
      throw Exception('Failed to search characters (${response.statusCode})');
    }
  }

  Future<List<CharacterFull>> searchCharacters({
    String? q,
    int? page,
    int? limit,
    String? orderBy,
    String? sort,
    String? letter,
  }) async {
    final result = await searchCharactersPaged(q: q, page: page);
    return result.data;
  }

  Future<({List<PersonFull> data, bool hasNextPage})> searchPeoplePaged({
    String? q,
    int? page,
  }) async {
    final queryParameters = <String, String>{
      if (q != null) 'q': q,
      if (page != null) 'page': page.toString(),
    };

    final url = Uri.parse('$_jikanv4/people').replace(
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
    );
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body) as Map<String, dynamic>;
      final list = ((jsonData['data'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => PersonFull.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final hasNext = jikanHasNextPage(jikanPagination(jsonData)) ?? false;
      return (data: list, hasNextPage: hasNext);
    } else {
      throw Exception('Failed to search people (${response.statusCode})');
    }
  }

  Future<List<PersonFull>> searchPeople({
    String? q,
    int? page,
    int? limit,
    String? orderBy,
    String? sort,
    String? letter,
  }) async {
    final result = await searchPeoplePaged(q: q, page: page);
    return result.data;
  }

  // ---- Random endpoints ----

  Future<JikanAnime> getRandomAnime() async {
    final url = Uri.parse('$_jikanv4/random/anime');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return JikanAnime.fromJson(jsonData['data']);
    } else {
      throw Exception('Failed to load random anime');
    }
  }

  Future<JikanAnime> getRandomManga() async {
    final url = Uri.parse('$_jikanv4/random/manga');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return JikanAnime.fromJson(jsonData['data']);
    } else {
      throw Exception('Failed to load random manga');
    }
  }

  // ---- User endpoints ----

  Future<Map<String, dynamic>> getUserFullProfile(String username) async {
    final url = Uri.parse('$_jikanv4/users/$username/full');
    final response = await JikanClient.instance.get(url);

    if (response.statusCode == 200) {
      final jsonData = jsonDecode(response.body);
      return jsonData['data'] as Map<String, dynamic>;
    } else {
      throw Exception('Failed to load user profile for $username');
    }
  }
}
