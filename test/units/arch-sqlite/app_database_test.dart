import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/db/schema_v1.dart';
import 'package:mywatchlist/data/db/schema_v2.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('AppDatabase', () {
    test('creates every schema table with foreign keys enabled', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);

      expect(db.isOpen, isTrue);
      expect(await db.readUserVersion(), equals(AppDatabase.currentVersion));

      final fkRows = await db.raw.rawQuery('PRAGMA foreign_keys');
      expect(fkRows.first.values.first, equals(1));

      final counts = await db.tableRowCounts();
      expect(counts.keys.toList(), equals([...schemaV1Tables, ...schemaV2Tables]));
      for (final count in counts.values) {
        expect(count, equals(0));
      }
    });

    test('enforces foreign-key cascades from works to child tables', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);

      final workId = await db.raw.insert('works', <String, Object?>{
        'kind': 'anime',
        'created_at': 1700000000000,
      });
      await db.raw.insert('work_links', <String, Object?>{
        'site': 'myanimelist',
        'kind': 'anime',
        'site_id': '5114',
        'work_id': workId,
        'how': 'manual',
        'unlinked': 0,
        'checked_at': 1700000000000,
      });
      await db.raw.insert('link_misses', <String, Object?>{
        'site': 'simkl',
        'kind': 'anime',
        'work_id': workId,
        'checked_at': 1700000000000,
        'retry_after': 1700600000000,
      });
      await db.raw.insert('pending_writes', <String, Object?>{
        'provider': 'myanimelist',
        'work_id': workId,
        'external_id': '5114',
        'kind': 'anime',
        'changes_json': '{"progress":5}',
        'updated_at': 1700000000000,
      });

      await db.raw.delete('works', where: 'work_id = ?', whereArgs: <Object>[workId]);

      final counts = await db.tableRowCounts();
      expect(counts['works'], equals(0));
      expect(counts['work_links'], equals(0));
      expect(counts['link_misses'], equals(0));
      expect(counts['pending_writes'], equals(0));
    });

    test('runs incremental upgrades and rolls back failed migration atomically',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('mwl_db_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final dbPath = p.join(tempDir.path, 'test.db');

      // 1. Open at v1 and verify file size > 0.
      final db1 = await AppDatabase.open(
        pathOverride: dbPath,
        factory: databaseFactoryFfi,
        version: 1,
      );
      expect(await db1.readUserVersion(), equals(1));
      expect(await db1.databaseSizeBytes(), greaterThan(0));
      await db1.close();

      // 2. Attempt a failing v1 -> v2 migration: must roll back and leave version at 1.
      final failingMigrations = <int, MigrationStep>{
        ...AppDatabase.defaultMigrations,
        2: (db) async {
          await db.execute('CREATE TABLE temp_should_rollback (id INTEGER PRIMARY KEY)');
          throw StateError('Simulated migration failure');
        },
      };
      await expectLater(
        AppDatabase.open(
          pathOverride: dbPath,
          factory: databaseFactoryFfi,
          version: 2,
          migrations: failingMigrations,
        ),
        throwsA(isA<StateError>()),
      );

      // 3. Reopen at v1 and confirm neither version bump nor partial table persisted.
      final dbCheck = await AppDatabase.open(
        pathOverride: dbPath,
        factory: databaseFactoryFfi,
        version: 1,
      );
      addTearDown(dbCheck.close);
      expect(await dbCheck.readUserVersion(), equals(1));
      final tables = await dbCheck.raw.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'temp_should_rollback'",
      );
      expect(tables, isEmpty);
    });
  });

  group('AppDatabase v2 (music)', () {
    test('an upgrade from version 1 adds the music tables', () async {
      final path = p.join(Directory.systemTemp.createTempSync('mwl_db').path, 'v1.db');
      final v1 = await AppDatabase.open(pathOverride: path, factory: databaseFactoryFfi, version: 1);
      await v1.raw.insert('bookmarks', <String, Object?>{
        'tracker': 'mal', 'kind': 'anime', 'external_id': '1', 'title': 't', 'created_at': 1,
      }).catchError((_) => 0);
      await v1.close();
      final v2 = await AppDatabase.open(pathOverride: path, factory: databaseFactoryFfi);
      addTearDown(v2.close);
      expect(await v2.readUserVersion(), 2);
      final id = await v2.raw.insert('music_playlists', {'name': 'x', 'created_at': 1, 'updated_at': 1});
      await v2.raw.insert('music_playlist_items',
          {'playlist_id': id, 'track_key': 'a/OP1', 'position': 0, 'payload': '{}', 'added_at': 1});
      await v2.raw.delete('music_playlists', where: 'id = ?', whereArgs: [id]);
      expect(await v2.raw.query('music_playlist_items'), isEmpty, reason: 'items go with their playlist');
    });
  });
}
