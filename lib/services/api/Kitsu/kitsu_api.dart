import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/constants/constants.dart';

/// Kitsu API client for public endpoints (no auth required)
class KitsuApi {
  KitsuApi({http.Client? client}) : _client = client;

  static const String _baseUrl = Constants.kitsuApiUrl;
  static const Duration _timeout = Duration(seconds: 15);

  static const Map<String, String> _headers = {
    'Accept': 'application/vnd.api+json',
    'Content-Type': 'application/vnd.api+json',
  };

  final http.Client? _client;

  Future<http.Response> _get(Uri uri) {
    final client = _client;
    final request = client != null
        ? client.get(uri, headers: _headers)
        : http.get(uri, headers: _headers);
    return request.timeout(_timeout);
  }

  static Map<String, dynamic> _decodeMap(http.Response response) {
    final decoded = json.decode(utf8.decode(response.bodyBytes));
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw const FormatException('Unexpected JSON payload from Kitsu');
  }

  // Helper to flatten a JSON:API resource
  static Map<String, dynamic> flattenResource(Map<String, dynamic> resource) {
    final attrs = resource['attributes'];
    return {
      'id': resource['id'],
      'type': resource['type'],
      if (attrs is Map) ...Map<String, dynamic>.from(attrs),
    };
  }

  // Helper to flatten a JSON:API collection response
  static List<Map<String, dynamic>> flattenCollection(Map<String, dynamic> response) {
    final data = response['data'];
    if (data is! List) return const [];
    return [
      for (final item in data)
        if (item is Map) flattenResource(Map<String, dynamic>.from(item)),
    ];
  }

  // Search anime - GET /anime
  Future<Map<String, dynamic>> searchAnime({
    String? query,
    int limit = 20,
    int offset = 0,
  }) async {
    final params = <String, String>{
      if (query != null) 'filter[text]': query,
      'page[limit]': limit.toString(),
      'page[offset]': offset.toString(),
    };
    final uri = Uri.parse('$_baseUrl/anime').replace(queryParameters: params);
    final response = await _get(uri);
    if (response.statusCode == 200) {
      return _decodeMap(response);
    }
    throw Exception('Failed to search anime on Kitsu');
  }

  // Get anime details - GET /anime/{id}
  Future<Map<String, dynamic>> getAnimeDetails(int id) async {
    final response = await _get(Uri.parse('$_baseUrl/anime/$id'));
    if (response.statusCode == 200) {
      final data = _decodeMap(response)['data'];
      if (data is Map) return flattenResource(Map<String, dynamic>.from(data));
      throw const FormatException('Missing anime data in Kitsu response');
    }
    throw Exception('Failed to get anime details from Kitsu');
  }

  // Search manga - GET /manga
  Future<Map<String, dynamic>> searchManga({
    String? query,
    int limit = 20,
    int offset = 0,
  }) async {
    final params = <String, String>{
      if (query != null) 'filter[text]': query,
      'page[limit]': limit.toString(),
      'page[offset]': offset.toString(),
    };
    final uri = Uri.parse('$_baseUrl/manga').replace(queryParameters: params);
    final response = await _get(uri);
    if (response.statusCode == 200) {
      return _decodeMap(response);
    }
    throw Exception('Failed to search manga on Kitsu');
  }

  // Get manga details - GET /manga/{id}
  Future<Map<String, dynamic>> getMangaDetails(int id) async {
    final response = await _get(Uri.parse('$_baseUrl/manga/$id'));
    if (response.statusCode == 200) {
      final data = _decodeMap(response)['data'];
      if (data is Map) return flattenResource(Map<String, dynamic>.from(data));
      throw const FormatException('Missing manga data in Kitsu response');
    }
    throw Exception('Failed to get manga details from Kitsu');
  }

  // Get trending anime - GET /trending/anime
  Future<List<Map<String, dynamic>>> getTrendingAnime({int limit = 20}) async {
    final uri = Uri.parse('$_baseUrl/trending/anime')
        .replace(queryParameters: {'limit': '$limit'});
    final response = await _get(uri);
    if (response.statusCode == 200) {
      return flattenCollection(_decodeMap(response));
    }
    throw Exception('Failed to get trending anime from Kitsu');
  }

  // Get trending manga - GET /trending/manga
  Future<List<Map<String, dynamic>>> getTrendingManga({int limit = 20}) async {
    final uri = Uri.parse('$_baseUrl/trending/manga')
        .replace(queryParameters: {'limit': '$limit'});
    final response = await _get(uri);
    if (response.statusCode == 200) {
      return flattenCollection(_decodeMap(response));
    }
    throw Exception('Failed to get trending manga from Kitsu');
  }

  // Get categories - GET /categories
  Future<Map<String, dynamic>> getCategories({int limit = 20, int offset = 0}) async {
    final params = <String, String>{
      'page[limit]': limit.toString(),
      'page[offset]': offset.toString(),
    };
    final uri = Uri.parse('$_baseUrl/categories').replace(queryParameters: params);
    final response = await _get(uri);
    if (response.statusCode == 200) {
      return _decodeMap(response);
    }
    throw Exception('Failed to get categories from Kitsu');
  }

  // Get genres - GET /genres
  Future<List<Map<String, dynamic>>> getGenres() async {
    final response = await _get(Uri.parse('$_baseUrl/genres?page[limit]=100'));
    if (response.statusCode == 200) {
      return flattenCollection(_decodeMap(response));
    }
    throw Exception('Failed to get genres from Kitsu');
  }
}
