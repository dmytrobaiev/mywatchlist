import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mwl_commons/mwl_commons.dart' show MalSearchItemHtml, MalSearchPageHtml;
import 'package:mywatchlist/screens/search/search_filters.dart';
import 'package:mywatchlist/screens/search/search_service.dart';
import 'package:mywatchlist/screens/search/search_sources.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_news.dart' as jikan_news;
import 'package:mywatchlist/services/api/Jikan/jikan_anime_videos.dart' as jikan_videos;
import 'package:mywatchlist/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/jikan_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'source_fakes.dart';

Future<SharedPreferences> _prefs([Map<String, Object> values = const {}]) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  group('launch choice (Tenrai primary, jikan-edge fallback)', () {
    test('Tenrai answers the probe: Tenrai is the source, Jikan is never asked for catalogue routes',
        () async {
      final rig = SourceRig(probe: true);
      await rig.source.start(await _prefs());
      expect(rig.source.active, DataSource.tenrai);
      expect(rig.source.tenraiMuted, isFalse);
      final response = await rig.get('/anime/1/full');
      expect(response.body, contains('"tenrai"'));
      expect(rig.jikanServer.requests, isEmpty);
      expect(rig.tenraiServer.requests.single.toString(), 'https://api.tenrai.org/v1/anime/1/full');
    });

    test('Tenrai fails the probe: Jikan only, Tenrai muted for session by default (not persisted)',
        () async {
      final rig = SourceRig(probe: false);
      final prefs = await _prefs();
      await rig.source.start(prefs);
      expect(rig.source.active, DataSource.jikan);
      expect(rig.source.muteDuration, JikanMuteDuration.nextAppOpen);
      expect(rig.source.tenraiMuted, isTrue);
      expect(rig.source.tenraiMutedForSession, isTrue);
      expect(rig.source.tenraiMutedUntil, isNull);
      await Future<void>.delayed(Duration.zero);
      expect(prefs.getString(JikanSource.mutedUntilKey), isNull);

      final response = await rig.get('/anime/1/full');
      expect(response.body, contains('"jikan"'));
      expect(rig.tenraiServer.requests, isEmpty);

      // Next app opening probes Tenrai again and recovers.
      final nextOpen = SourceRig(probe: true);
      await nextOpen.source.start(prefs);
      expect(nextOpen.probe.calls, 1);
      expect(nextOpen.source.active, DataSource.tenrai);
      expect(nextOpen.source.tenraiMuted, isFalse);
    });

    test('offline device at launch never mutes Tenrai', () async {
      final rig = SourceRig(
        probe: false,
        hasConnectivity: () async => false,
      );
      await rig.source.start(await _prefs());
      expect(rig.probe.calls, 0, reason: 'offline launch skips probe');
      expect(rig.source.active, DataSource.tenrai);
      expect(rig.source.tenraiMuted, isFalse);
    });

    test('network error on probe while internet is unreachable never mutes Tenrai', () async {
      final rig = SourceRig(
        probe: null,
        hasConnectivity: () async => true,
        internetReachable: () async => false,
      );
      await rig.source.start(await _prefs());
      expect(rig.source.active, DataSource.tenrai);
      expect(rig.source.tenraiMuted, isFalse);
    });

    test('a probe that times out or throws selects Jikan', () async {
      final silent = SourceRig(probe: null);
      await silent.source.start(await _prefs());
      expect(silent.source.active, DataSource.jikan, reason: 'probeTimeout elapsed');

      final throwing = JikanSource(probe: () async => throw http.ClientException('refused'));
      await throwing.start(await _prefs());
      expect(throwing.active, DataSource.jikan);
    });

    test('the default probe: one light Tenrai request, a 5xx counts as down, a 429 as up',
        () async {
      final asked = <Uri>[];
      var status = 503;
      JikanSource build() => JikanSource(
            probeClient: MockClient((r) async {
              asked.add(r.url);
              return http.Response('{}', status);
            }),
          );
      final down = build();
      await down.start(await _prefs());
      expect(down.active, DataSource.jikan);
      expect(asked.single, JikanSource.probeUrl);
      status = 429;
      final up = build();
      await up.start(await _prefs());
      expect(up.active, DataSource.tenrai);
    });

    test('a saved mute: Jikan without probing Tenrai until the date, then a probe again', () async {
      final until = DateTime(2026, 11, 20);
      final saved = {
        JikanSource.mutedUntilKey: until.toIso8601String(),
        JikanSource.mutedSinceKey: DateTime(2026, 10, 21).toIso8601String(),
      };
      final rig = SourceRig(probe: true);
      await rig.source.start(await _prefs(saved));
      expect(rig.probe.calls, 0, reason: 'muted Tenrai is not probed');
      expect(rig.source.active, DataSource.jikan);
      expect(rig.source.tenraiMutedUntil, until);
      await rig.get('/anime/1/full');
      await rig.get('/top/anime');
      expect(rig.tenraiServer.requests, isEmpty, reason: 'muted Tenrai is never called');

      final later = SourceRig(probe: true, now: until.add(const Duration(minutes: 1)));
      await later.source.start(await _prefs(saved));
      expect(later.probe.calls, 1);
      expect(later.source.active, DataSource.tenrai);
      expect(later.source.tenraiMuted, isFalse);
    });

    test('requests wait for the probe and go only to the chosen source', () async {
      final rig = SourceRig(probe: null);
      final probing = rig.source.start(await _prefs());
      final response = rig.get('/anime/1/full');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(rig.jikanServer.requests, isEmpty, reason: 'nothing leaves before the choice');
      expect(rig.tenraiServer.requests, isEmpty);
      rig.probe.pending!.complete(false);
      await probing;
      expect((await response).body, contains('"jikan"'));
      expect(rig.tenraiServer.requests, isEmpty);
    });

    test('the wait for the probe is bounded', () async {
      final rig = SourceRig(probe: null, readyTimeout: const Duration(milliseconds: 30));
      unawaited(rig.source.start(await _prefs()));
      final response = await rig.get('/anime/1/full');
      expect(response.body, contains('"tenrai"'), reason: 'still undecided: the default primary');
    });

    test('a source never started uses Tenrai at once', () async {
      final rig = SourceRig();
      expect(await rig.source.ready.then((_) => rig.source.active), DataSource.tenrai);
      await rig.get('/anime/1/full');
      expect(rig.tenraiServer.requests, hasLength(1));
      expect(rig.probe.calls, 0);
    });
  });

  group('during the session', () {
    test('Tenrai refused: Jikan answers after the failure, Tenrai is muted, next requests skip it',
        () async {
      final rig = SourceRig(tenrai: ServerMode.refused);
      final prefs = await _prefs();
      await rig.source.start(prefs);
      expect(rig.source.active, DataSource.tenrai);

      final response = await rig.get('/anime/1/full');
      await rig.source.confirmation;
      expect(response.body, contains('"jikan"'));
      expect(rig.source.active, DataSource.jikan);
      expect(rig.source.tenraiMuted, isTrue);
      expect(rig.source.tenraiMutedForSession, isTrue);
      expect(rig.inFlight.max, 1, reason: 'never both servers at once');
      await Future<void>.delayed(Duration.zero);
      expect(prefs.getString(JikanSource.mutedUntilKey), isNull);

      await rig.get('/anime/1/characters');
      expect(rig.tenraiServer.requests, hasLength(1));
      expect(rig.client.isUnreachable, isFalse);
    });

    test('both Tenrai and Jikan refused (offline): throws without muting Tenrai', () async {
      final rig = SourceRig(tenrai: ServerMode.refused, jikan: ServerMode.refused);
      await rig.source.start(await _prefs());
      expect(rig.source.active, DataSource.tenrai);

      await expectLater(rig.get('/anime/1/full'), throwsA(isA<JikanUnavailable>()));
      expect(rig.source.tenraiMuted, isFalse);
      expect(rig.source.active, DataSource.tenrai);
    });

    test('reportTenraiNetworkFailure mutes only when online', () async {
      final offline = SourceRig(
        probe: true,
        hasConnectivity: () async => false,
      );
      await offline.source.start(await _prefs());
      expect(await offline.source.reportTenraiNetworkFailure(), isFalse);
      expect(offline.source.tenraiMuted, isFalse);

      final online = SourceRig(
        probe: true,
        tenrai: ServerMode.refused,
        hasConnectivity: () async => true,
        internetReachable: () async => true,
      );
      await online.source.start(await _prefs());
      expect(await online.source.reportTenraiNetworkFailure(), isTrue);
      await online.source.confirmation;
      expect(online.source.tenraiMuted, isTrue);

      // One route failing while Tenrai itself answers does not mute it.
      final routeOnly = SourceRig(
        probe: true,
        hasConnectivity: () async => true,
        internetReachable: () async => true,
      );
      await routeOnly.source.start(await _prefs());
      await routeOnly.source.reportTenraiNetworkFailure();
      await routeOnly.source.confirmation;
      expect(routeOnly.source.tenraiMuted, isFalse);
      expect(routeOnly.source.active, DataSource.tenrai);
    });

    test('a silent Tenrai: Jikan only after the Tenrai timeout, never in parallel', () async {
      final rig = SourceRig(tenrai: ServerMode.silent, requestTimeout: const Duration(milliseconds: 60));
      await rig.source.start(await _prefs());
      final watch = Stopwatch()..start();
      final response = await rig.get('/anime/1/statistics');
      await rig.source.confirmation;
      expect(response.body, contains('"jikan"'));
      expect(watch.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 60)),
          reason: 'Jikan is asked only once Tenrai gave up, no hedge');
      expect(rig.source.active, DataSource.jikan);
    });

    test('many requests failing together switch once and none reaches both servers at once', () async {
      final rig = SourceRig(tenrai: ServerMode.refused);
      await rig.source.start(await _prefs());
      var changes = 0;
      rig.source.addListener(() => changes++);
      final answers = await Future.wait([
        for (final p in ['/anime/1/full', '/anime/2/full', '/anime/3/full']) rig.get(p),
      ]);
      await rig.source.confirmation;
      expect(answers.every((r) => r.body.contains('"jikan"')), isTrue);
      expect(changes, 1);
      for (final p in ['/anime/1/full', '/anime/2/full', '/anime/3/full']) {
        expect(rig.tenraiServer.requests.where((u) => u.path == '/v1$p'), hasLength(1));
        expect(rig.jikanServer.requests.where((u) => u.path == '/v4$p'), hasLength(1));
      }
    });

    test('a Tenrai 5xx fails over to Jikan and mutes Tenrai', () async {
      final rig = SourceRig(tenrai: ServerMode.error503);
      await rig.source.start(await _prefs());
      final response = await rig.get('/anime/1/reviews');
      await rig.source.confirmation;
      expect(response.statusCode, 200);
      expect(response.body, contains('"jikan"'));
      expect(rig.source.active, DataSource.jikan);
      expect(rig.source.tenraiMuted, isTrue);
    });

    test('one route answering 5xx while Tenrai answers the probe: fallback for that request only',
        () async {
      final rig = SourceRig(tenrai: ServerMode.error503);
      await rig.source.start(await _prefs());
      rig.probe.answer = true;
      final response = await rig.get('/anime/1/reviews');
      await rig.source.confirmation;
      expect(response.body, contains('"jikan"'));
      expect(rig.source.active, DataSource.tenrai);
      expect(rig.source.tenraiMuted, isFalse);
    });

    test('Jikan down while Tenrai is muted: the request fails, Tenrai is not asked', () async {
      final rig = SourceRig(probe: false, jikan: ServerMode.refused);
      await rig.source.start(await _prefs());
      await expectLater(rig.get('/anime/1/full'), throwsA(isA<JikanUnavailable>()));
      expect(rig.tenraiServer.requests, isEmpty);
      expect(rig.client.isUnreachable, isTrue, reason: 'no source left: callers go to their fallbacks');
    });

    test('Jikan down while Tenrai is no longer muted: Tenrai takes over', () async {
      final rig = SourceRig(probe: false, jikan: ServerMode.refused);
      await rig.source.start(await _prefs({JikanSource.muteDurationKey: 'oneDay'}));
      rig.clock = rig.clock.add(const Duration(hours: 2));
      await rig.source.setMuteDuration(JikanMuteDuration.oneHour);
      expect(rig.source.tenraiMuted, isFalse);
      expect(rig.source.active, DataSource.jikan);
      final response = await rig.get('/anime/1/full');
      expect(response.body, contains('"tenrai"'));
      expect(rig.source.active, DataSource.tenrai);
      expect(rig.inFlight.max, 1);
    });

    test('endpoints Tenrai lacks route directly to jikan-edge without muting Tenrai', () async {
      final rig = SourceRig(probe: true);
      await rig.source.start(await _prefs());
      for (final path in ['/users/someone/full', '/users/someone/statistics', '/anime/1/userupdates', '/clubs/1']) {
        final response = await rig.get(path);
        expect(response.body, contains('"jikan"'));
      }
      expect(rig.jikanServer.requests, hasLength(4));
      expect(rig.tenraiServer.requests, isEmpty);
      expect(rig.source.active, DataSource.tenrai);
      expect(rig.client.isUnreachable, isFalse);
    });

    test('Retry buttons do not end a mute', () async {
      final rig = SourceRig(probe: false);
      await rig.source.start(await _prefs());
      rig.client.resetReachability();
      expect(rig.source.tenraiMuted, isTrue);
      expect(rig.source.active, DataSource.jikan);
    });
  });

  group('settings', () {
    test('Test again: Tenrai answers -> unmuted and saved; fails -> muted again from now', () async {
      final rig = SourceRig(probe: false);
      final prefs = await _prefs({JikanSource.muteDurationKey: 'oneDay'});
      await rig.source.start(prefs);
      expect(rig.source.active, DataSource.jikan);

      rig.probe.answer = true;
      expect(await rig.source.testAgain(), DataSource.tenrai);
      expect(rig.source.tenraiMuted, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(prefs.getString(JikanSource.mutedUntilKey), isNull);
      await rig.get('/anime/1/full');
      expect(rig.tenraiServer.requests, hasLength(1));

      rig.clock = rig.clock.add(const Duration(days: 2));
      rig.probe.answer = false;
      expect(await rig.source.testAgain(), DataSource.jikan);
      expect(rig.source.tenraiMutedUntil, rig.clock.add(const Duration(days: 1)));
    });

    test('the mute duration is saved, read at launch and applied to the next mute', () async {
      final rig = SourceRig(probe: true);
      final prefs = await _prefs();
      await rig.source.start(prefs);
      await rig.source.setMuteDuration(JikanMuteDuration.oneHour);
      expect(prefs.getString(JikanSource.muteDurationKey), 'oneHour');

      final next = SourceRig(probe: false);
      await next.source.start(prefs);
      expect(next.source.muteDuration, JikanMuteDuration.oneHour);
      expect(next.source.tenraiMutedUntil, next.clock.add(const Duration(hours: 1)));
    });

    test('changing the mute duration updates an active mute from its start', () async {
      final start = DateTime(2026, 10, 30, 12);
      final rig = SourceRig(probe: false, now: start);
      await rig.source.start(await _prefs({JikanSource.muteDurationKey: 'oneDay'}));
      await rig.source.setMuteDuration(JikanMuteDuration.oneHour);
      expect(rig.source.tenraiMutedUntil, start.add(const Duration(hours: 1)));

      await rig.source.setMuteDuration(JikanMuteDuration.nextAppOpen);
      expect(rig.source.tenraiMuted, isTrue);
      expect(rig.source.tenraiMutedForSession, isTrue);
      expect(rig.source.tenraiMutedUntil, isNull);
    });

    test('legacy persisted mute durations migrate to nextAppOpen default', () {
      expect(JikanMuteDuration.byName('threeDays'), JikanMuteDuration.nextAppOpen);
      expect(JikanMuteDuration.byName('oneWeek'), JikanMuteDuration.nextAppOpen);
      expect(JikanMuteDuration.byName(null), JikanMuteDuration.nextAppOpen);
    });

    test('baseFor follows the active source and Tenrai coverage', () async {
      final rig = SourceRig(probe: true);
      await rig.source.start(await _prefs());
      expect(rig.source.baseFor('/anime/1/full'), JikanSource.tenraiBase);
      expect(rig.source.baseFor('/users/Xinil/full'), JikanSource.jikanBase);
      expect(rig.source.baseFor('/anime/1/userupdates'), JikanSource.jikanBase);
      rig.probe.answer = false;
      rig.source.tenraiFailed();
      await rig.source.confirmation;
      expect(rig.source.baseFor('/anime/1/full'), JikanSource.jikanBase);
    });
  });

  group('F-46: JikanClient.get(useCache: false) bypasses Tenrai cache', () {
    test('useCache: false skips Tenrai cache and fetches a fresh response', () async {
      final rig = SourceRig(probe: true);
      var seq = 0;
      rig.tenraiServer.body = (_) => '{"data":{"mal_id":${++seq},"title":"fresh-$seq"}}';
      await rig.source.start(await _prefs());

      final url = SourceRig.jikanUrl('/random/anime');
      final first = await rig.client.get(url, useCache: true);
      final cached = await rig.client.get(url, useCache: true);
      expect(first.body, contains('fresh-1'));
      expect(cached.body, contains('fresh-1'));
      expect(rig.tenraiServer.requests, hasLength(1));

      final fresh = await rig.client.get(url, useCache: false);
      expect(fresh.body, contains('fresh-2'));
      expect(rig.tenraiServer.requests, hasLength(2));
    });
  });

  group('F-16: SearchService genres_exclude and producers on Tenrai vs jikan-edge', () {
    late JikanClient savedClient;
    late JikanSource savedSource;

    setUp(() {
      savedClient = JikanClient.instance;
      savedSource = JikanSource.instance;
    });

    tearDown(() {
      JikanClient.instance = savedClient;
      JikanSource.instance = savedSource;
      SearchService.reset();
    });

    test('Tenrai active: anime search sends genres_exclude and producers', () async {
      final rig = SourceRig(probe: true);
      rig.tenraiServer.body = (_) => jsonEncode({
            'data': [
              {'mal_id': 1, 'title': 'Bebop', 'type': 'TV'}
            ],
            'pagination': {'has_next_page': false},
          });
      await rig.source.start(await _prefs());
      JikanSource.instance = rig.source;
      JikanClient.instance = rig.client;
      SearchService.malSearchPage = ({
        required String category,
        String query = '',
        Map<String, Object?> filters = const {},
        int page = 1,
      }) async =>
          Completer<MalSearchPageHtml?>().future;

      final page = await const SearchService().search(SearchRequest(
        category: SearchCategory.anime,
        query: '',
        filters: SearchFilters.empty
            .set(FilterKey.genresOut, [12, 9])
            .set(FilterKey.producer, 14),
      ));

      expect(page.source, MediaSource.jikan);
      expect(page.media.single.id, 1);
      final req = rig.tenraiServer.requests.single;
      expect(req.path, '/v1/anime');
      expect(req.queryParameters['genres_exclude'], '12,9');
      expect(req.queryParameters['producers'], '14');
      expect(rig.jikanServer.requests, isEmpty);
    });

    test('Tenrai active: manga search sends genres_exclude', () async {
      final rig = SourceRig(probe: true);
      rig.tenraiServer.body = (_) => jsonEncode({
            'data': [
              {'mal_id': 2, 'title': 'Berserk', 'type': 'Manga'}
            ],
            'pagination': {'has_next_page': false},
          });
      await rig.source.start(await _prefs());
      JikanSource.instance = rig.source;
      JikanClient.instance = rig.client;
      SearchService.malSearchPage = ({
        required String category,
        String query = '',
        Map<String, Object?> filters = const {},
        int page = 1,
      }) async =>
          Completer<MalSearchPageHtml?>().future;

      final page = await const SearchService().search(SearchRequest(
        category: SearchCategory.manga,
        query: '',
        filters: SearchFilters.empty.set(FilterKey.genresOut, [12]),
      ));

      expect(page.source, MediaSource.jikan);
      expect(page.media.single.id, 2);
      final req = rig.tenraiServer.requests.single;
      expect(req.path, '/v1/manga');
      expect(req.queryParameters['genres_exclude'], '12');
    });

    test('jikan-edge active: genres_exclude and producers skip jikan-edge and fall back to MAL page',
        () async {
      final rig = SourceRig(probe: false);
      await rig.source.start(await _prefs());
      JikanSource.instance = rig.source;
      JikanClient.instance = rig.client;
      var malCalled = 0;
      SearchService.malSearchPage = ({
        required String category,
        String query = '',
        Map<String, Object?> filters = const {},
        int page = 1,
      }) async {
        malCalled++;
        return const MalSearchPageHtml(
          items: [MalSearchItemHtml(id: 77, category: 'anime', title: 'From MAL')],
        );
      };

      final page = await const SearchService().search(SearchRequest(
        category: SearchCategory.anime,
        query: '',
        filters: SearchFilters.empty
            .set(FilterKey.genresOut, [12])
            .set(FilterKey.producer, 14),
      ));

      expect(page.source, MediaSource.malPage);
      expect(page.media.single.id, 77);
      expect(malCalled, 1);
      expect(rig.jikanServer.requests, isEmpty,
          reason: 'UnsupportedError skips jikan-edge completely');
      expect(rig.tenraiServer.requests, isEmpty);
    });
  });

  group('F-63: ONA 25-item paging, wired params, and guarded jpg map', () {
    late JikanClient savedClient;

    setUp(() => savedClient = JikanClient.instance);
    tearDown(() => JikanClient.instance = savedClient);

    test('ONA ranking uses 25-item pages on Tenrai so offset 25 requests page 2', () async {
      final rig = SourceRig(probe: true);
      rig.tenraiServer.body = (_) => jsonEncode({
            'data': [
              {'mal_id': 1, 'title': 'ONA', 'type': 'ONA'}
            ],
            'pagination': {'has_next_page': true},
          });
      await rig.source.start(await _prefs());
      JikanClient.instance = rig.client;

      expect(JikanApi.topPageSize, 25);
      await JikanApi().getTopAnimeResult(type: 'ona', limit: 100, offset: 25);
      expect(rig.tenraiServer.requests.single.queryParameters['page'], '2');
    });

    test('getAnimeUserUpdates, getProducers, getSeasonByYearAndSeason, getSchedules forward params',
        () async {
      final rig = SourceRig(probe: true);
      rig.tenraiServer.body = (_) => jsonEncode({
            'data': <Object?>[],
            'pagination': {'has_next_page': false, 'last_visible_page': 1},
          });
      rig.jikanServer.body = (_) => jsonEncode({
            'data': <Object?>[],
            'pagination': {'has_next_page': false, 'last_visible_page': 1},
          });
      await rig.source.start(await _prefs());
      JikanClient.instance = rig.client;

      await JikanApi.getAnimeUserUpdates(1, page: 2);
      expect(rig.jikanServer.requests.last.path, '/v1/anime/1/userupdates');
      expect(rig.jikanServer.requests.last.queryParameters['page'], '2');

      await JikanApi().getProducers(
        page: 3,
        limit: 10,
        q: 'kyo',
        orderBy: ProducersQueryOrderBy.favorites,
        sort: SearchQuerySort.desc,
        letter: 'K',
      );
      expect(rig.tenraiServer.requests.last.path, '/v1/producers');
      expect(rig.tenraiServer.requests.last.queryParameters, {
        'q': 'kyo',
        'page': '3',
        'limit': '10',
        'order_by': 'favorites',
        'sort': 'desc',
        'letter': 'K',
      });

      await JikanApi().getSeasonByYearAndSeason(2024, 'fall', page: 2);
      expect(rig.tenraiServer.requests.last.path, '/v1/seasons/2024/fall');
      expect(rig.tenraiServer.requests.last.queryParameters['page'], '2');

      await JikanApi().getSchedules(filter: 'monday', page: 4);
      expect(rig.tenraiServer.requests.last.path, '/v1/schedules');
      expect(rig.tenraiServer.requests.last.queryParameters, {
        'filter': 'monday',
        'page': '4',
      });
    });

    test('malformed non-map jpg field in anime videos and news does not throw', () {
      final videoImg = jikan_videos.Images.fromAny({'jpg': 'not-a-map'},
          fallbackImageUrl: 'https://cdn.example/v.jpg');
      expect(videoImg.jpg?.imageUrl, 'https://cdn.example/v.jpg');

      final newsImg = jikan_news.Images.fromAny({'jpg': 123},
          fallbackImageUrl: 'https://cdn.example/n.jpg');
      expect(newsImg.jpg?.imageUrl, 'https://cdn.example/n.jpg');
    });
  });
}
