import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';

/// Central registry for in-memory caches scoped to a signed-in tracker session.
///
/// Services and widgets register a clear callback via [register] so sign-out,
/// account removal, and active-account switches invalidate stale per-account
/// state from one place without introducing circular imports.
abstract final class SessionScopedCaches {
  static final Map<AccountType, List<void Function()>> _byTracker = {};
  static final List<void Function()> _shared = [];

  /// Registers [clear] for [tracker].
  ///
  /// Passing [AccountType.none] registers a tracker-agnostic cache that is
  /// cleared on any tracker sign-out/switch as well as [clearAll].
  static void register(AccountType tracker, void Function() clear) {
    if (tracker == AccountType.none) {
      if (!_shared.contains(clear)) _shared.add(clear);
      return;
    }
    final list = _byTracker.putIfAbsent(tracker, () => <void Function()>[]);
    if (!list.contains(clear)) list.add(clear);
  }

  /// Unregisters a previously registered [clear] callback.
  static void unregister(AccountType tracker, void Function() clear) {
    if (tracker == AccountType.none) {
      _shared.remove(clear);
      return;
    }
    _byTracker[tracker]?.remove(clear);
  }

  /// Clears all caches registered for [tracker] plus any shared caches.
  ///
  /// [keepDisk] keeps the tracker's rows saved on the device: true when the user only switches
  /// the active tracker (the same account comes back later, and its saved answers are what
  /// make that start cheap); false for a sign-out or an account removal.
  static void clearFor(AccountType tracker, {bool keepDisk = false}) {
    if (!keepDisk) QueryCache.instance.invalidateTracker(tracker);
    final callbacks = <void Function()>[
      if (tracker != AccountType.none) ...?_byTracker[tracker],
      ..._shared,
    ];
    _runAll(callbacks);
  }

  /// Clears every registered cache across all trackers.
  static void clearAll() {
    QueryCache.instance.evictMemory();
    final callbacks = <void Function()>[
      for (final list in _byTracker.values) ...list,
      ..._shared,
    ];
    _runAll(callbacks);
  }

  static void _runAll(List<void Function()> callbacks) {
    for (final clear in callbacks) {
      try {
        clear();
      } catch (e) {
        if (kDebugMode) {
          debugPrint('SessionScopedCaches clear failed (${e.runtimeType})');
        }
      }
    }
  }

  @visibleForTesting
  static void resetForTest() {
    _byTracker.clear();
    _shared.clear();
  }
}
