import 'package:mywatchlist/data/services/user/preferences/notification_preferences.dart';
import 'package:mywatchlist/ui/features/calendar/widgets/airing_schedule.dart' show AiringEpisode;

import 'package:mywatchlist/data/services/notifications/notification_models.dart';

/// Pure rules that turn the user's lists and the airing schedule into notifications.
///
/// Source of airing times: real schedules only ([AiringEpisode] from `AiringSchedule`:
/// LiveChart's season, then AniList's next episode for titles LiveChart does not list).
/// A title with no known next episode gets no notification: MAL's weekly broadcast slot
/// is never used, a series on hiatus stays "currently airing" there with its slot.
abstract final class NotificationPlanner {
  /// Weeks projected after the last scheduled episode (one episode per week). Kept short:
  /// an alarm stays in place even if the anime leaves the list, and the daily background
  /// refresh replaces the alarms long before then.
  static const int projectedWeeks = 1;

  /// Android keeps all pending alarms; stay far below any vendor limit.
  static const int maxNotifications = 200;

  static const int slotsPerAnime = 8;

  static List<PlannedNotification> plan({
    required List<AiringCandidate> candidates,
    required List<AiringEpisode> schedule,
    required NotificationPreferences prefs,
    required NotificationTexts texts,
    required DateTime now,
  }) {
    final at = now.toUtc();
    final byId = <int, List<AiringEpisode>>{};
    for (final e in schedule) {
      if (e.airingAt.isAfter(at)) (byId[e.malId] ??= []).add(e);
    }
    for (final list in byId.values) {
      list.sort((a, b) => a.airingAt.compareTo(b.airingAt));
    }

    final out = <PlannedNotification>[];
    for (final c in candidates) {
      final kind = switch (c.status) {
        'watching' when prefs.watchingList => NotificationKind.watching,
        'plan_to_watch' when prefs.planToWatchList => NotificationKind.planToWatch,
        _ => null,
      };
      if (kind == null || c.airingStatus == 'finished_airing') continue;
      final body = kind == NotificationKind.watching ? texts.watchingBody : texts.planToWatchBody;
      final payload = animePayload(c.malId);

      final real = byId[c.malId];
      if (real != null && real.isNotEmpty) {
        final entries = _episodesOf(real, c.numEpisodes);
        for (var slot = 0; slot < entries.length && slot < slotsPerAnime; slot++) {
          final e = entries[slot];
          out.add(PlannedNotification(
            id: c.malId * slotsPerAnime + slot,
            kind: kind,
            at: e.$2,
            title: texts.episodeTitle(c.title, e.$1),
            body: body,
            payload: payload,
            malId: c.malId,
            episode: e.$1,
            imageUrl: c.imageUrl,
          ));
        }
      }
      // No real next episode (finished, on hiatus, unknown to both sources): nothing is
      // guessed from MAL's weekly slot, which kept announcing paused series every week.
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out.length > maxNotifications ? out.sublist(0, maxNotifications) : out;
  }

  /// The scheduled episodes plus [projectedWeeks] weekly projections, capped by [total].
  static List<(int, DateTime)> _episodesOf(List<AiringEpisode> real, int? total) {
    final cap = total != null && total > 0 ? total : null;
    final list = <(int, DateTime)>[];
    for (final e in real) {
      if (cap != null && e.episode > cap) continue;
      list.add((e.episode, e.airingAt));
    }
    if (list.isEmpty) return list;
    var last = list.last;
    for (var i = 0; i < projectedWeeks; i++) {
      final next = (last.$1 + 1, last.$2.add(const Duration(days: 7)));
      if (cap != null && next.$1 > cap) break;
      list.add(next);
      last = next;
    }
    return list;
  }
}
