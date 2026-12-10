import 'dart:async';

import 'package:flutter/foundation.dart';

/// What the screens read this session, by key: a screen opened again shows it without
/// asking again while it is younger than [keepFor].
///
/// Only answers are kept. A failure, or an answer [isComplete] rejects (a page that came
/// back without its content), is forgotten at once: the next visit asks again for that
/// piece alone, the others stay. Callers asking the same key while it loads share the load.
class SessionMemo<V> {
  SessionMemo({
    required this.keepFor,
    this.maxEntries = 40,
    this.isComplete,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _all.add(this);
  }

  final Duration keepFor;
  final int maxEntries;
  final bool Function(V value)? isComplete;
  final DateTime Function() _clock;

  final Map<String, ({V value, DateTime at})> _kept = {};
  final Map<String, Future<V>> _running = {};

  /// Bumped by [clear]: a load started before does not keep its answer.
  int _generation = 0;

  static final List<SessionMemo<Object?>> _all = [];

  /// Forgets everything every memo holds (another account, a restart of the app).
  static void clearAll() {
    for (final memo in _all) {
      memo.clear();
    }
  }

  /// The kept answer of [key] while it is fresh, else null.
  V? peek(String key) {
    final kept = _kept[key];
    if (kept == null) return null;
    if (_clock().difference(kept.at) >= keepFor) {
      _kept.remove(key);
      return null;
    }
    return kept.value;
  }

  /// The kept answer of [key], or the load running for it, or a new [load]. [force] skips
  /// the kept answer (a pull to refresh) but still joins a load running.
  Future<V> get(String key, Future<V> Function() load, {bool force = false}) {
    if (!force) {
      final kept = _kept[key];
      if (kept != null && _clock().difference(kept.at) < keepFor) return Future.value(kept.value);
    }
    final running = _running[key];
    if (running != null) return running;
    final generation = _generation;
    final completer = Completer<V>();
    final future = completer.future;
    _running[key] = future;
    () async {
      try {
        final value = await load();
        if (generation == _generation && (isComplete?.call(value) ?? true)) {
          _keep(key, value);
        }
        completer.complete(value);
      } catch (e, st) {
        completer.completeError(e, st);
      } finally {
        if (identical(_running[key], future)) _running.remove(key);
      }
    }();
    return future;
  }

  void _keep(String key, V value) {
    _kept.remove(key);
    while (_kept.length >= maxEntries) {
      _kept.remove(_kept.keys.first);
    }
    _kept[key] = (value: value, at: _clock());
  }

  void forget(String key) => _kept.remove(key);

  void clear() {
    _generation++;
    _kept.clear();
    _running.clear();
  }

  @visibleForTesting
  int get keptCount => _kept.length;
}
