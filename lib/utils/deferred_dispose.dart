import 'package:flutter/widgets.dart';

/// Defers disposal of replaceable controllers (such as [TabController] or
/// [ScrollController]) until after the current frame finishes, while ensuring
/// every pending controller is disposed exactly once even if the owning
/// [State] is disposed before the post-frame callback fires.
class DeferredDisposer {
  final Set<ChangeNotifier> _pending = {};

  /// Schedules [notifier] to be disposed after the current frame.
  ///
  /// The post-frame callback removes [notifier] from the pending registry
  /// before disposing it; if [disposeAll] already removed and disposed it,
  /// the callback is a no-op.
  void schedule(ChangeNotifier notifier) {
    if (!_pending.add(notifier)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pending.remove(notifier)) {
        notifier.dispose();
      }
    });
  }

  /// Disposes any notifiers still awaiting their post-frame callback.
  ///
  /// Call from `State.dispose()` before `super.dispose()`.
  void disposeAll() {
    if (_pending.isEmpty) return;
    final toDispose = _pending.toList(growable: false);
    _pending.clear();
    for (final notifier in toDispose) {
      notifier.dispose();
    }
  }

  /// Number of controllers currently awaiting deferred disposal.
  @visibleForTesting
  int get pendingCount => _pending.length;
}
