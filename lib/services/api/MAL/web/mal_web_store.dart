import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// What the app last read of the MyAnimeList website (notifications, friends' activity,
/// messages, chats), kept on the device so screens show it at once and refresh it quietly.
/// Backed by SQLite (`mal_web_sections`) when [AppDatabase] is open, with a per-user JSON
/// file fallback for isolated tests.
class MalWebStore {
  MalWebStore({
    Future<Directory> Function()? directory,
    this.saveDelay = const Duration(milliseconds: 400),
    AppDatabase? database,
  })  : _directory = directory ?? getApplicationSupportDirectory,
        _database = database;

  static MalWebStore instance = MalWebStore();

  final Future<Directory> Function() _directory;
  final Duration saveDelay;
  final AppDatabase? _database;

  AppDatabase? get _db {
    final db = _database ?? AppDatabase.instanceOrNull;
    return (db != null && db.isOpen) ? db : null;
  }

  Map<String, Object?> _sections = {};
  String? _user;
  Future<void>? _loading;
  Timer? _saveTimer;

  /// The MAL user whose data is loaded.
  String? get user => _user;

  bool get isLoaded => _user != null;

  static String _normalizedUser(String user) =>
      user.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '_');

  static String _fileName(String user) => 'mal_web_${_normalizedUser(user)}.json';

  Future<File> _file(String user) async => File('${(await _directory()).path}/${_fileName(user)}');

  /// Reads the saved data of [user] once (again when the user changes). Never throws.
  Future<void> load(String? user) {
    final name = user?.trim();
    if (name == null || name.isEmpty) {
      _saveTimer?.cancel();
      _saveTimer = null;
      _sections = {};
      _user = null;
      _loading = null;
      return Future.value();
    }
    if (_user?.toLowerCase() == name.toLowerCase()) return _loading ?? Future.value();
    _saveTimer?.cancel();
    _saveTimer = null;
    _user = name;
    _sections = {};
    return _loading = () async {
      try {
        final db = _db;
        if (db != null) {
          final rows = await db.raw.query(
            'mal_web_sections',
            where: 'username = ?',
            whereArgs: <Object>[_normalizedUser(name)],
          );
          if (_user != name) return;
          final loaded = <String, Object?>{};
          for (final row in rows) {
            final section = row['section'] as String;
            final raw = row['payload'] as String;
            try {
              loaded[section] = jsonDecode(raw);
            } catch (_) {
              // Skip corrupt section payload.
            }
          }
          _sections = {...loaded, ..._sections};
          return;
        }
        final file = await _file(name);
        if (!await file.exists()) return;
        final data = jsonDecode(await file.readAsString());
        if (data is Map && _user == name) {
          _sections = {...data.map((k, v) => MapEntry('$k', v)), ..._sections};
        }
      } catch (e) {
        if (kDebugMode) debugPrint('MAL web store: $e');
      }
    }();
  }

  /// The saved JSON of [section], or null.
  Object? read(String section) => _sections[section];

  /// Saves [value] (JSON) as [section]; persisted shortly after, once for a burst.
  void write(String section, Object? value) {
    if (_user == null) return;
    if (value == null) {
      _sections.remove(section);
    } else {
      _sections[section] = value;
    }
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDelay, () => unawaited(flush()));
  }

  /// Persists the current user's sections immediately.
  Future<void> flush() async {
    _saveTimer?.cancel();
    final user = _user;
    if (user == null) return;
    try {
      final db = _db;
      if (db != null) {
        final normUser = _normalizedUser(user);
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final snapshot = Map<String, Object?>.of(_sections);
        await db.raw.transaction((txn) async {
          await txn.delete(
            'mal_web_sections',
            where: 'username = ?',
            whereArgs: <Object>[normUser],
          );
          for (final entry in snapshot.entries) {
            await txn.insert(
              'mal_web_sections',
              <String, Object?>{
                'username': normUser,
                'section': entry.key,
                'payload': jsonEncode(entry.value),
                'updated_at': nowMs,
              },
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        });
        return;
      }
      final file = await _file(user);
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(_sections), flush: true);
      await tmp.rename(file.path);
    } catch (e) {
      if (kDebugMode) debugPrint('MAL web store save: $e');
    }
  }

  @visibleForTesting
  void reset() {
    _saveTimer?.cancel();
    _sections = {};
    _user = null;
    _loading = null;
  }
}
