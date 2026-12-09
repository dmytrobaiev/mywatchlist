import 'package:flutter/foundation.dart';
import 'package:mwl_commons/mwl_commons.dart' show LiveChartEpisode;
import 'package:mywatchlist/services/api/Anilist/anilist_airing_batch.dart';
import 'package:mywatchlist/services/api/mwl_api.dart';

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

/// Finds the next episode of an anime.
///
/// Uses batched AniList GraphQL (`idMal_in`) as the primary source and falls
/// back to the weekly schedule ([source]) when AniList has no entry or fails.
abstract final class NextEpisodes {
  static Future<List<LiveChartEpisode>>? _season;

  static Future<List<LiveChartEpisode>> _defaultSource() =>
      MwlApi.i.getLiveChartSchedule();

  /// The schedule source; tests replace it.
  @visibleForTesting
  static Future<List<LiveChartEpisode>> Function() source = _defaultSource;

  /// Batched AniList lookup; tests may replace or set to null to test fallback.
  @visibleForTesting
  static Future<AnilistNextEpisode?> Function(int malId)? anilistLookup =
      (malId) => AnilistAiringBatch.instance.forMalId(malId);

  /// The first episode of [malId] airing after [now], or null when it is not
  /// on the schedule, has nothing left to air, or the request failed (a
  /// failure is retried on the next call).
  static Future<NextEpisode?> forMalId(int malId, {DateTime? now}) async {
    final ref = now ?? DateTime.now();
    // When tests override [source], respect that seam directly unless
    // [anilistLookup] was explicitly customized.
    final useAnilist =
        anilistLookup != null && identical(source, _defaultSource);
    if (useAnilist) {
      try {
        final hit = await anilistLookup!(malId);
        if (hit != null && hit.airingAt.isAfter(ref)) {
          return NextEpisode(hit.episode, hit.airingAt);
        }
      } catch (_) {
        // Fall through to the weekly schedule source.
      }
    }
    try {
      final episodes = await (_season ??= source());
      return pick(episodes, malId, ref);
    } catch (_) {
      _season = null;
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

  @visibleForTesting
  static void reset() {
    _season = null;
    source = _defaultSource;
    anilistLookup = (malId) => AnilistAiringBatch.instance.forMalId(malId);
  }
}
