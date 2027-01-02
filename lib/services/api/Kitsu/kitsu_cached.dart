import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';

/// The memory layer of the Kitsu app's answers, over [KitsuDiskCache]: each key holds the parsed
/// answer and when Kitsu sent it. A read goes memory → device → network:
///
/// - the memory copy while it is younger than its max age;
/// - else the device copy while it is younger than the same age (decoded off the UI isolate when
///   large), kept in memory with its own date so both copies age together;
/// - else one network read, shared by every caller asking the same key meanwhile, written to the
///   device and kept in memory.
///
/// `force` (a pull to refresh) skips both copies and replaces them. Cleared on a Kitsu account
/// switch or sign-out ([SessionScopedCaches]); the device copies stay on a switch and go on a
/// sign-out (`UserKitsuV2.clear`).
class KitsuMemoryCache {
  KitsuMemoryCache({KitsuDiskCache? disk, DateTime Function()? clock})
      : _disk = disk,
        _clock = clock ?? DateTime.now;

  /// The cache every Kitsu service uses through [kitsuCached]; tests replace it.
  static KitsuMemoryCache instance = KitsuMemoryCache().._register();

  static void _clearInstance() => instance.clear();

  void _register() => SessionScopedCaches.register(AccountType.kitsu, _clearInstance);

  final KitsuDiskCache? _disk;
  final DateTime Function() _clock;
  KitsuDiskCache get disk => _disk ?? KitsuDiskCache.instance;

  final Map<String, ({Object? value, DateTime at})> _items = {};
  final Map<String, Future<Object?>> _loading = {};

  /// Bumped by [clear]: a read started before does not keep its answer.
  int _epoch = 0;

  /// Network reads started (tests: what a screen costs).
  @visibleForTesting
  int networkLoads = 0;

  /// The parsed answer kept under [key] when it is younger than [maxAge] (any age when null);
  /// sends nothing.
  T? peek<T>(String key, {Duration? maxAge}) {
    final item = _items[key];
    if (item == null) return null;
    if (maxAge != null && _clock().difference(item.at) >= maxAge) return null;
    final value = item.value;
    return value is T ? value : null;
  }

  /// When the answer kept under [key] was read from Kitsu, null when none is kept.
  DateTime? readAt(String key) => _items[key]?.at;

  /// The answer of [key], see the class. [load] reads Kitsu's raw JSON (what is kept on the
  /// device); [parse] turns it into what the caller uses (kept in memory). [keep] refuses an
  /// answer that must not be kept (an empty page after a failure); [large] encodes it off the UI
  /// isolate.
  Future<T> get<T>(
    String key, {
    required Duration maxAge,
    required Future<Object?> Function() load,
    required T Function(Object? json) parse,
    bool force = false,
    bool Function(Object? json)? keep,
    bool large = false,
  }) async {
    if (!force) {
      final kept = _items[key];
      if (kept != null && _clock().difference(kept.at) < maxAge && kept.value is T) return kept.value as T;
    }
    final running = _loading[key];
    if (running != null) {
      if (force) {
        // A forced read waits for the running one, then reads the network anyway: sharing it
        // could hand back the device copy that read started from.
        try {
          await running;
        } catch (_) {}
      } else {
        final value = await running;
        if (value is T) return value;
      }
    }
    final future = _read<T>(key, maxAge: maxAge, load: load, parse: parse, force: force, keep: keep, large: large);
    _loading[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_loading[key], future)) _loading.remove(key);
    }
  }

  Future<T> _read<T>(
    String key, {
    required Duration maxAge,
    required Future<Object?> Function() load,
    required T Function(Object? json) parse,
    required bool force,
    required bool Function(Object? json)? keep,
    required bool large,
  }) async {
    final epoch = _epoch;
    final raw = await disk.rawOr(
      key,
      maxAge: maxAge,
      force: force,
      keep: keep,
      large: large,
      clock: _clock,
      fetch: () {
        networkLoads++;
        return load();
      },
    );
    final value = parse(raw.json);
    if (epoch == _epoch && (keep?.call(raw.json) ?? true)) _items[key] = (value: value, at: raw.at);
    return value;
  }

  /// Keeps [value] under [key] as read now (an answer that came with another request).
  void put(String key, Object? value, {DateTime? at}) => _items[key] = (value: value, at: at ?? _clock());

  /// Forgets [key] in memory and on the device (a write changed what it showed).
  Future<void> forget(String key) {
    _items.remove(key);
    return disk.available ? disk.forget(key) : Future.value();
  }

  /// Forgets every key starting with [prefix], in memory and on the device.
  Future<void> forgetPrefix(String prefix) {
    _items.removeWhere((k, _) => k.startsWith(prefix));
    return disk.available ? disk.forgetPrefix(prefix) : Future.value();
  }

  /// Forgets every answer kept in memory (account switch, sign-out). The device keeps its rows.
  void clear() {
    _epoch++;
    _items.clear();
    _loading.clear();
  }
}

/// One cached Kitsu read: memory → device (`query_cache`, tracker `kitsu`) → network, with
/// in-flight sharing. See [KitsuMemoryCache.get]. [key] must be stable across runs (built from
/// ids and words, never `hashCode`: see [KitsuDiskCache.stableHash]) and carry the scope of the
/// answer (the user, the title language, the adult filter) when it depends on them.
///
/// ```dart
/// final rows = await kitsuCached(
///   'trending:anime',
///   maxAge: const Duration(hours: 1),
///   load: () async => (await gql.execute(doc)).data,
///   parse: (json) => parseRows(json),
/// );
/// ```
Future<T> kitsuCached<T>(
  String key, {
  required Duration maxAge,
  required Future<Object?> Function() load,
  required T Function(Object? json) parse,
  bool force = false,
  bool Function(Object? json)? keep,
  bool large = false,
  KitsuMemoryCache? cache,
}) =>
    (cache ?? KitsuMemoryCache.instance)
        .get<T>(key, maxAge: maxAge, load: load, parse: parse, force: force, keep: keep, large: large);
