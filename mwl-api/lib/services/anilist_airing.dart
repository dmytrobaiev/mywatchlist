import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mwl_commons/mwl_commons.dart';

/// Next real episode of anime by MyAnimeList id, from AniList's airing schedule.
///
/// The fallback of the `schedules` route for titles LiveChart does not list (long series,
/// a season missing from LiveChart's page). AniList's `nextAiringEpisode` is kept up to date
/// by its community: a series on hiatus has none, or a far one (One Piece's next episode
/// after a break), so no episode is ever guessed from a weekly slot.
abstract final class AniListAiring {
  static const endpoint = 'https://graphql.anilist.co';

  /// AniList's largest page.
  static const pageSize = 50;

  static const _query = r'''
query ($ids: [Int]) {
  Page(perPage: 50) {
    media(idMal_in: $ids, type: ANIME) {
      idMal
      title { romaji }
      nextAiringEpisode { episode airingAt }
    }
  }
}''';

  /// The next episodes of [malIds] (titles without one are left out), in the
  /// [LiveChartEpisode] shape of the LiveChart source.
  static Future<List<LiveChartEpisode>> nextEpisodes(
    List<int> malIds, {
    http.Client? client,
  }) async {
    final ids = malIds.toSet().toList();
    final out = <LiveChartEpisode>[];
    final c = client ?? http.Client();
    try {
      for (var i = 0; i < ids.length; i += pageSize) {
        final chunk = ids.sublist(i, i + pageSize > ids.length ? ids.length : i + pageSize);
        final response = await c
            .post(
              Uri.parse(endpoint),
              headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
              body: jsonEncode({
                'query': _query,
                'variables': {'ids': chunk},
              }),
            )
            .timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) {
          throw StateError('AniList ${response.statusCode}');
        }
        out.addAll(parse(jsonDecode(response.body)));
      }
    } finally {
      if (client == null) c.close();
    }
    return out;
  }

  /// Reads an AniList answer; entries without a MAL id or a next episode are dropped.
  static List<LiveChartEpisode> parse(dynamic body) {
    final media = (((body as Map?)?['data'] as Map?)?['Page'] as Map?)?['media'];
    if (media is! List) return const [];
    final out = <LiveChartEpisode>[];
    for (final m in media.whereType<Map>()) {
      final malId = _int(m['idMal']);
      final next = m['nextAiringEpisode'];
      if (malId == null || next is! Map) continue;
      final episode = _int(next['episode']);
      final at = _int(next['airingAt']);
      if (episode == null || at == null || at <= 0) continue;
      out.add(LiveChartEpisode(
        timestamp: at,
        episode: episode,
        title: (m['title'] as Map?)?['romaji'] as String?,
        malId: malId,
      ));
    }
    return out;
  }

  static int? _int(dynamic v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('$v'));
}
