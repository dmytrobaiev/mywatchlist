import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/user/preferences/notification_preferences.dart';
import 'package:mywatchlist/widgets/calendar/airing_schedule.dart' show AiringEpisode;

import 'notification_models.dart';
import 'notification_payload.dart';

/// A single upcoming episode known directly from a tracker's own schedule (AniList
/// `nextAiringEpisode` / `airingSchedules`, Kitsu `nextRelease`, Simkl calendar v2).
@immutable
class DirectAiringEpisode {
  const DirectAiringEpisode({required this.episode, required this.airingAt});

  final int episode;
  final DateTime airingAt;
}

/// An airing anime from any connected tracker's Watching or Plan to watch list.
@immutable
class TrackerAiringCandidate {
  const TrackerAiringCandidate({
    required this.tracker,
    required this.trackerId,
    required this.title,
    required this.status,
    this.malId,
    this.imageUrl,
    this.numEpisodes,
    this.airingStatus,
    this.broadcastDay,
    this.broadcastTime,
    this.directEpisodes = const [],
  });

  /// The tracker that owns this entry (never [AccountType.none]).
  final AccountType tracker;

  /// The tracker's native positive anime id (MAL id, AniList id, Kitsu id, Simkl id).
  final int trackerId;

  /// Optional MyAnimeList id for cross-tracker deduplication and LiveChart fallback.
  final int? malId;
  final String title;

  /// Normalized status: `watching` or `plan_to_watch` (others are ignored).
  final String status;
  final String? imageUrl;
  final int? numEpisodes;
  final String? airingStatus;
  final String? broadcastDay;
  final String? broadcastTime;

  /// Exact upcoming episodes from the tracker's native schedule, when available.
  final List<DirectAiringEpisode> directEpisodes;
}

/// Pure rules that turn the user's lists and the airing schedule into notifications.
///
/// Source of airing times, in order: the tracker's native schedule ([DirectAiringEpisode]),
/// then the shared LiveChart schedule ([AiringEpisode] by MAL id), then the weekly MAL
/// broadcast slot when the anime is not in any schedule.
abstract final class NotificationPlanner {
  /// Weeks projected after the last scheduled episode (one episode per week). Kept short:
  /// an alarm stays in place even if the anime leaves the list, and the daily background
  /// refresh replaces the alarms long before then.
  static const int projectedWeeks = 1;

  /// Broadcast slots planned for an anime missing from the schedule (this week and the
  /// next). Never a repeating alarm: it would fire forever after the anime left the list.
  static const int broadcastWeeks = 2;

  /// Android keeps all pending alarms; stay far below any vendor limit.
  static const int maxNotifications = 200;

  static const int slotsPerAnime = 8;

  /// Stable non-overlapping alarm id ranges per tracker (never collides with testId == 1,
  /// MAL hub ids >= 0x3FFFFFF0, or PM ids >= 0x60000000).
  static int alarmIdFor(AccountType tracker, int trackerId, int slot) {
    final base = switch (tracker) {
      AccountType.myanimelist => 0,
      AccountType.anilist => 0x08000000,
      AccountType.kitsu => 0x10000000,
      AccountType.simkl => 0x18000000,
      AccountType.none => 0,
    };
    final local = (trackerId & 0x00FFFFFF) * slotsPerAnime + slot;
    final id = base + local;
    return id == 1 ? id + slotsPerAnime : id;
  }

  /// Legacy single-tracker planning entry point (kept for MAL callers & unit tests).
  static List<PlannedNotification> plan({
    required List<AiringCandidate> candidates,
    required List<AiringEpisode> schedule,
    required NotificationPreferences prefs,
    required NotificationTexts texts,
    required DateTime now,
    AccountType tracker = AccountType.myanimelist,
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
      final payload = tracker == AccountType.none
          ? animePayload(c.malId)
          : NotificationPayload.anime(tracker, c.malId).encode();

      final real = byId[c.malId];
      if (real != null && real.isNotEmpty) {
        final entries = _episodesOf(real, c.numEpisodes);
        for (var slot = 0; slot < entries.length && slot < slotsPerAnime; slot++) {
          final e = entries[slot];
          out.add(PlannedNotification(
            id: alarmIdFor(tracker, c.malId, slot),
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
        continue;
      }

      // Not in the schedule: repeat the weekly MAL broadcast slot, only for a series that is
      // on air (before the premiere the slot would fire weeks too early).
      if (c.airingStatus != 'currently_airing') continue;
      final next = nextBroadcast(c.broadcastDay, c.broadcastTime, at);
      if (next == null) continue;
      for (var week = 0; week < broadcastWeeks; week++) {
        out.add(PlannedNotification(
          id: alarmIdFor(tracker, c.malId, week),
          kind: kind,
          at: next.add(Duration(days: 7 * week)),
          title: texts.newEpisodeTitle(c.title),
          body: body,
          payload: payload,
          malId: c.malId,
          imageUrl: c.imageUrl,
        ));
      }
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out.length > maxNotifications ? out.sublist(0, maxNotifications) : out;
  }

  /// Plans airing reminders across all connected trackers whose airing switch is on,
  /// deduplicating the same anime across trackers (preferring [activeTracker] when present,
  /// otherwise MAL -> AniList -> Kitsu -> Simkl) and emitting tracker-tagged
  /// [NotificationPayload] strings.
  static List<PlannedNotification> planMultiTracker({
    required List<TrackerAiringCandidate> candidates,
    required List<AiringEpisode> schedule,
    required NotificationPreferences prefs,
    required NotificationTexts texts,
    required DateTime now,
    AccountType activeTracker = AccountType.none,
  }) {
    final at = now.toUtc();
    final byMalId = <int, List<AiringEpisode>>{};
    for (final e in schedule) {
      if (e.airingAt.isAfter(at)) (byMalId[e.malId] ??= []).add(e);
    }
    for (final list in byMalId.values) {
      list.sort((a, b) => a.airingAt.compareTo(b.airingAt));
    }

    int priorityOf(AccountType tracker) {
      if (tracker == activeTracker && activeTracker != AccountType.none) return 0;
      return switch (tracker) {
        AccountType.myanimelist => 1,
        AccountType.anilist => 2,
        AccountType.kitsu => 3,
        AccountType.simkl => 4,
        AccountType.none => 5,
      };
    }

    // Filter eligible candidates and sort by tracker priority so deduplication keeps the
    // preferred tracker's native entry and merges fallback schedule info from duplicates.
    final eligible = [
      for (final c in candidates)
        if (c.tracker != AccountType.none &&
            c.trackerId > 0 &&
            prefs.airingFor(c.tracker) &&
            c.airingStatus != 'finished_airing' &&
            ((c.status == 'watching' && prefs.watchingList) ||
                (c.status == 'plan_to_watch' && prefs.planToWatchList)))
          c,
    ]..sort((a, b) => priorityOf(a.tracker).compareTo(priorityOf(b.tracker)));

    final deduped = <String, TrackerAiringCandidate>{};
    for (final c in eligible) {
      final key = (c.malId != null && c.malId! > 0)
          ? 'mal:${c.malId}'
          : 'title:${_normalizeTitle(c.title)}';
      final existing = deduped[key];
      if (existing == null) {
        deduped[key] = c;
      } else {
        // Keep the higher-priority tracker's entry, enriching missing direct episodes or
        // cover/broadcast data from the secondary tracker if needed.
        final mergedDirect = existing.directEpisodes.isNotEmpty
            ? existing.directEpisodes
            : c.directEpisodes;
        final mergedMalId = existing.malId ?? c.malId;
        final mergedImage = (existing.imageUrl != null && existing.imageUrl!.isNotEmpty)
            ? existing.imageUrl
            : c.imageUrl;
        final mergedStatus = existing.status == 'watching' ? 'watching' : c.status;
        deduped[key] = TrackerAiringCandidate(
          tracker: existing.tracker,
          trackerId: existing.trackerId,
          malId: mergedMalId,
          title: existing.title,
          status: mergedStatus,
          imageUrl: mergedImage,
          numEpisodes: existing.numEpisodes ?? c.numEpisodes,
          airingStatus: existing.airingStatus ?? c.airingStatus,
          broadcastDay: existing.broadcastDay ?? c.broadcastDay,
          broadcastTime: existing.broadcastTime ?? c.broadcastTime,
          directEpisodes: mergedDirect,
        );
      }
    }

    final out = <PlannedNotification>[];
    for (final c in deduped.values) {
      final kind = c.status == 'watching'
          ? NotificationKind.watching
          : NotificationKind.planToWatch;
      final body = kind == NotificationKind.watching ? texts.watchingBody : texts.planToWatchBody;
      final payload = NotificationPayload.anime(c.tracker, c.trackerId).encode();
      final coverKey = c.malId ?? c.trackerId;

      final upcomingDirect = [
        for (final e in c.directEpisodes)
          if (e.airingAt.toUtc().isAfter(at))
            AiringEpisode(malId: coverKey, episode: e.episode, airingAt: e.airingAt.toUtc()),
      ]..sort((a, b) => a.airingAt.compareTo(b.airingAt));

      final real = upcomingDirect.isNotEmpty
          ? upcomingDirect
          : (c.malId != null ? byMalId[c.malId!] : null);

      if (real != null && real.isNotEmpty) {
        final entries = _episodesOf(real, c.numEpisodes);
        for (var slot = 0; slot < entries.length && slot < slotsPerAnime; slot++) {
          final e = entries[slot];
          out.add(PlannedNotification(
            id: alarmIdFor(c.tracker, c.trackerId, slot),
            kind: kind,
            at: e.$2,
            title: texts.episodeTitle(c.title, e.$1),
            body: body,
            payload: payload,
            malId: coverKey,
            episode: e.$1,
            imageUrl: c.imageUrl,
          ));
        }
        continue;
      }

      if (c.airingStatus != 'currently_airing') continue;
      final next = nextBroadcast(c.broadcastDay, c.broadcastTime, at);
      if (next == null) continue;
      for (var week = 0; week < broadcastWeeks; week++) {
        out.add(PlannedNotification(
          id: alarmIdFor(c.tracker, c.trackerId, week),
          kind: kind,
          at: next.add(Duration(days: 7 * week)),
          title: texts.newEpisodeTitle(c.title),
          body: body,
          payload: payload,
          malId: coverKey,
          imageUrl: c.imageUrl,
        ));
      }
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out.length > maxNotifications ? out.sublist(0, maxNotifications) : out;
  }

  static String _normalizeTitle(String title) =>
      title.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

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

  static const _days = {
    'monday': DateTime.monday,
    'tuesday': DateTime.tuesday,
    'wednesday': DateTime.wednesday,
    'thursday': DateTime.thursday,
    'friday': DateTime.friday,
    'saturday': DateTime.saturday,
    'sunday': DateTime.sunday,
  };

  /// The next UTC instant of a MAL broadcast slot (day name + `HH:mm`, Japan time, UTC+9),
  /// strictly after [now]; null when the slot is missing or malformed.
  static DateTime? nextBroadcast(String? day, String? time, DateTime now) {
    final weekday = _days[day?.trim().toLowerCase()];
    final parts = time?.split(':');
    if (weekday == null || parts == null || parts.length < 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null || hour < 0 || minute < 0 || hour > 23 || minute > 59) {
      return null;
    }

    const jst = Duration(hours: 9);
    final nowJst = now.toUtc().add(jst);
    var slot = DateTime.utc(nowJst.year, nowJst.month, nowJst.day, hour, minute);
    slot = slot.add(Duration(days: (weekday - slot.weekday) % 7));
    var result = slot.subtract(jst);
    while (!result.isAfter(now.toUtc())) {
      result = result.add(const Duration(days: 7));
    }
    return result;
  }
}
