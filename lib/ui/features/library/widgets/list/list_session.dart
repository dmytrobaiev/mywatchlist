import 'dart:async';
import 'dart:convert';

import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';

/// What one list tab had loaded, kept for the session so that coming back to the tab shows
/// it at once instead of downloading the list again.
class ListSnapshot {
  final List<ListEntryView> entries;
  final bool hasMore;

  /// When the entries came from the tracker (an edit applied on the device keeps it).
  final DateTime loadedAt;

  /// [ListSession.revision] when the snapshot was written or last brought up to date.
  final int revision;

  const ListSnapshot({
    required this.entries,
    required this.hasMore,
    required this.loadedAt,
    required this.revision,
  });
}

/// Loaded list tabs and tab counts of the session, by tracker, owner, category and query
/// shape. Keeps an instant RAM layer backed by persistent SQLite [QueryCache] snapshots so
/// the user's library opens immediately offline even after closing and restarting the app.
class ListSession {
  ListSession({
    this.checkEvery = const Duration(minutes: 2),
    this.readEvery = const Duration(minutes: 5),
    this.reloadAfter = const Duration(hours: 1),
    QueryCache? queryCache,
    EntryWriteQueueRepository? writeQueue,
    this.diskExpireAfter = const Duration(days: 30),
  })  : _queryCache = queryCache,
        _writeQueue = writeQueue;

  static final ListSession instance = ListSession();

  static const String _tabDiskPrefix = 'list_session:tab:';
  static const String _countsDiskPrefix = 'list_session:counts:';

  final Duration checkEvery;
  final Duration readEvery;
  final Duration reloadAfter;
  final Duration diskExpireAfter;
  final QueryCache? _queryCache;
  final EntryWriteQueueRepository? _writeQueue;

  QueryCache get _disk => _queryCache ?? QueryCache.instance;
  EntryWriteQueueRepository? get _outbox =>
      _writeQueue ?? EntryWriteQueueRepository.instanceOrNull;

  /// True when persistent SQLite storage is active for cold-start restores.
  bool get hasDiskBackend => _disk.hasDiskBackend;

  /// A list's first mark is the first load's time less this margin: the phone's clock may
  /// differ from the tracker's. Entries read again because of it change nothing.
  static const Duration clockMargin = Duration(hours: 24);

  final Map<String, ListSnapshot> _tabs = {};
  final Map<String, ({Map<ListEntryStatus, int> counts, DateTime at, int revision})> _counts = {};
  final Map<String, DateTime> _marks = {};
  final Map<String, DateTime> _checkedAt = {};
  final Set<ListStatusCache> _followed = {};
  int _revision = 0;

  /// The key of one list (tracker, owner, category); the tabs' keys start with it.
  static String listKeyOf(AccountType tracker, String? owner, String category) =>
      '${tracker.name}|${owner ?? ''}|$category';

  /// Bumped on every change of a followed status cache.
  int get revision => _revision;

  /// Counts the changes of [cache] from now on (once per cache).
  void follow(ListStatusCache cache) {
    if (_followed.add(cache)) cache.addListener(_bump);
  }

  void _bump() => _revision++;

  ListSnapshot? read(String key) => _tabs[key];

  void write(
    String key, {
    required List<ListEntryView> entries,
    required bool hasMore,
    required DateTime loadedAt,
  }) {
    final snapshot = ListSnapshot(
      entries: entries,
      hasMore: hasMore,
      loadedAt: loadedAt,
      revision: _revision,
    );
    _tabs[key] = snapshot;
    _persistTab(key, snapshot);
  }

  static AccountType _trackerFromKey(String key) {
    final sep = key.indexOf('|');
    if (sep <= 0) return AccountType.none;
    return accountTypeFromName(key.substring(0, sep));
  }

  static String? _canonicalTabKey(String key) {
    final parts = key.split('|');
    if (parts.length < 4) return null;
    return parts.take(4).join('|');
  }

  void _persistTab(String key, ListSnapshot snapshot) {
    final tracker = _trackerFromKey(key);
    final payload = jsonEncode(<String, Object?>{
      'hasMore': snapshot.hasMore,
      'loadedAt': snapshot.loadedAt.toUtc().millisecondsSinceEpoch,
      'entries': <Map<String, Object?>>[
        for (final e in snapshot.entries) e.toJson(),
      ],
    });
    final tags = <String>{
      'list_session',
      if (tracker != AccountType.none) 'list_session:${tracker.name}',
    };
    final effectiveTracker = tracker == AccountType.none ? null : tracker;
    unawaited(
      _disk.writeDiskRaw(
        '$_tabDiskPrefix$key',
        payload,
        staleAfter: reloadAfter,
        expireAfter: diskExpireAfter,
        tags: tags,
        tracker: effectiveTracker,
      ),
    );
    final canonical = _canonicalTabKey(key);
    if (canonical != null && canonical != key) {
      unawaited(
        _disk.writeDiskRaw(
          '$_tabDiskPrefix$canonical',
          payload,
          staleAfter: reloadAfter,
          expireAfter: diskExpireAfter,
          tags: tags,
          tracker: effectiveTracker,
        ),
      );
    }
  }

  /// Hydrates a persisted tab snapshot from SQLite `query_cache` on cold start,
  /// applying any uncommitted outbox edits/deletes from [EntryWriteQueueRepository].
  Future<ListSnapshot?> readDisk(String key) async {
    final inMemory = _tabs[key];
    if (inMemory != null) return inMemory;

    var raw = await _disk.readDiskRaw('$_tabDiskPrefix$key');
    if (raw == null) {
      final canonical = _canonicalTabKey(key);
      if (canonical != null && canonical != key) {
        raw = await _disk.readDiskRaw('$_tabDiskPrefix$canonical');
      }
    }
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw.payload);
      if (decoded is! Map) return null;
      final loadedMs = (decoded['loadedAt'] as num?)?.toInt();
      final loadedAt = loadedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(loadedMs, isUtc: true).toLocal()
          : raw.fetchedAt;
      final hasMore = decoded['hasMore'] == true;
      final rawEntries = decoded['entries'];
      var entries = <ListEntryView>[
        if (rawEntries is List)
          for (final item in rawEntries)
            if (item is Map)
              ListEntryView.fromJson(Map<String, dynamic>.from(item)),
      ];
      entries = await _applyPendingOverlays(key, entries);
      final snapshot = ListSnapshot(
        entries: List<ListEntryView>.unmodifiable(entries),
        hasMore: hasMore,
        loadedAt: loadedAt,
        revision: _revision,
      );
      _tabs[key] = snapshot;
      return snapshot;
    } catch (_) {
      return null;
    }
  }

  Future<List<ListEntryView>> _applyPendingOverlays(
    String key,
    List<ListEntryView> entries,
  ) async {
    final outbox = _outbox;
    if (outbox == null || entries.isEmpty) return entries;
    final parts = key.split('|');
    if (parts.length < 4) return entries;
    final tracker = accountTypeFromName(parts[0]);
    if (tracker == AccountType.none) return entries;
    final kind = MediaKind.fromCategory(parts[2]);
    final tabStatus = parts[3];

    final pending = await outbox.listAll();
    if (pending.isEmpty) return entries;
    final byId = <int, PendingWrite>{};
    for (final w in pending) {
      if (w.provider != tracker || w.kind != kind) continue;
      final id = int.tryParse(w.externalId ?? '');
      if (id != null) byId[id] = w;
    }
    if (byId.isEmpty) return entries;

    final out = <ListEntryView>[];
    for (final entry in entries) {
      final w = byId[entry.id];
      if (w == null) {
        out.add(entry);
        continue;
      }
      if (w.isDelete) continue;
      final p = w.patch;
      final updated = entry.copyWith(
        status: p.status != null
            ? (ListEntryStatus.fromMal(p.status) ?? entry.status)
            : null,
        score: p.score != null ? p.score!.round() : null,
        progress: p.progress,
        progressVolumes: p.volumes,
        repeating: p.isRewatching,
        priority: p.priority,
        timesRewatched: p.rewatches,
        repeatValue: p.rewatchValue,
        comments: p.notes,
        tags: p.tags,
        updatedAt: w.updatedAt,
      );
      if (tabStatus == 'all' || updated.effectiveTabStatus?.name == tabStatus) {
        out.add(updated);
      }
    }
    return out;
  }

  /// Hydrates persisted status tab counts from SQLite `query_cache` on cold start.
  Future<Map<ListEntryStatus, int>?> readDiskCounts(String listKey) async {
    final inMemory = _counts[listKey];
    if (inMemory != null) return inMemory.counts;
    final raw = await _disk.readDiskRaw('$_countsDiskPrefix$listKey');
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw.payload);
      if (decoded is! Map) return null;
      final counts = <ListEntryStatus, int>{};
      for (final status in ListEntryStatus.values) {
        final v = decoded[status.name];
        if (v is num) counts[status] = v.toInt();
      }
      if (counts.isEmpty) return null;
      _counts[listKey] = (counts: counts, at: raw.fetchedAt, revision: _revision);
      return counts;
    } catch (_) {
      return null;
    }
  }

  /// Whether [snapshot] is too old to be patched: the tab reads the tracker again.
  bool needsReload(ListSnapshot snapshot, DateTime now) => now.difference(snapshot.loadedAt) >= reloadAfter;

  /// Whether [snapshot] of [listKey] should be checked against the tracker's changes.
  ///
  /// [follows] false: the tracker cannot list its changes, the check reads the tab again.
  bool needsCheck(String listKey, ListSnapshot snapshot, DateTime now, {bool follows = true}) {
    if (snapshot.revision != _revision) return true;
    final checked = _checkedAt[listKey];
    return checked == null || now.difference(checked) >= (follows ? checkEvery : readEvery);
  }

  /// The tracker's time of the newest change the kept tabs of [listKey] are known to hold.
  DateTime? mark(String listKey) => _marks[listKey];

  /// A tab of [listKey] was read from the tracker at [now] (the phone's clock).
  ///
  /// [newest]: the latest change among the entries just read (the tracker's time). Every
  /// later change is after it; changes between it and the load show again, and are skipped
  /// as [knows] them. A clock ahead of the tracker's by less than [clockMargin] misses none.
  void loaded(String listKey, DateTime now, {DateTime? newest}) {
    var mark = now.subtract(clockMargin);
    if (newest != null && newest.isAfter(mark)) mark = newest;
    final kept = _marks[listKey];
    if (kept == null || mark.isAfter(kept)) _marks[listKey] = mark;
    _checkedAt[listKey] = now;
  }

  /// Whether a kept tab of [listKey] already holds [entry] as last changed.
  bool knows(String listKey, ListEntryView entry) {
    final at = entry.updatedAt;
    if (at == null) return false;
    for (final e in _tabs.entries) {
      if (!e.key.startsWith('$listKey|')) continue;
      for (final kept in e.value.entries) {
        if (kept.id == entry.id) {
          if (kept.updatedAt == at && kept.status == entry.status) return true;
          break;
        }
      }
    }
    return false;
  }

  /// The changes of [listKey] up to [newest] (the tracker's time) were applied at [now].
  void checked(String listKey, DateTime now, {DateTime? newest}) {
    final mark = _marks[listKey];
    if (newest != null && (mark == null || newest.isAfter(mark))) _marks[listKey] = newest;
    _checkedAt[listKey] = now;
    // Every kept tab and the counts of the list now hold what the tracker has.
    for (final e in _tabs.entries.toList()) {
      if (!e.key.startsWith('$listKey|')) continue;
      final s = e.value;
      _tabs[e.key] = ListSnapshot(entries: s.entries, hasMore: s.hasMore, loadedAt: s.loadedAt, revision: _revision);
    }
    final counts = _counts[listKey];
    if (counts != null) _counts[listKey] = (counts: counts.counts, at: counts.at, revision: _revision);
  }

  /// Moves [entry] in the kept tabs of [listKey] the way a tab on screen moves it: replaced
  /// where it is, dropped from the tabs of another status, added on top of its own. [removed]:
  /// it left the list.
  void patch(String listKey, ListEntryView entry, {bool removed = false}) {
    for (final e in _tabs.entries.toList()) {
      if (!e.key.startsWith('$listKey|')) continue;
      final parts = e.key.split('|');
      if (parts.length < 4) continue;
      final tab = parts[3];
      final belongs = !removed && (tab == 'all' || tab == entry.effectiveTabStatus?.name);
      final s = e.value;
      final index = s.entries.indexWhere((x) => x.id == entry.id);
      if (index < 0 && !belongs) continue;
      final next = [...s.entries];
      if (index >= 0) {
        if (belongs) {
          next[index] = entry;
        } else {
          next.removeAt(index);
        }
      } else {
        next.insert(0, entry);
      }
      final updated = ListSnapshot(
          entries: List.unmodifiable(next), hasMore: s.hasMore, loadedAt: s.loadedAt, revision: s.revision);
      _tabs[e.key] = updated;
      _persistTab(e.key, updated);
    }
  }

  /// Drops entry [id] from every kept tab snapshot of [listKey] (across all
  /// status tabs and sort keys) and clears kept counts so they refresh cleanly.
  void removeById(String listKey, int id) {
    var removedAny = false;
    for (final e in _tabs.entries.toList()) {
      if (!e.key.startsWith('$listKey|')) continue;
      final s = e.value;
      final next = s.entries.where((x) => x.id != id).toList(growable: false);
      if (next.length == s.entries.length) continue;
      removedAny = true;
      final updated = ListSnapshot(
        entries: List.unmodifiable(next),
        hasMore: s.hasMore,
        loadedAt: s.loadedAt,
        revision: s.revision,
      );
      _tabs[e.key] = updated;
      _persistTab(e.key, updated);
    }
    if (removedAny) _counts.remove(listKey);
  }

  /// Drops entry [id] from every kept tab snapshot of [tracker] + [category]
  /// (regardless of owner key) and clears matching kept counts.
  void removeForTracker(AccountType tracker, String category, int id) {
    final prefix = '${tracker.name}|';
    final touchedListKeys = <String>{};
    for (final e in _tabs.entries.toList()) {
      if (!e.key.startsWith(prefix)) continue;
      final parts = e.key.split('|');
      if (parts.length < 3 || parts[2] != category) continue;
      final s = e.value;
      final next = s.entries.where((x) => x.id != id).toList(growable: false);
      if (next.length == s.entries.length) continue;
      touchedListKeys.add('${parts[0]}|${parts[1]}|${parts[2]}');
      final updated = ListSnapshot(
        entries: List.unmodifiable(next),
        hasMore: s.hasMore,
        loadedAt: s.loadedAt,
        revision: s.revision,
      );
      _tabs[e.key] = updated;
      _persistTab(e.key, updated);
    }
    for (final listKey in touchedListKeys) {
      _counts.remove(listKey);
    }
    for (final key in _counts.keys.toList()) {
      if (!key.startsWith(prefix)) continue;
      final parts = key.split('|');
      if (parts.length >= 3 && parts[2] == category) {
        _counts.remove(key);
      }
    }
  }

  /// The kept tab counts of [key] while younger than [reloadAfter] at [now], else null;
  /// [stale] when the status cache changed since they were written.
  ///
  /// [follows] false: the tracker cannot list its changes, the counts are stale after
  /// [readEvery] as its tabs.
  ({Map<ListEntryStatus, int> counts, bool stale})? countsOf(String key, DateTime now,
      {bool follows = true}) {
    final kept = _counts[key];
    if (kept == null || now.difference(kept.at) >= reloadAfter) return null;
    final old = !follows && now.difference(kept.at) >= readEvery;
    return (counts: kept.counts, stale: old || kept.revision != _revision);
  }

  /// The kept tab counts of [key] when they are current at [now], else null.
  Map<ListEntryStatus, int>? counts(String key, DateTime now) {
    final kept = countsOf(key, now);
    return kept == null || kept.stale ? null : kept.counts;
  }

  /// Keeps tab counts; [loaded] true when they come from the tracker (an adjustment made on
  /// the device keeps the time of the last load).
  void writeCounts(String key, Map<ListEntryStatus, int> counts, DateTime now, {required bool loaded}) {
    final at = loaded ? now : (_counts[key]?.at ?? now);
    _counts[key] = (counts: counts, at: at, revision: _revision);
    final tracker = _trackerFromKey(key);
    final payload = jsonEncode(<String, int>{
      for (final e in counts.entries) e.key.name: e.value,
    });
    unawaited(
      _disk.writeDiskRaw(
        '$_countsDiskPrefix$key',
        payload,
        staleAfter: reloadAfter,
        expireAfter: diskExpireAfter,
        tags: <String>{
          'list_session',
          if (tracker != AccountType.none) 'list_session:${tracker.name}',
        },
        tracker: tracker == AccountType.none ? null : tracker,
      ),
    );
  }

  /// Forgets every tab (app restarted in place: restored backup, cleared caches).
  void clear() {
    _tabs.clear();
    _counts.clear();
    _marks.clear();
    _checkedAt.clear();
    unawaited(_disk.invalidatePrefix(_tabDiskPrefix));
    unawaited(_disk.invalidatePrefix(_countsDiskPrefix));
  }
}
