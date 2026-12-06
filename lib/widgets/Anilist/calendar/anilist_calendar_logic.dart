import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/user/preferences/content_preferences.dart';
import 'package:mywatchlist/widgets/calendar/calendar_logic.dart' show inTimezone, jstOffset;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// One scheduled AniList episode paired with the signed-in user's list entry (when present).
@immutable
class AnilistCalendarItem {
  const AnilistCalendarItem({
    required this.airing,
    this.listEntry,
  });

  final AnilistAiring airing;
  final ListEntryView? listEntry;

  AnilistMedia get media => airing.media;
  int get episode => airing.episode;
  DateTime get at => airing.at;
  ListEntryStatus? get status => listEntry?.status;
  bool get isRepeating => listEntry?.repeating ?? false;
  bool get isOnList => status != null;
  bool get isMyListMatch => isMyListCalendarEntry(listEntry);

  /// Episode 1 of the series.
  bool get isPremiere => episode == 1;

  /// The final scheduled episode when the total episode count is known and greater than 1.
  bool get isFinale =>
      media.episodes != null && media.episodes! > 1 && episode == media.episodes;

  /// AniList `MediaListStatus` code for [AnilistLabels.listStatus], or null when not on list.
  String? get anilistStatusCode {
    final s = status;
    if (s == null) return null;
    if (s == ListEntryStatus.current && isRepeating) return 'REPEATING';
    return switch (s) {
      ListEntryStatus.current => 'CURRENT',
      ListEntryStatus.completed => 'COMPLETED',
      ListEntryStatus.onHold => 'PAUSED',
      ListEntryStatus.dropped => 'DROPPED',
      ListEntryStatus.planned => 'PLANNING',
    };
  }
}

/// One day of the 7-day AniList airing schedule.
@immutable
class AnilistCalendarDay {
  const AnilistCalendarDay({
    required this.date,
    required this.isToday,
    required this.items,
  });

  /// Midnight marker (UTC `DateTime` whose year/month/day are the wall-clock date in the active
  /// timezone, matching [inTimezone]).
  final DateTime date;
  final bool isToday;
  final List<AnilistCalendarItem> items;

  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;
}

/// UTC query bounds and starting wall-clock day for the 7-day schedule in a timezone.
@immutable
class AnilistCalendarWindow {
  const AnilistCalendarWindow({
    required this.fromUtc,
    required this.toUtc,
    required this.startDay,
  });

  /// Strict lower bound (`airingAt_greater`): 1 second before midnight of [startDay] so exact
  /// midnight airings are included.
  final DateTime fromUtc;

  /// Strict upper bound (`airingAt_lesser`): midnight 7 days after [startDay].
  final DateTime toUtc;

  /// Midnight marker for today in the active timezone (UTC fields).
  final DateTime startDay;
}

/// Whether [entry] belongs to the user's Watching (including Rewatching) or Planning list.
bool isMyListCalendarEntry(ListEntryView? entry) {
  final s = entry?.status;
  return s == ListEntryStatus.current || s == ListEntryStatus.planned;
}

/// Computes the UTC query bounds and wall-clock starting day for 7 calendar days starting at
/// [now] in [timezone].
AnilistCalendarWindow anilistCalendarWindow(DateTime now, TimezonePref timezone) {
  final zoned = inTimezone(now, timezone);
  final startDay = DateTime.utc(zoned.year, zoned.month, zoned.day);
  final (DateTime windowStartUtc, DateTime windowEndUtc) = switch (timezone) {
    TimezonePref.utc => (
        startDay,
        DateTime.utc(startDay.year, startDay.month, startDay.day + 7),
      ),
    TimezonePref.jst => (
        startDay.subtract(jstOffset),
        DateTime.utc(startDay.year, startDay.month, startDay.day + 7).subtract(jstOffset),
      ),
    TimezonePref.local => () {
        final localNow = now.toLocal();
        return (
          DateTime(localNow.year, localNow.month, localNow.day).toUtc(),
          DateTime(localNow.year, localNow.month, localNow.day + 7).toUtc(),
        );
      }(),
  };
  return AnilistCalendarWindow(
    fromUtc: windowStartUtc.subtract(const Duration(seconds: 1)),
    toUtc: windowEndUtc,
    startDay: startDay,
  );
}

/// Whether any episode in [airings] within the 7-day window matches a Watching or Planning entry
/// in [listByMediaId].
bool hasAnilistMyListMatches(
  List<AnilistAiring> airings,
  Map<int, ListEntryView> listByMediaId, {
  required DateTime now,
  required TimezonePref timezone,
}) {
  if (listByMediaId.isEmpty) return false;
  final start = anilistCalendarWindow(now, timezone).startDay;
  for (final a in airings) {
    if (!isMyListCalendarEntry(listByMediaId[a.media.id])) continue;
    final zoned = inTimezone(a.at, timezone);
    final day = DateTime.utc(zoned.year, zoned.month, zoned.day);
    final idx = day.difference(start).inDays;
    if (idx >= 0 && idx < 7) return true;
  }
  return false;
}

/// Groups [airings] into the 7 calendar days starting at [now] in [timezone], joining each item
/// with [listByMediaId] (keyed by AniList media id). When [onlyMyList] is true, only Watching
/// (including Rewatching) and Planning entries are kept. Each day is sorted earliest first.
List<AnilistCalendarDay> buildAnilistCalendarDays(
  List<AnilistAiring> airings, {
  required DateTime now,
  required TimezonePref timezone,
  Map<int, ListEntryView> listByMediaId = const {},
  bool onlyMyList = false,
}) {
  final start = anilistCalendarWindow(now, timezone).startDay;
  final buckets = List<List<AnilistCalendarItem>>.generate(7, (_) => <AnilistCalendarItem>[]);
  for (final airing in airings) {
    final entry = listByMediaId[airing.media.id];
    if (onlyMyList && !isMyListCalendarEntry(entry)) continue;
    final zoned = inTimezone(airing.at, timezone);
    final day = DateTime.utc(zoned.year, zoned.month, zoned.day);
    final index = day.difference(start).inDays;
    if (index < 0 || index >= 7) continue;
    buckets[index].add(AnilistCalendarItem(airing: airing, listEntry: entry));
  }
  for (final bucket in buckets) {
    bucket.sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      if (byTime != 0) return byTime;
      final byId = a.media.id.compareTo(b.media.id);
      return byId != 0 ? byId : a.episode.compareTo(b.episode);
    });
  }
  return [
    for (var i = 0; i < 7; i++)
      AnilistCalendarDay(
        date: DateTime.utc(start.year, start.month, start.day + i),
        isToday: i == 0,
        items: List<AnilistCalendarItem>.unmodifiable(buckets[i]),
      ),
  ];
}

/// Selects today (`0`) if it has entries, otherwise the first non-empty day, or `0` if every day
/// is empty. Guarantees the schedule never opens on an empty day when any day has entries.
int pickInitialAnilistCalendarDay(List<AnilistCalendarDay> days) {
  if (days.isEmpty || days.first.isNotEmpty) return 0;
  for (var i = 1; i < days.length; i++) {
    if (days[i].isNotEmpty) return i;
  }
  return 0;
}

/// Formats [utc] as `HH:mm` in [timezone].
String formatAnilistAirTime(DateTime utc, TimezonePref timezone) =>
    DateFormat('HH:mm').format(inTimezone(utc, timezone));

/// Formats the relative time from [now] until [airingAt], or `Aired` once passed.
String formatAnilistCountdown(DateTime airingAt, DateTime now) {
  final delta = airingAt.toUtc().difference(now.toUtc());
  final s = S.current;
  if (delta.isNegative || delta == Duration.zero) return s.Alc_Aired;
  if (delta.inDays > 0) {
    return s.Alc_In_Days_Hours(delta.inDays, delta.inHours.remainder(24));
  }
  if (delta.inHours > 0) {
    return s.Alc_In_Hours_Minutes(delta.inHours, delta.inMinutes.remainder(60));
  }
  final minutes = delta.inMinutes < 1 ? 1 : delta.inMinutes;
  return s.Alc_In_Minutes(minutes);
}
