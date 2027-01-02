import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_profile.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_category_donut.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_header.dart' show kitsuNumber;
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_states.dart';
import 'package:mywatchlist/widgets/charts/chart_card.dart';
import 'package:mywatchlist/widgets/common/category_toggle.dart';

/// "12 d 5 h" or "3 h 20 min" in the app language.
String formatKitsuTime(Duration time) {
  final s = S.current;
  if (time.inDays >= 1) return s.Kitsu_Time_Days(time.inDays, time.inHours % 24);
  return s.Kitsu_Time_Hours(time.inHours, time.inMinutes % 60);
}

/// The Stats tab, MAL's: the Anime / Manga switch, the key numbers (time, titles, episodes or
/// chapters, completed), where the user stands among Kitsu users, the category breakdown, the
/// activity heatmap and the release years of the list. Everything comes from Kitsu's `stats`,
/// read with the profile: the tab sends nothing.
class KitsuStatsSection extends StatefulWidget {
  final KitsuProfile profile;
  final String storageKey;

  const KitsuStatsSection({super.key, required this.profile, required this.storageKey});

  @override
  State<KitsuStatsSection> createState() => _KitsuStatsSectionState();
}

class _KitsuStatsSectionState extends State<KitsuStatsSection> with AutomaticKeepAliveClientMixin {
  late bool _anime = !(widget.profile.anime.isEmpty && !widget.profile.manga.isEmpty);

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = S.of(context);
    final stats = widget.profile.of(_anime);
    final primary = Theme.of(context).colorScheme.primary;
    final cards = <Widget>[
      if (stats.timePercentile != null || stats.mediaPercentile != null || stats.unitsPercentile != null)
        _PercentileCard(stats: stats, anime: _anime),
      if (stats.categories.isNotEmpty)
        ChartCard(
          title: s.Kitsu_Chart_Categories,
          child: KitsuCategoryDonut(items: stats.categories),
        ),
      if (stats.days.isNotEmpty)
        ChartCard(
          title: s.Alpp_Activity_History,
          subtitle: _anime
              ? s.Kpr_Heatmap_Episodes(stats.days.fold<int>(0, (a, d) => a + d.units))
              : s.Kpr_Heatmap_Chapters(stats.days.fold<int>(0, (a, d) => a + d.units)),
          child: KitsuHeatmap(days: stats.days, color: primary),
        ),
      if (stats.years.isNotEmpty)
        ChartCard(
          title: s.Kpr_Favourite_Year,
          subtitle: _favouriteYear(stats.years),
          child: KitsuBarStrip(
            color: primary,
            scrollToEnd: true,
            items: [for (final y in stats.years) MapEntry('${y.key}', y.value)],
          ),
        ),
    ];
    return KitsuProfileTabScroll(
      storageKey: widget.storageKey,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: CategoryToggle<bool>(
                fontSize: 19,
                items: [
                  CategoryToggleItem(value: true, label: s.Prof_Anime),
                  CategoryToggleItem(value: false, label: s.Prof_Manga),
                ],
                selected: _anime,
                onSelected: (value) => setState(() => _anime = value),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(child: _SummaryCard(stats: stats, anime: _anime)),
        if (stats.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(s.Kitsu_Stats_Empty,
                  textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
            ),
          )
        else
          SliverList.builder(
            key: ValueKey('cards_$_anime'),
            itemCount: cards.length,
            itemBuilder: (context, i) => cards[i],
          ),
      ],
    );
  }

  /// "Most titles from 2006" (the year with the most titles; the latest on a tie).
  String _favouriteYear(List<MapEntry<int, int>> years) {
    var best = years.first;
    for (final y in years) {
      if (y.value >= best.value) best = y;
    }
    return S.current.Kpr_Favourite_Year_Best('${best.key}');
  }
}

/// The key numbers on one flat card (MAL's): the value in large, its label under it.
class _SummaryCard extends StatelessWidget {
  final KitsuMediaStats stats;
  final bool anime;

  const _SummaryCard({required this.stats, required this.anime});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tiles = <(String, String)>[
      (anime ? s.Kitsu_Stat_Time_Watched : s.Kitsu_Stat_Time_Read,
          stats.time == Duration.zero ? s.Pp_No_Value : formatKitsuTime(stats.time)),
      (s.Prof_Entries_Label, kitsuNumber(stats.media)),
      (anime ? s.Kitsu_Stat_Episodes : s.Kitsu_Stat_Chapters, kitsuNumber(stats.units)),
      (s.Kitsu_Stat_Completed, kitsuNumber(stats.completed)),
    ];
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = 12.0;
            final columns = constraints.maxWidth >= 520 ? tiles.length : 2;
            final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: 14,
              children: [
                for (final (label, value) in tiles)
                  SizedBox(
                    width: width,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface)),
                        const SizedBox(height: 2),
                        Text(label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Where the user stands among Kitsu users (Kitsu's percentiles): one bar per number.
class _PercentileCard extends StatelessWidget {
  final KitsuMediaStats stats;
  final bool anime;

  const _PercentileCard({required this.stats, required this.anime});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final rows = <(String, double)>[
      if (stats.timePercentile != null)
        (anime ? s.Kitsu_Stat_Time_Watched : s.Kitsu_Stat_Time_Read, stats.timePercentile!),
      if (stats.mediaPercentile != null) (s.Prof_Entries_Label, stats.mediaPercentile!),
      if (stats.unitsPercentile != null)
        (anime ? s.Kitsu_Stat_Episodes : s.Kitsu_Stat_Chapters, stats.unitsPercentile!),
    ];
    return ChartCard(
      title: s.Kpr_Percentiles,
      child: Column(
        children: [
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(label, style: theme.textTheme.labelLarge)),
                      Text(s.Kitsu_Stat_Percentile(value.round().toString()),
                          style: theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (value / 100).clamp(0.0, 1.0),
                      minHeight: 8,
                      backgroundColor: cs.surfaceContainerHighest,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The activity heatmap: one square per day over the last weeks (columns are weeks, rows
/// Monday to Sunday), darker the more episodes or chapters that day (Kitsu's activity history).
class KitsuHeatmap extends StatelessWidget {
  final List<KitsuActivityDay> days;
  final Color color;

  /// The last day shown; the last day of [days] (or today) by default, so an old history still
  /// shows.
  final DateTime? last;

  const KitsuHeatmap({super.key, required this.days, required this.color, this.last});

  static const double _cell = 11;
  static const double _gap = 3;

  static DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  /// 0 (nothing) to 10 (the busiest days), relative to the busiest day.
  static Map<DateTime, int> levels(List<KitsuActivityDay> days) {
    final max = days.fold<int>(0, (a, d) => d.units > a ? d.units : a);
    if (max <= 0) return const {};
    return {
      for (final d in days)
        if (d.units > 0) _day(d.date): (d.units * 10 / max).ceil().clamp(1, 10),
    };
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final byDay = levels(days);
    final today = _day(DateTime.now().toUtc());
    final lastActive = days.isEmpty ? today : _day(days.last.date);
    // A history that stopped long ago ends on its last day, not on an empty year.
    final end = last ?? (today.difference(lastActive).inDays > 365 ? lastActive : today);
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final weeks = ((constraints.maxWidth + _gap) ~/ (_cell + _gap)).clamp(8, 53);
          return SizedBox(
            height: 7 * (_cell + _gap) - _gap,
            width: constraints.maxWidth,
            child: CustomPaint(
              painter: _HeatmapPainter(
                byDay: byDay,
                weeks: weeks,
                last: end,
                color: color,
                empty: cs.surfaceContainerHighest,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _HeatmapPainter extends CustomPainter {
  final Map<DateTime, int> byDay;
  final int weeks;
  final DateTime last;
  final Color color;
  final Color empty;

  _HeatmapPainter({
    required this.byDay,
    required this.weeks,
    required this.last,
    required this.color,
    required this.empty,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const cell = KitsuHeatmap._cell;
    const gap = KitsuHeatmap._gap;
    // The last column ends on the week of [last]; Monday = row 0.
    final lastMonday = last.subtract(Duration(days: last.weekday - 1));
    final paint = Paint();
    for (var w = 0; w < weeks; w++) {
      final monday = lastMonday.subtract(Duration(days: 7 * (weeks - 1 - w)));
      for (var r = 0; r < 7; r++) {
        final day = monday.add(Duration(days: r));
        if (day.isAfter(last)) continue;
        final level = byDay[day] ?? 0;
        paint.color = level <= 0 ? empty : color.withValues(alpha: (0.3 + 0.07 * level).clamp(0.3, 1.0));
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * (cell + gap), r * (cell + gap), cell, cell),
            const Radius.circular(2.5),
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_HeatmapPainter old) =>
      old.byDay != byDay || old.weeks != weeks || old.last != last || old.color != color || old.empty != empty;
}

/// A small bar chart of labelled buckets (years), scrolling sideways when there are many; the
/// count is printed over each bar. [scrollToEnd] starts on the last buckets (the recent years).
class KitsuBarStrip extends StatelessWidget {
  final List<MapEntry<String, int>> items;
  final Color color;
  final double height;
  final bool scrollToEnd;

  const KitsuBarStrip({
    super.key,
    required this.items,
    required this.color,
    this.height = 140,
    this.scrollToEnd = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final max = items.fold<int>(1, (a, b) => b.value > a ? b.value : a);
    final labelStyle = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return SizedBox(
      height: height + 36,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        reverse: scrollToEnd,
        itemCount: items.length,
        itemBuilder: (context, i) {
          final item = items[scrollToEnd ? items.length - 1 - i : i];
          return SizedBox(
            width: 44,
            child: Tooltip(
              message: '${item.key} · ${kitsuNumber(item.value)}',
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(item.value == 0 ? '' : kitsuNumber(item.value), style: labelStyle),
                  const SizedBox(height: 2),
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionallySizedBox(
                        heightFactor: item.value == 0 ? 0 : (item.value / max).clamp(0.02, 1.0),
                        child: Container(
                          width: 22,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(item.key, maxLines: 1, style: labelStyle),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
