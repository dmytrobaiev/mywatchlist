import 'package:flutter/foundation.dart';
import 'package:mwl_commons/mwl_commons.dart' show LiveChartEpisode;
import 'package:mywatchlist/ui/features/calendar/widgets/airing_schedule.dart';

/// The next episode of an airing anime: its number and air time (UTC).
@immutable
class NextEpisode {
  final int episode;
  final DateTime airingAt;

  const NextEpisode(this.episode, this.airingAt);

  @override
  bool operator ==(Object other) =>
      other is NextEpisode && other.episode == episode && other.airingAt == airingAt;

  @override
  int get hashCode => Object.hash(episode, airingAt);
}

/// Finds the next episode of an anime in the LiveChart schedule of the
/// current season, read from [AiringSchedule] (one request shared with the
/// calendar, the cards and the related links), falling back to AniList's
/// per-title schedule via [AiringSchedule.cover] when the season list misses
/// the anime (e.g. long-running series).
abstract final class NextEpisodes {
  static Future<List<LiveChartEpisode>> _defaultSource() =>
      AiringSchedule.instance.season();

  /// The schedule source; tests replace it.
  @visibleForTesting
  static Future<List<LiveChartEpisode>> Function() source = _defaultSource;

  /// The first episode of [malId] airing after [now], or null when it is not
  /// on the schedule, has nothing left to air, or the request failed (a
  /// failure is retried on the next call).
  static Future<NextEpisode?> forMalId(int malId, {DateTime? now}) async {
    final effectiveNow = now ?? DateTime.now();
    try {
      final hit = pick(await source(), malId, effectiveNow);
      if (hit != null) return hit;
    } catch (_) {
      if (!identical(source, _defaultSource)) return null;
    }
    if (!identical(source, _defaultSource)) return null;
    try {
      await AiringSchedule.instance.cover([malId], now: effectiveNow);
      final ep = AiringSchedule.instance.nextEpisode(malId, now: effectiveNow);
      return ep == null ? null : NextEpisode(ep.episode, ep.airingAt);
    } catch (_) {
      return null;
    }
  }

  /// Earliest episode of [malId] that airs after [now].
  @visibleForTesting
  static NextEpisode? pick(List<LiveChartEpisode> episodes, int malId, DateTime now) {
    NextEpisode? best;
    for (final e in episodes) {
      if (e.malId != malId || e.timestamp <= 0) continue;
      final at = e.airingAt;
      if (!at.isAfter(now)) continue;
      if (best == null || at.isBefore(best.airingAt)) best = NextEpisode(e.episode, at);
    }
    return best;
  }

  /// Puts the real source back (tests).
  @visibleForTesting
  static void reset() => source = _defaultSource;
}
