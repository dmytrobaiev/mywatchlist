import 'dart:async';

import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';

/// Coordinates optimistic, rapid `+1` / `-1` progress taps so users can tap
/// multiple times per second with zero loading state on the button.
///
/// Each tap updates the UI immediately and resets a short per-entry debounce
/// timer; when the timer fires, a single coalesced delta is sent to the
/// tracker API. If additional taps arrive while a request is in flight, a
/// follow-up commit automatically runs once the first finishes. On failure,
/// the entry rolls back to its last server-confirmed state and notifies
/// [onError].
class RapidStepController {
  final Future<ListEntryView> Function(ListEntryView confirmed, int delta) onCommit;
  final void Function(ListEntryView optimistic, {required ListEntryView old}) onOptimistic;
  final void Function(ListEntryView saved, {required ListEntryView old}) onCommitted;
  final void Function(ListEntryView reverted, {required ListEntryView from}) onRollback;
  final void Function(Object error) onError;
  final Duration debounce;
  final bool autoCompleteOnTotal;

  final Map<int, _PendingStep> _pending = {};
  bool _disposed = false;

  RapidStepController({
    required this.onCommit,
    required this.onOptimistic,
    required this.onCommitted,
    required this.onRollback,
    required this.onError,
    this.debounce = Duration.zero,
    this.autoCompleteOnTotal = true,
  });

  /// Applies an immediate optimistic step of [delta] on [current] and
  /// schedules a coalesced remote commit.
  void step(ListEntryView current, int delta) {
    if (_disposed || delta == 0) return;
    final state = _pending.putIfAbsent(
      current.id,
      () => _PendingStep(confirmed: current, optimistic: current),
    );
    final base = state.optimistic;
    final rawTarget = base.progress + delta;
    final nextProgress = base.total > 0
        ? rawTarget.clamp(0, base.total)
        : (rawTarget < 0 ? 0 : rawTarget);
    if (nextProgress == base.progress) return;

    var nextStatus = base.status;
    var nextRepeating = base.repeating;
    var nextTimesRewatched = base.timesRewatched;
    if (autoCompleteOnTotal && base.total > 0 && nextProgress >= base.total) {
      if (base.repeating) {
        nextRepeating = false;
        nextTimesRewatched = base.timesRewatched + 1;
      } else {
        nextStatus = ListEntryStatus.completed;
      }
    } else if (nextStatus == null || nextStatus == ListEntryStatus.planned) {
      nextStatus = ListEntryStatus.current;
    }

    final next = base.copyWith(
      progress: nextProgress,
      status: nextStatus,
      repeating: nextRepeating,
      timesRewatched: nextTimesRewatched,
      updatedAt: DateTime.now().toUtc(),
    );
    state.optimistic = next;
    state.version++;
    onOptimistic(next, old: base);

    state.timer?.cancel();
    if (debounce == Duration.zero) {
      unawaited(_flush(current.id));
    } else {
      state.timer = Timer(debounce, () => unawaited(_flush(current.id)));
    }
  }

  /// Drops any pending optimistic state for [id] (e.g. after the user edits
  /// or deletes the entry through the full editor sheet).
  void clearEntry(int id) {
    final removed = _pending.remove(id);
    removed?.timer?.cancel();
  }

  Future<void> _flush(int id) async {
    if (_disposed) return;
    final state = _pending[id];
    if (state == null || state.inFlight) return;
    final delta = state.optimistic.progress - state.confirmed.progress;
    if (delta == 0) {
      _pending.remove(id);
      return;
    }

    state.inFlight = true;
    final sentVersion = state.version;
    final confirmedBefore = state.confirmed;
    final optimisticAtSend = state.optimistic;

    try {
      final saved = await onCommit(confirmedBefore, delta);
      if (_disposed) return;
      final latest = _pending[id];
      if (latest != state) return; // Cleared externally while in flight.

      state.confirmed = saved;
      state.inFlight = false;

      if (state.version != sentVersion && state.optimistic.progress != saved.progress) {
        // Additional taps arrived while the request was in flight.
        state.timer?.cancel();
        unawaited(_flush(id));
      } else {
        _pending.remove(id);
        onCommitted(saved, old: confirmedBefore);
      }
    } catch (error) {
      if (_disposed) return;
      final latest = _pending[id];
      if (latest != state) return;

      state.inFlight = false;
      if (state.version != sentVersion) {
        // Newer taps arrived after this failed attempt; retry with latest delta.
        state.timer?.cancel();
        state.timer = Timer(debounce, () => unawaited(_flush(id)));
      } else {
        _pending.remove(id);
        onRollback(confirmedBefore, from: optimisticAtSend);
        onError(error);
      }
    }
  }

  void dispose() {
    _disposed = true;
    for (final state in _pending.values) {
      state.timer?.cancel();
    }
    _pending.clear();
  }
}

class _PendingStep {
  ListEntryView confirmed;
  ListEntryView optimistic;
  Timer? timer;
  bool inFlight = false;
  int version = 0;

  _PendingStep({required this.confirmed, required this.optimistic});
}
