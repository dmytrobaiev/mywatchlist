import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/cached_user_profile.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/ui/features/explore/views/explore_data.dart';
import 'package:mywatchlist/data/cache/navigation_memory.dart';
import 'package:mywatchlist/data/cache/session_memo.dart';
import 'package:mywatchlist/ui/features/home/widgets/home_sections.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
  });

  group('QueryCache', () {
    test('evicts least-recently-used RAM entries when maxMemoryEntries is exceeded', () {
      var now = DateTime.utc(2026, 4, 1);
      final cache = QueryCache(maxMemoryEntries: 2, clock: () => now);

      cache.putMemory<String>('k1', 'v1', staleAfter: const Duration(minutes: 10));
      cache.putMemory<String>('k2', 'v2', staleAfter: const Duration(minutes: 10));
      // Touch k1 so k2 becomes the oldest.
      expect(cache.peek<String>('k1'), equals('v1'));

      cache.putMemory<String>('k3', 'v3', staleAfter: const Duration(minutes: 10));
      expect(cache.memoryCount, equals(2));
      expect(cache.peek<String>('k1'), equals('v1'));
      expect(cache.peek<String>('k2'), isNull);
      expect(cache.peek<String>('k3'), equals('v3'));
    });

    test('hydrates from SQLite across cold restarts and performs SWR revalidation',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('mwl_qcache_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final dbPath = p.join(tempDir.path, 'qcache.db');
      var now = DateTime.utc(2026, 5, 1, 12, 0);

      // Cold session 1: fetch and persist to SQLite.
      final db1 = await AppDatabase.open(pathOverride: dbPath, factory: databaseFactoryFfi);
      final cache1 = QueryCache(database: db1, clock: () => now);
      final v1 = await cache1.fetch<Map<String, dynamic>>(
        key: 'home:season:spring',
        fetcher: () async => <String, dynamic>{'count': 10},
        encode: jsonEncode,
        decode: (raw) => jsonDecode(raw) as Map<String, dynamic>,
        staleAfter: const Duration(minutes: 15),
        expireAfter: const Duration(days: 7),
        tags: const <String>{'home'},
        tracker: AccountType.myanimelist,
      );
      expect(v1['count'], equals(10));
      await db1.close();

      // Cold session 2 (after 30 min -> stale but unexpired): watch() yields disk first, then network.
      now = now.add(const Duration(minutes: 30));
      final db2 = await AppDatabase.open(pathOverride: dbPath, factory: databaseFactoryFfi);
      addTearDown(db2.close);
      final cache2 = QueryCache(database: db2, clock: () => now);

      final snapshots = await cache2
          .watch<Map<String, dynamic>>(
            key: 'home:season:spring',
            fetcher: () async => <String, dynamic>{'count': 12},
            encode: jsonEncode,
            decode: (raw) => jsonDecode(raw) as Map<String, dynamic>,
            staleAfter: const Duration(minutes: 15),
            expireAfter: const Duration(days: 7),
            tags: const <String>{'home'},
            tracker: AccountType.myanimelist,
          )
          .toList();

      expect(snapshots, hasLength(2));
      expect(snapshots[0].source, equals(QuerySource.disk));
      expect(snapshots[0].isStale, isTrue);
      expect(snapshots[0].data['count'], equals(10));
      expect(snapshots[1].source, equals(QuerySource.network));
      expect(snapshots[1].isStale, isFalse);
      expect(snapshots[1].data['count'], equals(12));
    });

    test('coalesces concurrent in-flight requests into one fetcher call', () async {
      final cache = QueryCache();
      final completer = Completer<int>();
      var calls = 0;

      Future<int> load() {
        calls++;
        return completer.future;
      }

      final f1 = cache.fetch<int>(key: 'shared', fetcher: load);
      final f2 = cache.fetch<int>(key: 'shared', fetcher: load);
      completer.complete(42);

      final results = await Future.wait(<Future<int>>[f1, f2]);
      expect(results, equals(<int>[42, 42]));
      expect(calls, equals(1));
      final stats = await cache.stats();
      expect(stats.inFlightCoalesced, equals(1));
    });

    test('enforces maxDiskBytes cap with LRU eviction and supports tag/tracker invalidation',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      var now = DateTime.utc(2026, 6, 1, 10, 0);
      final cache = QueryCache(
        database: db,
        maxDiskBytes: 60, // tiny cap to force LRU pruning
        clock: () => now,
      );

      await cache.writeDiskRaw(
        'a',
        '012345678901234567890123456789', // 30 bytes
        tags: const <String>{'alpha'},
        tracker: AccountType.myanimelist,
      );
      now = now.add(const Duration(seconds: 1));
      await cache.writeDiskRaw(
        'b',
        '012345678901234567890123456789', // 30 bytes (total 60)
        tags: const <String>{'beta'},
        tracker: AccountType.anilist,
      );
      now = now.add(const Duration(seconds: 1));
      // Adding 'c' (30 bytes -> 90 > 60) must evict oldest ('a').
      await cache.writeDiskRaw(
        'c',
        '012345678901234567890123456789',
        tags: const <String>{'beta'},
        tracker: AccountType.anilist,
      );

      expect(await cache.readDiskRaw('a'), isNull);
      expect(await cache.readDiskRaw('b'), isNotNull);
      expect(await cache.readDiskRaw('c'), isNotNull);

      // Tracker invalidation removes AniList entries from RAM & disk.
      await cache.invalidateTracker(AccountType.anilist);
      expect(await cache.readDiskRaw('b'), isNull);
      expect(await cache.readDiskRaw('c'), isNull);
    });

    test('cutover adapters share QueryCache and clear via NavigationMemory.clearAll',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      AppDatabase.setInstanceForTest(db);
      addTearDown(() async {
        AppDatabase.setInstanceForTest(null);
        await db.close();
      });

      // HomeSectionCache + ExploreCache + SessionMemo + CachedUserProfile
      HomeSectionCache.put('sec1', 'hello');
      expect(HomeSectionCache.fresh<String>('sec1', const Duration(minutes: 5)), equals('hello'));

      var exploreCalls = 0;
      final e1 = await ExploreCache.instance.load<String>('top', () async {
        exploreCalls++;
        return 'ok';
      });
      final e2 = await ExploreCache.instance.load<String>('top', () async {
        exploreCalls++;
        return 'ok2';
      });
      expect(e1, equals('ok'));
      expect(e2, equals('ok'));
      expect(exploreCalls, equals(1));

      final memo = SessionMemo<String>(keepFor: const Duration(minutes: 5));
      expect(await memo.get('m', () async => 'val'), equals('val'));
      expect(memo.peek('m'), equals('val'));

      await CachedUserProfile.instance.write('Alice', <String, dynamic>{'id': 1});
      expect((await CachedUserProfile.instance.read('Alice'))?.json['id'], equals(1));

      // NavigationMemory.clearAll() evicts RAM everywhere while keeping SQLite disk profile.
      NavigationMemory.clearAll();
      expect(HomeSectionCache.fresh<String>('sec1', const Duration(minutes: 5)), isNull);
      expect(memo.peek('m'), isNull);
      // Profile hydrates back from SQLite disk after RAM eviction!
      expect((await CachedUserProfile.instance.read('Alice'))?.json['id'], equals(1));
    });
  });
}
