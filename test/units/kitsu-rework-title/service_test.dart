import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media_detail.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/no_network.dart';
import 'fakes.dart';

void main() {
  setUpAll(() {
    forbidNetwork();
    sqfliteFfiInit();
  });

  Map<String, dynamic> withEntry(String root) => animeAnswer(
        root: root,
        edit: (node) => node['myLibraryEntry'] = {'id': '900', 'status': 'CURRENT', 'progress': 5},
      );

  FakeKitsu site() => FakeKitsu(
        graphql: {
          'findAnimeBySlug': (r) => r.body.contains('myLibraryEntry') ? withEntry('findAnimeBySlug') : animeAnswer(),
          'findAnimeById': (r) => r.body.contains('query MyEntry')
              ? {
                  'data': {
                    'findAnimeById': {'id': '46474', 'myLibraryEntry': null}
                  }
                }
              : animeAnswer(root: 'findAnimeById'),
        },
        rest: {'/anime/12/characters': (_) => castDocument(), '/anime/46474': (_) => ratingsDocument()},
      );

  group('with the device cache', () {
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

    KitsuMediaDetailService restart(FakeKitsu fake) =>
        KitsuMediaDetailService(graphql: fake.gql, cache: KitsuMemoryCache(disk: disk, clock: () => now));

    test('open = 1 request, reopen = 0, a restart within 30 minutes = 0, after them = 1', () async {
      final fake = site();
      final first = restart(fake);
      final d = await first.detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren');
      expect(d!.id, '46474');
      expect(fake.count, 1);
      await first.detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren');
      await first.detail(KitsuMediaKind.anime, id: '46474');
      expect(fake.count, 1, reason: 'known under its slug and its id');
      await KitsuDiskCache.flush();

      now = now.add(const Duration(minutes: 20));
      final again = await restart(fake).detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren');
      expect(again!.titles.canonical, 'Sousou no Frieren');
      expect(fake.count, 1, reason: 'read back from the device');

      now = now.add(const Duration(minutes: 15));
      await restart(fake).detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren');
      expect(fake.count, 2, reason: 'older than 30 minutes');
    });

    test('signed in: the entry comes in the same request, kept under the user, not with the title', () async {
      final fake = site();
      final service = restart(fake);
      final d = await service.detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren', user: 'me');
      expect(fake.count, 1);
      expect(fake.bodies.single, contains('myLibraryEntry'));
      expect(d!.myLibraryEntry, isNull, reason: 'the title itself is the same for everyone');
      expect(service.peekMine('me', KitsuMediaKind.anime, '46474')!.entry!['progress'], 5);
      final mine = await service.mine('me', KitsuMediaKind.anime, '46474');
      expect(mine.entry!['status'], 'CURRENT');
      expect(fake.count, 1);
      await KitsuDiskCache.flush();

      final later = restart(fake);
      await later.detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren', user: 'me');
      await later.mine('me', KitsuMediaKind.anime, '46474');
      expect(fake.count, 1, reason: 'the title and the entry come back from the device');

      // Another account reads the same title from the device but asks its own entry.
      await later.mine('other', KitsuMediaKind.anime, '46474');
      expect(fake.count, 2);
      expect(fake.bodies.last, contains('query MyEntry'));
    });

    test('an entry written from the page is kept: reopening sends nothing', () async {
      final fake = site();
      final service = restart(fake);
      await service.detail(KitsuMediaKind.anime, id: '46474', user: 'me');
      service.keepMine('me', KitsuMediaKind.anime, '46474', {'id': '900', 'status': 'COMPLETED', 'progress': 28});
      await KitsuDiskCache.flush();
      final mine = await restart(fake).mine('me', KitsuMediaKind.anime, '46474');
      expect(mine.entry!['status'], 'COMPLETED');
      expect(fake.count, 1);
    });

    test('the histogram, the favourite and the pages are kept too', () async {
      final fake = site();
      final service = restart(fake);
      final r = await service.ratings(KitsuMediaKind.anime, '46474');
      expect(r.total, 1230);
      var lookups = 0;
      Future<String?> lookup() async {
        lookups++;
        return '77';
      }

      final fav = await service.favourite('me', KitsuMediaKind.anime, '46474', lookup: lookup);
      expect(fav.id, '77');
      final cast = await service.characters(KitsuMediaKind.anime, '12', const KitsuPageArgs(first: 5));
      expect(cast.nodes, isNotEmpty);
      expect(fake.count, 2);
      expect(lookups, 1);
      await KitsuDiskCache.flush();
      final later = restart(fake);
      await later.ratings(KitsuMediaKind.anime, '46474');
      await later.favourite('me', KitsuMediaKind.anime, '46474', lookup: lookup);
      await later.characters(KitsuMediaKind.anime, '12', const KitsuPageArgs(first: 5));
      expect(fake.count, 2);
      expect(lookups, 1);
    });
  });

  test('force asks again; an unknown title is null and not kept', () async {
    final fake = site();
    final service = fake.service();
    await service.detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren');
    await service.detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren', force: true);
    expect(fake.count, 2);
    final missing = FakeKitsu(graphql: {
      'findAnimeBySlug': (_) => {
            'data': {'findAnimeBySlug': null}
          }
    });
    final s = missing.service();
    expect(await s.detail(KitsuMediaKind.anime, slug: 'nope'), isNull);
    expect(await s.detail(KitsuMediaKind.anime, slug: 'nope'), isNull);
    expect(missing.count, 2);
  });

  test('the full cast carries every voice actor with its language, Japanese first', () async {
    final fake = site();
    final cast = await fake.service().characters(KitsuMediaKind.anime, '12', const KitsuPageArgs(first: 5));
    // JSON:API, not GraphQL (whose voices of a character are empty); always pages of 20.
    expect(fake.graphqlCount, 0);
    final q = fake.requests.single.url.queryParameters;
    expect(q['include'], 'character,voices.person');
    expect(q['sort'], 'role');
    expect(q['page[limit]'], '20');
    expect(cast.nodes.single.name, 'Frieren');
    expect(cast.nodes.single.voices.map((v) => v.locale), ['ja_jp', 'en']);
    expect(cast.nodes.single.voice!.name, 'Atsumi Tanezaki');
  });

  test('a page can start anywhere: the cursor is the offset in base64', () {
    expect(KitsuPageArgs.afterOffset(12).after, 'MTI');
    expect(KitsuPageArgs.afterOffset(20).after, 'MjA');
    expect(KitsuPageArgs.afterOffset(0).after, isNull);
  });
}
