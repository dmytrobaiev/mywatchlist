import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/services/api/SimKl/scrapper/simkl_web_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_cdn.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_stats_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_store.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_title_language.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_user.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/no_network.dart';

/// A fake Simkl: answers by path, records every request. Each "run" of the app gets its own
/// (a new client, as after a restart); the database is what survives.
class FakeSimkl {
  FakeSimkl(this.routes);
  final Map<String, Object? Function(Uri uri)> routes;
  final List<Uri> calls = [];

  /// Holds every signed-in answer back until it completes.
  Future<void>? gate;

  late final SimklClient client = SimklClient(
    auth: (send, {idempotent}) async => send(_Client(this), 'token'),
    publicGet: (uri, headers) async => _answer(uri),
    clientId: () => 'cid',
    appVersion: () async => '1.0.0',
  );

  List<String> get paths => [for (final c in calls) c.path];

  http.Response _answer(Uri uri) {
    calls.add(uri);
    final route = routes[uri.path];
    if (route == null) return http.Response('{"error":"not_found"}', 404);
    return http.Response.bytes(utf8.encode(jsonEncode(route(uri))), 200,
        headers: {'content-type': 'application/json; charset=utf-8'});
  }
}

class _Client extends http.BaseClient {
  _Client(this.fake);
  final FakeSimkl fake;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final gate = fake.gate;
    if (gate != null) await gate;
    final r = fake._answer(request.url);
    return http.StreamedResponse(Stream.value(r.bodyBytes), r.statusCode, headers: r.headers);
  }
}

Map<String, dynamic> item(int id, String status, {int watched = 0, String kind = 'show'}) => {
      'status': status,
      'watched_episodes_count': watched,
      'total_episodes_count': 12,
      'not_aired_episodes_count': 0,
      kind: {
        'title': 'Title $id',
        'ids': {'simkl': id},
      },
    };

void main() {
  late AppDatabase db;
  late DateTime now;

  // The account's data on Simkl, changed by the tests between runs.
  late String stamp;
  late String removed;
  late List<Map<String, dynamic>> anime;
  late List<Map<String, dynamic>> delta;

  setUpAll(() {
    forbidNetwork();
    sqfliteFfiInit();
  });

  setUp(() async {
    db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
    AppDatabase.setInstanceForTest(db);
    QueryCache.instance = QueryCache();
    now = DateTime.utc(2027, 1, 1, 12);
    stamp = 't1';
    removed = 'r0';
    anime = [item(1, 'watching', watched: 3), item(2, 'plantowatch')];
    delta = [];
  });

  tearDown(() async {
    await Future<void>.delayed(const Duration(milliseconds: 50)); // the last saves land
    AppDatabase.setInstanceForTest(null);
    await db.close();
  });

  Map<String, Object? Function(Uri)> listRoutes() => {
        '/sync/activities': (_) => {
              'anime': {'all': stamp, 'removed_from_list': removed, 'playback': 'p1'},
              'tv_shows': {'all': 's1', 'removed_from_list': 'r0', 'playback': 'p1'},
              'movies': {'all': 'm1', 'removed_from_list': 'r0', 'playback': 'p1'},
            },
        '/sync/all-items/anime': (u) => {'anime': u.queryParameters.containsKey('date_from') ? delta : anime},
        '/sync/all-items/shows': (_) => {
              'shows': [item(10, 'watching')],
            },
        '/sync/all-items/movies': (_) => {
              'movies': [item(20, 'completed', kind: 'movie')],
            },
        '/ratings/anime': (_) => [
              {'id': 1, 'simkl': {'rating': 8.4, 'votes': 120}},
            ],
        '/ratings/tv': (_) => [],
        '/ratings/movies': (_) => [],
        '/sync/playback/anime': (_) => [
              {
                'progress': 40,
                'paused_at': '2026-12-31T10:00:00Z',
                'episode': {'episode': 4},
                'show': {'title': 'Paused', 'ids': {'simkl': 1}},
              },
            ],
        '/sync/add-to-list': (_) => {'added': {}},
        '/sync/remove-from-list': (_) => {'deleted': {}},
      };

  SimklListService listOf(FakeSimkl fake, {SimklKind kind = SimklKind.anime, String owner = 'me'}) => SimklListService(
        kind: kind,
        client: fake.client,
        clock: () => now,
        owner: () => owner,
        onChanges: (_, __, ___) {},
      );

  /// A first run that reads the whole list and saves it.
  Future<void> firstRun() async {
    final fake = FakeSimkl(listRoutes());
    await listOf(fake).entries();
    expect(fake.paths, ['/sync/activities', '/sync/all-items/anime', '/ratings/anime']);
  }

  /// The saved list at once, then (awaited here) the activities check behind it.
  Future<List<ListEntryView>> coldStart(SimklListService service) async {
    final shown = await service.entries();
    await service.pendingCheck;
    return shown;
  }

  group('lists', () {
    test('cold start, same activities: the saved list and only /sync/activities', () async {
      await firstRun();
      now = now.add(const Duration(hours: 2));
      final fake = FakeSimkl(listRoutes());
      final service = listOf(fake);
      final shown = await coldStart(service);
      expect(shown.map((e) => e.id), [1, 2]);
      expect(shown.first.progress, 3);
      expect(shown.first.meanScore, 8.4, reason: 'the community scores are saved with the list');
      expect(fake.paths, ['/sync/activities']);
      expect(service.fullPulls + service.deltaPulls, 0);
    });

    test('the saved list shows before the activities answer', () async {
      await firstRun();
      final fake = FakeSimkl(listRoutes());
      final answers = Completer<void>();
      fake.gate = answers.future;
      final service = listOf(fake);
      final shown = await service.entries();
      expect(shown.map((e) => e.id), [1, 2]);
      expect(fake.calls, isEmpty, reason: 'Simkl has not answered yet');
      answers.complete();
      await service.pendingCheck;
      expect(fake.paths, ['/sync/activities']);
    });

    test('cold start with changes: activities and the delta only, merged into the saved copy', () async {
      await firstRun();
      stamp = 't2';
      delta = [item(1, 'watching', watched: 5), item(3, 'plantowatch')];
      final fake = FakeSimkl(listRoutes());
      final announced = <int>[];
      final withAnnounce = SimklListService(
        client: fake.client,
        clock: () => now,
        owner: () => 'me',
        onChanges: (kind, changed, removedIds) => announced.addAll([for (final e in changed) e.id]),
      );
      final shown = await withAnnounce.entries();
      expect(shown.map((e) => e.id), [1, 2], reason: 'the saved list first');
      await withAnnounce.pendingCheck;
      final fresh = await withAnnounce.entries();
      expect(fresh.map((e) => e.id), [3, 1, 2]);
      expect(fresh[1].progress, 5);
      expect(fake.paths, ['/sync/activities', '/sync/all-items/anime', '/ratings/anime'],
          reason: 'a new title has no community score yet: one ratings call');
      expect(fake.calls[1].queryParameters['date_from'], 't1');
      expect(announced, unorderedEquals([3, 1]));
      expect(withAnnounce.fullPulls, 0);

      // The next run starts from the merged copy, at the new stamp.
      final again = FakeSimkl(listRoutes());
      final third = listOf(again);
      final list = await coldStart(third);
      expect(list.map((e) => e.id), [3, 1, 2]);
      expect(list[1].progress, 5);
      expect(again.paths, ['/sync/activities']);
    });

    test('a removal on another device reads the whole list', () async {
      await firstRun();
      stamp = 't2';
      removed = 'r1';
      anime = [item(2, 'plantowatch')];
      final fake = FakeSimkl(listRoutes());
      final service = listOf(fake);
      await service.entries();
      await service.pendingCheck;
      final fresh = await service.entries();
      expect(fresh.map((e) => e.id), [2]);
      expect(fake.paths, ['/sync/activities', '/sync/all-items/anime']);
      expect(fake.calls[1].queryParameters.containsKey('date_from'), isFalse);
      expect(service.fullPulls, 1);
    });

    test('a write of ours is saved: after a restart the change is pulled', () async {
      final first = FakeSimkl(listRoutes());
      final service = listOf(first);
      final list = await service.entries();
      await service.save(list[1], status: ListEntryStatus.current);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      // The app stops before reading the list again; Simkl's stamp has the one-second grain.
      final fake = FakeSimkl(listRoutes());
      delta = [item(2, 'watching')];
      final next = listOf(fake);
      await coldStart(next);
      expect(fake.paths, ['/sync/activities', '/sync/all-items/anime']);
      expect(fake.calls[1].queryParameters['date_from'], 't1');
    });

    test('a write made before the saved list is read still pulls the change', () async {
      await firstRun();
      final fake = FakeSimkl(listRoutes());
      final next = listOf(fake);
      final entry = ListEntryView(id: 2, category: 'anime', title: 'Title 2', status: ListEntryStatus.planned);
      await next.save(entry, status: ListEntryStatus.current);
      delta = [item(2, 'watching')];
      final list = await coldStart(next);
      expect(list.map((e) => e.id), [1, 2]);
      expect(fake.paths, ['/sync/add-to-list', '/sync/activities', '/sync/all-items/anime']);
      expect(fake.calls[2].queryParameters['date_from'], 't1');
      expect((await next.entries()).firstWhere((e) => e.id == 2).status, ListEntryStatus.current);
    });

    test('a removal of ours is saved: after a restart the whole list is read', () async {
      final first = FakeSimkl(listRoutes());
      final service = listOf(first);
      final list = await service.entries();
      await service.removeMany([list[1]]);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      anime = [item(1, 'watching', watched: 3)];
      final fake = FakeSimkl(listRoutes());
      final next = listOf(fake);
      await coldStart(next);
      expect(fake.paths, ['/sync/activities', '/sync/all-items/anime']);
      expect(fake.calls[1].queryParameters.containsKey('date_from'), isFalse);
    });

    test('another account never sees the saved list, and its switch drops the old rows', () async {
      await firstRun();
      final fake = FakeSimkl(listRoutes());
      final other = listOf(fake, owner: 'someone');
      await other.entries();
      expect(fake.paths, ['/sync/activities', '/sync/all-items/anime', '/ratings/anime']);
      expect(await SimklStore.readText('${SimklStore.userPrefix('me')}list:anime:items', maxAge: const Duration(days: 1), now: now),
          isNotNull);

      var owner = 'me';
      final switching = SimklListService(client: FakeSimkl(listRoutes()).client, clock: () => now, owner: () => owner);
      await switching.entries(force: true);
      owner = 'someone';
      await switching.entries(force: true);
      expect(await SimklStore.readText('${SimklStore.userPrefix('me')}list:anime:items', maxAge: const Duration(days: 1), now: now),
          isNull);
    });

    test('cold start of the home and the list tab: one request', () async {
      // First run: every list, the paused sessions, the settings.
      final first = FakeSimkl(listRoutes());
      for (final k in SimklKind.values) {
        await listOf(first, kind: k).entries();
      }
      await listOf(first).playback();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final user = SimklUser(client: first.client, owner: () => 'me', now: () => now);
      first.routes['/users/settings'] = (_) => {
            'user': {'name': 'Me'},
            'anime_title_language': 'romaji',
          };
      await user.settings();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Restart.
      now = now.add(const Duration(minutes: 10));
      final fake = FakeSimkl(listRoutes());
      final lists = [for (final k in SimklKind.values) listOf(fake, kind: k)];
      final settings = await SimklUser(client: fake.client, owner: () => 'me', now: () => now).settings();
      expect(settings.titleLanguage, SimklTitleLanguage.romaji);
      final shown = await Future.wait([for (final l in lists) l.entries()]);
      expect([for (final l in shown) l.length], [1, 2, 1]);
      final sessions = await lists[1].playback();
      expect(sessions.single.simklId, 1);
      for (final l in lists) {
        await l.pendingCheck;
      }
      expect(fake.paths, ['/sync/activities']);
    });
  });

  group('paused sessions', () {
    // What Simkl really answers: `playback: null` in every kind, and 404 with no paused session.
    Map<String, Object? Function(Uri)> realRoutes() => {
          '/sync/activities': (_) => {
                'tv_shows': {'all': 's1', 'removed_from_list': 'r0', 'playback': null},
              },
        };

    test('no paused session (404) is kept like an empty answer: a restart asks nothing', () async {
      final first = FakeSimkl(realRoutes());
      expect(await listOf(first, kind: SimklKind.tv).playback(), isEmpty);
      expect(first.paths, ['/sync/activities', '/sync/playback/shows']);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      now = now.add(const Duration(minutes: 10));
      final again = FakeSimkl(realRoutes());
      expect(await listOf(again, kind: SimklKind.tv).playback(), isEmpty);
      expect(again.paths, ['/sync/activities']);
    });
  });

  group('title pages', () {
    const html = '<html><head><script>var big = "${'x'}";</script><style>.a{}</style></head>'
        '<body><!-- note --><h1>Title</h1></body></html>';

    ({SimklDetailService service, FakeSimkl api, List<Uri> pages}) detail() {
      final api = FakeSimkl({
        '/anime/7': (_) => {
              'title': 'Seven',
              'ids': {'simkl': 7, 'slug': 'seven'},
            },
        '/anime/episodes/7': (_) => [
              {'episode': 1, 'title': 'One', 'type': 'episode', 'ids': {'simkl_id': 70}},
            ],
      });
      final pages = <Uri>[];
      final web = SimklWebClient(
        get: (uri, headers) async {
          pages.add(uri);
          return http.Response(html, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        },
        spacing: Duration.zero,
        now: () => now,
      );
      final service = SimklDetailService(
        client: api.client,
        web: web,
        runner: <Q, R>(R Function(Q) parse, Q input) async => parse(input),
        now: () => now,
      );
      return (service: service, api: api, pages: pages);
    }

    test('reopened after a restart within the max age: 0 requests', () async {
      final run1 = detail();
      final t = await run1.service.title(7);
      await run1.service.episodes(7);
      await run1.service.page(7, 'seven');
      expect(run1.api.calls.length + run1.pages.length, 3);
      await Future<void>.delayed(const Duration(milliseconds: 50)); // the saves land

      now = now.add(const Duration(minutes: 20));
      final run2 = detail();
      final again = await run2.service.title(7);
      final episodes = await run2.service.episodes(7);
      await run2.service.page(7, 'seven');
      expect(again.title, t.title);
      expect(episodes.single.number, 1);
      expect(run2.api.calls, isEmpty);
      expect(run2.pages, isEmpty);
    });

    test('past the max age, or refreshed, the network is asked and the copy replaced', () async {
      final run1 = detail();
      await run1.service.title(7);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      now = now.add(const Duration(minutes: 31));
      final run2 = detail();
      await run2.service.title(7);
      expect(run2.api.paths, ['/anime/7']);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      final run3 = detail();
      run3.service.invalidate(7);
      await run3.service.title(7);
      expect(run3.api.paths, ['/anime/7'], reason: 'pull to refresh does not read the saved copy');
      await run3.service.title(7, force: true);
      expect(run3.api.paths, ['/anime/7', '/anime/7']);
    });

    test('the saved page has no scripts, styles or comments', () {
      expect(compactSimklHtml(html), '<html><head></head><body><h1>Title</h1></body></html>');
    });

    test('TMDB bundle and art after a restart: 0 requests', () async {
      SimklTmdbClient client() => SimklTmdbClient(
            fetch: (uri) async {
              final body = switch (uri.path) {
                '/tmdb/tv/5' => {'id': 5, 'name': 'Five'},
                '/art/simkl/7' => {'logos': <Object>[]},
                _ => null,
              };
              return body == null ? http.Response('', 404) : http.Response(jsonEncode(body), 200);
            },
            language: () => 'en',
            host: 'meta.example',
            parse: SimklTmdbClient.inline,
            now: () => now,
          );
      final run1 = client();
      expect((await run1.title(const SimklTmdbTarget(5, isTv: true)))?.title, 'Five');
      await run1.art(7);
      expect(run1.requests, 2);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      now = now.add(const Duration(hours: 3));
      final run2 = client();
      expect((await run2.title(const SimklTmdbTarget(5, isTv: true)))?.title, 'Five');
      await run2.art(7);
      expect(run2.requests, 0);
      await run2.title(const SimklTmdbTarget(5, isTv: true), force: true);
      expect(run2.requests, 1);
    });

    test('CDN calendar after a restart: 0 requests; after a pull to refresh: asked', () async {
      var downloads = 0;
      SimklCdn cdn() => SimklCdn(
            get: (uri, headers) async {
              downloads++;
              return http.Response(
                  jsonEncode({
                    'calendar': [
                      {'simkl_id': 1, 'date': '2027-01-02T10:00:00Z', 'episode': {'episode': 3}},
                    ],
                    'metadata': {
                      '1': {'title': 'One', 'ids': {'simkl_id': 1}},
                    },
                  }),
                  200);
            },
            clientId: () => 'cid',
            appVersion: () async => '1.0.0',
            now: () => now,
          );
      expect((await cdn().calendar()).single.episode, 3);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final run2 = cdn();
      expect((await run2.calendar()).single.episode, 3);
      expect(downloads, 1);
      run2.invalidate();
      await run2.calendar();
      expect(downloads, 2);
    });

    test('profile extras after a restart: 0 requests', () async {
      final api = FakeSimkl({
        '/users/9/stats': (_) => {
              'anime': {'total_mins': 600},
            },
      });
      final first = SimklStatsService(client: api.client, owner: () => 'me', now: () => now);
      expect((await first.watchStats(9))?.totalMins, 600);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final again = FakeSimkl(api.routes);
      final second = SimklStatsService(client: again.client, owner: () => 'me', now: () => now);
      expect((await second.watchStats(9))?.totalMins, 600);
      expect(again.calls, isEmpty);
      second.refresh();
      await second.watchStats(9);
      expect(again.paths, ['/users/9/stats']);
    });
  });

  test('sign out clears the Simkl rows', () async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    await firstRun();
    await SimklStore.write('${SimklStore.prefix}title:anime:page:7', '<p>', maxAge: const Duration(hours: 1), now: now);
    await QueryCache.instance.writeDiskRaw('mal:kept', '{}', fetchedAt: now);
    Future<int> simklRows() async =>
        (await db.raw.query('query_cache', where: 'tracker = ?', whereArgs: ['simkl'])).length;
    expect(await simklRows(), greaterThanOrEqualTo(3));

    UserSimklV2.instance.clear();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await simklRows(), 0);
    expect(await QueryCache.instance.readDiskRaw('mal:kept', now: now), isNotNull, reason: 'other trackers keep theirs');

    final fake = FakeSimkl(listRoutes());
    await listOf(fake).entries();
    expect(fake.paths, ['/sync/activities', '/sync/all-items/anime', '/ratings/anime']);
  });
}
