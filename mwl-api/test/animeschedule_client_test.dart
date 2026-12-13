import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mwl_api/services/animeschedule_client.dart';
import 'package:test/test.dart';

void main() {
  setUp(AnimeScheduleClient.resetCacheForTest);

  test('fetchFromAnimeSchedule maps timetable + ongoing websites to LiveChartEpisode',
      () async {
    final seenPaths = <String>[];
    final client = MockClient((req) async {
      seenPaths.add('${req.url.path}?${req.url.query}');
      if (req.url.path == '/api/v3/timetables/sub') {
        expect(req.headers['Authorization'], 'Bearer test-token');
        return http.Response(
          jsonEncode([
            {
              'title': 'Sousou no Frieren',
              'route': 'sousou-no-frieren',
              'episodeNumber': 12,
              'episodeDate': '2026-12-10T14:00:00Z',
              'imageVersionRoute': 'frieren.jpg',
              'streams': {
                'crunchyroll': 'www.crunchyroll.com/series/G123',
              },
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (req.url.path == '/api/v3/anime') {
        return http.Response(
          jsonEncode({
            'anime': [
              {
                'route': 'sousou-no-frieren',
                'websites': {
                  'mal': 'myanimelist.net/anime/52991',
                  'aniList': 'anilist.co/anime/154587',
                },
              },
            ],
            'totalAmount': 1,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('not found', 404);
    });

    final episodes = await AnimeScheduleClient.fetchFromAnimeSchedule(
      token: 'test-token',
      client: client,
      clock: () => DateTime.utc(2026, 12, 9, 12),
    );

    expect(episodes, hasLength(1));
    final ep = episodes.single;
    expect(ep.malId, 52991);
    expect(ep.episode, 12);
    expect(ep.title, 'Sousou no Frieren');
    expect(ep.relatedLinks['mal'], 'https://myanimelist.net/anime/52991');
    expect(ep.relatedLinks['anilist'], 'https://anilist.co/anime/154587');
    expect(ep.relatedLinks['crunchyroll'], 'https://www.crunchyroll.com/series/G123');
    expect(seenPaths.any((p) => p.startsWith('/api/v3/timetables/sub')), isTrue);
    expect(seenPaths.any((p) => p.startsWith('/api/v3/anime')), isTrue);
  });

  test('fetchWeeklySchedule falls back to AniList GraphQL on HTTP 429', () async {
    var hitAniList = false;
    final client = MockClient((req) async {
      if (req.url.host == 'animeschedule.net') {
        return http.Response('Too Many Requests', 429);
      }
      if (req.url.host == 'graphql.anilist.co') {
        hitAniList = true;
        return http.Response(
          jsonEncode({
            'data': {
              'Page': {
                'pageInfo': {'hasNextPage': false},
                'airingSchedules': [
                  {
                    'airingAt': 1796911200,
                    'episode': 5,
                    'media': {
                      'id': 154587,
                      'idMal': 52991,
                      'title': {'romaji': 'Sousou no Frieren'},
                      'coverImage': {'large': 'https://cdn/frieren.jpg'},
                    },
                  },
                ],
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('unexpected', 500);
    });

    final rows = await AnimeScheduleClient.fetchWeeklySchedule(
      token: 'rate-limited-token',
      client: client,
      clock: () => DateTime.utc(2026, 12, 9, 12),
    );

    expect(hitAniList, isTrue);
    expect(rows, hasLength(1));
    expect(rows.single['malId'], 52991);
    expect(rows.single['episode'], 5);
  });
}
