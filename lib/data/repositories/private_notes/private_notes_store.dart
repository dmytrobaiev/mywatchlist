import 'package:mywatchlist/data/db/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// Local-only notes, one per list entry (DailyAL "private note").
///
/// Backed by SQLite (`private_notes` table) when [AppDatabase] is open, with
/// graceful fallback to `SharedPreferences` (`private_note_v1:<tracker>:<category>:<id>`)
/// for isolated tests. Blank text removes the note.
///
/// The backup unit uses [export] and [import] to carry the notes in v1 format.
class PrivateNotesStore {
  PrivateNotesStore({
    Future<SharedPreferences> Function()? prefs,
    AppDatabase? database,
  })  : _prefs = prefs ?? SharedPreferences.getInstance,
        _database = database;

  /// The app-wide store.
  static final PrivateNotesStore instance = PrivateNotesStore();

  /// Version of the [export] payload.
  static const int exportVersion = 1;
  static const String _prefix = 'private_note_v1:';

  final Future<SharedPreferences> Function() _prefs;
  final AppDatabase? _database;

  AppDatabase? get _db {
    final db = _database ?? AppDatabase.instanceOrNull;
    return (db != null && db.isOpen) ? db : null;
  }

  /// Key of an entry inside [export]'s `notes` map: `mal:anime:5114`.
  static String entryKey(int id, String category, {String tracker = 'mal'}) =>
      '$tracker:${category.toLowerCase()}:$id';

  /// The note of the entry, or null when it has none.
  Future<String?> read(int id, String category,
      {String tracker = 'mal'}) async {
    final cat = category.toLowerCase();
    final db = _db;
    if (db != null) {
      final rows = await db.raw.query(
        'private_notes',
        columns: const ['note'],
        where: 'tracker = ? AND category = ? AND item_id = ?',
        whereArgs: <Object>[tracker, cat, id],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      return rows.first['note'] as String?;
    }
    final prefs = await _prefs();
    return prefs.getString(_prefix + entryKey(id, cat, tracker: tracker));
  }

  /// Saves [note]; blank text deletes the note.
  Future<void> write(int id, String category, String note,
      {String tracker = 'mal'}) async {
    final cat = category.toLowerCase();
    final db = _db;
    if (db != null) {
      if (note.trim().isEmpty) {
        await db.raw.delete(
          'private_notes',
          where: 'tracker = ? AND category = ? AND item_id = ?',
          whereArgs: <Object>[tracker, cat, id],
        );
      } else {
        await db.raw.insert(
          'private_notes',
          <String, Object?>{
            'tracker': tracker,
            'category': cat,
            'item_id': id,
            'note': note,
            'updated_at': DateTime.now().millisecondsSinceEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      return;
    }
    final prefs = await _prefs();
    final key = _prefix + entryKey(id, cat, tracker: tracker);
    if (note.trim().isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, note);
    }
  }

  /// Every note, as a JSON-ready map:
  /// `{"version": 1, "notes": {"mal:anime:5114": "text", ...}}`.
  Future<Map<String, dynamic>> export() async {
    final db = _db;
    if (db != null) {
      final rows = await db.raw.query('private_notes');
      final notes = <String, String>{};
      for (final row in rows) {
        final tracker = row['tracker'] as String;
        final category = row['category'] as String;
        final itemId = row['item_id'] as int;
        final note = row['note'] as String;
        if (note.isNotEmpty) {
          notes['$tracker:$category:$itemId'] = note;
        }
      }
      return {'version': exportVersion, 'notes': notes};
    }
    final prefs = await _prefs();
    final notes = <String, String>{};
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(_prefix)) continue;
      final value = prefs.getString(key);
      if (value != null && value.isNotEmpty) {
        notes[key.substring(_prefix.length)] = value;
      }
    }
    return {'version': exportVersion, 'notes': notes};
  }

  /// Restores notes from an [export] payload and returns how many were written.
  ///
  /// With [replace] every existing note is deleted first; otherwise the
  /// imported notes overwrite the ones with the same key and the others stay.
  /// Malformed entries are skipped; a payload from a newer version throws a
  /// [FormatException] instead of guessing its shape.
  Future<int> import(Map<String, dynamic> data, {bool replace = false}) async {
    final version = data['version'];
    if (version is! int || version > exportVersion) {
      throw FormatException('Unsupported private notes version: $version');
    }
    final notes = data['notes'];
    if (notes is! Map) {
      throw const FormatException('Private notes payload has no notes map');
    }

    final db = _db;
    if (db != null) {
      var count = 0;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      await db.raw.transaction((txn) async {
        if (replace) {
          await txn.delete('private_notes');
        }
        for (final entry in notes.entries) {
          final key = entry.key;
          final value = entry.value;
          if (key is! String || !_validKey.hasMatch(key)) continue;
          if (value is! String || value.trim().isEmpty) continue;
          final parts = key.split(':');
          final itemId = int.tryParse(parts[2]);
          if (itemId == null) continue;
          await txn.insert(
            'private_notes',
            <String, Object?>{
              'tracker': parts[0],
              'category': parts[1],
              'item_id': itemId,
              'note': value,
              'updated_at': nowMs,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          count++;
        }
      });
      return count;
    }

    final prefs = await _prefs();
    if (replace) {
      for (final key in prefs.getKeys().toList()) {
        if (key.startsWith(_prefix)) await prefs.remove(key);
      }
    }
    var count = 0;
    for (final entry in notes.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is! String || !_validKey.hasMatch(key)) continue;
      if (value is! String || value.trim().isEmpty) continue;
      await prefs.setString(_prefix + key, value);
      count++;
    }
    return count;
  }

  static final RegExp _validKey = RegExp(r'^[a-z0-9_]+:[a-z0-9_]+:\d+$');
}
