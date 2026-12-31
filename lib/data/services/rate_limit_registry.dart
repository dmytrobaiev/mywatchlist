import 'package:flutter/foundation.dart';

/// Immutable rate-limit telemetry snapshot for one API source.
@immutable
class RateLimitSnapshot {
  final String source;
  final int? limit;
  final int? remaining;
  final DateTime? pausedUntil;
  final int total429s;
  final DateTime updatedAt;

  const RateLimitSnapshot({
    required this.source,
    this.limit,
    this.remaining,
    this.pausedUntil,
    this.total429s = 0,
    required this.updatedAt,
  });

  bool isPausedAt(DateTime now) =>
      pausedUntil != null && now.isBefore(pausedUntil!);

  Duration? remainingPauseAt(DateTime now) {
    final until = pausedUntil;
    if (until == null || !now.isBefore(until)) return null;
    return until.difference(now);
  }
}

/// Central local-only registry of API rate-limit budgets and 429 cooldowns
/// across all tracker and catalogue clients (AniList, MAL, Kitsu, Simkl,
/// Tenrai, Jikan), surfaced in `DiagnosticsScreen`.
class RateLimitRegistry extends ChangeNotifier {
  RateLimitRegistry({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static RateLimitRegistry instance = RateLimitRegistry();

  final DateTime Function() _clock;
  final Map<String, RateLimitSnapshot> _snapshots = <String, RateLimitSnapshot>{};

  Map<String, RateLimitSnapshot> get snapshots => Map.unmodifiable(_snapshots);

  RateLimitSnapshot? snapshotOf(String source) => _snapshots[source];

  void record({
    required String source,
    int? limit,
    int? remaining,
    DateTime? pausedUntil,
    bool hit429 = false,
  }) {
    final now = _clock();
    final prev = _snapshots[source];
    final next429s = (prev?.total429s ?? 0) + (hit429 ? 1 : 0);
    final effectivePaused = pausedUntil ??
        (prev != null && prev.isPausedAt(now) ? prev.pausedUntil : null);
    _snapshots[source] = RateLimitSnapshot(
      source: source,
      limit: limit ?? prev?.limit,
      remaining: remaining ?? prev?.remaining,
      pausedUntil: effectivePaused,
      total429s: next429s,
      updatedAt: now,
    );
    notifyListeners();
  }

  @visibleForTesting
  void reset() {
    _snapshots.clear();
    notifyListeners();
  }
}
