import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/cache/bookmarks.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// Summary of what [LegacyPrefsMigrator.migrate] copied into SQLite.
@immutable
class LegacyMigrationReport {
  final bool alreadyMigrated;
  final int worksCreated;
  final int workLinksInserted;
  final int listStatusesInserted;
  final int bookmarksInserted;
  final int privateNotesInserted;
  final int malWebSectionsInserted;

  const LegacyMigrationReport({
    this.alreadyMigrated = false,
    this.worksCreated = 0,
    this.workLinksInserted = 0,
    this.listStatusesInserted = 0,
    this.bookmarksInserted = 0,
    this.privateNotesInserted = 0,
    this.malWebSectionsInserted = 0,
  });

  const LegacyMigrationReport.skipped() : this(alreadyMigrated: true);

  int get totalRows =>
      workLinksInserted +
      listStatusesInserted +
      bookmarksInserted +
      privateNotesInserted +
      malWebSectionsInserted;
}

/// Idempotent one-time migrator that copies legacy `SharedPreferences` blobs and
/// `mal_web_*.json` files into [AppDatabase] inside a single SQLite transaction.
///
/// Legacy keys are never deleted until the SQLite transaction commits and
/// [migratedKey] is persisted. While legacy stores are still migrating across
/// phases, pass `deleteLegacyKeys: false` so old readers remain intact.
class LegacyPrefsMigrator {
  LegacyPrefsMigrator({
    required this.database,
    required this.prefs,
    Future<Directory?> Function()? supportDirectory,
    DateTime Function()? clock,
  })  : _supportDirectory = supportDirectory ?? _defaultSupportDirectory,
        _clock = clock ?? DateTime.now;

  /// Flag written to [SharedPreferences] only after a successful commit.
  static const String migratedKey = 'sqlite_migrated_v1';

  static const String _trackerLinkPrefix = 'tracker_link_';
  static const String _listStatusPrefix = 'list_status_cache_v1:';
  static const String _bookmarksKey = BookmarkStore.prefsKey;
  static const String _privateNotePrefix = 'private_note_v1:';
  static const String _unlinkedSentinel = '-';

  static final RegExp _trackerLinkPattern =
      RegExp(r'^tracker_link_(\d+)_(anime|manga)_([a-z0-9_]+)$');

  final AppDatabase database;
  final SharedPreferences prefs;
  final Future<Directory?> Function() _supportDirectory;
  final DateTime Function() _clock;

  static Future<Directory?> _defaultSupportDirectory() async {
    if (kIsWeb) return null;
    try {
      return await getApplicationSupportDirectory();
    } catch (_) {
      return null;
    }
  }

  /// Runs the migration once. Returns [LegacyMigrationReport.skipped] when
  /// [migratedKey] is already set.
  ///
  /// Throws on SQLite errors after rolling back the transaction, leaving
  /// [migratedKey] unset and all legacy keys untouched.
  Future<LegacyMigrationReport> migrate({
    bool deleteLegacyKeys = false,
  }) async {
    if (prefs.getBool(migratedKey) == true) {
      return const LegacyMigrationReport.skipped();
    }

    final nowMs = _clock().millisecondsSinceEpoch;
    final keys = prefs.getKeys().toList();
    final malWebFiles = await _discoverMalWebFiles();

    var worksCreated = 0;
    var workLinksInserted = 0;
    var listStatusesInserted = 0;
    var bookmarksInserted = 0;
    var privateNotesInserted = 0;
    var malWebSectionsInserted = 0;

    final migratedPrefKeys = <String>[];

    await database.raw.transaction((txn) async {
      // Cache of (kind, malId) -> work_id allocated during this transaction.
      final malWorkIds = <String, int>{};

      Future<int> ensureMalWork(String kind, String malId) async {
        final cacheKey = '$kind:$malId';
        final existing = malWorkIds[cacheKey];
        if (existing != null) return existing;

        final found = await txn.query(
          'work_links',
          columns: const ['work_id'],
          where: 'site = ? AND kind = ? AND site_id = ?',
          whereArgs: <Object>['myanimelist', kind, malId],
          limit: 1,
        );
        if (found.isNotEmpty) {
          final id = found.first['work_id'] as int;
          malWorkIds[cacheKey] = id;
          return id;
        }

        final workId = await txn.insert('works', <String, Object?>{
          'kind': kind,
          'created_at': nowMs,
        });
        worksCreated++;
        await txn.insert(
          'work_links',
          <String, Object?>{
            'site': 'myanimelist',
            'kind': kind,
            'site_id': malId,
            'work_id': workId,
            'how': 'migrated',
            'unlinked': 0,
            'checked_at': nowMs,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        workLinksInserted++;
        malWorkIds[cacheKey] = workId;
        return workId;
      }

      // 1. Tracker links: tracker_link_<malId>_<category>_<tracker>
      for (final key in keys) {
        if (!key.startsWith(_trackerLinkPrefix)) continue;
        final match = _trackerLinkPattern.firstMatch(key);
        if (match == null) continue;
        final malId = match.group(1)!;
        final kind = match.group(2)!;
        final tracker = match.group(3)!;
        final rawValue = prefs.getString(key);
        if (rawValue == null || rawValue.isEmpty || rawValue == 'null') {
          migratedPrefKeys.add(key);
          continue;
        }
        final workId = await ensureMalWork(kind, malId);
        final isUnlinked = rawValue == _unlinkedSentinel;
        final siteId = isUnlinked ? '__unlinked__:$workId' : rawValue;
        final inserted = await txn.insert(
          'work_links',
          <String, Object?>{
            'site': tracker,
            'kind': kind,
            'site_id': siteId,
            'work_id': workId,
            'how': 'migrated',
            'unlinked': isUnlinked ? 1 : 0,
            'checked_at': nowMs,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (inserted > 0) workLinksInserted++;
        migratedPrefKeys.add(key);
      }

      // 2. List status cache: list_status_cache_v1:<tracker>:<category>
      for (final key in keys) {
        if (!key.startsWith(_listStatusPrefix)) continue;
        final raw = prefs.getString(key);
        if (raw == null || raw.isEmpty) {
          migratedPrefKeys.add(key);
          continue;
        }
        final bucket = key.substring(_listStatusPrefix.length);
        final colon = bucket.indexOf(':');
        if (colon <= 0 || colon >= bucket.length - 1) continue;
        final tracker = bucket.substring(0, colon);
        final category = bucket.substring(colon + 1);
        final decoded = _tryDecodeJson(raw);
        if (decoded is! Map) continue;
        final owner = decoded['owner'] is String ? decoded['owner'] as String : null;
        final items = decoded['items'];
        if (items is Map) {
          for (final entry in items.entries) {
            final siteId = int.tryParse('${entry.key}');
            final parsed = _parseListStatusItem(entry.value);
            if (siteId == null || parsed == null) continue;
            await txn.insert(
              'list_status_cache',
              <String, Object?>{
                'tracker': tracker,
                'category': category,
                'site_id': siteId,
                'owner': owner,
                'status': parsed.status,
                'score': parsed.score,
                'progress': parsed.progress,
                'repeating': parsed.repeating ? 1 : 0,
                'updated_at': nowMs,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
            listStatusesInserted++;
          }
        }
        migratedPrefKeys.add(key);
      }

      // 3. Bookmarks: bookmarks_v1
      final rawBookmarks = prefs.getString(_bookmarksKey);
      if (rawBookmarks != null && rawBookmarks.isNotEmpty) {
        final decoded = _tryDecodeJson(rawBookmarks);
        if (decoded is List) {
          for (final rawItem in decoded) {
            final bookmark = Bookmark.tryFromJson(rawItem);
            if (bookmark == null) continue;
            final inserted = await txn.insert(
              'bookmarks',
              <String, Object?>{
                'tracker': bookmark.tracker,
                'kind': bookmark.kind.name,
                'item_id': bookmark.id,
                'title': bookmark.title,
                'image_url': bookmark.imageUrl,
                'subtitle': bookmark.subtitle,
                'mal_id': bookmark.malId,
                'added_at': bookmark.addedAt.millisecondsSinceEpoch,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
            if (inserted > 0) bookmarksInserted++;
          }
          migratedPrefKeys.add(_bookmarksKey);
        }
      }

      // 4. Private notes: private_note_v1:<tracker>:<category>:<id>
      for (final key in keys) {
        if (!key.startsWith(_privateNotePrefix)) continue;
        final note = prefs.getString(key);
        if (note == null || note.trim().isEmpty) {
          migratedPrefKeys.add(key);
          continue;
        }
        final parts = key.substring(_privateNotePrefix.length).split(':');
        if (parts.length != 3) continue;
        final tracker = parts[0];
        final category = parts[1];
        final itemId = int.tryParse(parts[2]);
        if (tracker.isEmpty || category.isEmpty || itemId == null) continue;
        final inserted = await txn.insert(
          'private_notes',
          <String, Object?>{
            'tracker': tracker,
            'category': category,
            'item_id': itemId,
            'note': note,
            'updated_at': nowMs,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (inserted > 0) privateNotesInserted++;
        migratedPrefKeys.add(key);
      }

      // 5. MAL Web Store files: mal_web_<user>.json
      for (final webFile in malWebFiles) {
        for (final entry in webFile.sections.entries) {
          final inserted = await txn.insert(
            'mal_web_sections',
            <String, Object?>{
              'username': webFile.username,
              'section': entry.key,
              'payload': jsonEncode(entry.value),
              'updated_at': nowMs,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          if (inserted > 0) malWebSectionsInserted++;
        }
      }
    });

    // Commit succeeded — mark migration complete first, then optionally clean up.
    await prefs.setBool(migratedKey, true);

    if (deleteLegacyKeys) {
      await cleanupLegacyStorage(
        keysToRemove: migratedPrefKeys,
        malWebFiles: malWebFiles.map((f) => f.file).toList(),
      );
    }

    return LegacyMigrationReport(
      worksCreated: worksCreated,
      workLinksInserted: workLinksInserted,
      listStatusesInserted: listStatusesInserted,
      bookmarksInserted: bookmarksInserted,
      privateNotesInserted: privateNotesInserted,
      malWebSectionsInserted: malWebSectionsInserted,
    );
  }

  /// Removes migrated legacy keys and files once all readers use SQLite.
  Future<void> cleanupLegacyStorage({
    Iterable<String>? keysToRemove,
    Iterable<File>? malWebFiles,
  }) async {
    final targets = keysToRemove ??
        prefs.getKeys().where((k) =>
            k.startsWith(_trackerLinkPrefix) ||
            k.startsWith(_listStatusPrefix) ||
            k == _bookmarksKey ||
            k.startsWith(_privateNotePrefix));
    for (final key in targets.toList()) {
      await prefs.remove(key);
    }
    final files = malWebFiles ??
        (await _discoverMalWebFiles()).map((entry) => entry.file);
    for (final file in files) {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Ignore best-effort cleanup failure.
      }
    }
  }

  Future<List<_MalWebFileData>> _discoverMalWebFiles() async {
    final dir = await _supportDirectory();
    if (dir == null || !await dir.exists()) return const [];
    final results = <_MalWebFileData>[];
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (!name.startsWith('mal_web_') || !name.endsWith('.json')) continue;
        final username = name.substring('mal_web_'.length, name.length - '.json'.length);
        if (username.isEmpty) continue;
        final decoded = _tryDecodeJson(await entity.readAsString());
        if (decoded is Map) {
          final sections = <String, Object?>{};
          decoded.forEach((k, v) {
            if (k is String && v != null) sections[k] = v;
          });
          results.add(_MalWebFileData(
            username: username,
            file: entity,
            sections: sections,
          ));
        }
      }
    } catch (_) {
      // Directory unreadable: skip MAL web file migration safely.
    }
    return results;
  }

  static Object? _tryDecodeJson(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  static _ParsedListStatus? _parseListStatusItem(Object? raw) {
    if (raw is List && raw.isNotEmpty && raw[0] is String) {
      int intAt(int i) => raw.length > i && raw[i] is int ? raw[i] as int : 0;
      final rep = raw.length > 3 && (raw[3] == 1 || raw[3] == true);
      return _ParsedListStatus(
        status: raw[0] as String,
        score: intAt(1),
        progress: intAt(2),
        repeating: rep,
      );
    }
    if (raw is String && raw.isNotEmpty) {
      return _ParsedListStatus(
        status: raw,
        score: 0,
        progress: 0,
        repeating: false,
      );
    }
    return null;
  }
}

class _MalWebFileData {
  final String username;
  final File file;
  final Map<String, Object?> sections;
  const _MalWebFileData({
    required this.username,
    required this.file,
    required this.sections,
  });
}

class _ParsedListStatus {
  final String status;
  final int score;
  final int progress;
  final bool repeating;
  const _ParsedListStatus({
    required this.status,
    required this.score,
    required this.progress,
    required this.repeating,
  });
}
