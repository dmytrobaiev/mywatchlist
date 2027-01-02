import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';

/// One answer read back from the device: the raw JSON Kitsu sent and when it was read.
typedef KitsuDiskHit = ({Object? json, DateTime at});

/// The disk layer of the Kitsu app: Kitsu's raw JSON answers (never Dart objects) in the app's
/// SQLite `query_cache` table, as MyAnimeList's `CacheManager` and `KitsuDiskCache` keep theirs.
/// Each service keeps its parsed answers in memory and asks here on a memory miss, with the same
/// max age as its memory copy: a restart within that age sends no request (see `kitsuCached`).
///
/// Every row has the `kitsu` tracker column and the `kitsu` tag; signing out of Kitsu
/// ([wipeAll], from `UserKitsuV2.clear`) deletes them all. Switching the active tracker keeps
/// them: keys carry the same scope as the memory keys (user, title language, adult filter), so
/// another account never reads them. Keys start with [prefix].
///
/// Without an open database (tests that do not set one, a failed open) every read misses and
/// every write is dropped: the services behave as they did in memory only.
class KitsuDiskCache {
  KitsuDiskCache({QueryCache? cache, DateTime Function()? clock})
      : _cache = cache,
        _clock = clock ?? DateTime.now {
    ensureRegistered();
  }

  static KitsuDiskCache instance = KitsuDiskCache();

  static const String prefix = 'kt:';
  static const String tag = 'kitsu';

  /// Answers above this size are encoded and decoded off the UI isolate.
  static const int isolateBytes = 32 * 1024;

  /// How long a row stays on the device past its max age: nothing reads it then, it is only
  /// the last copy a failed refresh may fall back to (the catalog, the lists).
  static const Duration keepOnDisk = Duration(days: 30);

  final QueryCache? _cache;
  final DateTime Function() _clock;
  QueryCache get _qc => _cache ?? QueryCache.instance;

  /// False without a database (tests that open none, a failed open): nothing is encoded for
  /// nothing. An injected cache is taken as having one.
  bool get available => _cache != null || (AppDatabase.instanceOrNull?.isOpen ?? false);

  /// Bumped by [wipe]: a write of a read started before it is dropped.
  static int _epoch = 0;
  static int get epoch => _epoch;

  static final Set<Future<void>> _pending = {};

  /// Deletes every Kitsu row: called when the user signs out of Kitsu (the account's data must
  /// not stay on the device). Switching the active tracker keeps the rows: they are keyed by
  /// account, and keeping them is what makes the next Kitsu start cheap.
  static void wipeAll() {
    _epoch++;
    unawaited(QueryCache.instance.invalidateTracker(AccountType.kitsu));
  }

  /// Kept for the constructors' calls: the wipe is no longer tied to the session caches (an
  /// active-tracker switch clears those), only to the sign-out ([wipeAll]).
  static void ensureRegistered() {}

  /// A short digest of [ids] that is the same in every run (FNV-1a over the sorted ids, in
  /// hex), for a key built from a set of titles. Never `hashCode` or `Object.hashAll` in a key
  /// kept on the device: Dart seeds them anew in each process, so a restart would never find the
  /// row again. Kitsu ids are strings; numbers are written as their decimal digits.
  static String stableIdsHash(Iterable<Object> ids) => stableHash([for (final id in ids) '$id']..sort());

  /// A short digest of [parts] in their order (FNV-1a, hex), the same in every run: for a key
  /// built from a query (filters, a search text) too long to keep as it is.
  static String stableHash(Iterable<String> parts) {
    var h = 0x811c9dc5;
    for (final part in parts) {
      // Each part as its UTF-16 code units and a separator: the same bytes in every run.
      for (final c in '$part\u0000'.codeUnits) {
        h ^= c;
        h = (h * 0x01000193) & 0xffffffff;
      }
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  static String _key(String key) => key.startsWith(prefix) ? key : '$prefix$key';

  /// The answer kept under [key] when it is younger than [maxAge] (null: any age before the
  /// row expires), decoded off the UI isolate when large; null when there is none.
  Future<KitsuDiskHit?> read(String key, {Duration? maxAge}) async {
    if (!available) return null;
    final row = await _qc.readDiskRaw(_key(key), maxAge: maxAge, now: _clock());
    if (row == null) return null;
    try {
      final payload = row.payload;
      final json = payload.length > isolateBytes ? await compute(_decode, payload) : _decode(payload);
      return (json: json, at: row.fetchedAt);
    } catch (_) {
      return null;
    }
  }

  /// The text kept under [key] as written (no decoding) and when it was written; null when
  /// there is none. For a value kept over several rows, decoded by its owner.
  Future<({String payload, DateTime at})?> readText(String key) async {
    if (!available) return null;
    final row = await _qc.readDiskRaw(_key(key), now: _clock());
    return row == null ? null : (payload: row.payload, at: row.fetchedAt);
  }

  /// Keeps each of [rows] (key, already encoded text) in order, read at [at]: a value kept
  /// over several rows writes its parts first and the row that points to them last, so a
  /// stop half way leaves parts nothing points to, never a pointer to missing parts. Stops
  /// at once when [since] (an [epoch] taken before the read) is older than the last wipe.
  Future<void> writeTexts(
    List<(String, String)> rows, {
    required Duration maxAge,
    DateTime? at,
    int? since,
  }) {
    if (!available || (since != null && since != _epoch)) return Future.value();
    final from = since ?? _epoch;
    final future = () async {
      for (final (key, payload) in rows) {
        if (from != _epoch) return;
        try {
          await _qc.writeDiskRaw(
            _key(key),
            payload,
            staleAfter: maxAge,
            expireAfter: maxAge > keepOnDisk ? maxAge : keepOnDisk,
            tags: const {tag},
            tracker: AccountType.kitsu,
            fetchedAt: at ?? _clock(),
          );
        } catch (e) {
          if (kDebugMode) debugPrint('KitsuDiskCache.writeTexts($key): ${e.runtimeType}');
        }
      }
    }();
    _pending.add(future);
    future.whenComplete(() => _pending.remove(future)).ignore();
    return future;
  }

  /// Keeps [json] (Kitsu's answer as decoded) under [key], read at [at] (now by default).
  /// Dropped when [since] (an [epoch] taken before the read) is older than the last wipe.
  Future<void> write(
    String key,
    Object? json, {
    required Duration maxAge,
    DateTime? at,
    int? since,
    bool large = false,
  }) {
    if (!available || (since != null && since != _epoch)) return Future.value();
    final future = _write(_key(key), json, maxAge: maxAge, at: at, since: since ?? _epoch, large: large);
    _pending.add(future);
    future.whenComplete(() => _pending.remove(future)).ignore();
    return future;
  }

  Future<void> _write(String key, Object? json,
      {required Duration maxAge, DateTime? at, required int since, required bool large}) async {
    try {
      final payload = large ? await compute(jsonEncode, json) : jsonEncode(json);
      if (since != _epoch) return;
      await _qc.writeDiskRaw(
        key,
        payload,
        staleAfter: maxAge,
        expireAfter: maxAge > keepOnDisk ? maxAge : keepOnDisk,
        tags: const {tag},
        tracker: AccountType.kitsu,
        fetchedAt: at ?? _clock(),
      );
    } catch (e) {
      // A copy that cannot be written only costs a request next time.
      if (kDebugMode) debugPrint('KitsuDiskCache.write($key): ${e.runtimeType}');
    }
  }

  /// The raw answer of [key]: the copy on the device while younger than [maxAge], else
  /// [fetch]'s, written to the device when [keep] accepts it (every answer by default).
  /// [force] skips the device copy (a pull to refresh) and replaces it.
  Future<({Object? json, DateTime at, bool fromDisk})> rawOr(
    String key, {
    required Duration maxAge,
    required Future<Object?> Function() fetch,
    bool force = false,
    bool Function(Object? json)? keep,
    bool large = false,
    DateTime Function()? clock,
  }) async {
    if (!force) {
      final hit = await read(key, maxAge: maxAge);
      if (hit != null && (keep?.call(hit.json) ?? true)) {
        return (json: hit.json, at: hit.at, fromDisk: true);
      }
    }
    final since = _epoch;
    final json = await fetch();
    // The caller's clock dates a network answer (its memory copy ages with it).
    final at = (clock ?? _clock)();
    if (keep?.call(json) ?? true) {
      unawaited(write(key, json, maxAge: maxAge, at: at, since: since, large: large));
    }
    return (json: json, at: at, fromDisk: false);
  }

  Future<void> forget(String key) => _qc.invalidateKey(_key(key));

  Future<void> forgetPrefix(String keyPrefix) => _qc.invalidatePrefix(_key(keyPrefix));

  /// Deletes every Kitsu row (sign out).
  Future<void> wipe() {
    _epoch++;
    return _qc.invalidateTracker(AccountType.kitsu);
  }

  /// Waits for the writes started so far (tests, a screen that must read back its write).
  static Future<void> flush() async {
    while (_pending.isNotEmpty) {
      await Future.wait(List.of(_pending));
    }
  }
}

Object? _decode(String payload) => jsonDecode(payload);
