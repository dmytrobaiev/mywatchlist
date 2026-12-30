import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:sqflite/sqflite.dart';

/// Composer area owning a saved draft in SQLite `drafts`.
enum DraftScope {
  review('review'),
  forumTopic('forum_topic'),
  forumReply('forum_reply'),
  malPm('mal_pm');

  const DraftScope(this.dbValue);
  final String dbValue;

  static DraftScope fromDb(String raw) =>
      values.where((v) => v.dbValue == raw).firstOrNull ?? DraftScope.review;
}

/// One persisted draft loaded from `drafts`.
@immutable
class SavedDraft {
  final DraftScope scope;
  final String targetKey;
  final Map<String, Object?> payload;
  final DateTime updatedAt;

  const SavedDraft({
    required this.scope,
    required this.targetKey,
    required this.payload,
    required this.updatedAt,
  });

  /// Convenience accessor for plain-text body drafts.
  String get text => payload['text'] is String ? payload['text'] as String : '';
}

/// SQLite-backed draft persistence (`drafts` table) with debounced autosave
/// for review, forum, and private-message composers.
class DraftRepository {
  DraftRepository({
    required this.database,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static DraftRepository? _instance;
  static DraftRepository? get instanceOrNull => _instance;
  static void setInstance(DraftRepository? repo) => _instance = repo;

  final AppDatabase database;
  final DateTime Function() _clock;

  final Map<String, Timer> _timers = <String, Timer>{};
  final Map<String, ({DraftScope scope, String targetKey, Map<String, Object?> payload})>
      _pending = <String, ({DraftScope scope, String targetKey, Map<String, Object?> payload})>{};

  static String _key(DraftScope scope, String targetKey) =>
      '${scope.dbValue}:$targetKey';

  /// Immediately persists [payload] for `(scope, targetKey)`.
  /// Empty payloads (or blank-only `text`) delete the draft instead.
  Future<void> saveDraft(
    DraftScope scope,
    String targetKey,
    Map<String, Object?> payload,
  ) async {
    final k = _key(scope, targetKey);
    _timers.remove(k)?.cancel();
    _pending.remove(k);

    if (_isBlankPayload(payload)) {
      await clearDraft(scope, targetKey);
      return;
    }

    await database.raw.insert(
      'drafts',
      <String, Object?>{
        'scope': scope.dbValue,
        'target_key': targetKey,
        'payload_json': jsonEncode(payload),
        'updated_at': _clock().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Debounces frequent text-change events into one SQLite write after [delay].
  void scheduleAutosave(
    DraftScope scope,
    String targetKey,
    Map<String, Object?> payload, {
    Duration delay = const Duration(milliseconds: 500),
  }) {
    final k = _key(scope, targetKey);
    _timers.remove(k)?.cancel();
    _pending[k] = (scope: scope, targetKey: targetKey, payload: payload);
    _timers[k] = Timer(delay, () {
      _timers.remove(k);
      final entry = _pending.remove(k);
      if (entry != null) {
        unawaited(saveDraft(entry.scope, entry.targetKey, entry.payload));
      }
    });
  }

  /// Reads the saved draft for `(scope, targetKey)`, or null if absent.
  Future<SavedDraft?> readDraft(DraftScope scope, String targetKey) async {
    final k = _key(scope, targetKey);
    final pending = _pending[k];
    if (pending != null) {
      if (_isBlankPayload(pending.payload)) return null;
      return SavedDraft(
        scope: scope,
        targetKey: targetKey,
        payload: pending.payload,
        updatedAt: _clock(),
      );
    }

    final rows = await database.raw.query(
      'drafts',
      where: 'scope = ? AND target_key = ?',
      whereArgs: <Object>[scope.dbValue, targetKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    try {
      final decoded = jsonDecode(row['payload_json'] as String);
      if (decoded is! Map) return null;
      return SavedDraft(
        scope: DraftScope.fromDb('${row['scope']}'),
        targetKey: row['target_key'] as String,
        payload: Map<String, Object?>.from(decoded),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
      );
    } catch (_) {
      return null;
    }
  }

  /// Deletes the draft for `(scope, targetKey)` and cancels any pending autosave.
  Future<void> clearDraft(DraftScope scope, String targetKey) async {
    final k = _key(scope, targetKey);
    _timers.remove(k)?.cancel();
    _pending.remove(k);
    await database.raw.delete(
      'drafts',
      where: 'scope = ? AND target_key = ?',
      whereArgs: <Object>[scope.dbValue, targetKey],
    );
  }

  /// Removes drafts older than [maxAge] and returns the number of rows deleted.
  Future<int> pruneOlderThan(Duration maxAge) async {
    final cutoff = _clock().subtract(maxAge).millisecondsSinceEpoch;
    return database.raw.delete(
      'drafts',
      where: 'updated_at < ?',
      whereArgs: <Object>[cutoff],
    );
  }

  /// Flushes all pending debounced autosaves immediately.
  Future<void> flushAll() async {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    final entries = _pending.values.toList();
    _pending.clear();
    for (final e in entries) {
      await saveDraft(e.scope, e.targetKey, e.payload);
    }
  }

  void dispose() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    _pending.clear();
  }

  static bool _isBlankPayload(Map<String, Object?> payload) {
    if (payload.isEmpty) return true;
    return payload.values.every(
      (v) => v == null || (v is String && v.trim().isEmpty),
    );
  }
}
