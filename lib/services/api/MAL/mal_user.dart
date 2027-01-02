import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/services/api/MAL/mal_user_prof.dart';
import 'package:mywatchlist/services/api/MAL/models/search_result.dart';
import 'package:mywatchlist/services/api/MAL/models/mal_user_search.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/html_parsers.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart';
import 'package:html/parser.dart' as html_parser;

class MalUser {
  static const String userBaseEndPoint = Constants.maluserBaseEndPoint;

  Future<MalUserProf> getUserInfo({List<String>? fields, String username = "@me"}) async {
    // For other users, try Jikan first (MAL API only works for @me with auth)
    if (username != '@me') {
      final jikanResult = await _adaptFromJikan(username);
      if (jikanResult != null) return jikanResult;
    }

    // For own user (@me), use MAL API
    String url = '$userBaseEndPoint/$username';
    if (fields != null && fields.isNotEmpty) {
      url += '?fields=${fields.join(",")}';
    }
    final response = await MalApi.signedGet(url);
    if (response.statusCode != 200) {
      throw Exception('Failed to load user info (${response.statusCode})');
    }

    final profileData = json.decode(response.body);
    return MalUserProf.fromJson(profileData);
  }

  /// Fallback to Jikan API for public user profiles.
  /// MAL's official API only supports @me for user info.
  static Future<MalUserProf?> _adaptFromJikan(String username) async {
    try {
      final jikanApi = JikanApi();
      final data = await jikanApi.getUserFullProfile(username);
      final profile = jikanMap(data['profile']) ?? data;
      final animeStats = jikanMap(jikanMap(data['statistics'])?['anime']) ?? const {};
      return MalUserProf.fromJson({
        'id': jikanInt(profile['malId'] ?? profile['mal_id']) ?? 0,
        'name': profile['canonicalUsername'] ?? profile['username'] ?? username,
        'location': profile['location'] ?? '',
        'gender': profile['gender'],
        'birthday': profile['birthday'],
        'time_zone': '',
        'joined_at': profile['joinedAt'] ?? profile['joined'] ?? '',
        'picture': jikanBestImage(profile) ?? '',
        'anime_statistics': {
          'mean_score': animeStats['meanScore'] ?? animeStats['mean_score'],
          'num_days_watched': animeStats['daysWatched'] ?? animeStats['days_watched'],
          'num_episodes': animeStats['episodesWatched'] ?? animeStats['episodes_watched'],
          'num_items': animeStats['totalEntries'] ?? animeStats['total_entries'],
          'num_items_watching': animeStats['watching'],
          'num_items_completed': animeStats['completed'],
          'num_items_on_hold': animeStats['onHold'] ?? animeStats['on_hold'],
          'num_items_dropped': animeStats['dropped'],
          'num_items_plan_to_watch': animeStats['planToWatch'] ?? animeStats['plan_to_watch'],
          'num_times_rewatched': animeStats['rewatched'],
        },
      });
    } catch (e) {
      if (kDebugMode) debugPrint('Jikan profile fallback failed: $e');
    }
    return null;
  }

  /// List fields asked when a caller gives none: the card data plus the
  /// whole list entry, with the episode total for anime and the chapter and
  /// volume totals for manga.
  static String defaultListFields(String category) =>
      'id,title,main_picture,mean,num_list_users,status,media_type,'
      '${category == 'manga' ? 'num_volumes,num_chapters' : 'num_episodes'},'
      'start_date,end_date,list_status{is_rewatching,is_rereading,'
      'num_times_rewatched,num_times_reread,priority,rewatch_value,'
      'reread_value,start_date,finish_date,tags,comments}';

  /// Get user's content list as SearchResult with pagination support.
  static Future<SearchResult> getMyContentListResult({
    int limit = 100,
    int offset = 0,
    String category = "anime",
    String? status = "all",
    String? sortType,
    List<String>? fields,
    String username = "@me",
  }) async {
    final fieldsString = (fields != null && fields.isNotEmpty)
        ? fields.join(",")
        : defaultListFields(category);

    String url = '$userBaseEndPoint/$username/${category}list?fields=$fieldsString&limit=$limit&offset=$offset';

    if (status != null) url += "&status=$status";
    if (sortType != null) url += "&sort=$sortType";

    final response = await MalApi.signedGet(url);

    if (response.statusCode == 200) {
      return SearchResult.fromJson(json.decode(response.body));
    } else {
      throw Exception('Failed to get user content list');
    }
  }

  static Future<List<Anime>> getMyContentList({
    int limit = 100,
    int offset = 0,
    String category = "anime",
    String? status = "all",
    String? sortType,
    List<String>? fields,
    String username = "@me",
  }) async {
    final result = await getMyContentListResult(
      limit: limit,
      offset: offset,
      category: category,
      status: status,
      sortType: sortType,
      fields: fields,
      username: username,
    );
    return result.data;
  }

  /// Search for MAL users by username (HTML scraping).
  static Future<MalUserSearchResult?> searchUser(String query, {int offset = 0}) async {
    try {
      final url = 'https://myanimelist.net/users.php?cat=user&q=${Uri.encodeComponent(query)}&show=$offset';
      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final document = html_parser.parse(response.body);
        return HtmlParsers.parseUserSearch(document);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('Error searching users: $e');
    }
    return null;
  }
}
