import 'package:flutter/foundation.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_calendar_source.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// [utc] in the time zone setting (local, JST or UTC).
DateTime kitsuInZone(DateTime utc, TimezonePref zone) => switch (zone) {
      TimezonePref.utc => utc.toUtc(),
      TimezonePref.jst => utc.toUtc().add(const Duration(hours: 9)),
      TimezonePref.local => utc.toLocal(),
    };

/// The calendar date of [utc] in [zone].
DateTime kitsuZoneDay(DateTime utc, TimezonePref zone) {
  final t = kitsuInZone(utc, zone);
  return DateTime(t.year, t.month, t.day);
}

/// The calendar date of an episode: the day in [zone] for a time, Kitsu's own day for a date
/// without a time (it would move a day in a zone west of UTC otherwise).
DateTime kitsuEpisodeDay(KitsuCalendarEpisode e, TimezonePref zone) {
  if (e.exact) return kitsuZoneDay(e.at, zone);
  final u = e.at.toUtc();
  return DateTime(u.year, u.month, u.day);
}

/// The episodes of one title at the same time (a batch released at once), one row.
@immutable
class KitsuAiringGroup {
  final List<KitsuCalendarEpisode> items;

  const KitsuAiringGroup(this.items);

  KitsuCalendarEpisode get first => items.first;
  KitsuCalendarEpisode get last => items.last;
  KitsuCalendarEntry? get entry => first.entry;
  DateTime get at => first.at;
  bool get exact => first.exact;
  int get length => items.length;
  bool get premiere => items.any((a) => a.premiere);
  bool get finale => items.any((a) => a.finale);

  /// "Ep. 5", "Ep. 5 - 8", with the total when Kitsu knows it: "Ep. 5 / 12"; "Next episode"
  /// when Kitsu gives the date without the number.
  String get episodeLabel {
    final a = first.episode;
    final b = last.episode;
    if (a == null || b == null) return S.current.Kso_Next_Episode;
    final range = b != a ? S.current.Kcl_Episode_Range(a, b) : S.current.Kcl_Episode_Short(a);
    final total = first.media.episodes;
    return total > 0 ? S.current.Kcl_Episode_Of_Total(range, total) : range;
  }

  /// Episodes left before this one on the viewer's entry (episode minus progress).
  int? get behind {
    final e = entry;
    final ep = last.episode;
    if (e == null || ep == null) return null;
    final left = ep - e.progress;
    return left > 0 ? left : null;
  }
}

/// [episodes] (by date) with the episodes of one title at the same time merged.
List<KitsuAiringGroup> kitsuGroupAirings(List<KitsuCalendarEpisode> episodes) {
  final groups = <String, List<KitsuCalendarEpisode>>{};
  for (final a in episodes) {
    (groups['${a.media.id}@${a.at.millisecondsSinceEpoch}'] ??= []).add(a);
  }
  return [
    for (final g in groups.values) KitsuAiringGroup(g..sort((x, y) => (x.episode ?? 0).compareTo(y.episode ?? 0))),
  ];
}

/// [episodes] by calendar day in [zone], each day's titles by time; [query] keeps the titles
/// holding it (any case); [mine] keeps the followed titles.
Map<DateTime, List<KitsuAiringGroup>> kitsuAiringsByDay(
  List<KitsuCalendarEpisode> episodes, {
  required TimezonePref zone,
  String query = '',
  bool mine = false,
}) {
  final q = query.trim().toLowerCase();
  final sorted = [
    for (final e in episodes)
      if (!mine || (e.entry?.followed ?? false))
        if (q.isEmpty || e.media.title.toLowerCase().contains(q)) e,
  ]..sort((a, b) => a.at.compareTo(b.at));
  final byDay = <DateTime, List<KitsuCalendarEpisode>>{};
  for (final e in sorted) {
    (byDay[kitsuEpisodeDay(e, zone)] ??= []).add(e);
  }
  return {for (final e in byDay.entries) e.key: kitsuGroupAirings(e.value)};
}

enum KitsuCountdownUnit { minutes, hours, days }

/// The wait from [now] to [at] in its largest whole unit (at least one minute); null once
/// [at] is past.
(int, KitsuCountdownUnit)? kitsuCountdown(DateTime at, DateTime now) {
  final wait = at.toUtc().difference(now.toUtc());
  if (wait.isNegative) return null;
  if (wait.inDays >= 1) return (wait.inDays, KitsuCountdownUnit.days);
  if (wait.inHours >= 1) return (wait.inHours, KitsuCountdownUnit.hours);
  return (wait.inMinutes < 1 ? 1 : wait.inMinutes, KitsuCountdownUnit.minutes);
}

String kitsuCountdownUnitLabel((int, KitsuCountdownUnit) c) => switch (c.$2) {
      KitsuCountdownUnit.days => S.current.Kit_Unit_Days(c.$1),
      KitsuCountdownUnit.hours => S.current.Kit_Unit_Hours(c.$1),
      KitsuCountdownUnit.minutes => S.current.Kit_Unit_Min,
    };

/// The first day of the week holding [day]; [firstWeekday] is 0 for Sunday, 1 for Monday…
DateTime kitsuWeekStart(DateTime day, int firstWeekday) {
  final back = (day.weekday % 7 - firstWeekday) % 7;
  return DateTime(day.year, day.month, day.day - back);
}

/// The days of the month grid of [month]: whole weeks from the one holding the 1st to the one
/// holding the last day.
List<DateTime> kitsuMonthGrid(DateTime month, int firstWeekday) {
  final start = kitsuWeekStart(DateTime(month.year, month.month), firstWeekday);
  final last = DateTime(month.year, month.month + 1, 0);
  final days = <DateTime>[];
  for (var d = start; !d.isAfter(last) || days.length % 7 != 0; d = DateTime(d.year, d.month, d.day + 1)) {
    days.add(d);
  }
  return days;
}

/// The calendar's layout, kept across runs (`kitsu_calendar_layout`): the month as a grid of
/// dots or of daily posters, or the week strip.
enum KitsuCalendarLayout { dots, posters, week }

class KitsuCalendarLayoutStore extends ValueNotifier<KitsuCalendarLayout> {
  KitsuCalendarLayoutStore._() : super(KitsuCalendarLayout.dots);

  static final KitsuCalendarLayoutStore instance = KitsuCalendarLayoutStore._();
  static const String _key = 'kitsu_calendar_layout';
  bool _loaded = false;

  /// The month layout to come back to from the week strip.
  KitsuCalendarLayout lastMonth = KitsuCalendarLayout.dots;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      final layout = KitsuCalendarLayout.values.where((l) => l.name == saved).firstOrNull;
      if (layout != null) {
        if (layout != KitsuCalendarLayout.week) lastMonth = layout;
        value = layout;
      }
    } catch (_) {
      // nothing saved: the month with dots
    }
  }

  @visibleForTesting
  void reset([KitsuCalendarLayout layout = KitsuCalendarLayout.dots]) {
    _loaded = true;
    lastMonth = layout == KitsuCalendarLayout.week ? KitsuCalendarLayout.dots : layout;
    value = layout;
  }

  void pick(KitsuCalendarLayout layout) {
    if (layout != KitsuCalendarLayout.week) lastMonth = layout;
    if (layout == value) return;
    value = layout;
    SharedPreferences.getInstance().then((p) => p.setString(_key, layout.name)).ignore();
  }
}
