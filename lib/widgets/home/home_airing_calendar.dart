import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/MAL/mal_home_page_preferences.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/MAL/home/section_header.dart';
import 'package:mywatchlist/widgets/calendar/airing_schedule.dart';
import 'package:mywatchlist/widgets/calendar/calendar_cubit.dart';
import 'package:mywatchlist/widgets/calendar/calendar_logic.dart';
import 'package:mywatchlist/widgets/calendar/calendar_models.dart';
import 'package:mywatchlist/widgets/calendar/current_season.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

/// Groups [entries] by weekday (`DateTime.monday`..`DateTime.sunday`) strictly
/// within the current calendar week containing [now] in [pref] (Monday 00:00
/// inclusive through next Monday 00:00 exclusive).
///
/// Unlike [buildWeek] (a rolling 7-day window starting from today), this ensures
/// an episode airing next week (e.g. a Friday premiere 6 days from Saturday)
/// never bleeds into the current week's already-passed weekday slot.
Map<int, List<CalendarEntry>> groupAiringForCalendarWeek(
  List<CalendarEntry> entries, {
  required DateTime now,
  required TimezonePref pref,
  String? filter = CalendarFilter.watchingOrPlanned,
  bool listKnown = true,
}) {
  final localNow = inTimezone(now, pref);
  final monday = DateTime.utc(
    localNow.year,
    localNow.month,
    localNow.day - (localNow.weekday - DateTime.monday),
  );
  final nextMonday = DateTime.utc(monday.year, monday.month, monday.day + 7);
  final grouped = <int, List<CalendarEntry>>{};

  for (final entry in withPreviousEpisodes(entries, now: now)) {
    if (!matchesFilter(entry, filter, listKnown: listKnown)) continue;
    final shown = inTimezone(entry.airingAt, pref);
    final day = DateTime.utc(shown.year, shown.month, shown.day);
    if (day.isBefore(monday) || !day.isBefore(nextMonday)) continue;
    grouped.putIfAbsent(day.weekday, () => []).add(entry);
  }

  for (final list in grouped.values) {
    // Prefer Watching entries before Plan to Watch so the cover thumbnail
    // represents an actively watched show whenever present.
    list.sort((a, b) {
      final wa = a.listStatus == CalendarFilter.watching ? 0 : 1;
      final wb = b.listStatus == CalendarFilter.watching ? 0 : 1;
      if (wa != wb) return wa.compareTo(wb);
      return a.airingAt.compareTo(b.airingAt);
    });
  }
  return grouped;
}

/// Home page "Airing this week" 7-day calendar strip (Monday..Sunday):
/// shows each weekday header (today highlighted), a dashed empty slot on days
/// without airing user-list shows, or the primary airing anime's poster with a
/// `+N` overflow badge when multiple shows air that day.
///
/// Populated from the user's Watching + Plan to Watch airing anime (via
/// [AiringSchedule] + [CurrentSeason] + [ListStatusCache]). Tapping the header
/// or any day opens [CalendarScreen] focused on that day.
class HomeAiringCalendarSection extends StatefulWidget {
  final HomeSectionPreference section;
  final int refresh;

  /// Optional test override: bypasses live schedule/season loading.
  final Map<int, List<CalendarEntry>>? weekOverride;
  final DateTime? nowOverride;
  final void Function(int? weekday)? onOpenCalendar;

  const HomeAiringCalendarSection({
    super.key,
    required this.section,
    this.refresh = 0,
    this.weekOverride,
    this.nowOverride,
    this.onOpenCalendar,
  });

  @override
  State<HomeAiringCalendarSection> createState() => _HomeAiringCalendarSectionState();
}

class _HomeAiringCalendarSectionState extends State<HomeAiringCalendarSection> {
  Map<int, List<CalendarEntry>> _byWeekday = const {};
  bool _loading = true;
  int _loadGen = 0;

  @override
  void initState() {
    super.initState();
    if (widget.weekOverride != null) {
      _byWeekday = widget.weekOverride!;
      _loading = false;
    } else {
      AiringSchedule.instance.addListener(_onSourceChanged);
      ListStatusCache.instance.addListener(_onSourceChanged);
      unawaited(_load(force: false));
    }
  }

  @override
  void didUpdateWidget(HomeAiringCalendarSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.weekOverride != null) {
      _byWeekday = widget.weekOverride!;
      _loading = false;
      return;
    }
    if (widget.refresh != oldWidget.refresh) {
      unawaited(_load(force: true));
    }
  }

  @override
  void dispose() {
    if (widget.weekOverride == null) {
      AiringSchedule.instance.removeListener(_onSourceChanged);
      ListStatusCache.instance.removeListener(_onSourceChanged);
    }
    super.dispose();
  }

  void _onSourceChanged() {
    if (!mounted) return;
    unawaited(_load(force: false));
  }

  Future<void> _load({required bool force}) async {
    final gen = ++_loadGen;
    try {
      await Future.wait([
        AiringSchedule.instance.ensureLoaded(refresh: force),
        ListStatusCache.instance.ensureLoaded(),
      ]);
      final season = await CurrentSeason.load(force: force);
      if (!mounted || gen != _loadGen) return;

      Map<int, List<CalendarEntry>> week() => groupAiringForCalendarWeek(
            CalendarCubit.joinEntries(
              AiringSchedule.instance.episodes,
              season,
              statusOf: (id) => ListStatusCache.instance.statusOf(
                id,
                category: 'anime',
                tracker: AccountType.myanimelist,
              ),
            ),
            now: widget.nowOverride ?? DateTime.now(),
            pref: Preferences.content.timezone,
            filter: CalendarFilter.watchingOrPlanned,
            listKnown: true,
          );

      final grouped = week();
      if (!mounted || gen != _loadGen) return;
      setState(() {
        _byWeekday = grouped;
        _loading = false;
      });

      // Shows carried over from an earlier season are not in [season]: read
      // their covers, then draw the week again.
      final missing = [
        for (final day in grouped.values)
          for (final e in day)
            if (e.imageUrl.isEmpty) e.malId,
      ];
      if (!await CalendarCovers.fill(missing)) return;
      if (!mounted || gen != _loadGen) return;
      setState(() => _byWeekday = week());
    } catch (_) {
      if (!mounted || gen != _loadGen) return;
      setState(() => _loading = false);
    }
  }

  void _openCalendar([int? weekday]) {
    final override = widget.onOpenCalendar;
    if (override != null) {
      override(weekday);
      return;
    }
    unawaited(AppRoutes.openCalendar(context, initialWeekday: weekday));
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final now = widget.nowOverride ?? DateTime.now();
    final localNow = inTimezone(now.toUtc(), Preferences.content.timezone);
    final todayWeekday = localNow.weekday;
    final title = widget.section.getDisplayTitle();

    // 2024-01-01 is a Monday, so 1..7 formats Mon..Sun in the active locale.
    String weekdayShort(int weekday) {
      final raw = DateFormat.E(locale).format(DateTime.utc(2024, 1, weekday));
      return raw.replaceAll('.', '').toUpperCase();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: title,
            onTap: () => _openCalendar(),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var weekday = DateTime.monday; weekday <= DateTime.sunday; weekday++) ...[
                  if (weekday > DateTime.monday) const SizedBox(width: 6),
                  Expanded(
                    child: _DaySlot(
                      label: weekdayShort(weekday),
                      isToday: weekday == todayWeekday,
                      loading: _loading,
                      entries: _byWeekday[weekday] ?? const [],
                      onTap: () => _openCalendar(weekday),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DaySlot extends StatelessWidget {
  final String label;
  final bool isToday;
  final bool loading;
  final List<CalendarEntry> entries;
  final VoidCallback onTap;

  const _DaySlot({
    required this.label,
    required this.isToday,
    required this.loading,
    required this.entries,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const todayColor = Color(0xFF678629);
    final radius = BorderRadius.circular(10);
    final primary = entries.isEmpty ? null : entries.first;
    final extraCount = entries.length > 1 ? entries.length - 1 : 0;

    return Semantics(
      button: true,
      label: primary == null
          ? '$label, ${S.current.Cal_Empty_Schedule}'
          : '$label, ${primary.title}${extraCount > 0 ? ' +$extraCount' : ''}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: isToday ? todayColor : scheme.onSurfaceVariant,
                letterSpacing: 0.3,
              ),
            ),
            const SizedBox(height: 8),
            AspectRatio(
              aspectRatio: 0.65,
              child: loading
                  ? ShimmerColor(
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: radius,
                        ),
                      ),
                    )
                  : primary == null
                      ? CustomPaint(
                          painter: _DashedRRectPainter(
                            color: isToday
                                ? todayColor.withValues(alpha: 0.75)
                                : scheme.outlineVariant.withValues(alpha: 0.65),
                            radius: 10,
                          ),
                          child: const SizedBox.expand(),
                        )
                      : Stack(
                          fit: StackFit.expand,
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: radius,
                                border: isToday
                                    ? Border.all(color: todayColor, width: 2)
                                    : null,
                              ),
                              child: ClipRRect(
                                borderRadius:
                                    BorderRadius.circular(isToday ? 8 : 10),
                                child: AppImage(
                                  url: primary.imageUrl,
                                  fit: BoxFit.cover,
                                  placeholderColor:
                                      scheme.surfaceContainerHighest,
                                  semanticLabel: primary.title,
                                ),
                              ),
                            ),
                            if (extraCount > 0)
                              PositionedDirectional(
                                bottom: -2,
                                end: -2,
                                child: Container(
                                  width: extraCount < 10 ? 20 : null,
                                  height: 20,
                                  constraints: extraCount < 10
                                      ? null
                                      : const BoxConstraints(minWidth: 20),
                                  padding: extraCount < 10
                                      ? EdgeInsets.zero
                                      : const EdgeInsets.symmetric(horizontal: 5),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: const Color(0xE6141414),
                                    shape: extraCount < 10
                                        ? BoxShape.circle
                                        : BoxShape.rectangle,
                                    borderRadius: extraCount < 10
                                        ? null
                                        : BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '+$extraCount',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontSize: 9.5,
                                      height: 1.0,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  static const double _strokeWidth = 1.25;
  static const double _dashLength = 5;
  static const double _gapLength = 4;

  final Color color;
  final double radius;

  const _DashedRRectPainter({
    required this.color,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(_strokeWidth / 2),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + _dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += _dashLength + _gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
