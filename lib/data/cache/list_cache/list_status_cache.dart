import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// What the cache knows about one entry of the user's list.
@immutable
class CachedListStatus {
  /// The tracker's list status in MAL's words (`watching`, `reading`,
  /// `completed`, `on_hold`, `dropped`, `plan_to_watch`, `plan_to_read`), so
  /// badges read the same whatever the tracker.
  final String status;

  /// The user's score, 0-10 (0 = not scored).
  final int score;

  /// Episodes watched or chapters read.
  final int progress;

  /// True when the entry is being rewatched / reread.
  final bool repeating;

  const CachedListStatus({
    required this.status,
    this.score = 0,
    this.progress = 0,
    this.repeating = false,
  });

  List<Object> _toJson() => [
        status,
        score,
        progress,
        if (repeating) 1,
      ];

  static CachedListStatus? _fromJson(Object? json) {
    if (json is List && json.isNotEmpty && json[0] is String) {
      int at(int i) => json.length > i && json[i] is int ? json[i] as int : 0;
      final rep = json.length > 3 && (json[3] == 1 || json[3] == true);
      return CachedListStatus(
        status: json[0] as String,
        score: at(1),
        progress: at(2),
        repeating: rep,
      );
    }
    if (json is String && json.isNotEmpty) return CachedListStatus(status: json);
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is CachedListStatus &&
      other.status == status &&
      other.score == score &&
      other.progress == progress &&
      other.repeating == repeating;

  @override
  int get hashCode => Object.hash(status, score, progress, repeating);

  @override
  String toString() =>
      'CachedListStatus($status, $score, $progress${repeating ? ', repeating' : ''})';
}

/// The list status of every anime and manga the user's lists have shown,
/// kept across restarts (DailyAL `UserListCache`, b490f94 / 5f1a965), so that
/// any card (home, search, seasonal, rankings…) can show a status badge
/// without asking the tracker.
///
/// Keys are `(tracker, category, id)` with the tracker's own id: MAL ids for
/// [AccountType.myanimelist]. Writers are the list pages (each loaded page,
/// each edit, each removal); readers never wait for the network.
///
/// ```dart
/// // Anywhere, synchronous (null before the first load or when not listed):
/// final s = ListStatusCache.instance.statusOf(5114, category: 'anime');
/// // A card that follows edits:
/// ValueListenableBuilder(
///   valueListenable: ListStatusCache.instance.watch(5114, category: 'anime'),
///   builder: (context, CachedListStatus? s, _) => s == null ? SizedBox() : Badge(s.status),
/// );
/// ```
///
/// Storage: one SharedPreferences string per tracker and category,
/// `list_status_cache_v1:<tracker>:<category>` =
/// `{"owner": "<username>", "items": {"<id>": [status, score, progress]}}`,
/// written at most once per [saveDelay]. The legacy DailyAL keys are not read.
class ListStatusCache extends ChangeNotifier {
  ListStatusCache({
    this.saveDelay = const Duration(milliseconds: 600),
    AppDatabase? database,
  }) : _database = database;

  static ListStatusCache instance = ListStatusCache();

  /// Pause between a change and its write to disk (many changes, one write).
  final Duration saveDelay;
  final AppDatabase? _database;

  AppDatabase? get _db {
    final db = _database ?? AppDatabase.instanceOrNull;
    return (db != null && db.isOpen) ? db : null;
  }

  static const String _prefix = 'list_status_cache_v1';

  final Map<String, Map<int, CachedListStatus>> _items = {};
  final Map<String, Set<int>> _removed = {};
  final Map<String, String?> _owners = {};
  final Map<String, ValueNotifier<CachedListStatus?>> _watchers = {};
  final Set<String> _dirty = {};
  Future<void>? _loading;
  bool _loaded = false;
  Timer? _saveTimer;
  bool _disposed = false;

  /// True once the saved statuses are in memory.
  bool get isLoaded => _loaded;

  /// Loads the saved statuses once; later calls return the same future.
  /// The first read ([entryOf], [statusOf], [watch]) starts it; call it early
  /// (e.g. at startup) so cards have badges from the first frame.
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final db = _db;
      if (db != null) {
        final rows = await db.raw.query('list_status_cache');
        for (final row in rows) {
          final tracker = row['tracker'] as String;
          final category = row['category'] as String;
          final siteId = row['site_id'] as int;
          final bucket = '$tracker:$category';
          final items = _items.putIfAbsent(bucket, () => {});
          final removed = _removed[bucket];
          if (removed?.contains(siteId) ?? false) continue;
          items.putIfAbsent(
            siteId,
            () => CachedListStatus(
              status: row['status'] as String,
              score: row['score'] as int? ?? 0,
              progress: row['progress'] as int? ?? 0,
              repeating: (row['repeating'] as int? ?? 0) != 0,
            ),
          );
          final owner = row['owner'];
          if (owner is String && owner.isNotEmpty) {
            _owners.putIfAbsent(bucket, () => owner);
          }
        }
      } else {
        final prefs = await SharedPreferences.getInstance();
        for (final key in prefs.getKeys()) {
          if (!key.startsWith('$_prefix:')) continue;
          final raw = prefs.getString(key);
          if (raw == null || raw.isEmpty) continue;
          final bucket = key.substring(_prefix.length + 1);
          final decoded = raw.length > 32 * 1024
              ? await compute(_decode, raw)
              : _decode(raw);
          if (decoded == null) continue;
          final items = _items.putIfAbsent(bucket, () => {});
          final removed = _removed[bucket];
          // Entries written or removed while loading are newer than the saved ones.
          decoded.items.forEach((id, value) {
            if (removed?.contains(id) ?? false) return;
            items.putIfAbsent(id, () => value);
          });
          _owners.putIfAbsent(bucket, () => decoded.owner);
        }
      }
    } catch (e) {
      debugPrint('ListStatusCache load: $e');
    }
    _loaded = true;
    if (_disposed) return;
    for (final entry in _watchers.entries) {
      entry.value.value = _lookup(entry.key);
    }
    notifyListeners();
  }

  static String _bucket(AccountType tracker, String category) =>
      '${tracker.name}:$category';

  static String _watchKey(AccountType tracker, String category, int id) =>
      '${_bucket(tracker, category)}:$id';

  CachedListStatus? _lookup(String watchKey) {
    final cut = watchKey.lastIndexOf(':');
    final id = int.tryParse(watchKey.substring(cut + 1));
    if (id == null) return null;
    return _items[watchKey.substring(0, cut)]?[id];
  }

  /// The cached entry, or null when the id is not on the user's list (or
  /// was never shown).
  CachedListStatus? entryOf(int? id,
      {String category = 'anime', AccountType tracker = AccountType.myanimelist}) {
    if (id == null) return null;
    if (!_loaded) ensureLoaded();
    return _items[_bucket(tracker, category)]?[id];
  }

  /// The cached list status (`watching`, `completed`…), or null.
  String? statusOf(int? id,
          {String category = 'anime', AccountType tracker = AccountType.myanimelist}) =>
      entryOf(id, category: category, tracker: tracker)?.status;

  /// A listenable that follows one entry (null = not listed). Cheap: one
  /// notifier per watched id, shared by every caller.
  ValueListenable<CachedListStatus?> watch(int id,
      {String category = 'anime', AccountType tracker = AccountType.myanimelist}) {
    if (!_loaded) ensureLoaded();
    final key = _watchKey(tracker, category, id);
    return _watchers.putIfAbsent(
        key, () => ValueNotifier(entryOf(id, category: category, tracker: tracker)));
  }

  /// Id to status of every entry known for [tracker] and [category] (scores and progress
  /// left out): what decides which anime get airing notifications.
  Map<int, String> statusesOf(
      {String category = 'anime', AccountType tracker = AccountType.myanimelist}) {
    final items = _items[_bucket(tracker, category)];
    if (items == null) return const {};
    return {for (final e in items.entries) e.key: e.value.status};
  }

  /// Whether [id] was explicitly removed from the user's list this session.
  /// Callers holding a stale server `myListStatus` must check this before
  /// falling back to the snapshot's status.
  bool isRemoved(int? id,
      {String category = 'anime', AccountType tracker = AccountType.myanimelist}) {
    if (id == null) return false;
    return _removed[_bucket(tracker, category)]?.contains(id) ?? false;
  }

  /// All ids explicitly removed this session for [tracker] and [category].
  Set<int> removedIdsOf(
      {String category = 'anime', AccountType tracker = AccountType.myanimelist}) {
    return Set.unmodifiable(_removed[_bucket(tracker, category)] ?? const {});
  }

  /// Number of entries known for [tracker] and [category].
  int countOf({String category = 'anime', AccountType tracker = AccountType.myanimelist}) =>
      _items[_bucket(tracker, category)]?.length ?? 0;

  /// Ties the [tracker] cache to [owner] (the signed-in username): a cache
  /// written for another account is dropped, so a new account never shows the
  /// previous one's badges. A null [owner] (not known yet) changes nothing.
  void bindOwner(AccountType tracker, String? owner) {
    if (owner == null || owner.isEmpty) return;
    var changed = false;
    for (final category in const ['anime', 'manga']) {
      final bucket = _bucket(tracker, category);
      final current = _owners[bucket];
      if (current == owner) continue;
      if (current != null && (_items[bucket]?.isNotEmpty ?? false)) {
        _items[bucket]?.clear();
        _removed.remove(bucket);
        _refreshWatchers(bucket);
      }
      _owners[bucket] = owner;
      _markDirty(bucket);
      changed = true;
    }
    // The list page binds on every opening: the same owner again is no change.
    if (changed) notifyListeners();
  }

  /// Records the status of [id] (list page load or edit).
  void put(int id, CachedListStatus value,
      {String category = 'anime', AccountType tracker = AccountType.myanimelist}) {
    putAll({id: value}, category: category, tracker: tracker);
  }

  /// Records many statuses at once (one notification, one write).
  void putAll(Map<int, CachedListStatus> values,
      {String category = 'anime', AccountType tracker = AccountType.myanimelist}) {
    if (values.isEmpty) return;
    final bucket = _bucket(tracker, category);
    final items = _items.putIfAbsent(bucket, () => {});
    final removed = _removed[bucket];
    var changed = false;
    values.forEach((id, value) {
      final wasRemoved = removed?.remove(id) ?? false;
      if (!wasRemoved && items[id] == value) return;
      items[id] = value;
      changed = true;
      _watchers['$bucket:$id']?.value = value;
    });
    if (!changed) return;
    _markDirty(bucket);
    notifyListeners();
  }

  /// Forgets [id] (removed from the list) and tombstones it for this session
  /// so stale server snapshots cannot resurrect its status badge.
  void remove(int id,
      {String category = 'anime', AccountType tracker = AccountType.myanimelist}) {
    final bucket = _bucket(tracker, category);
    final removedFromItems = _items[bucket]?.remove(id) != null;
    final addedTombstone = _removed.putIfAbsent(bucket, () => {}).add(id);
    _watchers['$bucket:$id']?.value = null;
    if (!removedFromItems && !addedTombstone) return;
    _dirty.add(bucket);
    unawaited(flush());
    notifyListeners();
  }

  /// Replaces every cached status of one list status of [category]: entries
  /// cached with a status in [statuses] but absent from [values] are dropped
  /// (they moved or left the list on another device). Use it after loading a
  /// whole status tab; [statuses] null means the whole list.
  void replaceStatuses(Map<int, CachedListStatus> values,
      {required Set<String>? statuses,
      bool keepRepeating = false,
      String category = 'anime',
      AccountType tracker = AccountType.myanimelist}) {
    final bucket = _bucket(tracker, category);
    final items = _items.putIfAbsent(bucket, () => {});
    final stale = [
      for (final e in items.entries)
        if ((statuses == null || statuses.contains(e.value.status)) &&
            !(keepRepeating && e.value.repeating) &&
            !values.containsKey(e.key))
          e.key,
    ];
    var changed = stale.isNotEmpty;
    for (final id in stale) {
      items.remove(id);
      _watchers['$bucket:$id']?.value = null;
    }
    values.forEach((id, value) {
      _removed[bucket]?.remove(id);
      if (items[id] == value) return;
      items[id] = value;
      changed = true;
      _watchers['$bucket:$id']?.value = value;
    });
    if (!changed) return;
    _markDirty(bucket);
    notifyListeners();
  }

  /// Forgets everything of [tracker] (sign out), or everything.
  Future<void> clear({AccountType? tracker}) async {
    final buckets = {
      ..._items.keys,
      ..._removed.keys,
    }
        .where((b) => tracker == null || b.startsWith('${tracker.name}:'))
        .toList();
    for (final b in buckets) {
      _items.remove(b);
      _removed.remove(b);
      _owners.remove(b);
      _refreshWatchers(b);
    }
    notifyListeners();
    try {
      final db = _db;
      if (db != null) {
        if (tracker == null) {
          await db.raw.delete('list_status_cache');
        } else {
          await db.raw.delete(
            'list_status_cache',
            where: 'tracker = ?',
            whereArgs: <Object>[tracker.name],
          );
        }
      }
      final prefs = await SharedPreferences.getInstance();
      for (final b in buckets) {
        await prefs.remove('$_prefix:$b');
      }
    } catch (e) {
      debugPrint('ListStatusCache clear: $e');
    }
  }

  void _refreshWatchers(String bucket) {
    for (final entry in _watchers.entries) {
      if (entry.key.startsWith('$bucket:')) entry.value.value = _lookup(entry.key);
    }
  }

  void _markDirty(String bucket) {
    _dirty.add(bucket);
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDelay, flush);
  }

  /// Writes pending changes now (tests, app pause).
  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (_dirty.isEmpty) return;
    // Never write a bucket before the saved one is merged into memory.
    if (!_loaded) await ensureLoaded();
    final buckets = _dirty.toList();
    _dirty.clear();
    try {
      final db = _db;
      if (db != null) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        await db.raw.transaction((txn) async {
          for (final b in buckets) {
            final sep = b.indexOf(':');
            if (sep <= 0 || sep >= b.length - 1) continue;
            final tracker = b.substring(0, sep);
            final category = b.substring(sep + 1);
            await txn.delete(
              'list_status_cache',
              where: 'tracker = ? AND category = ?',
              whereArgs: <Object>[tracker, category],
            );
            final items = _items[b] ?? const {};
            final owner = _owners[b];
            final batch = txn.batch();
            items.forEach((id, value) {
              batch.insert(
                'list_status_cache',
                <String, Object?>{
                  'tracker': tracker,
                  'category': category,
                  'site_id': id,
                  'owner': owner,
                  'status': value.status,
                  'score': value.score,
                  'progress': value.progress,
                  'repeating': value.repeating ? 1 : 0,
                  'updated_at': nowMs,
                },
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
            });
            await batch.commit(noResult: true);
          }
        });
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      for (final b in buckets) {
        final items = _items[b] ?? const {};
        await prefs.setString(
          '$_prefix:$b',
          jsonEncode({
            'owner': _owners[b],
            'items': {for (final e in items.entries) '${e.key}': e.value._toJson()},
          }),
        );
      }
    } catch (e) {
      debugPrint('ListStatusCache save: $e');
    }
  }

  /// Forgets the in-memory state (tests).
  @visibleForTesting
  void resetForTest() {
    _saveTimer?.cancel();
    _items.clear();
    _removed.clear();
    _owners.clear();
    _dirty.clear();
    _loading = null;
    _loaded = false;
    for (final w in _watchers.values) {
      w.value = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    for (final w in _watchers.values) {
      w.dispose();
    }
    super.dispose();
  }
}

class _Decoded {
  final String? owner;
  final Map<int, CachedListStatus> items;
  const _Decoded(this.owner, this.items);
}

_Decoded? _decode(String raw) {
  try {
    final json = jsonDecode(raw);
    if (json is! Map) return null;
    final owner = json['owner'] is String ? json['owner'] as String : null;
    final items = <int, CachedListStatus>{};
    final map = json['items'];
    if (map is Map) {
      map.forEach((key, value) {
        final id = int.tryParse('$key');
        final status = CachedListStatus._fromJson(value);
        if (id != null && status != null) items[id] = status;
      });
    }
    return _Decoded(owner, items);
  } catch (_) {
    return null;
  }
}
