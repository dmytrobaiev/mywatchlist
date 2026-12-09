// ignore_for_file: constant_identifier_names

import 'package:flutter/foundation.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:html/parser.dart' as parser;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'dart:async';
import 'dart:convert';

import 'package:mywatchlist/cache/response_cache.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/enums.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/MAL/mal_connect.dart';
import 'package:mywatchlist/services/api/MAL/models/paging.dart';
import 'package:mywatchlist/services/api/MAL/models/search_result.dart';
import 'package:mywatchlist/services/api/MAL/models/all_search_result.dart';
import 'package:mywatchlist/services/api/MAL/models/my_anime_list_status.dart'
    as mal_status;
import 'package:mywatchlist/services/api/MAL/models/my_manga_list_status.dart'
    as manga_status;
import 'package:mywatchlist/services/api/MAL/scrapper/html_parsers.dart';
import 'package:mywatchlist/user/accounts/provider/account_manager_singleton.dart';
import 'package:mywatchlist/user/user_mal_v2.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';

enum SeasonalAnimeSortOption {
  score,
  numListUsers,
}

enum AnimeListStatus {
  watching,
  completed,
  onHold,
  dropped,
  planToWatch,
}

enum AnimeListSort {
  listScore,
  listUpdatedAt,
  animeTitle,
  animeStartDate,
}

enum MangaListStatus {
  reading,
  completed,
  onHold,
  dropped,
  planToRead,
}

enum MangaListSort {
  listScore,
  listUpdatedAt,
  mangaTitle,
  mangaStartDate,
  mangaId,
}

class MalApi {
  static String? _clientIdOverride;
  static String get clientId => _clientIdOverride ?? Constants.malclientId;
  @visibleForTesting
  static set clientId(String value) => _clientIdOverride = value;
  @visibleForTesting
  static void resetClientIdForTest() => _clientIdOverride = null;
  static const String animeEndPoint = Constants.malanimeEndPoint;
  static const String mangaEndPoint = Constants.malmangaEndPoint;
  static const String animeRankingEndPoint = Constants.malanimeRankingEndPoint;
  static const String mangaRankingEndPoint = Constants.malmangaRankingEndPoint;
  static const String malApiUrl = Constants.malapiUrl;
  static const String animeSeasonalEndPoint =
      Constants.malanimeSeasonalEndPoint;
  static const String animeSuggestedEndPoint =
      Constants.malanimeSuggestedEndPoint;
  static const String mangaSuggestedEndPoint =
      Constants.malmangaSuggestedEndPoint;
  static const String userBaseEndPoint = Constants.maluserBaseEndPoint;
  static const String forumEndPoint = Constants.malforumEndPoint;

  AccountType selectedAcc = AccountType.none;

  static String _cacheUserScope() {
    ResponseCache.ensureSessionHooks();
    if (AccountManagerSingleton().selectedAcc != AccountType.myanimelist) {
      return 'public';
    }
    try {
      final user = UserMalV2.instance;
      if (user.accessToken != null && user.accessToken!.isNotEmpty) {
        final name = user.username;
        if (name != null && name.isNotEmpty) return name.toLowerCase();
        return 'auth';
      }
    } catch (_) {}
    return 'anon';
  }

  static Future<http.Response> _cachedGet(
    String url, {
    required String cacheKey,
    required Duration freshTtl,
    Duration staleTtl = const Duration(hours: 24),
    bool forceRefresh = false,
    bool allowStaleOnError = true,
  }) async {
    ResponseCache.ensureSessionHooks();
    final expiredBefore = _sessionExpired.value;
    final response = await ResponseCache.instance.fetchHttp(
      key: cacheKey,
      url: Uri.parse(url),
      freshTtl: freshTtl,
      staleTtl: staleTtl,
      forceRefresh: forceRefresh || expiredBefore,
      allowStaleOnError: allowStaleOnError,
      networkFetch: (_) => _get(url),
    );
    if (_sessionExpired.value &&
        AccountManagerSingleton().selectedAcc == AccountType.myanimelist) {
      unawaited(ResponseCache.instance.invalidate(cacheKey));
    }
    return response;
  }

  static void invalidateDetailCache(String category, int id) {
    final scope = _cacheUserScope();
    unawaited(ResponseCache.instance.invalidatePrefix('mal:$scope:$category:$id'));
  }

  // Get anime details - GET /anime/{anime_id}
  Future<MalAnime> getAnimeDetails(int animeId, {bool forceRefresh = false}) async {
    final fields = animeDetailFields;

    final url = '$animeEndPoint/$animeId?fields=$fields';
    final scope = _cacheUserScope();

    final response = await _cachedGet(
      url,
      cacheKey: 'mal:$scope:anime:$animeId',
      freshTtl: const Duration(minutes: 3),
      forceRefresh: forceRefresh,
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      return MalAnime.fromJson(data);
    } else {
      debugPrint('MAL API error: ${response.statusCode} for $url');
      throw Exception('Failed to load anime details (${response.statusCode})');
    }
  }

  /// Anime detail fields; [Constants.malAnimeFields] already asks for the
  /// whole list entry (`my_list_status{...}`).
  static const String animeDetailFields = Constants.malAnimeFields;

  /// Manga detail fields; [Constants.malMangaFields] already asks for the
  /// whole list entry.
  static const String mangaDetailFields = Constants.malMangaFields;

  // Get manga details - GET /manga/{manga_id}
  Future<MalAnime> getMangaDetails(int mangaId, {bool forceRefresh = false}) async {
    final fields = mangaDetailFields;

    final url = '$mangaEndPoint/$mangaId?fields=$fields';
    final scope = _cacheUserScope();

    final response = await _cachedGet(
      url,
      cacheKey: 'mal:$scope:manga:$mangaId',
      freshTtl: const Duration(minutes: 3),
      forceRefresh: forceRefresh,
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body) as Map<String, dynamic>;
      return MalAnime.fromJson(data);
    } else {
      debugPrint('MAL API error: ${response.statusCode} for $url');
      throw Exception('Failed to load manga details (${response.statusCode})');
    }
  }

  // Search anime - GET /anime
  Future<SearchResult> searchAnimeResult(String query,
      {int limit = 100,
      int offset = 0,
      List<String>? fields,
      bool forceRefresh = false}) async {
    final encodedQuery = Uri.encodeQueryComponent(query);
    String url = '$animeEndPoint?q=$encodedQuery&limit=$limit&offset=$offset';

    if (fields != null && fields.isNotEmpty) {
      url +=
          "&fields=${fields.reduce((value, element) => ("$value,$element"))}";
    } else {
      url += "&fields=${Constants.malDefaultAnimeListFields}";
    }

    final response = await _cachedGet(
      url,
      cacheKey: 'mal:search:anime:$url',
      freshTtl: const Duration(minutes: 5),
      forceRefresh: forceRefresh,
      allowStaleOnError: false,
    );

    if (response.statusCode == 200) {
      final fullResponse = json.decode(response.body) as Map<String, dynamic>;
      return SearchResult.fromJson(fullResponse);
    } else {
      throw Exception('Failed to search anime');
    }
  }

  Future<List<Anime>> searchAnime(String query,
      {int limit = 100, int offset = 0, List<String>? fields}) async {
    return (await searchAnimeResult(query,
            limit: limit, offset: offset, fields: fields))
        .data;
  }

  // Search manga - GET /manga
  Future<SearchResult> searchMangaResult(String query,
      {int limit = 100,
      int offset = 0,
      List<String>? fields,
      bool forceRefresh = false}) async {
    final encodedQuery = Uri.encodeQueryComponent(query);
    String url = '$mangaEndPoint?q=$encodedQuery&limit=$limit&offset=$offset';

    if (fields != null && fields.isNotEmpty) {
      url +=
          "&fields=${fields.reduce((value, element) => ("$value,$element"))}";
    } else {
      url +=
          "&fields=id,title,main_picture,alternative_titles,start_date,end_date,synopsis,mean,rank,popularity,num_list_users,num_scoring_users,nsfw,media_type,status,genres,my_list_status,num_volumes,num_chapters";
    }

    final response = await _cachedGet(
      url,
      cacheKey: 'mal:search:manga:$url',
      freshTtl: const Duration(minutes: 5),
      forceRefresh: forceRefresh,
      allowStaleOnError: false,
    );

    if (response.statusCode == 200) {
      final fullResponse = json.decode(response.body) as Map<String, dynamic>;
      return SearchResult.fromJson(fullResponse);
    } else {
      throw Exception('Failed to search manga');
    }
  }

  Future<List<Anime>> searchManga(String query,
      {int limit = 100, int offset = 0, List<String>? fields}) async {
    return (await searchMangaResult(query,
            limit: limit, offset: offset, fields: fields))
        .data;
  }

  // Get anime/manga ranking - GET /anime/ranking or /manga/ranking
  static Future<SearchResult> getContentRankingResult(
    dynamic rankingType, {
    int limit = 100,
    int offset = 0,
    String category = "anime",
    List<String>? fields,
    bool forceRefresh = false,
  }) async {
    // MAL answers 400 to ranking_type=ona: Jikan (Tenrai when it is down) serves it.
    if (category == "anime" && rankingType == RankingType.ONA) {
      return JikanApi().getTopAnimeResult(
          type: 'ona', limit: limit, offset: offset, sfw: !Preferences.general.nsfw);
    }
    // Get the ranking type name using enum
    String rankingTypeValue = (category == "anime"
        ? rankingMap[rankingType]
        : mangaRankingMap[rankingType])!;

    // Determine the endpoint based on the category
    String endpoint =
        category == "anime" ? animeRankingEndPoint : mangaRankingEndPoint;

    String url =
        '$endpoint?ranking_type=$rankingTypeValue&limit=$limit&offset=$offset';

    if (fields != null && fields.isNotEmpty) {
      url +=
          "&fields=${fields.reduce((value, element) => ("$value,$element"))}";
    } else {
      url += "&fields=${Constants.malDefaultAnimeListFields}";
    }

    final response = await _cachedGet(
      url,
      cacheKey: 'mal:ranking:${_cacheUserScope()}:$url',
      freshTtl: const Duration(minutes: 15),
      forceRefresh: forceRefresh,
    );

    if (response.statusCode == 200) {
      final fullResponse = json.decode(response.body) as Map<String, dynamic>;
      return SearchResult.fromJson(fullResponse);
    } else {
      throw Exception('Failed to get anime ranking');
    }
  }

  static Future<List<Anime>> getContentRanking(
    dynamic rankingType, {
    int limit = 100,
    int offset = 0,
    String category = "anime",
    List<String>? fields,
  }) async {
    return (await getContentRankingResult(rankingType,
            limit: limit, offset: offset, category: category, fields: fields))
        .data;
  }

  static Future<SearchResult> getCurrentSeasonResult({
    SortType? sortType,
    int limit = 100,
    int offset = 0,
    List<String>? fields,
  }) async {
    return await getAnimeSeasonalResult(
      MalApi.getSeasonType(),
      MalApi.getCurrentSeasonYear(),
      sortType: sortType,
      limit: limit,
      offset: offset,
      fields: fields,
    );
  }

  static Future<List<Anime>> getCurrentSeason({
    SortType? sortType,
    int limit = 100,
    int offset = 0,
    List<String>? fields,
  }) async {
    return (await getCurrentSeasonResult(
            sortType: sortType, limit: limit, offset: offset, fields: fields))
        .data;
  }

  // Get seasonal anime - GET /anime/season/{year}/{season}
  static Future<SearchResult> getAnimeSeasonalResult(
    SeasonType seasonType,
    int year, {
    SortType? sortType,
    int limit = 100,
    int offset = 0,
    List<String>? fields,
    bool forceRefresh = false,
  }) async {
    String season = getSeasonName(seasonType).toLowerCase();
    String sortValue = sortMap[sortType] ?? 'anime_score';

    String url =
        '$animeSeasonalEndPoint/$year/$season?sort=$sortValue&limit=$limit&offset=$offset';

    if (fields != null && fields.isNotEmpty) {
      url += "&fields=${fields.join(',')}";
    } else {
      url += "&fields=${Constants.malDefaultAnimeListFields}";
    }

    final response = await _cachedGet(
      url,
      cacheKey: 'mal:seasonal:${_cacheUserScope()}:$url',
      freshTtl: const Duration(minutes: 15),
      forceRefresh: forceRefresh,
    );

    if (response.statusCode == 200) {
      final fullResponse = json.decode(response.body) as Map<String, dynamic>;
      return SearchResult.fromJson(fullResponse);
    } else {
      throw Exception('Failed to get seasonal anime');
    }
  }

  static Future<List<Anime>> getAnimeSeasonal(
    SeasonType seasonType,
    int year, {
    SortType? sortType,
    int limit = 100,
    int offset = 0,
    List<String>? fields,
  }) async {
    return (await getAnimeSeasonalResult(seasonType, year,
            sortType: sortType, limit: limit, offset: offset, fields: fields))
        .data;
  }

  // Get suggested anime/manga - GET /anime/suggestions or /manga/suggestions
  static Future<SearchResult> getContentSuggestionsResult({
    int limit = 100,
    int offset = 0,
    String category = "anime",
    List<String>? fields,
  }) async {
    // MAL v2 documents no manga suggestions: answer empty at once, no failing call.
    if (category != "anime") return SearchResult();
    String endpoint = animeSuggestedEndPoint;
    String url = '$endpoint?limit=$limit&offset=$offset';

    if (fields != null && fields.isNotEmpty) {
      url +=
          "&fields=${fields.reduce((value, element) => ("$value,$element"))}";
    } else {
      url += "&fields=${Constants.malDefaultAnimeListFields}";
    }

    final response = await _get(url);

    if (response.statusCode == 200) {
      final fullResponse = json.decode(response.body) as Map<String, dynamic>;
      return SearchResult.fromJson(fullResponse);
    } else {
      throw Exception('Failed to get suggested anime');
    }
  }

  static Future<List<Anime>> getContentSuggestions({
    int limit = 100,
    int offset = 0,
    String category = "anime",
    List<String>? fields,
  }) async {
    return (await getContentSuggestionsResult(
            limit: limit, offset: offset, category: category, fields: fields))
        .data;
  }

  // Get user anime list - GET /users/{user_name}/animelist
  Future<SearchResult> getUserAnimeListResult({
    String userName = '@me',
    AnimeListStatus? status,
    AnimeListSort? sort,
    int limit = 1000,
    int offset = 0,
    List<String>? fields,
  }) async {
    String url = '$userBaseEndPoint/$userName/animelist';

    List<String> queryParams = [];

    if (status != null) {
      String statusValue = getAnimeListStatusValue(status);
      queryParams.add('status=$statusValue');
    }

    if (sort != null) {
      String sortValue = getAnimeListSortValue(sort);
      queryParams.add('sort=$sortValue');
    }

    queryParams.add('limit=$limit');
    queryParams.add('offset=$offset');

    if (fields != null && fields.isNotEmpty) {
      queryParams.add('fields=${fields.join(",")}');
    } else {
      queryParams.add(
          'fields=id,title,main_picture,mean,num_list_users,status,media_type,num_episodes,start_date,end_date,list_status{is_rewatching,is_rereading,num_times_rewatched,num_times_reread,priority,rewatch_value,reread_value,start_date,finish_date,tags,comments}');
    }

    if (queryParams.isNotEmpty) {
      url += '?${queryParams.join("&")}';
    }

    final response = await _get(url);

    if (response.statusCode == 200) {
      final fullResponse = json.decode(response.body) as Map<String, dynamic>;
      return SearchResult.fromJson(fullResponse);
    } else {
      throw Exception('Failed to get user anime list');
    }
  }

  Future<List<Anime>> getUserAnimeList({
    String userName = '@me',
    AnimeListStatus? status,
    AnimeListSort? sort,
    int limit = 1000,
    int offset = 0,
    List<String>? fields,
  }) async {
    return (await getUserAnimeListResult(
            userName: userName,
            status: status,
            sort: sort,
            limit: limit,
            offset: offset,
            fields: fields))
        .data;
  }

  // Update anime list status - PUT /anime/{anime_id}/my_list_status
  // MAL requires application/x-www-form-urlencoded format
  Future<mal_status.MyAnimeListStatus?> updateMyAnimeListStatus({
    required int animeId,
    String? status,
    bool? isRewatching,
    int? score,
    int? numWatchedEpisodes,
    int? priority,
    int? numTimesRewatched,
    int? rewatchValue,
    String? tags,
    String? comments,
    String? startDate,
    String? finishDate,
  }) async {
    String url = '$animeEndPoint/$animeId/my_list_status';

    _requireMalAccount('Access token required for updating list status');

    // MAL requires form-urlencoded format, not JSON
    Map<String, String> requestBody = {};

    if (status != null) requestBody['status'] = status;
    if (isRewatching != null) {
      requestBody['is_rewatching'] = isRewatching.toString();
    }
    if (score != null) requestBody['score'] = score.toString();
    if (numWatchedEpisodes != null) {
      requestBody['num_watched_episodes'] = numWatchedEpisodes.toString();
    }
    if (priority != null) requestBody['priority'] = priority.toString();
    if (numTimesRewatched != null) {
      requestBody['num_times_rewatched'] = numTimesRewatched.toString();
    }
    if (rewatchValue != null) {
      requestBody['rewatch_value'] = rewatchValue.toString();
    }
    if (tags != null) requestBody['tags'] = tags;
    if (comments != null) requestBody['comments'] = comments;
    if (startDate != null) requestBody['start_date'] = startDate;
    if (finishDate != null) requestBody['finish_date'] = finishDate;

    final response = await _signedWrite(() => MalConnect.authPut(
          url,
          headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
          body: requestBody,
        ));

    if (response.statusCode == 200) {
      invalidateDetailCache('anime', animeId);
      final responseData = json.decode(response.body) as Map<String, dynamic>;
      if (kDebugMode) {
        print('List status updated successfully: $responseData');
      }
      return mal_status.MyAnimeListStatus.fromJson(responseData);
    } else {
      throw Exception(
          'Failed to update anime list status: ${response.statusCode}');
    }
  }

  // Update manga list status - PUT /manga/{manga_id}/my_list_status
  Future<manga_status.MyMangaListStatus?> updateMyMangaListStatus({
    required int mangaId,
    String? status,
    bool? isRereading,
    int? score,
    int? numVolumesRead,
    int? numChaptersRead,
    int? priority,
    int? numTimesReread,
    int? rereadValue,
    String? tags,
    String? comments,
    String? startDate,
    String? finishDate,
  }) async {
    String url = '$mangaEndPoint/$mangaId/my_list_status';

    _requireMalAccount('Access token required for updating list status');

    Map<String, String> requestBody = {};

    if (status != null) requestBody['status'] = status;
    if (isRereading != null) {
      requestBody['is_rereading'] = isRereading.toString();
    }
    if (score != null) requestBody['score'] = score.toString();
    if (numVolumesRead != null) {
      requestBody['num_volumes_read'] = numVolumesRead.toString();
    }
    if (numChaptersRead != null) {
      requestBody['num_chapters_read'] = numChaptersRead.toString();
    }
    if (priority != null) requestBody['priority'] = priority.toString();
    if (numTimesReread != null) {
      requestBody['num_times_reread'] = numTimesReread.toString();
    }
    if (rereadValue != null) {
      requestBody['reread_value'] = rereadValue.toString();
    }
    if (tags != null) requestBody['tags'] = tags;
    if (comments != null) requestBody['comments'] = comments;
    if (startDate != null) requestBody['start_date'] = startDate;
    if (finishDate != null) requestBody['finish_date'] = finishDate;

    final response = await _signedWrite(() => MalConnect.authPut(
          url,
          headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
          body: requestBody,
        ));

    if (response.statusCode == 200) {
      final responseData = json.decode(response.body) as Map<String, dynamic>;
      if (kDebugMode) {
        print('Manga list status updated successfully: $responseData');
      }
      invalidateDetailCache('manga', mangaId);
      return manga_status.MyMangaListStatus.fromJson(responseData);
    } else {
      throw Exception(
          'Failed to update manga list status: ${response.statusCode}');
    }
  }

  /// Updates an anime list entry and returns it with MAL's own text dates
  /// (`YYYY`, `YYYY-MM`, `YYYY-MM-DD`), which [updateMyAnimeListStatus]'s
  /// model would turn into a `DateTime` and so lose when partial. Dates are
  /// sent as given.
  Future<MyListStatus> saveAnimeListStatus({
    required int animeId,
    String? status,
    bool? isRewatching,
    int? score,
    int? numWatchedEpisodes,
    int? priority,
    int? numTimesRewatched,
    int? rewatchValue,
    String? tags,
    String? comments,
    String? startDate,
    String? finishDate,
  }) async {
    final result = await _saveListStatus('$animeEndPoint/$animeId/my_list_status', {
      'status': status,
      'is_rewatching': isRewatching,
      'score': score,
      'num_watched_episodes': numWatchedEpisodes,
      'priority': priority,
      'num_times_rewatched': numTimesRewatched,
      'rewatch_value': rewatchValue,
      'tags': tags,
      'comments': comments,
      'start_date': startDate,
      'finish_date': finishDate,
    });
    invalidateDetailCache('anime', animeId);
    return result;
  }

  /// Manga counterpart of [saveAnimeListStatus].
  Future<MyListStatus> saveMangaListStatus({
    required int mangaId,
    String? status,
    bool? isRereading,
    int? score,
    int? numVolumesRead,
    int? numChaptersRead,
    int? priority,
    int? numTimesReread,
    int? rereadValue,
    String? tags,
    String? comments,
    String? startDate,
    String? finishDate,
  }) async {
    final result = await _saveListStatus('$mangaEndPoint/$mangaId/my_list_status', {
      'status': status,
      'is_rereading': isRereading,
      'score': score,
      'num_volumes_read': numVolumesRead,
      'num_chapters_read': numChaptersRead,
      'priority': priority,
      'num_times_reread': numTimesReread,
      'reread_value': rereadValue,
      'tags': tags,
      'comments': comments,
      'start_date': startDate,
      'finish_date': finishDate,
    });
    invalidateDetailCache('manga', mangaId);
    return result;
  }

  /// Form body of a list update: only the fields that were given.
  @visibleForTesting
  static Map<String, String> listStatusBody(Map<String, Object?> fields) => {
        for (final e in fields.entries)
          if (e.value != null) e.key: e.value.toString(),
      };

  Future<MyListStatus> _saveListStatus(
      String url, Map<String, Object?> fields) async {
    _requireMalAccount('Access token required for updating list status');
    final body = listStatusBody(fields);
    final response = await _signedWrite(() => MalConnect.authPatch(
          url,
          headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
          body: body,
        ));
    if (response.statusCode == 200) {
      return MyListStatus.fromJson(
          json.decode(response.body) as Map<String, dynamic>);
    }
    throw Exception('Failed to update list status: ${response.statusCode}');
  }

  // Delete anime from list - DELETE /anime/{anime_id}/my_list_status
  Future<void> deleteAnimeFromList(int animeId) async {
    String url = '$animeEndPoint/$animeId/my_list_status';

    _requireMalAccount('Access token required for deleting from list');

    final response = await _signedWrite(() => MalConnect.authDelete(url));

    if (response.statusCode != 200 && response.statusCode != 404) {
      throw Exception(
          'Failed to delete anime from list: ${response.statusCode}');
    }
    invalidateDetailCache('anime', animeId);
  }

  // Delete manga from list - DELETE /manga/{manga_id}/my_list_status
  Future<void> deleteMangaFromList(int mangaId) async {
    String url = '$mangaEndPoint/$mangaId/my_list_status';

    _requireMalAccount('Access token required for deleting from list');

    final response = await _signedWrite(() => MalConnect.authDelete(url));

    if (response.statusCode != 200 && response.statusCode != 404) {
      throw Exception(
          'Failed to delete manga from list: ${response.statusCode}');
    }
    invalidateDetailCache('manga', mangaId);
  }

  // Utility methods
  static SeasonType getSeasonType() {
    final date = DateTime.now();
    final month = date.month;
    final day = date.day;
    SeasonType seasonType;

    if ((month == 12 && day >= 28) ||
        (month == 1) ||
        (month == 2) ||
        (month == 3 && day < 28)) {
      seasonType = SeasonType.WINTER;
    } else if ((month == 3 && day >= 28) ||
        (month == 4) ||
        (month == 5) ||
        (month == 6 && day < 28)) {
      seasonType = SeasonType.SPRING;
    } else if ((month == 6 && day >= 28) ||
        (month == 7) ||
        (month == 8) ||
        (month == 9 && day < 28)) {
      seasonType = SeasonType.SUMMER;
    } else {
      seasonType = SeasonType.FALL;
    }
    return seasonType;
  }

  static String getSeasonName(SeasonType seasonType) {
    switch (seasonType) {
      case SeasonType.WINTER:
        return "Winter";
      case SeasonType.SPRING:
        return "Spring";
      case SeasonType.SUMMER:
        return "Summer";
      case SeasonType.FALL:
        return "Fall";
    }
  }

  static String getRankingTypeValue(RankingType rankingType) {
    switch (rankingType) {
      case RankingType.ALL:
        return "all";
      case RankingType.AIRING:
        return "airing";
      case RankingType.UPCOMING:
        return "upcoming";
      case RankingType.TV:
        return "tv";
      case RankingType.OVA:
        return "ova";
      case RankingType.MOVIE:
        return "movie";
      case RankingType.SPECIAL:
        return "special";
      case RankingType.BYPOPULARITY:
        return "bypopularity";
      case RankingType.FAVOURITE:
        return "favorite";
      case RankingType.ONA:
        return "ona";
    }
  }

  static String getSeasonalSortOptionValue(SeasonalAnimeSortOption option) {
    switch (option) {
      case SeasonalAnimeSortOption.score:
        return "anime_score";
      case SeasonalAnimeSortOption.numListUsers:
        return "anime_num_list_users";
    }
  }

  String getAnimeListStatusValue(AnimeListStatus status) {
    switch (status) {
      case AnimeListStatus.watching:
        return 'watching';
      case AnimeListStatus.completed:
        return 'completed';
      case AnimeListStatus.onHold:
        return 'on_hold';
      case AnimeListStatus.dropped:
        return 'dropped';
      case AnimeListStatus.planToWatch:
        return 'plan_to_watch';
    }
  }

  String getAnimeListSortValue(AnimeListSort sort) {
    switch (sort) {
      case AnimeListSort.listScore:
        return 'list_score';
      case AnimeListSort.listUpdatedAt:
        return 'list_updated_at';
      case AnimeListSort.animeTitle:
        return 'anime_title';
      case AnimeListSort.animeStartDate:
        return 'anime_start_date';
    }
  }

  String getMangaListStatusValue(MangaListStatus status) {
    switch (status) {
      case MangaListStatus.reading:
        return 'reading';
      case MangaListStatus.completed:
        return 'completed';
      case MangaListStatus.onHold:
        return 'on_hold';
      case MangaListStatus.dropped:
        return 'dropped';
      case MangaListStatus.planToRead:
        return 'plan_to_read';
    }
  }

  String getMangaListSortValue(MangaListSort sort) {
    switch (sort) {
      case MangaListSort.listScore:
        return 'list_score';
      case MangaListSort.listUpdatedAt:
        return 'list_updated_at';
      case MangaListSort.mangaTitle:
        return 'manga_title';
      case MangaListSort.mangaStartDate:
        return 'manga_start_date';
      case MangaListSort.mangaId:
        return 'manga_id';
    }
  }

  static int getCurrentSeasonYear() {
    final date = DateTime.now();
    final month = date.month;
    final day = date.day;
    if ((month == 12 && day >= 28) ||
        (month == 1) ||
        (month == 2) ||
        (month == 3 && day < 28)) {
      if (month == 12 && day >= 28) {
        return date.year + 1;
      }
      return date.year;
    } else if ((month == 3 && day >= 28) ||
        (month == 4) ||
        (month == 5) ||
        (month == 6 && day < 28)) {
      return date.year;
    } else if ((month == 6 && day >= 28) ||
        (month == 7) ||
        (month == 8) ||
        (month == 9 && day < 28)) {
      return date.year;
    } else {
      return date.year;
    }
  }

  /// GET on the MAL API for the selected account. A MyAnimeList account goes
  /// through [signedGet]; any other account uses the public client id.
  static Future<http.Response> _get(String url) {
    if (AccountManagerSingleton().selectedAcc == AccountType.myanimelist) {
      return signedGet(url);
    }
    return _publicGet(url);
  }

  /// Same as [_get] for callers outside this class (forum client).
  static Future<http.Response> authorizedGet(String url) => _get(url);

  /// GET with the MyAnimeList session (token renewed before expiry, one
  /// refresh and replay on 401). When the session is dead (refresh refused,
  /// signed out), a public endpoint is replayed with the client id so that
  /// browsing keeps working; an endpoint that needs the user (`/users/@me`,
  /// suggestions) throws [MalSessionExpired]. Either way [sessionExpired]
  /// turns true.
  static Future<http.Response> signedGet(String url) async {
    url = withNsfw(url);
    final http.Response response;
    try {
      response = await MalConnect.authGet(url);
    } on MalSessionExpired {
      _markSessionExpired();
      if (_needsUser(url)) rethrow;
      return _publicGet(url);
    }
    if (response.statusCode == 401 && UserMalV2.instance.needsReLogin) {
      _markSessionExpired();
      if (_needsUser(url)) throw const MalSessionExpired();
      return _publicGet(url);
    }
    return response;
  }

  /// Runs an authenticated write; a dead session raises [sessionExpired]
  /// before the [MalSessionExpired] reaches the caller.
  static Future<http.Response> _signedWrite(
      Future<http.Response> Function() send) async {
    try {
      final response = await send();
      if (response.statusCode == 401 && UserMalV2.instance.needsReLogin) {
        _markSessionExpired();
        throw const MalSessionExpired();
      }
      return response;
    } on MalSessionExpired {
      _markSessionExpired();
      rethrow;
    }
  }

  /// HTTP client of the public calls and of the maintenance probe; tests
  /// replace it, the app leaves it null (default `http` client).
  @visibleForTesting
  static http.Client? httpClient;

  static const Duration _publicGetTimeout = Duration(seconds: 15);

  static Future<http.Response> _publicGet(String url) {
    final uri = Uri.parse(withNsfw(url));
    final request = httpClient?.get(uri, headers: publicHeaders) ??
        http.get(uri, headers: publicHeaders);
    return request.timeout(_publicGetTimeout);
  }

  /// Adds the adult content choice (`nsfw=1` or `nsfw=0`) to a MAL API URL
  /// that does not carry one yet: MAL hides adult entries from search,
  /// rankings, seasons, suggestions and lists unless asked. [nsfw] defaults
  /// to the saved preference. Pages (`paging.next`) already carry the
  /// parameter and are left alone.
  ///
  /// The user's own lists (`/users/@me/animelist`, `/users/@me/mangalist`)
  /// always ask for `nsfw=1`, whatever [nsfw] and the preference say: the
  /// adult entries the user added stay in their list (and match the profile
  /// counts). The preference filters browse, search, rankings and seasons.
  static String withNsfw(String url, {bool? nsfw}) {
    final uri = Uri.parse(url);
    if (_isOwnList(uri)) {
      final current = uri.queryParameters['nsfw'];
      if (current == '1' || current == 'true') return url;
      url = _withoutNsfw(url);
      nsfw = true;
    } else if (uri.queryParameters.containsKey('nsfw')) {
      return url;
    }
    final value = (nsfw ?? Preferences.general.nsfw) ? '1' : '0';
    final hash = url.indexOf('#');
    final base = hash < 0 ? url : url.substring(0, hash);
    final fragment = hash < 0 ? '' : url.substring(hash);
    final separator = !base.contains('?')
        ? '?'
        : (base.endsWith('?') || base.endsWith('&') ? '' : '&');
    return '$base${separator}nsfw=$value$fragment';
  }

  static final RegExp _ownListPath =
      RegExp(r'/users/@me/(anime|manga)list/?$');

  /// True for the signed in user's own anime or manga list.
  static bool _isOwnList(Uri uri) =>
      _ownListPath.hasMatch(Uri.decodeComponent(uri.path));

  /// [url] without its `nsfw` query parameters, the rest kept as written.
  static String _withoutNsfw(String url) => url
      .replaceAll(RegExp(r'(?<=[?&])nsfw=[^&#]*(&|(?=#)|$)'), '')
      .replaceFirst(RegExp(r'[?&](?=#|$)'), '');

  /// Endpoints MAL only answers for the signed in user.
  static bool _needsUser(String url) {
    final path = Uri.parse(url).path;
    return path.contains('/users/@me') || path.endsWith('/suggestions');
  }

  static final ValueNotifier<bool> _sessionExpired = _watchMalUser();

  /// True while the MyAnimeList session is dead and the user must sign in
  /// again. It turns true on the first failed call (one notification, not
  /// one per request) and false again once the account signs in. The UI
  /// listens to this single place to show its "sign in again" prompt.
  static ValueListenable<bool> get sessionExpired => _sessionExpired;

  static ValueNotifier<bool> _watchMalUser() {
    final user = UserMalV2.instance;
    final notifier = ValueNotifier<bool>(user.needsReLogin);
    String? lastToken = user.accessToken;
    user.addListener(() {
      final wasExpired = notifier.value;
      notifier.value = user.needsReLogin;
      final token = user.accessToken;
      if (token != lastToken || (wasExpired && !user.needsReLogin)) {
        lastToken = token;
        unawaited(ResponseCache.instance.invalidatePrefix('mal:'));
      }
    });
    return notifier;
  }

  static void _markSessionExpired() => _sessionExpired.value = true;

  /// Headers of a public (client id only) MAL call.
  static Map<String, String> get publicHeaders => {
        'Content-Type': 'application/x-www-form-urlencoded',
        'X-MAL-CLIENT-ID': clientId,
      };

  /// List writes need a signed in MyAnimeList account.
  static void _requireMalAccount(String message) {
    if (AccountManagerSingleton().selectedAcc != AccountType.myanimelist) {
      throw message;
    }
  }

  static const weekdaysOrderMap = {
    'Monday': 1,
    'Tuesday': 2,
    'Wednesday': 3,
    'Thursday': 4,
    'Friday': 5,
    'Saturday': 6,
    'Sunday': 7
  };

  static String? getFormattedAiringDate(
    Broadcast broadcast, [
    DateFormat? dateFormat,
    TimezonePref? timezonePref,
  ]) {
    timezonePref ??= Preferences.content.timezone;
    try {
      final weekday = weekdaysOrderMap[broadcast.dayOfTheWeek];
      if (weekday == null || broadcast.startTime.isEmpty) return null;

      final timeSplit = broadcast.startTime.split(":");
      final hours = int.tryParse(timeSplit[0]);
      final mins = int.tryParse(timeSplit[1]);
      if (hours == null || mins == null) return null;

      final now = DateTime.now();

      // Get airing date in UTC (subtracts 9h from JST)
      final airingDate = getAiringDate(broadcast);
      if (airingDate == null) return null;

      // Adjust time based on user's timezone preference
      final adjustedTime = getAdjustedTime(airingDate, now, timezonePref);

      dateFormat ??= DateFormat('EEEE h:mm a');

      final tzName = getTimezoneName(now, timezonePref);

      return '${dateFormat.format(adjustedTime)} ($tzName)';
    } catch (e) {
      debugPrint('Error formatting airing date: $e');
    }
    return null;
  }

  static DateTime? getAiringDate(Broadcast broadcast) {
    final nowDate = DateTime.now();
    try {
      final weekday = weekdaysOrderMap[broadcast.dayOfTheWeek];
      if (weekday != null) {
        final timeSplit = broadcast.startTime.split(":");
        final hours = int.tryParse(timeSplit[0]);
        final mins = int.tryParse(timeSplit[1]);
        if (hours != null && mins != null) {
          return nowDate.nextDate(weekday).add(Duration(
                hours: hours - 9, // Japan Time offset
                minutes: mins,
              ));
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('Error getting airing date: $e');
    }
    return null;
  }

  /// Adjust airing time based on user's timezone preference.
  /// [airingTime] is in UTC (already converted from JST by subtracting 9h).
  static DateTime getAdjustedTime(
    DateTime airingTime,
    DateTime nowDate, [
    TimezonePref? pref,
  ]) {
    switch (pref ?? Preferences.content.timezone) {
      case TimezonePref.jst:
        return airingTime.add(const Duration(hours: 9));
      case TimezonePref.utc:
        return airingTime;
      case TimezonePref.local:
        return airingTime.add(Duration(
          minutes: nowDate.timeZoneOffset.inMinutes,
        ));
    }
  }

  /// Get timezone display name based on user preference.
  static String getTimezoneName(DateTime dateTime, [TimezonePref? pref]) {
    switch (pref ?? Preferences.content.timezone) {
      case TimezonePref.jst:
        return 'JST';
      case TimezonePref.utc:
        return 'UTC';
      case TimezonePref.local:
        try {
          return dateTime.timeZoneName;
        } catch (_) {
          final h = dateTime.timeZoneOffset.inHours;
          final m = dateTime.timeZoneOffset.inMinutes.remainder(60);
          return 'UTC${h >= 0 ? '+' : ''}$h${m != 0 ? ':${m.abs().toString().padLeft(2, '0')}' : ''}';
        }
    }
  }

  /// Load the next or previous page of a paginated MAL API response.
  static Future<SearchResult> getContentListPage(Paging page,
      {bool next = true}) async {
    final url = next ? page.next : page.previous;
    if (url == null) return SearchResult();

    // A Jikan page (the ONA ranking) is not a MAL URL.
    if (JikanClient.instance.source?.isJikan(Uri.parse(url)) ?? false) {
      final u = Uri.parse(url);
      final size = int.tryParse(u.queryParameters['limit'] ?? '') ??
          JikanApi.topPageSize;
      final page = int.tryParse(u.queryParameters['page'] ?? '') ?? 1;
      final sfwParam = u.queryParameters['sfw'];
      return JikanApi().getTopAnimeResult(
          type: u.queryParameters['type'] ?? 'ona',
          limit: size,
          offset: (page - 1) * size,
          sfw: sfwParam != null ? sfwParam == 'true' : !Preferences.general.nsfw);
    }

    final response = await _get(url);

    if (response.statusCode == 200) {
      return SearchResult.fromJson(json.decode(response.body));
    } else {
      throw Exception('Failed to load page');
    }
  }

  /// Fields of each anime of [getSchedule]: what the weekly cards, sorts and filters use.
  static const String scheduleFields = 'id,title,main_picture,start_date,end_date,mean,'
      'popularity,num_list_users,num_scoring_users,media_type,status,genres,num_episodes,'
      'broadcast,my_list_status{status,score,num_episodes_watched,is_rewatching,updated_at,priority}';

  /// Weekly schedule of a season (DailyAL `getSchedule`): every anime of [seasonType] of
  /// [year] (all pages of 500), as the raw MAL `node` maps grouped in 8 lists, Monday to
  /// Sunday then "others" (no broadcast slot). The day is the broadcast day in the time zone
  /// [pref] (the preference by default), see [scheduleWeekday].
  static Future<List<List<Map<String, dynamic>>>> getSchedule({
    SeasonType? seasonType,
    int? currentYear,
    TimezonePref? pref,
    DateTime? now,
  }) async {
    seasonType ??= MalApi.getSeasonType();
    currentYear ??= MalApi.getCurrentSeasonYear();
    final season = getSeasonName(seasonType).toLowerCase();
    final schedule = List.generate(8, (_) => <Map<String, dynamic>>[]);
    String? url = '$animeSeasonalEndPoint/$currentYear/$season'
        '?sort=anime_score&limit=500&offset=0&fields=$scheduleFields';
    while (url != null) {
      final response = await _get(url);
      if (response.statusCode != 200) {
        throw Exception('Failed to get the season schedule (${response.statusCode})');
      }
      final decoded = await _decode(response.body);
      final body = decoded is Map ? decoded : const {};
      final data = body['data'];
      if (data is! List || data.isEmpty) break;
      for (final item in data) {
        final node = item is Map ? item['node'] : null;
        if (node is! Map || node['id'] is! num) continue;
        final broadcast = node['broadcast'];
        final day = broadcast is Map
            ? scheduleWeekday(broadcast['day_of_the_week'] as String?,
                broadcast['start_time'] as String?,
                pref: pref, now: now)
            : 8;
        schedule[day - 1].add(Map<String, dynamic>.from(node));
      }
      final paging = body['paging'];
      final next = paging is Map ? paging['next'] : null;
      url = next is String && next.isNotEmpty ? next : null;
    }
    return schedule;
  }

  /// Day (1 = Monday … 7 = Sunday) a MAL broadcast slot ([day] `monday`…, [time] `23:30`, both
  /// Japan time) falls on in the time zone [pref]; 8 when the slot is unknown or `other`. A
  /// late-night JST slot can be the day before in UTC or in the device zone; the device zone
  /// is read at the next airing after [now], so summer time is taken into account.
  static int scheduleWeekday(String? day, String? time, {TimezonePref? pref, DateTime? now}) {
    final normalized = day == null || day.isEmpty
        ? ''
        : day[0].toUpperCase() + day.substring(1).toLowerCase();
    final weekday = weekdaysOrderMap[normalized];
    final parts = time?.split(':');
    final hours = parts != null && parts.length >= 2 ? int.tryParse(parts[0]) : null;
    final minutes = parts != null && parts.length >= 2 ? int.tryParse(parts[1]) : null;
    if (weekday == null || hours == null || minutes == null) return 8;
    final zone = pref ?? Preferences.content.timezone;
    if (zone == TimezonePref.jst && hours < 24) return weekday;
    // JST wall clock of the next airing, written in UTC fields, then shifted back by 9 hours.
    final jstNow = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 9));
    final start = DateTime.utc(jstNow.year, jstNow.month, jstNow.day)
        .add(Duration(days: (weekday - jstNow.weekday) % 7, hours: hours, minutes: minutes));
    final airing = start.subtract(const Duration(hours: 9));
    return switch (zone) {
      TimezonePref.jst => start.weekday,
      TimezonePref.utc => airing.weekday,
      TimezonePref.local => airing.toLocal().weekday,
    };
  }

  /// JSON body decoded off the UI isolate when large (a season of 500 anime).
  static Future<Object?> _decode(String body) =>
      body.length < 32 * 1024 ? Future.value(json.decode(body)) : compute(json.decode, body);

  /// Wrap a single anime/manga detail lookup into a SearchResult.
  Future<SearchResult> searchById(int id, {String category = "anime"}) async {
    Anime content;
    if (category == "anime") {
      final details = await getAnimeDetails(id);
      content = Anime(
        id: details.id,
        title: details.title,
        imageUrl: details.mainPicture?.medium ?? '',
        score: details.mean ?? 0.0,
        members: details.numListUsers ?? 0,
        mediaType: details.mediaType,
        numEpisodes: details.numEpisodes,
      );
    } else {
      final details = await getMangaDetails(id);
      content = Anime(
        id: details.id,
        title: details.title,
        imageUrl: details.mainPicture?.medium ?? '',
        score: details.mean ?? 0.0,
        members: details.numListUsers ?? 0,
        mediaType: details.mediaType,
        numVolumes: details.numVolumes,
      );
    }
    return SearchResult(data: [content]);
  }

  /// Convenience method to update the episode count for an anime.
  /// Validates bounds and auto-completes when reaching total episodes.
  /// Returns the updated status or null on failure.
  Future<mal_status.MyAnimeListStatus?> updateEpisodeCount(
    dynamic content, {
    int? episodes,
    int? add,
  }) async {
    int totalEpisodes = (episodes ?? 0) + (add ?? 0);
    if (totalEpisodes < 0) return null;

    String? watchStatus;

    // Check bounds if we have episode count info
    int? maxEpisodes;
    int? contentId;

    if (content is MalAnime) {
      maxEpisodes = content.numEpisodes;
      contentId = content.id;
    } else if (content is Anime) {
      maxEpisodes = content.numEpisodes;
      contentId = content.id;
    }

    if (contentId == null) return null;

    if (maxEpisodes != null && maxEpisodes > 0) {
      if (totalEpisodes > maxEpisodes) {
        unawaited(Fluttertoast.showToast(msg: "Maximum reached!"));
        return null;
      }
      if (totalEpisodes == maxEpisodes) {
        watchStatus = "completed";
      }
    }

    return await updateMyAnimeListStatus(
      animeId: contentId,
      numWatchedEpisodes: totalEpisodes,
      status: watchStatus,
    );
  }

  static bool? _maintenance;
  static DateTime _maintenanceCheckedAt =
      DateTime.fromMillisecondsSinceEpoch(0);

  /// True while the MAL API answers 503 (maintenance). The probe is a public
  /// call with the client id, bounded to 5 s, and its answer is kept for 60 s
  /// so that several screens can ask without hitting MAL each time. Offline
  /// or any other failure is not a maintenance. Home wiring calls this.
  static Future<bool> isUnderMaintenance({bool force = false}) async {
    final cached = _maintenance;
    if (!force &&
        cached != null &&
        DateTime.now().difference(_maintenanceCheckedAt) <
            const Duration(seconds: 60)) {
      return cached;
    }
    if (httpClient == null && !await MalConnect.hasConnection()) return false;
    try {
      final uri = Uri.parse('$animeEndPoint/1?fields=id');
      final request = httpClient?.get(uri, headers: publicHeaders) ??
          http.get(uri, headers: publicHeaders);
      final response = await request.timeout(const Duration(seconds: 5));
      _maintenance = response.statusCode == 503;
      _maintenanceCheckedAt = DateTime.now();
      return _maintenance!;
    } catch (e) {
      return false;
    }
  }

  @visibleForTesting
  static void resetMaintenanceCache() => _maintenance = null;

  /// Check if the device has network connectivity.
  static Future<bool> hasConnection() async {
    return MalConnect.hasConnection();
  }

  /// Search across all MAL categories (anime, manga, character, person, etc.) via HTML scraping.
  static Future<AllSearchResult?> searchAllCategories(String query) async {
    try {
      final url =
          'https://myanimelist.net/search/all?q=${Uri.encodeComponent(query)}&cat=all';
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final document = parser.parse(response.body);
        return HtmlParsersApp.parseAllSearchResults(document);
      }
    } catch (e) {
      debugPrint('Error searching all categories: $e');
    }
    return null;
  }
}
