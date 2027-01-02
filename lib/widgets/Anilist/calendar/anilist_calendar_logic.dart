import 'package:flutter/foundation.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_source.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus;
import 'package:shared_preferences/shared_preferences.dart';

/// [utc] in the time zone setting (local, JST or UTC).
DateTime anilistInZone(DateTime utc, TimezonePref zone) => switch (zone) {
      TimezonePref.utc => utc.toUtc(),
      TimezonePref.jst => utc.toUtc().add(const Duration(hours: 9)),
      TimezonePref.local => utc.toLocal(),
    };

/// The UTC start of [day] (a calendar date, its time ignored) in [zone].
DateTime anilistDayStart(DateTime day, TimezonePref zone) => AnilistCalendarSource.dayStart(day, zone);

/// The calendar date of [utc] in [zone].
DateTime anilistZoneDay(DateTime utc, TimezonePref zone) {
  final t = anilistInZone(utc, zone);
  return DateTime(t.year, t.month, t.day);
}

/// The list status of an AniList `MediaListStatus` value (`REPEATING` counts as watching).
ListEntryStatus? anilistListStatus(String? status) => switch (status) {
      'CURRENT' || 'REPEATING' => ListEntryStatus.current,
      'PLANNING' => ListEntryStatus.planned,
      'COMPLETED' => ListEntryStatus.completed,
      'PAUSED' => ListEntryStatus.onHold,
      'DROPPED' => ListEntryStatus.dropped,
      _ => null,
    };

/// The episodes of one title airing at the same minute (a batch released at once), one row.
@immutable
class AnilistAiringGroup {
  final List<AnilistCalendarEpisode> items;

  const AnilistAiringGroup(this.items);

  AnilistCalendarEpisode get first => items.first;
  AnilistCalendarEpisode get last => items.last;
  AnilistCalendarEntry? get entry => first.entry;
  DateTime get at => first.at;
  int get length => items.length;
  bool get premiere => items.any((a) => a.premiere);
  bool get finale => items.any((a) => a.finale);

  /// "Ep. 5", "Ep. 5 - 8", with the total when AniList knows it: "Ep. 5 / 12".
  String get episodeLabel {
    final a = first.episode;
    final b = last.episode;
    final head = S.current.Sk_Episode_Short(a);
    final range = b != a ? '$head - $b' : head;
    final total = first.media.episodes;
    return total != null && total > 0 ? '$range / $total' : range;
  }

  /// Episodes left before this one on the viewer's entry (episode minus progress).
  int? get behind {
    final e = entry;
    if (e == null) return null;
    final left = last.episode - e.progress;
    return left > 0 ? left : null;
  }
}

/// [episodes] (by air time) with the episodes of one title at the same minute merged.
List<AnilistAiringGroup> anilistGroupAirings(List<AnilistCalendarEpisode> episodes) {
  final groups = <String, List<AnilistCalendarEpisode>>{};
  for (final a in episodes) {
    (groups['${a.media.id}@${a.at.millisecondsSinceEpoch}'] ??= []).add(a);
  }
  return [
    for (final g in groups.values) AnilistAiringGroup(g..sort((x, y) => x.episode.compareTo(y.episode))),
  ];
}

/// [episodes] by calendar day in [zone], each day's titles by air time; [query] keeps the
/// titles holding it (any case); [mine] keeps the followed titles.
Map<DateTime, List<AnilistAiringGroup>> anilistAiringsByDay(
  List<AnilistCalendarEpisode> episodes, {
  required TimezonePref zone,
  String query = '',
  bool mine = false,
}) {
  final q = query.trim().toLowerCase();
  final sorted = [
    for (final e in episodes)
      if (!mine || (e.entry?.followed ?? false))
        if (q.isEmpty || e.media.title.toLowerCase().contains(q) || (e.media.altTitle?.toLowerCase().contains(q) ?? false))
          e,
  ]..sort((a, b) => a.at.compareTo(b.at));
  final byDay = <DateTime, List<AnilistCalendarEpisode>>{};
  for (final e in sorted) {
    (byDay[anilistZoneDay(e.at, zone)] ??= []).add(e);
  }
  return {for (final e in byDay.entries) e.key: anilistGroupAirings(e.value)};
}

enum AnilistCountdownUnit { minutes, hours, days }

/// The wait from [now] to [at] in its largest whole unit (at least one minute); null once
/// [at] is past.
(int, AnilistCountdownUnit)? anilistCountdown(DateTime at, DateTime now) {
  final wait = at.toUtc().difference(now.toUtc());
  if (wait.isNegative) return null;
  if (wait.inDays >= 1) return (wait.inDays, AnilistCountdownUnit.days);
  if (wait.inHours >= 1) return (wait.inHours, AnilistCountdownUnit.hours);
  return (wait.inMinutes < 1 ? 1 : wait.inMinutes, AnilistCountdownUnit.minutes);
}

String anilistCountdownUnitLabel((int, AnilistCountdownUnit) c) => switch (c.$2) {
      AnilistCountdownUnit.days => S.current.Skca_Unit_Days(c.$1),
      AnilistCountdownUnit.hours => S.current.Skca_Unit_Hours(c.$1),
      AnilistCountdownUnit.minutes => S.current.Skca_Unit_Min,
    };

/// The first day of the week holding [day]; [firstWeekday] is 0 for Sunday, 1 for Monday…
DateTime anilistWeekStart(DateTime day, int firstWeekday) {
  final back = (day.weekday % 7 - firstWeekday) % 7;
  return DateTime(day.year, day.month, day.day - back);
}

/// The days of the month grid of [month]: whole weeks from the one holding the 1st to the
/// one holding the last day.
List<DateTime> anilistMonthGrid(DateTime month, int firstWeekday) {
  final start = anilistWeekStart(DateTime(month.year, month.month), firstWeekday);
  final last = DateTime(month.year, month.month + 1, 0);
  final days = <DateTime>[];
  for (var d = start; !d.isAfter(last) || days.length % 7 != 0; d = DateTime(d.year, d.month, d.day + 1)) {
    days.add(d);
  }
  return days;
}

/// The calendar's layout, kept across runs (`anilist_calendar_layout`): the month as a grid
/// of dots or of daily posters, or the week strip.
enum AnilistCalendarLayout { dots, posters, week }

class AnilistCalendarLayoutStore extends ValueNotifier<AnilistCalendarLayout> {
  AnilistCalendarLayoutStore._() : super(AnilistCalendarLayout.dots);

  static final AnilistCalendarLayoutStore instance = AnilistCalendarLayoutStore._();
  static const String _key = 'anilist_calendar_layout';
  bool _loaded = false;

  /// The month layout to come back to from the week strip.
  AnilistCalendarLayout lastMonth = AnilistCalendarLayout.dots;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      final layout = AnilistCalendarLayout.values.where((l) => l.name == saved).firstOrNull;
      if (layout != null) {
        if (layout != AnilistCalendarLayout.week) lastMonth = layout;
        value = layout;
      }
    } catch (_) {
      // nothing saved: the month with dots
    }
  }

  @visibleForTesting
  void reset([AnilistCalendarLayout layout = AnilistCalendarLayout.dots]) {
    _loaded = true;
    lastMonth = layout == AnilistCalendarLayout.week ? AnilistCalendarLayout.dots : layout;
    value = layout;
  }

  void pick(AnilistCalendarLayout layout) {
    if (layout != AnilistCalendarLayout.week) lastMonth = layout;
    if (layout == value) return;
    value = layout;
    SharedPreferences.getInstance().then((p) => p.setString(_key, layout.name)).ignore();
  }
}
