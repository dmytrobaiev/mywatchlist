import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/data/services/tracker_sync_service.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/tracker_clients.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../sync-dialog/fakes.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('WorkIdentityRepository', () {
    test('links across all 4 trackers without anchoring to MAL', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);

      final repo = WorkIdentityRepository(database: db);
      final workId = await repo.ensureWork(
        AccountType.anilist,
        MediaKind.anime,
        '21',
        origin: LinkOrigin.autoMapping,
      );
      await repo.link(
        workId: workId,
        site: AccountType.kitsu,
        kind: MediaKind.anime,
        siteId: '12',
        origin: LinkOrigin.manual,
      );
      await repo.link(
        workId: workId,
        site: AccountType.simkl,
        kind: MediaKind.anime,
        siteId: '38636',
        origin: LinkOrigin.manual,
      );

      expect(
        await repo.findWorkId(AccountType.kitsu, MediaKind.anime, '12'),
        equals(workId),
      );
      expect(
        await repo.getSiteId(workId, AccountType.simkl, MediaKind.anime),
        equals('38636'),
      );
      expect(
        await repo.getSiteId(workId, AccountType.myanimelist, MediaKind.anime),
        isNull,
      );
    });

    test('merges two separate works transactionally when linked', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);

      final repo = WorkIdentityRepository(database: db);
      final w1 = await repo.ensureWork(AccountType.myanimelist, MediaKind.anime, '5114');
      final w2 = await repo.ensureWork(AccountType.anilist, MediaKind.anime, '5114');
      await repo.link(
        workId: w2,
        site: AccountType.kitsu,
        kind: MediaKind.anime,
        siteId: '3936',
      );
      expect(w1, isNot(equals(w2)));

      // Link AniList 5114 into w1 -> w2 (including Kitsu 3936) merges into w1.
      final survivor = await repo.link(
        workId: w1,
        site: AccountType.anilist,
        kind: MediaKind.anime,
        siteId: '5114',
      );
      expect(survivor, equals(w1));
      expect(await repo.getWork(w2), isNull);

      final merged = await repo.getWork(w1);
      expect(merged, isNotNull);
      expect(merged!.siteIdFor(AccountType.myanimelist), equals('5114'));
      expect(merged.siteIdFor(AccountType.anilist), equals('5114'));
      expect(merged.siteIdFor(AccountType.kitsu), equals('3936'));
    });

    test('unlink blocks automatic re-link until manually linked again', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);

      final repo = WorkIdentityRepository(database: db);
      final workId = await repo.ensureWork(AccountType.myanimelist, MediaKind.anime, '5114');
      await repo.link(
        workId: workId,
        site: AccountType.anilist,
        kind: MediaKind.anime,
        siteId: '5114',
      );

      await repo.unlink(
        workId: workId,
        site: AccountType.anilist,
        kind: MediaKind.anime,
      );
      expect(await repo.isUnlinked(workId, AccountType.anilist, MediaKind.anime), isTrue);

      var lookups = 0;
      final resolved = await repo.resolveSiteId(
        workId: workId,
        target: AccountType.anilist,
        kind: MediaKind.anime,
        lookup: (_) async {
          lookups++;
          return '5114';
        },
      );
      expect(resolved, isNull);
      expect(lookups, equals(0));

      // Manual re-link clears tombstone.
      await repo.link(
        workId: workId,
        site: AccountType.anilist,
        kind: MediaKind.anime,
        siteId: '9999',
      );
      expect(await repo.isUnlinked(workId, AccountType.anilist, MediaKind.anime), isFalse);
      expect(await repo.getSiteId(workId, AccountType.anilist, MediaKind.anime), equals('9999'));
    });

    test('caches lookup misses in link_misses for backoff window and retries after expiry',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);

      var now = DateTime.utc(2026, 1, 1);
      final repo = WorkIdentityRepository(
        database: db,
        clock: () => now,
        defaultMissBackoff: const Duration(days: 7),
      );
      final workId = await repo.ensureWork(AccountType.myanimelist, MediaKind.anime, '999999');

      var lookups = 0;
      final first = await repo.resolveSiteId(
        workId: workId,
        target: AccountType.kitsu,
        kind: MediaKind.anime,
        lookup: (_) async {
          lookups++;
          return null;
        },
      );
      expect(first, isNull);
      expect(lookups, equals(1));
      expect(await repo.linkMissCount(), equals(1));

      // Within 7 days: negative cache suppresses lookup.
      now = now.add(const Duration(days: 3));
      final second = await repo.resolveSiteId(
        workId: workId,
        target: AccountType.kitsu,
        kind: MediaKind.anime,
        lookup: (_) async {
          lookups++;
          return '777';
        },
      );
      expect(second, isNull);
      expect(lookups, equals(1));

      // After 7 days: retries and persists match, clearing miss row.
      now = now.add(const Duration(days: 5));
      final third = await repo.resolveSiteId(
        workId: workId,
        target: AccountType.kitsu,
        kind: MediaKind.anime,
        lookup: (_) async {
          lookups++;
          return '777';
        },
      );
      expect(third, equals('777'));
      expect(lookups, equals(2));
      expect(await repo.linkMissCount(), equals(0));
    });

    test('TrackerSyncService delegates links cleanly to WorkIdentityRepository', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);

      final repo = WorkIdentityRepository(database: db);
      final client = FakeClient(null, found: '55');
      final syncService = TrackerSyncService(
        clients: <AccountType, TrackerEntryClient>{AccountType.anilist: client},
        mal: FakeMal(null),
        identity: repo,
      );

      expect(await syncService.resolveLink(5, 'anime', AccountType.anilist), equals('55'));
      expect(await syncService.getLinkId(5, 'anime', AccountType.anilist), equals('55'));
      expect(client.finds, equals(1));

      // Second resolve hits SQLite graph without network call.
      expect(await syncService.resolveLink(5, 'anime', AccountType.anilist), equals('55'));
      expect(client.finds, equals(1));

      await syncService.removeLinkId(5, 'anime', AccountType.anilist);
      expect(await syncService.resolveLink(5, 'anime', AccountType.anilist), isNull);
      expect(client.finds, equals(1));
    });

    test('exports and re-imports manual links and unlinks cleanly', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);

      final repo = WorkIdentityRepository(database: db);
      final workId = await repo.ensureWork(AccountType.myanimelist, MediaKind.anime, '5114');
      await repo.link(
        workId: workId,
        site: AccountType.anilist,
        kind: MediaKind.anime,
        siteId: '5114',
        origin: LinkOrigin.manual,
      );
      await repo.unlink(workId: workId, site: AccountType.kitsu, kind: MediaKind.anime);

      final exported = await repo.exportManualLinks();
      expect(exported, hasLength(1));

      final db2 = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db2.close);
      final repo2 = WorkIdentityRepository(database: db2);
      final importedCount = await repo2.importManualLinks(exported);
      expect(importedCount, greaterThanOrEqualTo(3));

      final restoredWorkId =
          await repo2.findWorkId(AccountType.myanimelist, MediaKind.anime, '5114');
      expect(restoredWorkId, isNotNull);
      expect(
        await repo2.getSiteId(restoredWorkId!, AccountType.anilist, MediaKind.anime),
        equals('5114'),
      );
      expect(
        await repo2.isUnlinked(restoredWorkId, AccountType.kitsu, MediaKind.anime),
        isTrue,
      );
    });
  });
}
