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
import 'package:mywatchlist/widgets/calendar/airing_schedule.dart';
import 'package:mywatchlist/widgets/calendar/calendar_cubit.dart';
import 'package:mywatchlist/widgets/calendar/calendar_logic.dart';
import 'package:mywatchlist/widgets/calendar/calendar_models.dart';
import 'package:mywatchlist/widgets/calendar/current_season.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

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

      final entries = CalendarCubit.joinEntries(
        AiringSchedule.instance.episodes,
        season,
        statusOf: (id) => ListStatusCache.instance.statusOf(
          id,
          category: 'anime',
          tracker: AccountType.myanimelist,
        ),
      );

      final now = widget.nowOverride ?? DateTime.now();
      final tz = Preferences.content.timezone;
      final days = buildWeek(
        withPreviousEpisodes(entries, now: now),
        now: now,
        pref: tz,
        filter: CalendarFilter.watchingOrPlanned,
        listKnown: true,
      );

      final grouped = <int, List<CalendarEntry>>{};
      for (final day in days) {
        if (day.entries.isEmpty) continue;
        // Prefer Watching entries before Plan to Watch so the cover thumbnail
        // represents an actively watched show whenever present.
        final sorted = [...day.entries]..sort((a, b) {
            final wa = a.listStatus == CalendarFilter.watching ? 0 : 1;
            final wb = b.listStatus == CalendarFilter.watching ? 0 : 1;
            if (wa != wb) return wa.compareTo(wb);
            return a.airingAt.compareTo(b.airingAt);
          });
        grouped[day.date.weekday] = sorted;
      }

      if (!mounted || gen != _loadGen) return;
      setState(() {
        _byWeekday = grouped;
        _loading = false;
      });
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => _openCalendar(),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 22,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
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
                fontSize: 11,
                fontWeight: isToday ? FontWeight.w600 : FontWeight.w500,
                color: isToday ? scheme.primary : scheme.onSurfaceVariant,
                letterSpacing: 0.3,
              ),
            ),
            const SizedBox(height: 6),
            AspectRatio(
              aspectRatio: 0.68,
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
                                ? scheme.primary.withValues(alpha: 0.7)
                                : scheme.outlineVariant.withValues(alpha: 0.6),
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
                                    ? Border.all(color: scheme.primary, width: 2)
                                    : null,
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(isToday ? 8 : 10),
                                child: AppImage(
                                  url: primary.imageUrl,
                                  fit: BoxFit.cover,
                                  placeholderColor: scheme.surfaceContainerHighest,
                                  semanticLabel: primary.title,
                                ),
                              ),
                            ),
                            if (extraCount > 0)
                              PositionedDirectional(
                                bottom: -3,
                                end: -3,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: scheme.surfaceContainerLowest,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: scheme.outlineVariant.withValues(alpha: 0.6),
                                      width: 1,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 1.5,
                                    ),
                                    child: Text(
                                      '+$extraCount',
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        fontSize: 9.5,
                                        height: 1.1,
                                        fontWeight: FontWeight.w600,
                                        color: scheme.onSurface,
                                      ),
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
