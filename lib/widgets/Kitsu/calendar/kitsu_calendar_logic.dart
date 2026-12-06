import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart' show KitsuCalendarEntry;
import 'package:mywatchlist/user/preferences/content_preferences.dart' show TimezonePref;
import 'package:mywatchlist/widgets/calendar/calendar_logic.dart' show inTimezone;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus;

/// Library list filter for the Kitsu calendar.
enum KitsuCalendarFilter {
  /// Both Currently watching and Want to watch entries.
  all,

  /// Only Currently watching (`CURRENT`) entries.
  watching,

  /// Only Want to watch (`PLANNED`) entries.
  planned,
}

/// One day of the 7-day Kitsu calendar strip.
@immutable
class KitsuCalendarDay {
  /// Midnight of the day on the wall clock of the chosen time zone (stored with UTC fields).
  final DateTime date;

  /// Upcoming episodes airing on [date], sorted earliest first.
  final List<KitsuCalendarEntry> entries;

  const KitsuCalendarDay(this.date, this.entries);

  bool get isEmpty => entries.isEmpty;
  bool get isNotEmpty => entries.isNotEmpty;
}

/// Whether [entry] matches [filter].
bool matchesKitsuCalendarFilter(KitsuCalendarEntry entry, KitsuCalendarFilter filter) =>
    switch (filter) {
      KitsuCalendarFilter.all =>
        entry.status == ListEntryStatus.current || entry.status == ListEntryStatus.planned,
      KitsuCalendarFilter.watching => entry.status == ListEntryStatus.current,
      KitsuCalendarFilter.planned => entry.status == ListEntryStatus.planned,
    };

/// Groups [entries] into the 7 days starting at today in [timezone], keeping only entries that
/// match [filter] and have a `nextRelease` inside `[today, today + 6]`.
List<KitsuCalendarDay> buildKitsuWeek(
  List<KitsuCalendarEntry> entries, {
  required DateTime now,
  required TimezonePref timezone,
  KitsuCalendarFilter filter = KitsuCalendarFilter.all,
}) {
  final today = inTimezone(now, timezone);
  final start = DateTime.utc(today.year, today.month, today.day);
  final buckets = List.generate(7, (_) => <KitsuCalendarEntry>[]);

  for (final entry in entries) {
    final release = entry.nextRelease;
    if (release == null || !matchesKitsuCalendarFilter(entry, filter)) continue;
    final shown = inTimezone(release, timezone);
    final day = DateTime.utc(shown.year, shown.month, shown.day);
    final index = day.difference(start).inDays;
    if (index < 0 || index > 6) continue;
    buckets[index].add(entry);
  }

  return [
    for (var i = 0; i < 7; i++)
      KitsuCalendarDay(
        DateTime.utc(start.year, start.month, start.day + i),
        List.unmodifiable(
          buckets[i]
            ..sort((a, b) {
              final cmp = a.nextRelease!.compareTo(b.nextRelease!);
              return cmp != 0 ? cmp : a.title.toLowerCase().compareTo(b.title.toLowerCase());
            }),
        ),
      ),
  ];
}

/// Picks which day index to open on: [preferred] if it has items, else the first day with items
/// so the calendar never opens on an empty day when another day in the week has episodes.
int pickKitsuInitialDay(List<KitsuCalendarDay> days, {int preferred = 0}) {
  if (days.isEmpty) return 0;
  if (preferred >= 0 && preferred < days.length && days[preferred].isNotEmpty) {
    return preferred;
  }
  for (var i = 0; i < days.length; i++) {
    if (days[i].isNotEmpty) return i;
  }
  return preferred.clamp(0, days.length - 1);
}

/// Counts total items across all 7 days of [days].
int countKitsuWeekEntries(List<KitsuCalendarDay> days) =>
    days.fold(0, (sum, day) => sum + day.entries.length);

/// Formats [utc] as `HH:mm` on the wall clock of [timezone].
String kitsuCalendarClock(DateTime utc, TimezonePref timezone, {String? locale}) =>
    DateFormat.Hm(locale ?? Intl.getCurrentLocale()).format(inTimezone(utc, timezone));

/// Relative countdown until [airingAt] from [now], or "Aired" once passed.
String kitsuCalendarCountdown(DateTime airingAt, DateTime now) {
  final wait = airingAt.toUtc().difference(now.toUtc());
  if (wait.isNegative || wait == Duration.zero) return S.current.Kcal_Aired;
  if (wait.inDays > 0) {
    return S.current.Kcal_In_Days_Hours(wait.inDays, wait.inHours % 24);
  }
  if (wait.inHours > 0) {
    return S.current.Kcal_In_Hours_Minutes(wait.inHours, wait.inMinutes % 60);
  }
  return S.current.Kcal_In_Minutes(wait.inMinutes < 1 ? 1 : wait.inMinutes);
}
