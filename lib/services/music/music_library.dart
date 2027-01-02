import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:sqflite/sqflite.dart';

/// A playlist the user made.
@immutable
class MusicPlaylist {
  final int id;
  final String name;
  final int count;

  /// The first songs' covers, for the playlist's picture.
  final List<String> covers;
  final DateTime updatedAt;

  const MusicPlaylist({
    required this.id,
    required this.name,
    required this.count,
    required this.updatedAt,
    this.covers = const [],
  });
}

/// The user's music on this device: playlists, liked songs and what was played
/// (`music_*` tables of the app's SQLite, schema v2). Nothing goes to a server. Listeners are
/// told after every change.
class MusicLibrary extends ChangeNotifier {
  MusicLibrary({AppDatabase? db, DateTime Function()? clock})
      : _dbOverride = db,
        _clock = clock ?? DateTime.now;

  static MusicLibrary instance = MusicLibrary();

  /// Songs kept in the history.
  static const int historyLimit = 200;

  final AppDatabase? _dbOverride;
  final DateTime Function() _clock;

  Database get _db => (_dbOverride ?? AppDatabase.instance).raw;
  int get _now => _clock().millisecondsSinceEpoch;

  /// Liked keys in memory, so hearts draw without a read.
  Set<String>? _liked;

  // --- playlists -------------------------------------------------------------------------

  Future<List<MusicPlaylist>> playlists() async {
    final rows = await _db.rawQuery('''
      SELECT p.id, p.name, p.updated_at, COUNT(i.track_key) AS n
      FROM music_playlists p LEFT JOIN music_playlist_items i ON i.playlist_id = p.id
      GROUP BY p.id ORDER BY p.updated_at DESC''');
    final out = <MusicPlaylist>[];
    for (final r in rows) {
      final id = r['id'] as int;
      final first = await _db.query('music_playlist_items',
          columns: ['payload'], where: 'playlist_id = ?', whereArgs: [id], orderBy: 'position', limit: 4);
      out.add(MusicPlaylist(
        id: id,
        name: r['name'] as String,
        count: (r['n'] as int?) ?? 0,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
        covers: [
          for (final f in first)
            if (_track(f['payload'])?.cover case final c?) c,
        ],
      ));
    }
    return out;
  }

  Future<MusicPlaylist?> playlist(int id) async {
    for (final p in await playlists()) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Creates a playlist, with [tracks] in it; returns its id.
  Future<int> createPlaylist(String name, {List<MusicTrack> tracks = const []}) async {
    final id = await _db.insert('music_playlists',
        {'name': name.trim().isEmpty ? '—' : name.trim(), 'created_at': _now, 'updated_at': _now});
    if (tracks.isNotEmpty) {
      await _insertItems(id, tracks);
    }
    notifyListeners();
    return id;
  }

  Future<void> renamePlaylist(int id, String name) async {
    if (name.trim().isEmpty) return;
    await _db.update('music_playlists', {'name': name.trim(), 'updated_at': _now},
        where: 'id = ?', whereArgs: [id]);
    notifyListeners();
  }

  Future<void> deletePlaylist(int id) async {
    await _db.delete('music_playlist_items', where: 'playlist_id = ?', whereArgs: [id]);
    await _db.delete('music_playlists', where: 'id = ?', whereArgs: [id]);
    notifyListeners();
  }

  Future<List<MusicTrack>> playlistTracks(int id) async {
    final rows = await _db.query('music_playlist_items',
        columns: ['payload'], where: 'playlist_id = ?', whereArgs: [id], orderBy: 'position');
    return [
      for (final r in rows)
        if (_track(r['payload']) case final t?) t,
    ];
  }

  /// Adds [tracks] at the end of the playlist (songs already in it stay where they are);
  /// returns how many were added.
  Future<int> addToPlaylist(int id, List<MusicTrack> tracks) async {
    final added = await _insertItems(id, tracks);
    await _touch(id);
    notifyListeners();
    return added;
  }

  Future<void> removeFromPlaylist(int id, String trackKey) async {
    await _db.delete('music_playlist_items',
        where: 'playlist_id = ? AND track_key = ?', whereArgs: [id, trackKey]);
    await _renumber(id);
    await _touch(id);
    notifyListeners();
  }

  /// Moves the song at [from] to [to] (indices in the playlist's order).
  Future<void> movePlaylistItem(int id, int from, int to) async {
    final rows = await _db.query('music_playlist_items',
        columns: ['track_key'], where: 'playlist_id = ?', whereArgs: [id], orderBy: 'position');
    final keys = [for (final r in rows) r['track_key'] as String];
    if (from < 0 || from >= keys.length) return;
    final key = keys.removeAt(from);
    keys.insert(to.clamp(0, keys.length), key);
    await _db.transaction((txn) async {
      for (var i = 0; i < keys.length; i++) {
        await txn.update('music_playlist_items', {'position': i},
            where: 'playlist_id = ? AND track_key = ?', whereArgs: [id, keys[i]]);
      }
    });
    await _touch(id);
    notifyListeners();
  }

  Future<int> _insertItems(int id, List<MusicTrack> tracks) async {
    final max = Sqflite.firstIntValue(await _db.rawQuery(
            'SELECT MAX(position) FROM music_playlist_items WHERE playlist_id = ?', [id])) ??
        -1;
    var pos = max + 1;
    var added = 0;
    await _db.transaction((txn) async {
      for (final t in tracks) {
        final n = await txn.insert(
          'music_playlist_items',
          {
            'playlist_id': id,
            'track_key': t.key,
            'position': pos,
            'payload': jsonEncode(t.toJson()),
            'added_at': _now,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (n > 0) {
          pos++;
          added++;
        }
      }
    });
    return added;
  }

  Future<void> _renumber(int id) async {
    final rows = await _db.query('music_playlist_items',
        columns: ['track_key'], where: 'playlist_id = ?', whereArgs: [id], orderBy: 'position');
    await _db.transaction((txn) async {
      for (var i = 0; i < rows.length; i++) {
        await txn.update('music_playlist_items', {'position': i},
            where: 'playlist_id = ? AND track_key = ?', whereArgs: [id, rows[i]['track_key']]);
      }
    });
  }

  Future<void> _touch(int id) =>
      _db.update('music_playlists', {'updated_at': _now}, where: 'id = ?', whereArgs: [id]);

  // --- liked -----------------------------------------------------------------------------

  /// Loads the liked keys (call once before [isLiked] is trusted; the music pages do).
  Future<void> ensureLoaded() async {
    if (_liked != null) return;
    final rows = await _db.query('music_liked', columns: ['track_key']);
    _liked = {for (final r in rows) r['track_key'] as String};
    notifyListeners();
  }

  bool isLiked(String trackKey) => _liked?.contains(trackKey) ?? false;

  /// Likes or unlikes [track]; returns whether it is liked now.
  Future<bool> toggleLike(MusicTrack track) async {
    await ensureLoaded();
    final liked = _liked!;
    if (liked.remove(track.key)) {
      await _db.delete('music_liked', where: 'track_key = ?', whereArgs: [track.key]);
      notifyListeners();
      return false;
    }
    liked.add(track.key);
    await _db.insert('music_liked',
        {'track_key': track.key, 'payload': jsonEncode(track.toJson()), 'liked_at': _now},
        conflictAlgorithm: ConflictAlgorithm.replace);
    notifyListeners();
    return true;
  }

  /// Liked songs, last liked first.
  Future<List<MusicTrack>> liked() async {
    final rows = await _db.query('music_liked', columns: ['payload'], orderBy: 'liked_at DESC');
    return [
      for (final r in rows)
        if (_track(r['payload']) case final t?) t,
    ];
  }

  // --- history ---------------------------------------------------------------------------

  /// Notes that [track] started playing.
  Future<void> recordPlay(MusicTrack track) async {
    await _db.rawInsert('''
      INSERT INTO music_history (track_key, payload, played_at, play_count) VALUES (?, ?, ?, 1)
      ON CONFLICT(track_key) DO UPDATE SET payload = excluded.payload,
        played_at = excluded.played_at, play_count = play_count + 1''',
        [track.key, jsonEncode(track.toJson()), _now]);
    await _db.rawDelete('''
      DELETE FROM music_history WHERE track_key NOT IN (
        SELECT track_key FROM music_history ORDER BY played_at DESC LIMIT $historyLimit)''');
    notifyListeners();
  }

  /// Songs played, last first.
  Future<List<MusicTrack>> history({int limit = historyLimit}) async {
    final rows = await _db.query('music_history',
        columns: ['payload'], orderBy: 'played_at DESC', limit: limit);
    return [
      for (final r in rows)
        if (_track(r['payload']) case final t?) t,
    ];
  }

  /// Most played songs first.
  Future<List<MusicTrack>> mostPlayed({int limit = 30}) async {
    final rows = await _db.query('music_history',
        columns: ['payload'], orderBy: 'play_count DESC, played_at DESC', limit: limit);
    return [
      for (final r in rows)
        if (_track(r['payload']) case final t?) t,
    ];
  }

  Future<void> clearHistory() async {
    await _db.delete('music_history');
    notifyListeners();
  }

  static MusicTrack? _track(Object? payload) {
    if (payload is! String) return null;
    try {
      return MusicTrack.fromJson(jsonDecode(payload));
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  void resetForTest() => _liked = null;
}
