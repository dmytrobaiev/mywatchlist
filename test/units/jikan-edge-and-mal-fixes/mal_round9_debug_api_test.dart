import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_data.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/featured_section.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/pictures_section.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/recommendations_section.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_fallbacks.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/episodes_page.dart';
import 'package:mywatchlist/services/api/jikan_source.dart';
import 'package:mywatchlist/widgets/MAL/review/reviews_feed.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => S.load(const Locale('en')));

  late JikanClient originalClient;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    originalClient = JikanClient.instance;
    FeaturedArticles.reset();
    MalEpisodesPage.reset();
  });

  tearDown(() {
    JikanClient.instance = originalClient;
    FeaturedArticles.reset();
    MalEpisodesPage.reset();
    JikanFallbacks.clearCache();
  });

  Future<JikanSource> makeSource(DebugApiOverride override) async {
    final prefs = await SharedPreferences.getInstance();
    final source = JikanSource(probe: () async => true);
    await source.start(prefs);
    await source.setDebugOverride(override);
    return source;
  }

  group('Round 9 — Debug Content API Source strict single-API isolation', () {
    test('JikanSource.baseFor respects debugOverride (jikanEdge vs tenrai)', () async {
      final tenrai = await makeSource(DebugApiOverride.tenrai);
      expect(tenrai.baseFor('/anime/52991/full'), JikanSource.tenraiBase);

      final edge = await makeSource(DebugApiOverride.jikanEdge);
      expect(edge.baseFor('/anime/52991/full'), JikanSource.jikanBase);
    });

    test('ReviewsFeed uses JikanClient strictly under jikanEdge/tenrai without MAL HTML fallback',
        () async {
      final source = await makeSource(DebugApiOverride.jikanEdge);
      final requested = <Uri>[];
      JikanClient.instance = JikanClient(
        source: source,
        client: MockClient((req) async {
          requested.add(req.url);
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'malId': 999,
                  'review': 'Strictly from jikan-edge',
                  'score': 9,
                  'user': {'username': 'edge_user'},
                },
              ],
              'meta': {
                'pagination': {'hasNextPage': false},
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final feed = ReviewsFeed(id: 52991, category: 'anime');
      addTearDown(feed.dispose);
      await feed.start();

      expect(requested, isNotEmpty);
      expect(requested.first.path, contains('/anime/52991/reviews'));
      expect(feed.reviews, hasLength(1));
      expect(feed.reviews.first.review, 'Strictly from jikan-edge');
      expect(feed.failed, isFalse);

      // On Jikan failure under Tenrai override, feed fails honestly instead of falling back.
      final tenraiSource = await makeSource(DebugApiOverride.tenrai);
      JikanClient.instance = JikanClient(
        source: tenraiSource,
        client: MockClient((_) async => http.Response('error', 500)),
      );
      final failFeed = ReviewsFeed(id: 52991, category: 'anime');
      addTearDown(failFeed.dispose);
      await failFeed.start();
      expect(failFeed.failed, isTrue);
      expect(failFeed.reviews, isEmpty);
    });

    test('MalEpisodesPage.loadSynopsis never scrapes MAL HTML under jikanEdge/tenrai', () async {
      final source = await makeSource(DebugApiOverride.jikanEdge);
      var malHtmlCalled = false;
      MalEpisodesPage.fetch = (_) async {
        malHtmlCalled = true;
        return '<html><body>MAL HTML</body></html>';
      };
      JikanClient.instance = JikanClient(
        source: source,
        client: MockClient((req) async {
          expect(req.url.path, contains('/anime/52991/episodes/1'));
          return http.Response(
            jsonEncode({
              'data': {'synopsis': 'Episode 1 synopsis from jikan-edge.'},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final synopsis = await MalEpisodesPage.loadSynopsis(52991, 1);
      expect(malHtmlCalled, isFalse);
      expect(synopsis, 'Episode 1 synopsis from jikan-edge.');
    });

    test('JikanApi.getAnimeRecommendations parses both jikan-edge and Tenrai payloads', () async {
      final source = await makeSource(DebugApiOverride.jikanEdge);
      JikanClient.instance = JikanClient(
        source: source,
        client: MockClient((req) async {
          expect(req.url.path, contains('/anime/52991/recommendations'));
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'entry': {
                    'malId': 101,
                    'title': 'Edge Rec',
                    'images': {'large': 'https://cdn.example/101.jpg'},
                  },
                  'votes': 42,
                },
                {
                  'entry': {
                    'mal_id': 202,
                    'title': 'Tenrai Rec',
                    'images': {
                      'jpg': {'large_image_url': 'https://cdn.example/202.jpg'},
                    },
                  },
                  'votes': 15,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final recs = await JikanApi().getAnimeRecommendations(52991);
      expect(recs, hasLength(2));
      expect(recs[0].id, 101);
      expect(recs[0].title, 'Edge Rec');
      expect(recs[0].imageUrl, 'https://cdn.example/101.jpg');
      expect(recs[0].votes, 42);
      expect(recs[1].id, 202);
      expect(recs[1].title, 'Tenrai Rec');
      expect(recs[1].imageUrl, 'https://cdn.example/202.jpg');
      expect(recs[1].votes, 15);
    });

    test('featuredSection returns null under jikanEdge and tenrai', () async {
      final malAnime = MalAnime(id: 52991, title: 'Frieren');
      final data = DetailData(id: 52991, category: 'anime', content: malAnime);

      for (final mode in [DebugApiOverride.jikanEdge, DebugApiOverride.tenrai]) {
        final source = await makeSource(mode);
        JikanClient.instance = JikanClient(source: source);
        expect(featuredSection(data), isNull);
      }

      final autoSource = await makeSource(DebugApiOverride.auto);
      JikanClient.instance = JikanClient(source: autoSource);
      expect(featuredSection(data), isNotNull);
    });

    test('picturesSection & recommendationsSection isolate strictly when debugIsolated is true',
        () {
      final malAnime = MalAnime(
        id: 52991,
        title: 'Frieren',
        pictures: [Picture(large: 'https://mal.example/pic.jpg')],
        recommendations: [
          Recommendation(
            animenode: Anime(
              id: 1,
              title: 'MAL v2 Rec',
              imageUrl: '',
              score: 0,
              members: 0,
            ),
            numRecommendations: 10,
          ),
        ],
      );

      // Under Auto (debugIsolated: false), MAL API v2 pictures/recs are rendered.
      final autoData = DetailData(
        id: 52991,
        category: 'anime',
        content: malAnime,
        debugIsolated: false,
      );
      expect(picturesSection(autoData), isNotNull);
      expect(recommendationsSection(autoData), isNotNull);

      // Under Debug isolation with empty debug data, MAL API v2 fields are NOT borrowed.
      final isolatedEmpty = DetailData(
        id: 52991,
        category: 'anime',
        content: malAnime,
        debugIsolated: true,
        debugPictures: const [],
        debugRecommendations: const [],
      );
      expect(picturesSection(isolatedEmpty), isNull);
      expect(recommendationsSection(isolatedEmpty), isNull);

      // Under Debug isolation with populated debug data, debug items are rendered.
      final isolatedPopulated = DetailData(
        id: 52991,
        category: 'anime',
        content: malAnime,
        debugIsolated: true,
        debugPictures: [Picture(large: 'https://jikan.example/pic.jpg')],
        debugRecommendations: [
          Recommendation(
            animenode: Anime(
              id: 2,
              title: 'Debug Rec',
              imageUrl: '',
              score: 0,
              members: 0,
            ),
            numRecommendations: 5,
          ),
        ],
      );
      expect(picturesSection(isolatedPopulated), isNotNull);
      expect(recommendationsSection(isolatedPopulated), isNotNull);
    });
  });
}
