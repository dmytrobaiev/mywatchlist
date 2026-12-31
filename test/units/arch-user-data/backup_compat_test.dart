import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/bookmarks.dart';
import 'package:mywatchlist/data/cache/cachemanager.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/draft_repository.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_web_store.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/data/repositories/private_notes/private_notes_store.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('SQLite-backed user-data stores', () {
    test('Bookmarks, PrivateNotes, ListStatusCache, and MalWebStore persist in SQLite across reopen',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('mwl_userdata_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final dbPath = p.join(tempDir.path, 'userdata.db');

      final db1 = await AppDatabase.open(pathOverride: dbPath, factory: databaseFactoryFfi);
      final bm1 = BookmarkStore(database: db1);
      await bm1.ready;
      await bm1.put(Bookmark(
        tracker: 'myanimelist',
        kind: BookmarkKind.anime,
        id: '5114',
        title: 'FMAB',
        addedAt: DateTime.utc(2026, 1, 1),
      ));

      final notes1 = PrivateNotesStore(database: db1);
      await notes1.write(5114, 'anime', 'Masterpiece');

      final list1 = ListStatusCache(database: db1);
      await list1.ensureLoaded();
      list1.bindOwner(AccountType.myanimelist, 'alice');
      list1.put(5114, const CachedListStatus(status: 'completed', score: 10, progress: 64));
      await list1.flush();
      list1.dispose();

      final web1 = MalWebStore(database: db1);
      await web1.load('alice');
      web1.write('inbox', <Object?>['msg1']);
      await web1.flush();

      await db1.close();

      // Reopen on fresh store instances backed by the same SQLite file.
      final db2 = await AppDatabase.open(pathOverride: dbPath, factory: databaseFactoryFfi);
      addTearDown(db2.close);

      final bm2 = BookmarkStore(database: db2);
      await bm2.ready;
      expect(bm2.contains('myanimelist:anime:5114'), isTrue);
      expect(bm2.get('myanimelist:anime:5114')?.title, equals('FMAB'));

      final notes2 = PrivateNotesStore(database: db2);
      expect(await notes2.read(5114, 'anime'), equals('Masterpiece'));

      final list2 = ListStatusCache(database: db2);
      addTearDown(list2.dispose);
      await list2.ensureLoaded();
      expect(list2.entryOf(5114)?.score, equals(10));
      expect(list2.entryOf(5114)?.progress, equals(64));

      final web2 = MalWebStore(database: db2);
      await web2.load('alice');
      expect(web2.read('inbox'), equals(<Object?>['msg1']));
    });
  });

  group('DraftRepository', () {
    test('saves, debounces autosaves, clears blank drafts, and prunes old entries', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);

      var now = DateTime.utc(2026, 5, 1);
      final drafts = DraftRepository(database: db, clock: () => now);
      addTearDown(drafts.dispose);

      await drafts.saveDraft(DraftScope.review, 'anime:5114', <String, Object?>{'text': 'Great show'});
      final read = await drafts.readDraft(DraftScope.review, 'anime:5114');
      expect(read?.text, equals('Great show'));

      // Debounced autosave readable immediately from pending buffer & persisted on flush.
      drafts.scheduleAutosave(
        DraftScope.malPm,
        'bob',
        <String, Object?>{'text': 'Hello Bob'},
        delay: const Duration(seconds: 5),
      );
      expect((await drafts.readDraft(DraftScope.malPm, 'bob'))?.text, equals('Hello Bob'));
      await drafts.flushAll();

      // Blank text removes the draft.
      await drafts.saveDraft(DraftScope.malPm, 'bob', <String, Object?>{'text': '   '});
      expect(await drafts.readDraft(DraftScope.malPm, 'bob'), isNull);

      // Pruning removes drafts older than cutoff.
      now = now.add(const Duration(days: 40));
      final pruned = await drafts.pruneOlderThan(const Duration(days: 30));
      expect(pruned, equals(1));
      expect(await drafts.readDraft(DraftScope.review, 'anime:5114'), isNull);
    });
  });

  group('BackupService v1 & v2 compatibility', () {
    test('restores legacy format v1 JSON cleanly into SQLite stores', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      AppDatabase.setInstanceForTest(db);
      final bmStore = BookmarkStore(database: db);
      await bmStore.ready;
      final prevStore = Bookmarks.listenable;
      Bookmarks.store = bmStore;
      addTearDown(() async {
        Bookmarks.store = prevStore;
        AppDatabase.setInstanceForTest(null);
        await db.close();
      });

      final legacyV1Json = jsonEncode(<String, Object?>{
        'app': 'mywatchlist',
        'format': 1,
        'createdAt': '2026-01-15T10:00:00Z',
        'settings': <String, Object?>{'theme_mode_name': 'dark'},
        'bookmarks': <String, Object?>{
          'version': 1,
          'bookmarks': <Object?>[
            <String, Object?>{
              'tracker': 'myanimelist',
              'kind': 'anime',
              'id': '9253',
              'title': 'Steins;Gate',
              'addedAt': 1700000000000,
            },
          ],
        },
        'notes': <String, Object?>{
          'version': 1,
          'notes': <String, Object?>{'mal:anime:9253': 'El Psy Kongroo'},
        },
      });

      final bundle = BackupService.parse(legacyV1Json);
      expect(bundle.version, equals(1));
      expect(bundle.bookmarksCount, equals(1));
      expect(bundle.notesCount, equals(1));

      final prefs = await SharedPreferences.getInstance();
      final notesStore = PrivateNotesStore(database: db);
      final result = await BackupService.restore(
        bundle,
        prefs: prefs,
        notesStore: notesStore,
      );
      expect(result.settings, equals(1));
      expect(result.bookmarks, equals(1));
      expect(result.notes, equals(1));
      expect(bmStore.contains('myanimelist:anime:9253'), isTrue);
      expect(await notesStore.read(9253, 'anime'), equals('El Psy Kongroo'));
    });

    test('exports and restores v2 backups including manual workLinks and mirrorRules', () async {
      final db1 = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db1.close);
      final bm1 = BookmarkStore(database: db1);
      await bm1.ready;
      final prevStore = Bookmarks.listenable;
      Bookmarks.store = bm1;
      addTearDown(() => Bookmarks.store = prevStore);

      final notes1 = PrivateNotesStore(database: db1);
      final id1 = WorkIdentityRepository(database: db1);
      final q1 = EntryWriteQueueRepository(database: db1, identity: id1);
      addTearDown(q1.dispose);

      final w = await id1.ensureWork(AccountType.myanimelist, MediaKind.anime, '5114');
      await id1.link(
        workId: w,
        site: AccountType.anilist,
        kind: MediaKind.anime,
        siteId: '5114',
        origin: LinkOrigin.manual,
      );
      await q1.setMirrorEnabled(AccountType.myanimelist, AccountType.anilist, true);
      await notes1.write(5114, 'anime', 'Top tier');

      final prefs = await SharedPreferences.getInstance();
      final exportedJson = await BackupService.create(
        prefs: prefs,
        notesStore: notes1,
        identityRepo: id1,
        writeQueueRepo: q1,
      );

      final parsed = BackupService.parse(exportedJson);
      expect(parsed.version, equals(2));
      expect(parsed.workLinksCount, equals(1));
      expect(parsed.mirrorRulesCount, equals(1));

      // Restore into a completely fresh SQLite database.
      final db2 = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db2.close);
      final bm2 = BookmarkStore(database: db2);
      await bm2.ready;
      Bookmarks.store = bm2;
      final notes2 = PrivateNotesStore(database: db2);
      final id2 = WorkIdentityRepository(database: db2);
      final q2 = EntryWriteQueueRepository(database: db2, identity: id2);
      addTearDown(q2.dispose);

      final restored = await BackupService.restore(
        parsed,
        prefs: prefs,
        notesStore: notes2,
        identityRepo: id2,
        writeQueueRepo: q2,
      );
      expect(restored.workLinks, greaterThanOrEqualTo(2));
      expect(restored.mirrorRules, equals(1));
      expect(await q2.isMirrorEnabled(AccountType.myanimelist, AccountType.anilist), isTrue);
      final restoredWork = await id2.findWorkId(AccountType.myanimelist, MediaKind.anime, '5114');
      expect(restoredWork, isNotNull);
      expect(
        await id2.getSiteId(restoredWork!, AccountType.anilist, MediaKind.anime),
        equals('5114'),
      );
    });
  });
}
