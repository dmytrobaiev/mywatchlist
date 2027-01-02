import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/db/schema_v1.dart';
import 'package:mywatchlist/data/db/schema_v2.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// A single schema migration step targeting a specific SQLite `user_version`.
typedef MigrationStep = Future<void> Function(Database db);

/// Central SQLite database manager for MyWatchList's Data Layer.
///
/// Uses `PRAGMA foreign_keys = ON`, WAL journaling (when file-backed), and
/// ordered migrations keyed by target `user_version`. `sqflite` executes
/// `onCreate` and `onUpgrade` inside a single SQLite transaction, so any thrown
/// error rolls back the migration and preserves the previous `user_version`.
class AppDatabase {
  AppDatabase._(this._db, this.path);

  /// Current production schema version.
  static const int currentVersion = 2;

  /// Default database file name inside `getDatabasesPath()`.
  static const String fileName = 'mywatchlist.db';

  static AppDatabase? _instance;

  /// Global opened instance (null until [openAsInstance] or [setInstanceForTest] runs).
  static AppDatabase? get instanceOrNull => _instance;

  /// Global opened instance; throws [StateError] if accessed before opening.
  static AppDatabase get instance {
    final db = _instance;
    if (db == null) {
      throw StateError('AppDatabase has not been opened yet.');
    }
    return db;
  }

  /// Default migration registry, ordered by target version.
  static final Map<int, MigrationStep> defaultMigrations = <int, MigrationStep>{
    1: (db) async {
      for (final statement in schemaV1Statements) {
        await db.execute(statement);
      }
    },
    2: (db) async {
      for (final statement in schemaV2Statements) {
        await db.execute(statement);
      }
    },
  };

  final Database _db;

  /// File path of the opened database (or [inMemoryDatabasePath]).
  final String path;

  /// Underlying sqflite [Database] handle.
  Database get raw => _db;

  /// Whether the underlying database handle is currently open.
  bool get isOpen => _db.isOpen;

  /// Opens the database and sets it as the app-wide [instance].
  static Future<AppDatabase> openAsInstance({
    String? pathOverride,
    DatabaseFactory? factory,
  }) async {
    final opened = await open(pathOverride: pathOverride, factory: factory);
    _instance = opened;
    return opened;
  }

  /// Replaces or clears the global [instance] in tests.
  @visibleForTesting
  static void setInstanceForTest(AppDatabase? db) {
    _instance = db;
  }

  /// Opens (or creates/upgrades) an [AppDatabase] instance.
  static Future<AppDatabase> open({
    String? pathOverride,
    DatabaseFactory? factory,
    int version = currentVersion,
    Map<int, MigrationStep>? migrations,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final resolvedPath =
        pathOverride ?? p.join(await dbFactory.getDatabasesPath(), fileName);
    final steps = migrations ?? defaultMigrations;

    final db = await dbFactory.openDatabase(
      resolvedPath,
      options: OpenDatabaseOptions(
        version: version,
        singleInstance: resolvedPath != inMemoryDatabasePath,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
          // rawQuery avoids Android execSQL errors on PRAGMAs that return a row.
          await db.rawQuery('PRAGMA journal_mode = WAL');
          await db.rawQuery('PRAGMA synchronous = NORMAL');
        },
        onCreate: (db, targetVersion) async {
          await _runMigrations(db, 0, targetVersion, steps);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          await _runMigrations(db, oldVersion, newVersion, steps);
        },
      ),
    );
    return AppDatabase._(db, resolvedPath);
  }

  /// Opens a fresh, isolated in-memory database using [ffiFactory] (tests).
  @visibleForTesting
  static Future<AppDatabase> inMemoryForTest(
    DatabaseFactory ffiFactory, {
    int version = currentVersion,
    Map<int, MigrationStep>? migrations,
  }) {
    return open(
      pathOverride: inMemoryDatabasePath,
      factory: ffiFactory,
      version: version,
      migrations: migrations,
    );
  }

  static Future<void> _runMigrations(
    Database db,
    int fromVersion,
    int toVersion,
    Map<int, MigrationStep> steps,
  ) async {
    for (var v = fromVersion + 1; v <= toVersion; v++) {
      final step = steps[v];
      if (step == null) {
        throw StateError('Missing SQLite migration step for version $v.');
      }
      await step(db);
    }
  }

  /// Reads SQLite's current `PRAGMA user_version`.
  Future<int> readUserVersion() async {
    final rows = await _db.rawQuery('PRAGMA user_version');
    if (rows.isEmpty) return 0;
    final val = rows.first.values.first;
    return val is int ? val : int.tryParse('$val') ?? 0;
  }

  /// Row counts for every schema table (used by Storage & Diagnostics screens).
  Future<Map<String, int>> tableRowCounts() async {
    final counts = <String, int>{};
    for (final table in [...schemaV1Tables, ...schemaV2Tables]) {
      final result = await _db.rawQuery('SELECT COUNT(*) AS c FROM $table');
      final count = Sqflite.firstIntValue(result) ?? 0;
      counts[table] = count;
    }
    return counts;
  }

  /// Total bytes on disk for the main database file plus WAL/SHM sidecars.
  /// Returns 0 for in-memory databases or if files do not exist yet.
  Future<int> databaseSizeBytes() async {
    if (path == inMemoryDatabasePath || kIsWeb) return 0;
    var total = 0;
    for (final candidate in <String>[path, '$path-wal', '$path-shm']) {
      try {
        final file = File(candidate);
        if (await file.exists()) {
          total += await file.length();
        }
      } catch (_) {
        // Ignore transient stat failures.
      }
    }
    return total;
  }

  /// Closes the underlying SQLite connection.
  Future<void> close() async {
    if (_instance == this) {
      _instance = null;
    }
    if (_db.isOpen) {
      await _db.close();
    }
  }
}
