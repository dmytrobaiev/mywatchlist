import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';

/// The Kitsu title search of the shared sync dialog (`TrackerSyncService`): plain JSON:API
/// resources, flattened. Goes through [KitsuHttp] (retry of reads, 429 pause, request log).
class KitsuApi {
  KitsuApi({KitsuHttp? http}) : _http = http;

  final KitsuHttp? _http;
  KitsuHttp get _client => _http ?? KitsuHttp.instance;

  /// A JSON:API resource as one map: its `id`, `type` and attributes.
  static Map<String, dynamic> flattenResource(Map<String, dynamic> resource) {
    final attributes = resource['attributes'];
    return {
      'id': resource['id'],
      'type': resource['type'],
      if (attributes is Map<String, dynamic>) ...attributes,
    };
  }

  /// Every resource of a JSON:API collection, flattened.
  static List<Map<String, dynamic>> flattenCollection(Map<String, dynamic> response) {
    final data = response['data'];
    if (data is! List) return const [];
    return [
      for (final item in data)
        if (item is Map<String, dynamic>) flattenResource(item),
    ];
  }

  /// GET /anime with `filter[text]`.
  Future<Map<String, dynamic>> searchAnime({String? query, int limit = 20, int offset = 0}) =>
      _search('/anime', query, limit, offset);

  /// GET /manga with `filter[text]`.
  Future<Map<String, dynamic>> searchManga({String? query, int limit = 20, int offset = 0}) =>
      _search('/manga', query, limit, offset);

  Future<Map<String, dynamic>> _search(String path, String? query, int limit, int offset) =>
      _client.getJson(path, query: {
        if (query != null) 'filter[text]': query,
        'page[limit]': '$limit',
        'page[offset]': '$offset',
      });
}
