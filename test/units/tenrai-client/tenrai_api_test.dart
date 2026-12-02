import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_api.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_client.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_params.dart';
import 'package:mywatchlist/services/api/jikan_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tenrai_fakes.dart';

void main() {
  late FakeTenrai fake;
  late TenraiApi api;

  setUp(() {
    fake = FakeTenrai();
    api = TenraiApi(client: fake.client());
  });

  test('one method per OpenAPI path: 103 paths, no duplicate', () {
    expect(TenraiApi.paths.length, 103);
    expect(TenraiApi.paths.toSet().length, 103);
    final spec = File('lib/services/api/Tenrai/tenrai_api.dart').readAsStringSync();
    for (final path in TenraiApi.paths) {
      expect(spec.contains('`GET $path`'), isTrue, reason: 'no method documented for $path');
    }
    expect(TenraiApi.keyOnlyPaths, everyElement(endsWith('/ids')));
  });

  group('real Tenrai answers parse with the Jikan models', () {
    test('anime details, cast, staff, episodes', () async {
      final anime = await api.getAnimeFull(1);
      expect(anime.malId, 1);
      expect(anime.title, isNotEmpty);
      expect(await api.getAnimeCharacters(1), isNotEmpty);
      expect(await api.getAnimeStaff(1), isNotEmpty);
      expect((await api.getAnimeEpisodes(1)).data, isNotEmpty);
    });

    test('news, forum, videos, pictures, statistics, reviews', () async {
      expect((await api.getAnimeNews(1)).data, isNotEmpty);
      expect((await api.getAnimeForum(1, filter: TenraiForumFilter.episode)).data, isNotEmpty);
      await api.getAnimeVideos(1);
      expect((await api.getAnimePictures(1)).data, isNotEmpty);
      final stats = await api.getAnimeStatistics(1);
      expect(stats.scores, isNotEmpty);
      expect((await api.getAnimeReviews(1)).data, isNotEmpty);
      expect((await api.getRecentAnimeReviews()).data, isNotEmpty);
    });

    test('search, seasons, top, schedules, random', () async {
      final search = await api.searchAnime(q: 'bebop', limit: 2);
      expect(search.data, isNotEmpty);
      expect(search.pagination, isNotNull);
      expect((await api.searchManga(q: 'berserk')).data, isNotEmpty);
      expect((await api.getSeasonNow()).data, isNotEmpty);
      expect((await api.getTopAnime()).data, isNotEmpty);
      expect((await api.getSchedules()).data, isNotEmpty);
      expect((await api.getRandomAnime()).malId, greaterThan(0));
      expect((await api.getMangaFull(2)).malId, 2);
    });

    test('characters, people, producers, genres', () async {
      expect((await api.getCharacterFull(417)).name, isNotEmpty);
      expect((await api.getPersonFull(118)).name, isNotEmpty);
      expect((await api.getTopCharacters()).data, isNotEmpty);
      expect((await api.getTopPeople()).data, isNotEmpty);
      expect((await api.getProducerFull(14)).malId, 14);
      expect((await api.searchProducers()).data, isNotEmpty);
      expect((await api.getAnimeGenres()).data, isNotEmpty);
    });
  });

  test('query parameters: lists comma separated, enums by value, nulls left out', () async {
    await api.searchAnime(
      q: 'x',
      type: [AnimeSearchQueryType.tv, AnimeSearchQueryType.tvSpecial],
      rating: [AnimeSearchQueryRating.pg13],
      status: AnimeSearchQueryStatus.airing,
      unapproved: TenraiTriState.only,
      sfwStrict: true,
      minScore: 7.5,
      season: TenraiSeason.fall,
    );
    final url = fake.requests.single;
    expect(url.host, 'api.tenrai.org');
    expect(url.path, '/v1/anime');
    expect(url.queryParameters, {
      'q': 'x',
      'type': 'tv,tv_special',
      'rating': 'pg13',
      'status': 'airing',
      'unapproved': 'only',
      'sfw-strict': 'true',
      'min_score': '7.5',
      'season': 'fall',
    });
  });

  test('path parameters: season and episode', () async {
    try {
      await api.getSeason(2024, TenraiSeason.fall, filter: [AnimeSearchQueryType.tv]);
    } on TenraiHttpError catch (_) {}
    try {
      await api.getAnimeEpisode(1, 5);
    } on TenraiHttpError catch (_) {}
    expect(fake.requests.map((u) => u.path), ['/v1/seasons/2024/fall', '/v1/anime/1/episodes/5']);
    expect(fake.requests.first.queryParameters['filter'], 'tv');
  });

  test('a non-200 answer throws TenraiHttpError with the status', () async {
    final api401 = TenraiApi(
      client: TenraiClient(
        client: MockClient((_) async => http.Response(jsonEncode({'status': 401}), 401)),
        minInterval: Duration.zero,
      ),
    );
    await expectLater(
      api401.getAnimeIds(),
      throwsA(isA<TenraiHttpError>().having((e) => e.statusCode, 'statusCode', 401)),
    );
  });

  group('F-15: TenraiApi._guard single-source routing', () {
    Future<SharedPreferences> emptyPrefs() async {
      SharedPreferences.setMockInitialValues({});
      return SharedPreferences.getInstance();
    }

    test('obeys JikanSource mute and throws TenraiUnavailable without hitting network', () async {
      final asked = <Uri>[];
      final source = JikanSource(
        tenrai: TenraiClient(
          client: MockClient((r) async {
            asked.add(r.url);
            return http.Response('{"data":[]}', 200);
          }),
          minInterval: Duration.zero,
        ),
        probe: () async => false,
      );
      await source.start(await emptyPrefs());
      expect(source.active, DataSource.jikan);
      expect(source.tenraiMuted, isTrue);

      final guarded = TenraiApi(source: source);
      await expectLater(
        guarded.getAnimeArticles(1),
        throwsA(isA<TenraiUnavailable>()),
      );
      expect(asked, isEmpty);
    });

    test('waits for JikanSource.ready before deciding whether to call Tenrai', () async {
      final asked = <Uri>[];
      final probeCompleter = Completer<bool>();
      final source = JikanSource(
        tenrai: TenraiClient(
          client: MockClient((r) async {
            asked.add(r.url);
            return http.Response('{"data":[]}', 200);
          }),
          minInterval: Duration.zero,
        ),
        probe: () => probeCompleter.future,
      );
      final starting = source.start(await emptyPrefs());
      final guarded = TenraiApi(source: source);
      final pending = guarded.getAnimeArticles(1);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(asked, isEmpty, reason: 'nothing leaves while launch probe is pending');

      probeCompleter.complete(false);
      await starting;
      await expectLater(pending, throwsA(isA<TenraiUnavailable>()));
      expect(asked, isEmpty);
    });

    test('mutes Tenrai on network-level errors (ClientException, SocketException, HandshakeException, timeout)',
        () async {
      for (final Object error in [
        http.ClientException('Connection refused'),
        const SocketException('Network unreachable'),
        const HandshakeException('TLS handshake failed'),
      ]) {
        final asked = <Uri>[];
        final source = JikanSource(
          tenrai: TenraiClient(
            client: MockClient((r) async {
              asked.add(r.url);
              throw error;
            }),
            minInterval: Duration.zero,
          ),
          probe: () async => true,
        );
        await source.start(await emptyPrefs());
        final guarded = TenraiApi(source: source);

        await expectLater(
          guarded.getAnimeArticles(1),
          throwsA(isA<TenraiUnavailable>()),
        );
        expect(source.active, DataSource.jikan, reason: '$error must mute Tenrai');
        expect(source.tenraiMuted, isTrue);
        expect(asked, hasLength(1));

        // Subsequent call fails fast without touching the network.
        await expectLater(
          guarded.getAnimeArticles(2),
          throwsA(isA<TenraiUnavailable>()),
        );
        expect(asked, hasLength(1));
      }

      // Timeout also mutes Tenrai.
      final timeoutSource = JikanSource(
        tenrai: TenraiClient(
          client: MockClient((_) => Completer<http.Response>().future),
          minInterval: Duration.zero,
          requestTimeout: const Duration(milliseconds: 30),
        ),
        probe: () async => true,
      );
      await timeoutSource.start(await emptyPrefs());
      await expectLater(
        TenraiApi(source: timeoutSource).getAnimeArticles(1),
        throwsA(isA<TenraiUnavailable>()),
      );
      expect(timeoutSource.active, DataSource.jikan);
      expect(timeoutSource.tenraiMuted, isTrue);
    });

    test('does NOT mute Tenrai on HTTP 5xx for Tenrai-only routes', () async {
      final asked = <Uri>[];
      final source = JikanSource(
        tenrai: TenraiClient(
          client: MockClient((r) async {
            asked.add(r.url);
            return http.Response('{"status":503}', 503);
          }),
          minInterval: Duration.zero,
        ),
        probe: () async => true,
      );
      await source.start(await emptyPrefs());
      final guarded = TenraiApi(source: source);

      await expectLater(
        guarded.getAnimeArticles(1),
        throwsA(isA<TenraiHttpError>().having((e) => e.statusCode, 'statusCode', 503)),
      );
      expect(source.active, DataSource.tenrai, reason: '5xx must not mute Tenrai');
      expect(source.tenraiMuted, isFalse);
      expect(asked, hasLength(1));
    });
  });
}
