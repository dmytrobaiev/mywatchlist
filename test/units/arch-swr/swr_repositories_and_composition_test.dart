import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/repositories/explore_seasonal_repository.dart';
import 'package:mywatchlist/data/repositories/home_feed_repository.dart';
import 'package:mywatchlist/data/repositories/media_detail_repository.dart';
import 'package:mywatchlist/data/repositories/user_list_repository.dart';
import 'package:mywatchlist/data/repositories/user_profile_swr_repository.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/domain/capabilities/entry_patch.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/models/media_detail_snapshot.dart';
import 'package:mywatchlist/domain/use_cases/merge_media_detail.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
  });

  group('MergeMediaDetail multi-source composition', () {
    test('Main Tracker wins primary fields while secondary sources enrich missing gaps', () {
      const merger = MergeMediaDetail();
      const mal = MediaDetailSnapshot(
        source: AccountType.myanimelist,
        kind: MediaKind.anime,
        siteId: '5114',
        title: 'Fullmetal Alchemist: Brotherhood',
        synopsis: 'MAL primary synopsis.',
        posterUrl: 'https://cdn.mal/poster.jpg',
        meanScore: 9.1,
        rank: 1,
        totalUnits: 64,
        genres: ['Action', 'Adventure'],
      );
      final nextAir = DateTime.utc(2026, 7, 1, 15, 0);
      final anilist = MediaDetailSnapshot(
        source: AccountType.anilist,
        kind: MediaKind.anime,
        siteId: '5114',
        title: 'Hagane no Renkinjutsushi',
        englishTitle: 'Fullmetal Alchemist: Brotherhood',
        synopsis: 'AniList fallback synopsis.',
        bannerUrl: 'https://cdn.anilist/banner.jpg',
        meanScore: 9.0,
        genres: const ['adventure', 'Drama'],
        tags: const ['Alchemy', 'Military'],
        trailerUrl: 'https://youtube.com/watch?v=abc',
        nextAiringAt: nextAir,
        nextAiringEpisode: 12,
      );

      final merged = merger(
        primary: mal,
        enrichments: <MediaDetailSnapshot>[anilist],
      );

      expect(merged.source, AccountType.myanimelist);
      expect(merged.title, 'Fullmetal Alchemist: Brotherhood');
      expect(merged.synopsis, 'MAL primary synopsis.');
      expect(merged.posterUrl, 'https://cdn.mal/poster.jpg');
      expect(merged.bannerUrl, 'https://cdn.anilist/banner.jpg');
      expect(merged.englishTitle, 'Fullmetal Alchemist: Brotherhood');
      expect(merged.trailerUrl, 'https://youtube.com/watch?v=abc');
      expect(merged.nextAiringAt, nextAir);
      expect(merged.nextAiringEpisode, 12);
      expect(merged.genres, <String>['Action', 'Adventure', 'Drama']);
      expect(merged.tags, <String>['Alchemy', 'Military']);
      expect(merged.scoresBySource[AccountType.myanimelist], 9.1);
      expect(merged.scoresBySource[AccountType.anilist], 9.0);
      expect(
        merged.contributingSources,
        containsAll(<AccountType>[AccountType.myanimelist, AccountType.anilist]),
      );

      // JSON round-trip preserves everything.
      final roundTripped = MediaDetailSnapshot.fromJson(merged.toJson());
      expect(roundTripped, equals(merged));
    });
  });

  group('Tiered Persistent SWR Feature Repositories', () {
    test('HomeFeedRepository serves SQLite disk hit after RAM eviction and revalidates when stale',
        () async {
      var now = DateTime.utc(2026, 6, 1, 12, 0);
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final cache = QueryCache(database: db, clock: () => now);
      final repo = HomeFeedRepository(cache: cache);

      var networkCalls = 0;
      Future<List<String>> fetchFeed() async {
        networkCalls++;
        return <String>['Item v$networkCalls'];
      }

      // 1. Cold start -> fetches from network and persists to SQLite.
      final first = await repo
          .watchSection<List<String>>(
            tracker: AccountType.myanimelist,
            sectionKey: 'airing',
            fetcher: fetchFeed,
            encode: jsonEncode,
            decode: (raw) => (jsonDecode(raw) as List).cast<String>(),
          )
          .toList();
      expect(first, hasLength(1));
      expect(first.single.source, QuerySource.network);
      expect(first.single.data, <String>['Item v1']);

      // 2. Evict RAM (simulating app restart) and advance past staleAfter.
      cache.evictMemory();
      now = now.add(const Duration(minutes: 20));

      final second = await repo
          .watchSection<List<String>>(
            tracker: AccountType.myanimelist,
            sectionKey: 'airing',
            fetcher: fetchFeed,
            encode: jsonEncode,
            decode: (raw) => (jsonDecode(raw) as List).cast<String>(),
          )
          .toList();
      expect(second, hasLength(2));
      expect(second[0].source, QuerySource.disk);
      expect(second[0].isStale, isTrue);
      expect(second[0].data, <String>['Item v1']);
      expect(second[1].source, QuerySource.network);
      expect(second[1].data, <String>['Item v2']);
    });

    test('UserListRepository overlays pending outbox edits and deletes onto cached list rows',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final cache = QueryCache(database: db);
      final identity = WorkIdentityRepository(database: db);
      final queue = EntryWriteQueueRepository(database: db, identity: identity);
      addTearDown(queue.dispose);
      final repo = UserListRepository(cache: cache, writeQueue: queue);

      final w1 = await identity.ensureWork(
        AccountType.myanimelist,
        MediaKind.anime,
        '1',
      );
      final w2 = await identity.ensureWork(
        AccountType.myanimelist,
        MediaKind.anime,
        '2',
      );
      await queue.enqueue(
        provider: AccountType.myanimelist,
        workId: w1,
        externalId: '1',
        kind: MediaKind.anime,
        patch: const EntryPatch(progress: 9, score: 10),
      );
      await queue.enqueue(
        provider: AccountType.myanimelist,
        workId: w2,
        externalId: '2',
        kind: MediaKind.anime,
        patch: EntryPatch.empty,
        isDelete: true,
      );

      final snaps = await repo
          .watchList(
            tracker: AccountType.myanimelist,
            kind: MediaKind.anime,
            fetcher: () async => const <CachedLibraryItem>[
              CachedLibraryItem(
                siteId: '1',
                title: 'Cowboy Bebop',
                kind: MediaKind.anime,
                status: 'watching',
                progress: 5,
                score: 8,
              ),
              CachedLibraryItem(
                siteId: '2',
                title: 'To Remove',
                kind: MediaKind.anime,
                status: 'watching',
              ),
            ],
          )
          .toList();

      expect(snaps, hasLength(1));
      final rows = snaps.single.data;
      expect(rows, hasLength(1));
      expect(rows.single.siteId, '1');
      expect(rows.single.progress, 9);
      expect(rows.single.score, 10);
    });

    test('MediaDetailRepository.watchComposed merges primary and linked secondary sources',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final cache = QueryCache(database: db);
      final identity = WorkIdentityRepository(database: db);
      final repo = MediaDetailRepository(cache: cache, identity: identity);

      final workId = await identity.ensureWork(
        AccountType.myanimelist,
        MediaKind.anime,
        '5114',
      );
      await identity.link(
        workId: workId,
        site: AccountType.anilist,
        kind: MediaKind.anime,
        siteId: '5114',
        origin: LinkOrigin.autoMapping,
      );

      final snaps = await repo
          .watchComposed(
            primaryTracker: AccountType.myanimelist,
            kind: MediaKind.anime,
            primarySiteId: '5114',
            primaryFetcher: () async => const MediaDetailSnapshot(
              source: AccountType.myanimelist,
              kind: MediaKind.anime,
              siteId: '5114',
              title: 'Fullmetal Alchemist: Brotherhood',
              meanScore: 9.1,
            ),
            secondaryFetchers: {
              AccountType.anilist: (id) async => MediaDetailSnapshot(
                    source: AccountType.anilist,
                    kind: MediaKind.anime,
                    siteId: id,
                    title: 'FMA:B',
                    bannerUrl: 'https://cdn.anilist/fmab-banner.jpg',
                    tags: const ['Alchemy'],
                    meanScore: 9.0,
                  ),
            },
          )
          .toList();

      expect(snaps, hasLength(1));
      final detail = snaps.single.data;
      expect(detail.title, 'Fullmetal Alchemist: Brotherhood');
      expect(detail.bannerUrl, 'https://cdn.anilist/fmab-banner.jpg');
      expect(detail.tags, <String>['Alchemy']);
      expect(detail.scoresBySource[AccountType.anilist], 9.0);
    });

    test('ExploreSeasonalRepository and UserProfileSwrRepository persist and invalidate cleanly',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final cache = QueryCache(database: db);
      final explore = ExploreSeasonalRepository(cache: cache);
      final profile = UserProfileSwrRepository(cache: cache);

      var seasonCalls = 0;
      await explore
          .watchSeasonal<List<int>>(
            year: 2026,
            season: 'fall',
            fetcher: () async => <int>[++seasonCalls],
            encode: jsonEncode,
            decode: (raw) => (jsonDecode(raw) as List).cast<int>(),
          )
          .toList();
      await explore.invalidateSeason(2026, 'fall');
      final afterSeasonInv = await explore
          .watchSeasonal<List<int>>(
            year: 2026,
            season: 'fall',
            fetcher: () async => <int>[++seasonCalls],
            encode: jsonEncode,
            decode: (raw) => (jsonDecode(raw) as List).cast<int>(),
          )
          .toList();
      expect(afterSeasonInv.last.data, <int>[2]);

      var profileCalls = 0;
      await profile
          .watchProfile<Map<String, dynamic>>(
            tracker: AccountType.myanimelist,
            username: 'Xinil',
            fetcher: () async => <String, dynamic>{'v': ++profileCalls},
            encode: jsonEncode,
            decode: (raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map),
          )
          .toList();
      await profile.invalidateUser(AccountType.myanimelist, 'xinil');
      final afterProfileInv = await profile
          .watchProfile<Map<String, dynamic>>(
            tracker: AccountType.myanimelist,
            username: 'Xinil',
            fetcher: () async => <String, dynamic>{'v': ++profileCalls},
            encode: jsonEncode,
            decode: (raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map),
          )
          .toList();
      expect(afterProfileInv.last.data['v'], 2);
    });
  });
}
