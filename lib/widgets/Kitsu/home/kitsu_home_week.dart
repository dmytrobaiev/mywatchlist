import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_home_service.dart';
import 'package:mywatchlist/widgets/Kitsu/home/kitsu_home_common.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// One episode of the user's library on a day of the week strip.
@immutable
class KitsuWeekItem {
  final KitsuHomeEntry entry;

  /// When it airs (Kitsu's date: `nextRelease`, an episode's `releasedAt`, or a week after the
  /// last one for an airing title Kitsu gives no date for).
  final DateTime at;

  /// The episode number, when known.
  final int? episode;

  const KitsuWeekItem(this.entry, this.at, this.episode);
}

/// The start of the seven days of the week strip (today, local midnight) and its end.
(DateTime, DateTime) kitsuWeekWindow(DateTime now) {
  final local = now.toLocal();
  final start = DateTime(local.year, local.month, local.day);
  return (start, DateTime(start.year, start.month, start.day + 7));
}

/// The episodes of the user's current and planned anime ([library]) over the seven days from
/// today (local time), by day: 0 is today, 6 is six days later. Kitsu has no airing schedule:
/// an episode comes from the title's `nextRelease`, from the air date of one of its latest
/// episodes, or, for a title still airing that Kitsu gives no date for, a week after its
/// latest episode. One slot per title and day; each day lists current titles first, then by
/// time. A rolling week so that no day of the strip is always past.
Map<int, List<KitsuWeekItem>> kitsuGroupWeek(KitsuHomeLibrary library, {required DateTime now}) {
  final (start, end) = kitsuWeekWindow(now);
  final byDay = <int, List<KitsuWeekItem>>{};
  final seen = <String>{};
  void add(KitsuHomeEntry e, DateTime? at, int? episode) {
    if (at == null) return;
    final local = at.toLocal();
    if (local.isBefore(start) || !local.isBefore(end)) return;
    // Calendar days counted on UTC dates: local midnights are 23 or 25 hours apart on a DST
    // change.
    final day = DateTime.utc(local.year, local.month, local.day)
        .difference(DateTime.utc(start.year, start.month, start.day))
        .inDays;
    if (day < 0 || day > 6 || !seen.add('$day:${e.media.id}')) return;
    byDay.putIfAbsent(day, () => []).add(KitsuWeekItem(e, local, episode));
  }

  for (final e in [...library.current, ...library.planned]) {
    if (!e.media.isAnime) continue;
    if (e.status != ListEntryStatus.current && e.status != ListEntryStatus.planned) continue;
    final media = e.media;
    final released = [
      for (final ep in media.latest)
        if (ep.releasedAt != null) ep,
    ];
    final aired = [
      for (final ep in released)
        if (!ep.releasedAt!.isAfter(now)) ep,
    ];
    final last = aired.isEmpty ? null : aired.reduce((a, b) => a.number >= b.number ? a : b);
    for (final ep in released) {
      add(e, ep.releasedAt, ep.number);
    }
    if (media.nextRelease != null) {
      add(e, media.nextRelease, last == null ? null : last.number + 1);
    } else if (last != null && media.status == 'CURRENT' && (media.total <= 0 || last.number < media.total)) {
      add(e, last.releasedAt!.add(const Duration(days: 7)), last.number + 1);
    }
  }
  for (final day in byDay.values) {
    day.sort((a, b) {
      final wa = a.entry.status == ListEntryStatus.current ? 0 : 1;
      final wb = b.entry.status == ListEntryStatus.current ? 0 : 1;
      if (wa != wb) return wa.compareTo(wb);
      return a.at.compareTo(b.at);
    });
  }
  return byDay;
}

/// "Airing this week" on the Kitsu home: a strip of the seven days
/// from today (today first and highlighted), each day the cover of the first of the user's
/// titles airing that day with a `+N` badge, a dashed slot when nothing airs. [byDay] null
/// draws the loading strip. The header and every day call [onOpen] (the Kitsu calendar).
class KitsuWeekStrip extends StatelessWidget {
  final String title;
  final Map<int, List<KitsuWeekItem>>? byDay;
  final DateTime now;
  final VoidCallback onOpen;

  const KitsuWeekStrip({super.key, required this.title, required this.byDay, required this.now, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final local = now.toLocal();
    String weekday(int offset) => DateFormat.E(locale)
        .format(DateTime(local.year, local.month, local.day + offset))
        .replaceAll('.', '')
        .toUpperCase();
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KitsuHomeHeader(title: title, onTap: onOpen),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var day = 0; day < 7; day++) ...[
                  if (day > 0) const SizedBox(width: 6),
                  Expanded(
                    child: _DaySlot(
                      label: weekday(day),
                      isToday: day == 0,
                      loading: byDay == null,
                      items: byDay?[day] ?? const [],
                      onTap: onOpen,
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
  final List<KitsuWeekItem> items;
  final VoidCallback onTap;

  const _DaySlot({
    required this.label,
    required this.isToday,
    required this.loading,
    required this.items,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final todayColor = scheme.primary;
    final radius = BorderRadius.circular(10);
    final first = items.isEmpty ? null : items.first;
    final extra = items.length > 1 ? items.length - 1 : 0;

    return Semantics(
      button: true,
      label: first == null
          ? '$label, ${S.current.Cal_Empty_Day}'
          : '$label, ${first.entry.media.title}${extra > 0 ? ' +$extra' : ''}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 11.5,
                  fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                  color: isToday ? todayColor : scheme.onSurfaceVariant,
                  letterSpacing: 0.3,
                ),
              ),
            ),
            const SizedBox(height: 8),
            AspectRatio(
              aspectRatio: 0.65,
              child: loading
                  ? ShimmerColor(
                      DecoratedBox(decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: radius)),
                    )
                  : first == null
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
                                border: isToday ? Border.all(color: todayColor, width: 2) : null,
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(isToday ? 8 : 10),
                                child: AppImage(
                                  url: first.entry.media.posterUrl,
                                  fit: BoxFit.cover,
                                  placeholderColor: scheme.surfaceContainerHighest,
                                ),
                              ),
                            ),
                            if (extra > 0)
                              PositionedDirectional(
                                bottom: -2,
                                end: -2,
                                child: Container(
                                  constraints: const BoxConstraints(minWidth: 20),
                                  height: 20,
                                  padding: EdgeInsets.symmetric(horizontal: extra < 10 ? 0 : 5),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: const Color(0xE6141414),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '+$extra',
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

  const _DashedRRectPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth;
    final rrect = RRect.fromRectAndRadius((Offset.zero & size).deflate(_strokeWidth / 2), Radius.circular(radius));
    for (final metric in (Path()..addRRect(rrect)).computeMetrics()) {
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
