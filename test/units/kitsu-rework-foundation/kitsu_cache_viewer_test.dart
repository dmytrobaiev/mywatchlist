import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_viewer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/no_network.dart';

/// A Kitsu GraphQL endpoint answering `currentAccount`; counts what it is sent.
class _FakeAccount {
  _FakeAccount({this.signedIn = true});

  String id = '42';
  final bool signedIn;
  final List<http.Request> requests = [];
  Completer<void>? hold;

  late final MockClient client = MockClient((r) async {
    requests.add(r);
    final gate = hold;
    if (gate != null) await gate.future;
    return http.Response(
      jsonEncode({
        'data': {
          'currentAccount': signedIn
              ? {
                  'id': 'acc$id',
                  'titleLanguagePreference': 'LOCALIZED',
                  'ratingSystem': 'REGULAR',
                  'sfwFilterPreference': 'SFW',
                  'profile': {
                    'id': id,
                    'name': 'Taro',
                    'slug': 'taro',
                    'avatarImage': {'original': {'url': 'https://media.kitsu.app/a.png'}},
                    'bannerImage': {'original': {'url': 'https://media.kitsu.app/b.png'}},
                  },
                }
              : null,
        },
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  });

  KitsuGraphql get gql => KitsuGraphql(client: client, auth: (send, {idempotent}) => send(client, 'tok'));
}

void main() {
  setUpAll(() {
    forbidNetwork();
    sqfliteFfiInit();
  });

  late AppDatabase db;
  late DateTime now;
  late KitsuDiskCache disk;

  setUp(() async {
    db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
    now = DateTime(2027, 1, 1, 12);
    disk = KitsuDiskCache(cache: QueryCache(database: db, clock: () => now), clock: () => now);
  });

  tearDown(() async {
    await KitsuDiskCache.flush();
    await db.close();
  });

  Future<List<Map<String, Object?>>> rows() => db.raw.query('query_cache');

  group('KitsuDiskCache', () {
    test('rows are keyed kt:, tracker kitsu, tag kitsu', () async {
      await disk.write('trending:anime', {'a': 1}, maxAge: const Duration(hours: 1));
      final all = await rows();
      expect(all.single['cache_key'], 'kt:trending:anime');
      expect(all.single['tracker'], AccountType.kitsu.name);
      expect(all.single['tags'], contains('kitsu'));
      expect((await disk.read('trending:anime'))?.json, {'a': 1});
    });

    test('a row older than the age asked is not read', () async {
      await disk.write('k', [1, 2], maxAge: const Duration(minutes: 10));
      now = now.add(const Duration(minutes: 11));
      expect(await disk.read('k', maxAge: const Duration(minutes: 10)), isNull);
      expect((await disk.read('k'))?.json, [1, 2]);
    });

    test('a large answer goes through the isolate both ways', () async {
      final big = {'items': List.generate(3000, (i) => 'title number $i')};
      await disk.write('big', big, maxAge: const Duration(hours: 1), large: true);
      expect((await disk.read('big'))?.json, big);
    });

    test('a write started before a wipe is dropped', () async {
      final since = KitsuDiskCache.epoch;
      await disk.wipe();
      await disk.write('late', 1, maxAge: const Duration(hours: 1), since: since);
      expect(await rows(), isEmpty);
    });

    test('wipe deletes the Kitsu rows only', () async {
      final qc = QueryCache(database: db, clock: () => now);
      await qc.writeDiskRaw('al:x', '1',
          staleAfter: const Duration(hours: 1), expireAfter: const Duration(days: 1), tracker: AccountType.anilist);
      await disk.write('x', 1, maxAge: const Duration(hours: 1));
      await disk.wipe();
      expect([for (final r in await rows()) r['cache_key']], ['al:x']);
    });

    test('key digests are the same in every run and ignore the order of ids', () {
      expect(KitsuDiskCache.stableIdsHash(['3', '1', '2']), KitsuDiskCache.stableIdsHash([2, 3, 1]));
      expect(KitsuDiskCache.stableHash(['a', 'b']), isNot(KitsuDiskCache.stableHash(['ab'])));
      // Fixed value: FNV-1a never changes between processes (unlike hashCode).
      expect(KitsuDiskCache.stableHash(['kitsu']), '0aaa87a1');
    });
  });

  group('kitsuCached', () {
    late KitsuMemoryCache cache;
    late int loads;

    setUp(() {
      cache = KitsuMemoryCache(disk: disk, clock: () => now);
      loads = 0;
    });

    Future<int> read({bool force = false, Duration maxAge = const Duration(hours: 1), KitsuMemoryCache? on}) =>
        kitsuCached<int>(
          'rows:anime',
          maxAge: maxAge,
          force: force,
          cache: on ?? cache,
          load: () async {
            loads++;
            return {'n': loads};
          },
          parse: (json) => (json as Map)['n'] as int,
        );

    test('memory, then device, then network; a restart within the age sends nothing', () async {
      expect(await read(), 1);
      expect(await read(), 1);
      expect(loads, 1);
      await KitsuDiskCache.flush();
      // A new process: nothing in memory, the same database.
      final restart = KitsuMemoryCache(disk: disk, clock: () => now);
      expect(await read(on: restart), 1);
      expect(loads, 1);
      expect(restart.networkLoads, 0);
    });

    test('callers asking meanwhile share one read', () async {
      final results = await Future.wait([read(), read(), read()]);
      expect(results, [1, 1, 1]);
      expect(loads, 1);
    });

    test('past the age, or forced, it reads Kitsu again', () async {
      await read();
      now = now.add(const Duration(hours: 2));
      expect(await read(), 2);
      expect(await read(force: true), 3);
      expect(loads, 3);
    });

    test('an account switch empties memory; the device copy answers', () async {
      await read();
      await KitsuDiskCache.flush();
      cache.clear();
      expect(cache.peek<int>('rows:anime'), isNull);
      expect(await read(), 1);
      expect(loads, 1);
    });

    test('an answer keep refuses is neither kept nor written', () async {
      var n = 0;
      Future<int> empty() => kitsuCached<int>('empty',
          maxAge: const Duration(hours: 1),
          cache: cache,
          keep: (json) => json != null,
          load: () async {
            n++;
            return null;
          },
          parse: (json) => 0);
      await empty();
      await empty();
      await KitsuDiskCache.flush();
      expect(n, 2);
      expect(await rows(), isEmpty);
    });
  });

  group('KitsuViewer', () {
    test('one request reads id, name, slug, avatar, cover and the settings', () async {
      final fake = _FakeAccount();
      final viewer = KitsuViewer(graphql: fake.gql, disk: disk, clock: () => now, owner: () => 'taro');
      final data = await viewer.get();
      expect(fake.requests, hasLength(1));
      final query = jsonDecode(fake.requests.single.body)['query'] as String;
      expect(query, contains('currentAccount'));
      expect(query, contains('titleLanguagePreference ratingSystem sfwFilterPreference'));
      expect(fake.requests.single.headers['Authorization'], 'Bearer tok');
      expect(data.id, '42');
      expect(data.name, 'Taro');
      expect(data.slug, 'taro');
      expect(data.avatarUrl, 'https://media.kitsu.app/a.png');
      expect(data.coverUrl, 'https://media.kitsu.app/b.png');
      expect(data.ratingSystem, KitsuRatingSystem.regular);
      expect(data.sfwFilter, isTrue);
      expect(data.prefs, const KitsuAccountPrefs(titleLang: 'en', ratingSystem: KitsuRatingSystem.regular, sfwFilter: true));
    });

    test('callers share one read; later ones read memory', () async {
      final fake = _FakeAccount()..hold = Completer<void>();
      final viewer = KitsuViewer(graphql: fake.gql, disk: disk, clock: () => now, owner: () => 'taro');
      final waiting = Future.wait([viewer.get(), viewer.id(), viewer.get()]);
      await Future<void>.delayed(Duration.zero);
      fake.hold!.complete();
      await waiting;
      expect(await viewer.id(), '42');
      expect(fake.requests, hasLength(1));
      expect(viewer.current()?.name, 'Taro');
    });

    test('a restart reads the device copy: 0 requests', () async {
      final fake = _FakeAccount();
      await KitsuViewer(graphql: fake.gql, disk: disk, clock: () => now, owner: () => 'taro').get();
      await KitsuDiskCache.flush();
      now = now.add(const Duration(minutes: 20));
      final restart = KitsuViewer(graphql: fake.gql, disk: disk, clock: () => now, owner: () => 'taro');
      expect((await restart.get()).id, '42');
      expect(fake.requests, hasLength(1));
      // The id is good at any age.
      now = now.add(const Duration(days: 2));
      expect(await KitsuViewer(graphql: fake.gql, disk: disk, clock: () => now, owner: () => 'taro').id(), '42');
      expect(fake.requests, hasLength(1));
    });

    test('another account never reads the first one', () async {
      final fake = _FakeAccount();
      var owner = 'taro';
      final viewer = KitsuViewer(graphql: fake.gql, disk: disk, clock: () => now, owner: () => owner);
      await viewer.get();
      await KitsuDiskCache.flush();
      owner = 'hanako';
      fake.id = '77';
      expect(viewer.current(), isNull);
      expect(await viewer.id(), '77');
      expect(fake.requests, hasLength(2));
    });

    test('signed out is KitsuSessionExpired', () async {
      final viewer = KitsuViewer(graphql: _FakeAccount(signedIn: false).gql, disk: disk, owner: () => 'x');
      await expectLater(viewer.id(), throwsA(isA<KitsuSessionExpired>()));
    });

    test('clear forgets memory, invalidate the device copy too', () async {
      final fake = _FakeAccount();
      final viewer = KitsuViewer(graphql: fake.gql, disk: disk, clock: () => now, owner: () => 'taro');
      await viewer.get();
      await KitsuDiskCache.flush();
      viewer.clear();
      expect(viewer.current(), isNull);
      await viewer.get();
      expect(fake.requests, hasLength(1));
      viewer.invalidate();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await viewer.get();
      expect(fake.requests, hasLength(2));
    });

    test('the library and the catalogue read the account from the viewer', () async {
      final fake = _FakeAccount();
      final viewer = KitsuViewer(graphql: fake.gql, disk: disk, clock: () => now, owner: () => 'taro');
      final rest = <http.Request>[];
      final client = MockClient((r) async {
        rest.add(r);
        return http.Response('{"data":[]}', 200);
      });
      final library = KitsuLibrary(http: KitsuHttp(publicClient: client), viewer: viewer);
      expect(await library.userId(), '42');
      final catalog = KitsuCatalog(http: KitsuHttp(publicClient: client), viewer: viewer);
      expect(catalog.account?.titleLang, 'en');
      expect((await catalog.loadAccountPrefs())?.ratingSystem, KitsuRatingSystem.regular);
      expect(fake.requests, hasLength(1));
      expect(rest, isEmpty);
    });
  });
}
