import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/bookmarks.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/db/legacy_prefs_migrator.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
  });

  group('LegacyPrefsMigrator', () {
    test('migrates tracker links, list statuses, bookmarks, notes, and MAL web files once',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);

      final tempDir = await Directory.systemTemp.createTemp('mwl_migrator_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final malWebFile = File(p.join(tempDir.path, 'mal_web_alice.json'));
      await malWebFile.writeAsString(jsonEncode(<String, Object?>{
        'notifications': <Object?>[
          <String, Object?>{'id': 1, 'title': 'Episode 2'},
        ],
        'messages': <Object?>[],
      }));

      SharedPreferences.setMockInitialValues(<String, Object>{
        // Two links for the same MAL anime (5114): AniList linked, Kitsu explicitly unlinked.
        'tracker_link_5114_anime_anilist': '5114',
        'tracker_link_5114_anime_kitsu': '-',
        // List status cache (array format + legacy string format).
        'list_status_cache_v1:myanimelist:anime': jsonEncode(<String, Object?>{
          'owner': 'alice',
          'items': <String, Object?>{
            '5114': <Object?>['completed', 10, 64, 1],
            '9253': 'watching',
          },
        }),
        // Bookmarks.
        BookmarkStore.prefsKey: jsonEncode(<Object?>[
          <String, Object?>{
            'tracker': 'myanimelist',
            'kind': 'anime',
            'id': '5114',
            'title': 'Fullmetal Alchemist: Brotherhood',
            'addedAt': 1700000000000,
          },
        ]),
        // Private notes.
        'private_note_v1:mal:anime:5114': 'Rewatch with friends',
        // Unrelated setting that must remain untouched.
        'user_theme_mode': 'dark',
      });
      final prefs = await SharedPreferences.getInstance();

      final migrator = LegacyPrefsMigrator(
        database: db,
        prefs: prefs,
        supportDirectory: () async => tempDir,
        clock: () => DateTime.fromMillisecondsSinceEpoch(1710000000000),
      );

      final report = await migrator.migrate(deleteLegacyKeys: false);
      expect(report.alreadyMigrated, isFalse);
      expect(report.worksCreated, equals(1));
      expect(report.workLinksInserted, equals(3)); // MAL + AniList + Kitsu(unlinked)
      expect(report.listStatusesInserted, equals(2));
      expect(report.bookmarksInserted, equals(1));
      expect(report.privateNotesInserted, equals(1));
      expect(report.malWebSectionsInserted, equals(2));

      expect(prefs.getBool(LegacyPrefsMigrator.migratedKey), isTrue);
      // Legacy keys kept when deleteLegacyKeys is false.
      expect(prefs.getString('tracker_link_5114_anime_anilist'), equals('5114'));
      expect(await malWebFile.exists(), isTrue);

      // Verify SQLite contents.
      final links = await db.raw.query('work_links', orderBy: 'site ASC');
      expect(links.length, equals(3));
      final kitsuLink = links.firstWhere((r) => r['site'] == 'kitsu');
      expect(kitsuLink['unlinked'], equals(1));
      final alLink = links.firstWhere((r) => r['site'] == 'anilist');
      expect(alLink['site_id'], equals('5114'));
      expect(alLink['unlinked'], equals(0));
      expect(alLink['work_id'], equals(kitsuLink['work_id']));

      final statuses = await db.raw.query('list_status_cache', orderBy: 'site_id ASC');
      expect(statuses.length, equals(2));
      expect(statuses.first['site_id'], equals(5114));
      expect(statuses.first['score'], equals(10));
      expect(statuses.first['progress'], equals(64));
      expect(statuses.first['repeating'], equals(1));
      expect(statuses.last['site_id'], equals(9253));
      expect(statuses.last['status'], equals('watching'));

      final bookmarks = await db.raw.query('bookmarks');
      expect(bookmarks.length, equals(1));
      expect(bookmarks.first['title'], equals('Fullmetal Alchemist: Brotherhood'));

      final notes = await db.raw.query('private_notes');
      expect(notes.length, equals(1));
      expect(notes.first['note'], equals('Rewatch with friends'));

      final webSections = await db.raw.query('mal_web_sections');
      expect(webSections.length, equals(2));

      // Second call is idempotent and skips work.
      final second = await migrator.migrate(deleteLegacyKeys: true);
      expect(second.alreadyMigrated, isTrue);
      expect(second.totalRows, equals(0));
    });

    test('deletes legacy keys and files only when deleteLegacyKeys is true',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);

      final tempDir = await Directory.systemTemp.createTemp('mwl_migrator_del_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final malWebFile = File(p.join(tempDir.path, 'mal_web_bob.json'));
      await malWebFile.writeAsString(jsonEncode(<String, Object?>{'inbox': <Object?>[]}));

      SharedPreferences.setMockInitialValues(<String, Object>{
        'tracker_link_1_anime_anilist': '1',
        'private_note_v1:mal:anime:1': 'Classic',
        'keep_me': 'yes',
      });
      final prefs = await SharedPreferences.getInstance();

      final migrator = LegacyPrefsMigrator(
        database: db,
        prefs: prefs,
        supportDirectory: () async => tempDir,
      );

      await migrator.migrate(deleteLegacyKeys: true);

      expect(prefs.containsKey('tracker_link_1_anime_anilist'), isFalse);
      expect(prefs.containsKey('private_note_v1:mal:anime:1'), isFalse);
      expect(prefs.getString('keep_me'), equals('yes'));
      expect(await malWebFile.exists(), isFalse);
    });

    test('leaves migratedKey unset and legacy keys intact if SQLite fails',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      // Close DB before migrating to trigger a SQLite failure.
      await db.close();

      SharedPreferences.setMockInitialValues(<String, Object>{
        'tracker_link_5114_anime_anilist': '5114',
      });
      final prefs = await SharedPreferences.getInstance();

      final migrator = LegacyPrefsMigrator(
        database: db,
        prefs: prefs,
        supportDirectory: () async => null,
      );

      await expectLater(migrator.migrate(deleteLegacyKeys: true), throwsA(anything));
      expect(prefs.getBool(LegacyPrefsMigrator.migratedKey), isNull);
      expect(prefs.getString('tracker_link_5114_anime_anilist'), equals('5114'));
    });
  });
}
