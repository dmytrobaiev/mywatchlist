import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';

/// Session-scoped memo backed by [QueryCache]: a screen opened again shows its
/// answer without asking again while it is younger than [keepFor].
///
/// Only complete answers are kept. Failures, or answers [isComplete] rejects,
/// are never stored. Callers asking the same key while a load is running share
/// that load.
class SessionMemo<V> {
  SessionMemo({
    required this.keepFor,
    this.maxEntries = 40,
    this.isComplete,
    DateTime Function()? clock,
  })  : _namespace = 'memo:${_nextId++}:',
        _cache = clock != null || maxEntries != 40
            ? QueryCache(maxMemoryEntries: maxEntries, clock: clock)
            : QueryCache.instance,
        _usesSharedCache = clock == null && maxEntries == 40 {
    _all.add(this);
  }

  static int _nextId = 0;

  final Duration keepFor;
  final int maxEntries;
  final bool Function(V value)? isComplete;
  final String _namespace;
  final QueryCache _cache;
  final bool _usesSharedCache;

  final Set<String> _keys = <String>{};

  static final List<SessionMemo<Object?>> _all = <SessionMemo<Object?>>[];

  String _scoped(String key) => '$_namespace$key';

  /// Forgets everything every memo holds (another account, a restart, or tests).
  static void clearAll() {
    for (final memo in _all) {
      memo.clear();
    }
    QueryCache.instance.invalidateByTag('memo');
  }

  /// The kept answer of [key] while it is fresh, else null.
  V? peek(String key) => _cache.peek<V>(_scoped(key), maxAge: keepFor);

  /// The kept answer of [key], or the load running for it, or a new [load].
  Future<V> get(String key, Future<V> Function() load, {bool force = false}) {
    final scoped = _scoped(key);
    _keys.add(scoped);
    return _cache.fetch<V>(
      key: scoped,
      fetcher: load,
      staleAfter: keepFor,
      expireAfter: keepFor,
      tags: const <String>{'memo'},
      forceRefresh: force,
      staleWhileRevalidate: false,
      fallbackToStaleOnError: false,
      shouldCache: isComplete,
    );
  }

  void forget(String key) {
    final scoped = _scoped(key);
    _keys.remove(scoped);
    _cache.invalidateKey(scoped);
  }

  void clear() {
    if (_usesSharedCache) {
      _cache.invalidatePrefix(_namespace);
    } else {
      _cache.evictMemory();
    }
    _keys.clear();
  }

  @visibleForTesting
  int get keptCount {
    var count = 0;
    for (final k in _keys) {
      if (_cache.isMemoryFresh(k, maxAge: keepFor)) count++;
    }
    return count;
  }
}
