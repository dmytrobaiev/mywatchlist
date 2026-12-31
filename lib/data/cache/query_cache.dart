import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:sqflite/sqflite.dart';

/// Origin of a [QuerySnapshot] emitted by [QueryCache.watch].
enum QuerySource { memory, disk, network }

/// Snapshot emitted by [QueryCache.watch].
@immutable
class QuerySnapshot<T> {
  final T data;
  final QuerySource source;
  final DateTime fetchedAt;
  final bool isStale;

  const QuerySnapshot({
    required this.data,
    required this.source,
    required this.fetchedAt,
    required this.isStale,
  });
}

/// Raw UTF-8 JSON payload read from the SQLite `query_cache` table.
@immutable
class DiskCacheEntry {
  final String payload;
  final DateTime fetchedAt;
  final DateTime staleAt;
  final DateTime expiresAt;

  const DiskCacheEntry({
    required this.payload,
    required this.fetchedAt,
    required this.staleAt,
    required this.expiresAt,
  });

  bool isStaleAt(DateTime now) => !now.isBefore(staleAt);
  bool isExpiredAt(DateTime now) => !now.isBefore(expiresAt);
}

/// Runtime telemetry exposed to Storage Settings and DiagnosticsScreen.
@immutable
class QueryCacheStats {
  final int memoryEntries;
  final int maxMemoryEntries;
  final int memoryHits;
  final int diskHits;
  final int misses;
  final int inFlightCoalesced;
  final int diskEntries;
  final int diskBytes;
  final int maxDiskBytes;

  const QueryCacheStats({
    required this.memoryEntries,
    required this.maxMemoryEntries,
    required this.memoryHits,
    required this.diskHits,
    required this.misses,
    required this.inFlightCoalesced,
    required this.diskEntries,
    required this.diskBytes,
    required this.maxDiskBytes,
  });
}

class _MemoryEntry {
  final Object? value;
  final DateTime fetchedAt;
  final DateTime staleAt;
  final DateTime expiresAt;
  final Set<String> tags;
  final AccountType? tracker;

  const _MemoryEntry({
    required this.value,
    required this.fetchedAt,
    required this.staleAt,
    required this.expiresAt,
    required this.tags,
    required this.tracker,
  });
}

/// Unified two-tier Stale-While-Revalidate (SWR) cache for MyWatchList:
/// - **RAM tier:** bounded LRU [LinkedHashMap] holding decoded Dart objects for
///   zero-jank synchronous `peek()` reads on hot UI paths.
/// - **Disk tier:** size-capped SQLite `query_cache` table in [AppDatabase] for
///   instant cold-start hydration across restarts.
/// - **Coalescing:** concurrent requests for the same key share one in-flight future.
/// - **Invalidation:** clear by key, prefix, tag, tracker, or whole-RAM eviction.
class QueryCache {
  QueryCache({
    AppDatabase? database,
    this.maxMemoryEntries = 250,
    this.maxDiskBytes = 25 * 1024 * 1024,
    DateTime Function()? clock,
  })  : _database = database,
        _clock = clock ?? DateTime.now;

  /// App-wide singleton cache. Automatically uses [AppDatabase.instanceOrNull]
  /// when no explicit database was injected.
  static QueryCache instance = QueryCache();

  final AppDatabase? _database;
  final int maxMemoryEntries;
  final int maxDiskBytes;
  final DateTime Function() _clock;

  final LinkedHashMap<String, _MemoryEntry> _memory = LinkedHashMap<String, _MemoryEntry>();
  final Map<String, Future<Object?>> _inFlight = <String, Future<Object?>>{};
  final List<void Function()> _memoryOwners = <void Function()>[];

  int _generation = 0;
  int _memoryHits = 0;
  int _diskHits = 0;
  int _misses = 0;
  int _inFlightCoalesced = 0;

  AppDatabase? get _db {
    final db = _database ?? AppDatabase.instanceOrNull;
    return (db != null && db.isOpen) ? db : null;
  }

  /// True when a live SQLite database backs this cache's persistent disk tier.
  bool get hasDiskBackend => _db != null;

  /// Registers a stateful cache owner (e.g. franchise graph index or airing
  /// schedule timer) so [evictMemory] clears it from one central place.
  void registerMemoryOwner(void Function() onEvict) {
    if (!_memoryOwners.contains(onEvict)) {
      _memoryOwners.add(onEvict);
    }
  }

  void unregisterMemoryOwner(void Function() onEvict) {
    _memoryOwners.remove(onEvict);
  }

  /// Synchronous RAM lookup (safe inside `Widget.build()`).
  ///
  /// Returns `null` when absent, expired, or older than [maxAge]. Bumps LRU on hit.
  T? peek<T>(String key, {Duration? maxAge, DateTime? now}) {
    final entry = _memory.remove(key);
    if (entry == null) return null;
    final at = now ?? _clock();
    if (!at.isBefore(entry.expiresAt)) return null;
    if (maxAge != null && at.difference(entry.fetchedAt) >= maxAge) {
      // Keep in map if still valid for longer callers, or drop if caller dictates expiry.
      _memory[key] = entry;
      return null;
    }
    if (entry.value is! T) {
      _memory[key] = entry;
      return null;
    }
    _memory[key] = entry; // Touch LRU (most recent last).
    _memoryHits++;
    return entry.value as T;
  }

  /// Timestamp when [key] was stored in RAM, or null when not in RAM.
  DateTime? peekFetchedAt(String key) => _memory[key]?.fetchedAt;

  /// True when [key] is in RAM and younger than its `staleAt` (and optional [maxAge]).
  bool isMemoryFresh(String key, {Duration? maxAge, DateTime? now}) {
    final entry = _memory[key];
    if (entry == null) return false;
    final at = now ?? _clock();
    if (!at.isBefore(entry.staleAt)) return false;
    if (maxAge != null && at.difference(entry.fetchedAt) >= maxAge) return false;
    return true;
  }

  /// Stores a decoded value in the bounded RAM LRU tier synchronously.
  void putMemory<T>(
    String key,
    T value, {
    Duration staleAfter = const Duration(minutes: 10),
    Duration? expireAfter,
    Set<String> tags = const <String>{},
    AccountType? tracker,
    DateTime? fetchedAt,
  }) {
    final at = fetchedAt ?? _clock();
    final effectiveExpire = expireAfter ?? staleAfter;
    _memory.remove(key);
    _memory[key] = _MemoryEntry(
      value: value,
      fetchedAt: at,
      staleAt: at.add(staleAfter),
      expiresAt: at.add(effectiveExpire),
      tags: tags,
      tracker: tracker,
    );
    while (_memory.length > maxMemoryEntries) {
      _memory.remove(_memory.keys.first);
    }
  }

  /// Reads raw UTF-8 JSON from SQLite `query_cache` (null if absent or expired).
  Future<DiskCacheEntry?> readDiskRaw(
    String key, {
    Duration? maxAge,
    DateTime? now,
  }) async {
    final db = _db;
    if (db == null) return null;
    try {
      final rows = await db.raw.query(
        'query_cache',
        where: 'cache_key = ?',
        whereArgs: <Object>[key],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final row = rows.first;
      final at = now ?? _clock();
      final fetchedAt = DateTime.fromMillisecondsSinceEpoch(row['fetched_at'] as int);
      final staleAt = DateTime.fromMillisecondsSinceEpoch(row['stale_at'] as int);
      final expiresAt = DateTime.fromMillisecondsSinceEpoch(row['expires_at'] as int);

      if (!at.isBefore(expiresAt)) {
        unawaited(_deleteDiskKey(db, key));
        return null;
      }
      if (maxAge != null && at.difference(fetchedAt) >= maxAge) {
        return null;
      }

      // Best-effort LRU touch.
      unawaited(db.raw
          .update(
            'query_cache',
            <String, Object?>{'last_accessed_at': at.millisecondsSinceEpoch},
            where: 'cache_key = ?',
            whereArgs: <Object>[key],
          )
          .catchError((_) => 0));

      _diskHits++;
      return DiskCacheEntry(
        payload: row['payload'] as String,
        fetchedAt: fetchedAt,
        staleAt: staleAt,
        expiresAt: expiresAt,
      );
    } catch (e) {
      if (kDebugMode) debugPrint('QueryCache.readDiskRaw($key): $e');
      return null;
    }
  }

  /// Persists UTF-8 JSON into SQLite `query_cache` and enforces [maxDiskBytes] LRU cap.
  Future<void> writeDiskRaw(
    String key,
    String payload, {
    Duration staleAfter = const Duration(minutes: 10),
    Duration expireAfter = const Duration(days: 7),
    Set<String> tags = const <String>{},
    AccountType? tracker,
    DateTime? fetchedAt,
  }) async {
    final db = _db;
    if (db == null) return;
    final at = fetchedAt ?? _clock();
    final byteSize = utf8.encode(payload).length;
    if (byteSize > maxDiskBytes) return; // Never store a single item larger than cap.

    final encodedTags = tags.isEmpty ? '' : '|${tags.join('|')}|';
    try {
      await db.raw.insert(
        'query_cache',
        <String, Object?>{
          'cache_key': key,
          'tracker': tracker?.name,
          'tags': encodedTags,
          'payload': payload,
          'byte_size': byteSize,
          'fetched_at': at.millisecondsSinceEpoch,
          'stale_at': at.add(staleAfter).millisecondsSinceEpoch,
          'expires_at': at.add(expireAfter).millisecondsSinceEpoch,
          'last_accessed_at': at.millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _pruneDiskIfNeeded(db);
    } catch (e) {
      if (kDebugMode) debugPrint('QueryCache.writeDiskRaw($key): $e');
    }
  }

  Future<void> _pruneDiskIfNeeded(AppDatabase db) async {
    final totalRows =
        await db.raw.rawQuery('SELECT COALESCE(SUM(byte_size), 0) FROM query_cache');
    var totalBytes = Sqflite.firstIntValue(totalRows) ?? 0;
    if (totalBytes <= maxDiskBytes) return;

    final victims = await db.raw.query(
      'query_cache',
      columns: const ['cache_key', 'byte_size'],
      orderBy: 'last_accessed_at ASC',
    );
    final keysToDelete = <String>[];
    for (final v in victims) {
      if (totalBytes <= maxDiskBytes) break;
      keysToDelete.add(v['cache_key'] as String);
      totalBytes -= (v['byte_size'] as int? ?? 0);
    }
    if (keysToDelete.isEmpty) return;

    await db.raw.transaction((txn) async {
      for (final k in keysToDelete) {
        await txn.delete('query_cache', where: 'cache_key = ?', whereArgs: <Object>[k]);
      }
    });
  }

  /// One-shot SWR fetch with RAM, SQLite disk hydration, and in-flight coalescing.
  Future<T> fetch<T>({
    required String key,
    required Future<T> Function() fetcher,
    String Function(T value)? encode,
    T Function(String raw)? decode,
    Duration staleAfter = const Duration(minutes: 10),
    Duration expireAfter = const Duration(days: 7),
    Set<String> tags = const <String>{},
    AccountType? tracker,
    bool forceRefresh = false,
    bool staleWhileRevalidate = true,
    bool fallbackToStaleOnError = true,
    bool Function(T value)? shouldCache,
  }) async {
    final now = _clock();
    T? staleFallback;

    if (!forceRefresh) {
      // 1. RAM check.
      final memEntry = _memory[key];
      if (memEntry != null && now.isBefore(memEntry.expiresAt) && memEntry.value is T) {
        _memory.remove(key);
        _memory[key] = memEntry;
        _memoryHits++;
        final val = memEntry.value as T;
        if (now.isBefore(memEntry.staleAt)) {
          return val;
        }
        staleFallback = val;
        if (staleWhileRevalidate) {
          unawaited(_runCoalesced<T>(
            key: key,
            fetcher: fetcher,
            encode: encode,
            staleAfter: staleAfter,
            expireAfter: expireAfter,
            tags: tags,
            tracker: tracker,
            shouldCache: shouldCache,
          ).catchError((Object _) => val));
          return val;
        }
      }

      // 2. Disk check.
      if (staleFallback == null && decode != null) {
        final disk = await readDiskRaw(key, now: now);
        if (disk != null) {
          try {
            final decoded = decode(disk.payload);
            putMemory<T>(
              key,
              decoded,
              staleAfter: disk.staleAt.difference(disk.fetchedAt),
              expireAfter: disk.expiresAt.difference(disk.fetchedAt),
              tags: tags,
              tracker: tracker,
              fetchedAt: disk.fetchedAt,
            );
            if (!disk.isStaleAt(now)) {
              return decoded;
            }
            staleFallback = decoded;
            if (staleWhileRevalidate) {
              unawaited(_runCoalesced<T>(
                key: key,
                fetcher: fetcher,
                encode: encode,
                staleAfter: staleAfter,
                expireAfter: expireAfter,
                tags: tags,
                tracker: tracker,
                shouldCache: shouldCache,
              ).catchError((Object _) => decoded));
              return decoded;
            }
          } catch (_) {
            // Corrupt disk entry: ignore and fetch fresh.
          }
        }
      }
    }

    _misses++;
    try {
      return await _runCoalesced<T>(
        key: key,
        fetcher: fetcher,
        encode: encode,
        staleAfter: staleAfter,
        expireAfter: expireAfter,
        tags: tags,
        tracker: tracker,
        shouldCache: shouldCache,
      );
    } catch (_) {
      if (fallbackToStaleOnError && staleFallback != null) {
        return staleFallback;
      }
      rethrow;
    }
  }

  /// Reactive Stale-While-Revalidate stream:
  /// yields cached RAM/disk data immediately (if present), then revalidates
  /// over the network whenever past [staleAfter] or [forceRefresh] is true.
  Stream<QuerySnapshot<T>> watch<T>({
    required String key,
    required Future<T> Function() fetcher,
    String Function(T value)? encode,
    T Function(String raw)? decode,
    Duration staleAfter = const Duration(minutes: 10),
    Duration expireAfter = const Duration(days: 7),
    Set<String> tags = const <String>{},
    AccountType? tracker,
    bool forceRefresh = false,
    bool Function(T value)? shouldCache,
  }) async* {
    final now = _clock();
    var emittedFresh = false;
    var emittedAny = false;

    if (!forceRefresh) {
      final mem = _memory[key];
      if (mem != null && now.isBefore(mem.expiresAt) && mem.value is T) {
        _memory.remove(key);
        _memory[key] = mem;
        _memoryHits++;
        final stale = !now.isBefore(mem.staleAt);
        emittedAny = true;
        emittedFresh = !stale;
        yield QuerySnapshot<T>(
          data: mem.value as T,
          source: QuerySource.memory,
          fetchedAt: mem.fetchedAt,
          isStale: stale,
        );
      } else if (decode != null) {
        final disk = await readDiskRaw(key, now: now);
        if (disk != null) {
          try {
            final decoded = decode(disk.payload);
            putMemory<T>(
              key,
              decoded,
              staleAfter: disk.staleAt.difference(disk.fetchedAt),
              expireAfter: disk.expiresAt.difference(disk.fetchedAt),
              tags: tags,
              tracker: tracker,
              fetchedAt: disk.fetchedAt,
            );
            final stale = disk.isStaleAt(now);
            emittedAny = true;
            emittedFresh = !stale;
            yield QuerySnapshot<T>(
              data: decoded,
              source: QuerySource.disk,
              fetchedAt: disk.fetchedAt,
              isStale: stale,
            );
          } catch (_) {
            // Corrupt disk entry -> fall through to network fetch.
          }
        }
      }
    }

    if (emittedFresh && !forceRefresh) return;

    _misses++;
    try {
      final fresh = await _runCoalesced<T>(
        key: key,
        fetcher: fetcher,
        encode: encode,
        staleAfter: staleAfter,
        expireAfter: expireAfter,
        tags: tags,
        tracker: tracker,
        shouldCache: shouldCache,
      );
      yield QuerySnapshot<T>(
        data: fresh,
        source: QuerySource.network,
        fetchedAt: _clock(),
        isStale: false,
      );
    } catch (_) {
      if (!emittedAny) rethrow;
    }
  }

  Future<T> _runCoalesced<T>({
    required String key,
    required Future<T> Function() fetcher,
    String Function(T value)? encode,
    required Duration staleAfter,
    required Duration expireAfter,
    required Set<String> tags,
    required AccountType? tracker,
    bool Function(T value)? shouldCache,
  }) {
    final existing = _inFlight[key];
    if (existing != null) {
      _inFlightCoalesced++;
      return existing.then((v) => v as T);
    }

    final gen = _generation;
    final completer = Completer<T>();
    final future = completer.future;
    _inFlight[key] = future;

    () async {
      try {
        final value = await fetcher();
        if (gen == _generation && (shouldCache?.call(value) ?? true)) {
          final fetchedAt = _clock();
          putMemory<T>(
            key,
            value,
            staleAfter: staleAfter,
            expireAfter: expireAfter,
            tags: tags,
            tracker: tracker,
            fetchedAt: fetchedAt,
          );
          if (encode != null) {
            await writeDiskRaw(
              key,
              encode(value),
              staleAfter: staleAfter,
              expireAfter: expireAfter,
              tags: tags,
              tracker: tracker,
              fetchedAt: fetchedAt,
            );
          }
        }
        completer.complete(value);
      } catch (e, st) {
        completer.completeError(e, st);
      } finally {
        if (identical(_inFlight[key], future)) {
          _inFlight.remove(key);
        }
      }
    }();

    return future;
  }

  // ---------------------------------------------------------------------------
  // Centralized invalidation & telemetry
  // ---------------------------------------------------------------------------

  Future<void> invalidateKey(String key) async {
    _memory.remove(key);
    _inFlight.remove(key);
    final db = _db;
    if (db != null) await _deleteDiskKey(db, key);
  }

  Future<void> invalidatePrefix(String prefix) async {
    _memory.removeWhere((k, _) => k.startsWith(prefix));
    _inFlight.removeWhere((k, _) => k.startsWith(prefix));
    final db = _db;
    if (db != null) {
      await db.raw
          .delete(
            'query_cache',
            where: 'cache_key LIKE ?',
            whereArgs: <Object>['$prefix%'],
          )
          .catchError((_) => 0);
    }
  }

  Future<void> invalidateByTag(String tag) async {
    _memory.removeWhere((_, v) => v.tags.contains(tag));
    final db = _db;
    if (db != null) {
      await db.raw
          .delete(
            'query_cache',
            where: 'tags LIKE ?',
            whereArgs: <Object>['%|$tag|%'],
          )
          .catchError((_) => 0);
    }
  }

  Future<void> invalidateTracker(AccountType tracker) async {
    if (tracker == AccountType.none) return;
    _memory.removeWhere((_, v) => v.tracker == tracker);
    final db = _db;
    if (db != null) {
      await db.raw
          .delete(
            'query_cache',
            where: 'tracker = ?',
            whereArgs: <Object>[tracker.name],
          )
          .catchError((_) => 0);
    }
  }

  /// Drops all RAM entries and notifies registered memory owners without wiping
  /// SQLite disk snapshots (called by `NavigationMemory` after idle background).
  void evictMemory() {
    _generation++;
    _memory.clear();
    _inFlight.clear();
    for (final owner in List<void Function()>.of(_memoryOwners)) {
      try {
        owner();
      } catch (e) {
        if (kDebugMode) debugPrint('QueryCache.evictMemory owner failed: $e');
      }
    }
  }

  /// Empties the SQLite `query_cache` table as well as RAM.
  Future<void> clearDisk() async {
    _generation++;
    _memory.clear();
    _inFlight.clear();
    final db = _db;
    if (db != null) {
      await db.raw.delete('query_cache');
    }
  }

  Future<QueryCacheStats> stats() async {
    var diskEntries = 0;
    var diskBytes = 0;
    final db = _db;
    if (db != null) {
      try {
        final rows = await db.raw.rawQuery(
          'SELECT COUNT(*) AS cnt, COALESCE(SUM(byte_size), 0) AS bytes FROM query_cache',
        );
        if (rows.isNotEmpty) {
          diskEntries = (rows.first['cnt'] as int?) ?? 0;
          diskBytes = (rows.first['bytes'] as int?) ?? 0;
        }
      } catch (_) {
        // Ignore stat error on closed DB.
      }
    }
    return QueryCacheStats(
      memoryEntries: _memory.length,
      maxMemoryEntries: maxMemoryEntries,
      memoryHits: _memoryHits,
      diskHits: _diskHits,
      misses: _misses,
      inFlightCoalesced: _inFlightCoalesced,
      diskEntries: diskEntries,
      diskBytes: diskBytes,
      maxDiskBytes: maxDiskBytes,
    );
  }

  Future<void> _deleteDiskKey(AppDatabase db, String key) async {
    try {
      await db.raw.delete(
        'query_cache',
        where: 'cache_key = ?',
        whereArgs: <Object>[key],
      );
    } catch (_) {
      // Ignore cleanup errors.
    }
  }

  @visibleForTesting
  void resetStatsForTest() {
    _memoryHits = 0;
    _diskHits = 0;
    _misses = 0;
    _inFlightCoalesced = 0;
  }

  @visibleForTesting
  int get memoryCount => _memory.length;
}
