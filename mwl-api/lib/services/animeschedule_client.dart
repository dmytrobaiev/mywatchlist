import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mwl_commons/mwl_commons.dart';

import '../client/http_connect.dart';
import '../handlers/environment.dart';

/// Raised when AnimeSchedule.net returns HTTP 429 or cannot answer.
class AnimeScheduleException implements Exception {
  final int statusCode;
  final String message;

  const AnimeScheduleException(this.statusCode, this.message);

  bool get isRateLimited => statusCode == 429;

  @override
  String toString() => 'AnimeScheduleException($statusCode): $message';
}

class _RouteMetadata {
  final int? malId;
  final Map<String, String> relatedLinks;

  const _RouteMetadata({this.malId, this.relatedLinks = const {}});
}

/// Client for AnimeSchedule.net API v3 (`timetables/sub` + cached ongoing
/// anime metadata) with automatic AniList GraphQL fallback when rate-limited,
/// misconfigured, or unreachable.
class AnimeScheduleClient {
  AnimeScheduleClient._();

  static const String _baseUrl = 'https://animeschedule.net/api/v3';
  static const String _anilistUrl = 'https://graphql.anilist.co';
  static const Duration _metadataTtl = Duration(hours: 24);
  static const Duration _timeout = Duration(seconds: 12);

  static Map<String, _RouteMetadata> _routeCache = {};
  static DateTime? _routeCacheAt;

  /// Clears cached route -> MAL ID mappings (for tests).
  static void resetCacheForTest() {
    _routeCache = {};
    _routeCacheAt = null;
  }

  /// Fetches the weekly anime airing timetable as [LiveChartEpisode] maps.
  ///
  /// Uses AnimeSchedule.net API v3 first (when a token is configured) and falls
  /// back to AniList GraphQL `airingSchedules` if the token is missing,
  /// AnimeSchedule returns 429, or any request fails.
  static Future<List<Map<String, dynamic>>> fetchWeeklySchedule({
    String? token,
    http.Client? client,
    DateTime Function()? clock,
  }) async {
    final activeToken = (token ?? Environment.i.animeScheduleToken ?? '').trim();
    final httpClient = client ?? HttpConnect.client;
    final nowFn = clock ?? DateTime.now;

    if (activeToken.isNotEmpty) {
      try {
        final episodes = await fetchFromAnimeSchedule(
          token: activeToken,
          client: httpClient,
          clock: nowFn,
        );
        if (episodes.isNotEmpty) {
          return episodes.map((e) => e.toJson()).toList();
        }
      } catch (e) {
        logMwl('AnimeScheduleClient: falling back to AniList ($e)');
      }
    }

    final fallback = await fetchFromAniListFallback(
      client: httpClient,
      clock: nowFn,
    );
    return fallback.map((e) => e.toJson()).toList();
  }

  /// Fetches the weekly subbed timetable from AnimeSchedule.net API v3 and
  /// enriches each entry with MAL ID and website links from the cached ongoing
  /// anime index.
  static Future<List<LiveChartEpisode>> fetchFromAnimeSchedule({
    required String token,
    http.Client? client,
    DateTime Function()? clock,
  }) async {
    final httpClient = client ?? HttpConnect.client;
    final now = (clock ?? DateTime.now)();
    final headers = <String, String>{
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
      'User-Agent': 'MyWatchList',
    };

    final timetableResp = await httpClient
        .get(Uri.parse('$_baseUrl/timetables/sub'), headers: headers)
        .timeout(_timeout);

    if (timetableResp.statusCode != 200) {
      throw AnimeScheduleException(
        timetableResp.statusCode,
        'Timetable request failed (${timetableResp.statusCode})',
      );
    }

    final decoded = jsonDecode(timetableResp.body);
    if (decoded is! List) {
      throw const AnimeScheduleException(502, 'Unexpected timetable payload');
    }

    final metadata = await _ensureOngoingMetadata(
      headers: headers,
      client: httpClient,
      now: now,
    );

    final episodes = <LiveChartEpisode>[];
    for (final raw in decoded) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final epDateRaw = item['episodeDate'] as String?;
      final parsedDate = epDateRaw == null ? null : DateTime.tryParse(epDateRaw);
      if (parsedDate == null) continue;

      final epNumber = _asInt(item['episodeNumber']) ?? 0;
      if (epNumber <= 0) continue;

      final route = (item['route'] as String?)?.trim() ?? '';
      final meta = route.isNotEmpty ? metadata[route] : null;
      final title = _pickTitle(item);

      final links = <String, String>{
        if (meta != null) ...meta.relatedLinks,
      };
      final rawStreams = item['streams'];
      if (rawStreams is Map) {
        for (final entry in rawStreams.entries) {
          final url = _normalizeUrl(entry.value?.toString());
          if (url != null) {
            links.putIfAbsent('${entry.key}'.toLowerCase(), () => url);
          }
        }
      }

      episodes.add(LiveChartEpisode(
        timestamp: parsedDate.toUtc().millisecondsSinceEpoch ~/ 1000,
        episode: epNumber,
        title: title,
        malId: meta?.malId,
        relatedLinks: links,
      ));
    }

    return episodes;
  }

  static Future<Map<String, _RouteMetadata>> _ensureOngoingMetadata({
    required Map<String, String> headers,
    required http.Client client,
    required DateTime now,
  }) async {
    if (_routeCache.isNotEmpty &&
        _routeCacheAt != null &&
        now.difference(_routeCacheAt!) < _metadataTtl) {
      return _routeCache;
    }

    final collected = <String, _RouteMetadata>{};
    try {
      const maxPages = 15;
      for (var page = 1; page <= maxPages; page++) {
        final uri = Uri.parse(
          '$_baseUrl/anime?airing-statuses=ongoing&page=$page',
        );
        final resp = await client.get(uri, headers: headers).timeout(_timeout);
        if (resp.statusCode == 429) {
          if (collected.isNotEmpty) break;
          throw const AnimeScheduleException(429, 'Rate limited loading anime index');
        }
        if (resp.statusCode != 200) break;

        final body = jsonDecode(resp.body);
        if (body is! Map) break;
        final list = body['anime'];
        if (list is! List || list.isEmpty) break;

        for (final raw in list) {
          if (raw is! Map) continue;
          final route = (raw['route'] as String?)?.trim();
          if (route == null || route.isEmpty) continue;
          final websites = raw['websites'] is Map
              ? Map<String, dynamic>.from(raw['websites'] as Map)
              : const <String, dynamic>{};
          collected[route] = _parseWebsites(websites);
        }

        final total = _asInt(body['totalAmount']);
        if (total != null && collected.length >= total) break;
        if (list.length < 18) break;
      }
      if (collected.isNotEmpty) {
        _routeCache = collected;
        _routeCacheAt = now;
      }
    } catch (e) {
      if (e is AnimeScheduleException && e.isRateLimited && _routeCache.isEmpty) {
        rethrow;
      }
      logMwl('AnimeScheduleClient: ongoing index partial/failed ($e)');
    }
    return _routeCache.isNotEmpty ? _routeCache : collected;
  }

  static final RegExp _malIdRegex = RegExp(r'myanimelist\.net/anime/(\d+)');

  static _RouteMetadata _parseWebsites(Map<String, dynamic> websites) {
    final links = <String, String>{};
    int? malId;

    void addLink(String key, dynamic raw) {
      final url = _normalizeUrl(raw?.toString());
      if (url == null) return;
      links[key] = url;
    }

    addLink('mal', websites['mal']);
    addLink('anilist', websites['aniList'] ?? websites['anilist']);
    addLink('kitsu', websites['kitsu']);
    addLink('animeplanet', websites['animePlanet'] ?? websites['animeplanet']);
    addLink('anidb', websites['aniDb'] ?? websites['anidb']);
    addLink('website', websites['official']);
    addLink('twitter', websites['twitter']);

    final malUrl = links['mal'];
    if (malUrl != null) {
      final match = _malIdRegex.firstMatch(malUrl);
      if (match != null) malId = int.tryParse(match.group(1)!);
    }

    return _RouteMetadata(malId: malId, relatedLinks: links);
  }

  /// Fallback weekly airing schedule fetched directly from AniList GraphQL
  /// (`airingSchedules` across `[now - 1 day, now + 7 days]`).
  static Future<List<LiveChartEpisode>> fetchFromAniListFallback({
    http.Client? client,
    DateTime Function()? clock,
    int maxPages = 6,
  }) async {
    final httpClient = client ?? HttpConnect.client;
    final now = (clock ?? DateTime.now)().toUtc();
    final startSec =
        now.subtract(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
    final endSec =
        now.add(const Duration(days: 7)).millisecondsSinceEpoch ~/ 1000;

    const query = r'''
query ($page: Int, $start: Int, $end: Int) {
  Page(page: $page, perPage: 50) {
    pageInfo { hasNextPage }
    airingSchedules(airingAt_greater: $start, airingAt_lesser: $end, sort: TIME) {
      airingAt
      episode
      media {
        id
        idMal
        isAdult
        title { romaji english }
      }
    }
  }
}
''';

    final out = <LiveChartEpisode>[];
    for (var page = 1; page <= maxPages; page++) {
      final resp = await httpClient
          .post(
            Uri.parse(_anilistUrl),
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'query': query,
              'variables': {'page': page, 'start': startSec, 'end': endSec},
            }),
          )
          .timeout(_timeout);

      if (resp.statusCode != 200) {
        if (out.isNotEmpty) break;
        throw AnimeScheduleException(
          resp.statusCode,
          'AniList fallback failed (${resp.statusCode})',
        );
      }

      final body = jsonDecode(resp.body);
      if (body is! Map) break;
      final pageObj = (body['data'] as Map?)?['Page'] as Map?;
      if (pageObj == null) break;
      final schedules = pageObj['airingSchedules'] as List?;
      if (schedules == null || schedules.isEmpty) break;

      for (final raw in schedules) {
        if (raw is! Map) continue;
        final media = raw['media'] as Map?;
        if (media == null) continue;
        final malId = _asInt(media['idMal']);
        final aniId = _asInt(media['id']);
        final ts = _asInt(raw['airingAt']) ?? 0;
        final ep = _asInt(raw['episode']) ?? 0;
        if (ts <= 0 || ep <= 0) continue;

        final titleMap = media['title'] as Map?;
        final title = (titleMap?['romaji'] as String?) ??
            (titleMap?['english'] as String?);
        final links = <String, String>{
          if (malId != null && malId > 0)
            'mal': 'https://myanimelist.net/anime/$malId',
          if (aniId != null && aniId > 0)
            'anilist': 'https://anilist.co/anime/$aniId',
        };
        out.add(LiveChartEpisode(
          timestamp: ts,
          episode: ep,
          title: title,
          malId: malId,
          relatedLinks: links,
        ));
      }

      final hasNext = (pageObj['pageInfo'] as Map?)?['hasNextPage'] == true;
      if (!hasNext) break;
    }

    return out;
  }

  static String? _pickTitle(Map<String, dynamic> item) {
    for (final key in const ['romaji', 'title', 'english', 'native']) {
      final v = (item[key] as String?)?.trim();
      if (v != null && v.isNotEmpty) return v;
    }
    return null;
  }

  static String? _normalizeUrl(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    return 'https://$trimmed';
  }

  static int? _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }
}
