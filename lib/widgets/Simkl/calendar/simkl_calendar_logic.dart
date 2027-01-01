import 'package:flutter/foundation.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The episodes of one title dropped at the same minute (a season released at once), shown as
/// one row the way Simkl's app does ("S10E01 - E10", "10 eps").
@immutable
class SimklAiringGroup {
  final List<SimklAiring> items;

  const SimklAiringGroup(this.items);

  SimklAiring get first => items.first;
  SimklAiring get last => items.last;
  SimklMedia get media => first.media;
  ListEntryView? get entry => first.entry;
  DateTime? get airDate => media.airDate;
  int get length => items.length;
  bool get premiere => items.any((a) => a.premiere);
  bool get finale => items.any((a) => a.finale);

  /// "S02E05", "S10E01 - E10", "Ep. 5", "Ep. 5 - 8"; null for a movie.
  String? get episodeLabel {
    final a = first.media.episode;
    if (a == null) return null;
    final b = last.media.episode;
    final season = media.season;
    String pad(int n) => n.toString().padLeft(2, '0');
    if (season != null) {
      final head = 'S${pad(season)}E${pad(a)}';
      return b != null && b != a ? '$head - E${pad(b)}' : head;
    }
    final head = S.current.Sk_Episode_Short(a);
    return b != null && b != a ? '$head - $b' : head;
  }

  /// "Season 3 premiere" for a later season's first episode, "Premiere" for the first one.
  String? get premiereLabel {
    if (!premiere) return null;
    final season = media.season;
    if (season != null && season > 1) return S.current.Skca_Season_Premiere(season);
    return S.current.Skr_Premiere;
  }

  /// Episodes left to watch on the user's list entry (total minus progress), null off the list.
  int? get toWatch {
    final e = entry;
    if (e == null || e.total <= 0 || e.total <= e.progress) return null;
    return e.total - e.progress;
  }
}

/// [airings] (by air time) with the episodes of one title at the same minute merged.
List<SimklAiringGroup> simklGroupAirings(List<SimklAiring> airings) {
  final groups = <String, List<SimklAiring>>{};
  for (final a in airings) {
    final key = '${a.media.simklId}@${a.media.airDate?.millisecondsSinceEpoch}';
    (groups[key] ??= []).add(a);
  }
  return [
    for (final g in groups.values)
      SimklAiringGroup(g..sort((x, y) => (x.media.episode ?? 0).compareTo(y.media.episode ?? 0))),
  ];
}

/// Every episode of [calendar] by day (time zone setting), joined with [list]; [mine] keeps
/// the listed titles, [query] those whose title holds it (any case).
Map<DateTime, List<SimklAiringGroup>> simklAiringsByDay(
  List<SimklMedia> calendar, {
  Map<int, ListEntryView> list = const {},
  bool mine = false,
  String query = '',
  TimezonePref? zone,
}) {
  final q = query.trim().toLowerCase();
  final sorted = [
    for (final m in calendar)
      if (m.airDate != null && (!mine || list.containsKey(m.simklId)))
        if (q.isEmpty || m.title.toLowerCase().contains(q)) SimklAiring(m, list[m.simklId]),
  ]..sort((a, b) => a.media.airDate!.compareTo(b.media.airDate!));
  final byDay = <DateTime, List<SimklAiring>>{};
  for (final a in sorted) {
    (byDay[simklZoneDay(a.media.airDate!, zone: zone)] ??= []).add(a);
  }
  return {for (final e in byDay.entries) e.key: simklGroupAirings(e.value)};
}

enum SimklCountdownUnit { minutes, hours, days }

/// The wait from [now] to [at] in its largest whole unit (at least one minute); null once
/// [at] is past.
(int, SimklCountdownUnit)? simklCountdown(DateTime at, DateTime now) {
  final wait = at.toUtc().difference(now.toUtc());
  if (wait.isNegative) return null;
  if (wait.inDays >= 1) return (wait.inDays, SimklCountdownUnit.days);
  if (wait.inHours >= 1) return (wait.inHours, SimklCountdownUnit.hours);
  return (wait.inMinutes < 1 ? 1 : wait.inMinutes, SimklCountdownUnit.minutes);
}

String simklCountdownUnitLabel((int, SimklCountdownUnit) c) => switch (c.$2) {
      SimklCountdownUnit.days => S.current.Skca_Unit_Days(c.$1),
      SimklCountdownUnit.hours => S.current.Skca_Unit_Hours(c.$1),
      SimklCountdownUnit.minutes => S.current.Skca_Unit_Min,
    };

/// The first day of the week holding [day]; [firstWeekday] is 0 for Sunday, 1 for Monday…
DateTime simklWeekStart(DateTime day, int firstWeekday) {
  final back = (day.weekday % 7 - firstWeekday) % 7;
  return DateTime(day.year, day.month, day.day - back);
}

/// The days shown by the month grid of [month]: whole weeks from the one holding the 1st to
/// the one holding the last day.
List<DateTime> simklMonthGrid(DateTime month, int firstWeekday) {
  final start = simklWeekStart(DateTime(month.year, month.month), firstWeekday);
  final last = DateTime(month.year, month.month + 1, 0);
  final days = <DateTime>[];
  for (var d = start; !d.isAfter(last) || days.length % 7 != 0; d = DateTime(d.year, d.month, d.day + 1)) {
    days.add(d);
  }
  return days;
}

/// The calendar's layout, kept across runs (`simkl_calendar_layout`): the month as a grid of
/// dots or of daily posters, or the week strip.
enum SimklCalendarLayout { dots, posters, week }

class SimklCalendarLayoutStore extends ValueNotifier<SimklCalendarLayout> {
  SimklCalendarLayoutStore._() : super(SimklCalendarLayout.dots);

  static final SimklCalendarLayoutStore instance = SimklCalendarLayoutStore._();
  static const String _key = 'simkl_calendar_layout';
  bool _loaded = false;

  /// The month layout to come back to from the week strip.
  SimklCalendarLayout lastMonth = SimklCalendarLayout.dots;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      final layout = SimklCalendarLayout.values.where((l) => l.name == saved).firstOrNull;
      if (layout != null) {
        if (layout != SimklCalendarLayout.week) lastMonth = layout;
        value = layout;
      }
    } catch (_) {
      // nothing saved: the month with dots
    }
  }

  @visibleForTesting
  void reset([SimklCalendarLayout layout = SimklCalendarLayout.dots]) {
    _loaded = true;
    lastMonth = layout == SimklCalendarLayout.week ? SimklCalendarLayout.dots : layout;
    value = layout;
  }

  void pick(SimklCalendarLayout layout) {
    if (layout != SimklCalendarLayout.week) lastMonth = layout;
    if (layout == value) return;
    value = layout;
    SharedPreferences.getInstance().then((p) => p.setString(_key, layout.name)).ignore();
  }
}
