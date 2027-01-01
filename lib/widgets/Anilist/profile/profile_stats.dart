import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_staff_page.dart' show openAnilistStaff;
import 'package:mywatchlist/pages/Anilist/anilist_studio_page.dart' show openAnilistStudio;
import 'package:mywatchlist/services/api/Anilist/anilist_profile_service.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_format.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_ranked.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_states.dart';
import 'package:mywatchlist/widgets/charts/chart_card.dart';
import 'package:mywatchlist/widgets/charts/chart_palette.dart';
import 'package:mywatchlist/widgets/charts/ranked_bar_list.dart';
import 'package:mywatchlist/widgets/charts/score_stack_chart.dart';
import 'package:mywatchlist/widgets/charts/status_bar_chart.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/category_toggle.dart';

/// The Stats tab, MAL's: the Anime / Manga switch, the key numbers, the list status chart,
/// the score distribution, then the breakdowns (formats, lengths, years, countries, genres,
/// tags, studios, voice actors, staff). Everything comes from AniList's `statistics`: the
/// profile read brings the numbers and distributions, and the ranked statistics come in one
/// more request per category when the tab scrolls down to them.
class AnilistStatsSection extends StatefulWidget {
  final AnilistProfile profile;
  final String storageKey;
  final AnilistProfileService? service;

  const AnilistStatsSection({
    super.key,
    required this.profile,
    required this.storageKey,
    this.service,
  });

  @override
  State<AnilistStatsSection> createState() => _AnilistStatsSectionState();
}

class _AnilistStatsSectionState extends State<AnilistStatsSection>
    with AutomaticKeepAliveClientMixin {
  late String _category = widget.profile.anime.list.isEmpty && !widget.profile.manga.list.isEmpty
      ? 'manga'
      : 'anime';

  @override
  bool get wantKeepAlive => true;

  AnilistProfileService get _service => widget.service ?? AnilistProfileService.instance;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = S.of(context);
    final profile = widget.profile;
    final manga = _category == 'manga';
    final stats = profile.of(_category);
    final colors = themedStatusChartColors(
      AppColors.of(context),
      context.select<PreferencesBloc?, List<int>>(
          (bloc) => bloc?.state.general.statsChartColors ?? const []),
    );
    final cards = stats.list.isEmpty ? const <Widget>[] : _cards(context, stats, manga, colors);
    return AnilistProfileTabScroll(
      storageKey: widget.storageKey,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: CategoryToggle<String>(
                fontSize: 19,
                items: [
                  CategoryToggleItem(value: 'anime', label: s.Prof_Anime),
                  CategoryToggleItem(value: 'manga', label: s.Prof_Manga),
                ],
                selected: _category,
                onSelected: (value) => setState(() => _category = value),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(child: _SummaryCard(stats: stats, manga: manga)),
        if (stats.list.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(s.Prof_Dist_Empty,
                  textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
            ),
          )
        else
          // Built lazily: the ranked statistics are asked only once scrolled to.
          SliverList.builder(
            key: ValueKey('cards_$_category'),
            itemCount: cards.length,
            itemBuilder: (context, i) => cards[i],
          ),
      ],
    );
  }

  List<Widget> _cards(
      BuildContext context, AnilistCategoryStats stats, bool manga, List<Color> colors) {
    final s = S.of(context);
    final primary = Theme.of(context).colorScheme.primary;
    final profile = widget.profile;
    final labels = anilistStatusLabels(_category, s);
    final folded = foldScores(stats.rawScores, profile.scoreFormat);
    final tens = !{'POINT_5', 'POINT_3'}.contains(profile.scoreFormat);
    final scored = folded.fold<int>(0, (a, b) => a + b.count);
    final unrated = stats.list.totalEntries - scored;
    String scoreLabel(int bucket) => switch (profile.scoreFormat) {
          'POINT_3' => switch (bucket) {
              1 => s.Alpp_Score_Bad,
              2 => s.Alpp_Score_Neutral,
              _ => s.Alpp_Score_Good,
            },
          _ => '$bucket',
        };
    AnilistBreakdownItem item(AnilistStatCount c, String label) =>
        AnilistBreakdownItem(label: label, count: c.count, mean: c.mean, amount: c.amount);
    final category = _category;
    final username = profile.data.username;
    return [
      _StatusCard(
        key: ValueKey('status_$category'),
        stats: stats,
        manga: manga,
        labels: labels,
        colors: colors,
      ),
      if (scored > 0)
        ChartCard(
          title: s.Prof_Score_Dist,
          subtitle: unrated > 0 ? s.Prof_Unrated_Count(unrated) : null,
          child: tens
              ? ScoreStackChart(
                  scoreByStatus: {for (final b in folded) b.bucket: [b.count]},
                  labels: [s.Prof_Score_Dist],
                  colors: [primary],
                )
              : AnilistBarStrip(
                  color: primary,
                  items: [for (final b in folded) AnilistStatCount(scoreLabel(b.bucket), b.count)],
                ),
        ),
      if (stats.formats.isNotEmpty)
        AnilistBreakdownCard(
          key: ValueKey('formats_$category'),
          title: s.Prof_Dist_Media,
          manga: manga,
          radar: true,
          items: [for (final f in stats.formats) item(f, anilistFormatLabel(f.label))],
        ),
      if (stats.lengths.isNotEmpty)
        ChartCard(
          title: manga ? s.Alpp_Stats_Chapter_Count : s.Alpp_Stats_Episode_Count,
          child: AnilistBarStrip(color: primary, items: stats.lengths),
        ),
      if (stats.releaseYears.isNotEmpty)
        ChartCard(
          title: s.Alpp_Stats_Release_Year,
          child: AnilistBarStrip(color: primary, items: stats.releaseYears, scrollToEnd: true),
        ),
      if (stats.startYears.isNotEmpty)
        ChartCard(
          title: manga ? s.Alpr_Year_Started_Reading : s.Alpp_Stats_Start_Year,
          child: AnilistBarStrip(color: primary, items: stats.startYears, scrollToEnd: true),
        ),
      if (stats.countries.length > 1)
        ChartCard(
          title: s.Alpp_Stats_Countries,
          child: RankedBarList(color: primary, items: [
            for (final c in stats.countries)
              RankedBarItem(label: anilistCountryLabel(c.label), count: c.count, mean: c.mean),
          ]),
        ),
      if (stats.genres.isNotEmpty)
        AnilistBreakdownCard(
          key: ValueKey('genres_$category'),
          title: s.Prof_Dist_Genres,
          manga: manga,
          radar: true,
          items: [
            for (final g in stats.genres)
              AnilistBreakdownItem(
                label: g.label,
                count: g.count,
                mean: g.mean,
                amount: g.amount,
                onTap: () => _showTitles(context, g.label, AnilistStatsPart.genres, g.label),
              ),
          ],
        ),
      _RankedCards(
        key: ValueKey('ranked_$username/$category'),
        load: () => _service.loadStatsExtras(username, category),
        category: category,
        onTitles: (name, part, key) => _showTitles(context, name, part, key),
      ),
    ];
  }

  /// The titles counted in the row [key] of [part]: their ids come with the ranked
  /// statistics (asked now when the tab has not read them yet).
  void _showTitles(BuildContext context, String title, AnilistStatsPart part, String key) {
    final username = widget.profile.data.username;
    final category = _category;
    showAnilistStatTitles(
      context,
      title: title,
      category: category,
      service: widget.service,
      mediaIds: () async {
        final extras = await _service.loadStatsExtras(username, category);
        for (final r in extras[part]) {
          if (r.name == key || '${r.id}' == key) return r.mediaIds;
        }
        return const <int>[];
      },
    );
  }
}

/// The key numbers on one flat card (MAL's): the value in large, its label under it, the
/// mean score in the score colour.
class _SummaryCard extends StatelessWidget {
  final AnilistCategoryStats stats;
  final bool manga;

  const _SummaryCard({required this.stats, required this.manga});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final list = stats.list;
    final hasMean = (list.meanScore ?? 0) > 0;
    final tiles = <(String, String, Color?)>[
      (s.Prof_Mean_Score, anilistMean(list.meanScore),
          hasMean ? AppColors.of(context).score.color : null),
      (s.Prof_Entries_Label, anilistNumber(list.totalEntries), null),
      if (!manga)
        (s.Prof_Days_Label,
            list.days == null ? s.Pp_No_Value : anilistNumber(list.days!, digits: 1), null),
      (manga ? s.Prof_Chapters_Label : s.Prof_Episodes_Label, anilistNumber(list.progress), null),
      if (manga) (s.Prof_Volumes_Label, anilistNumber(list.volumes), null),
      (
        s.Alpr_Std_Dev,
        stats.standardDeviation > 0 ? anilistNumber(stats.standardDeviation, digits: 1) : s.Pp_No_Value,
        null
      ),
      (
        manga ? s.Alpr_Chapters_Planned : s.Alpr_Days_Planned,
        manga
            ? anilistNumber(stats.plannedAmount)
            : anilistNumber(stats.plannedAmount / 1440, digits: 1),
        null
      ),
    ];
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = 12.0;
            final columns = constraints.maxWidth >= 520 ? tiles.length : 3;
            final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: 14,
              children: [
                for (final (label, value, color) in tiles)
                  SizedBox(
                    width: width,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700, color: color ?? cs.onSurface)),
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

/// MAL's status chart: entries per status, or the time spent in each (days watched, chapters
/// read).
class _StatusCard extends StatefulWidget {
  final AnilistCategoryStats stats;
  final bool manga;
  final List<String> labels;
  final List<Color> colors;

  const _StatusCard({
    super.key,
    required this.stats,
    required this.manga,
    required this.labels,
    required this.colors,
  });

  @override
  State<_StatusCard> createState() => _StatusCardState();
}

class _StatusCardState extends State<_StatusCard> {
  bool _byTime = false;

  /// Planning has no time spent: the time view has the four other statuses.
  bool get _hasTime => widget.stats.statusAmounts.take(4).any((a) => a > 0);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final manga = widget.manga;
    final byTime = _byTime && _hasTime;
    final slots = byTime ? 4 : 5;
    final values = byTime
        ? [
            for (final a in widget.stats.statusAmounts.take(4))
              manga ? a.toDouble() : a / 1440,
          ]
        : [for (final c in widget.stats.list.statusCounts) c.toDouble()];
    String valueText(double v) => byTime
        ? (manga ? s.Alpp_Chapters_Count(v.round()) : s.Prof_Days_Count(anilistNumber(v, digits: 1)))
        : anilistNumber(v);
    return ChartCard(
      title: manga ? s.Prof_Chart_Manga_Title : s.Prof_Chart_Anime_Title,
      actions: [
        if (_hasTime)
          SegmentedButton<bool>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              ButtonSegment(value: false, label: Text(s.Prof_Chart_By_Entries)),
              ButtonSegment(
                  value: true, label: Text(manga ? s.Alpr_Chart_By_Chapters : s.Prof_Chart_By_Days)),
            ],
            selected: {byTime},
            onSelectionChanged: (v) => setState(() => _byTime = v.first),
          ),
      ],
      footer: Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          for (var i = 0; i < slots; i++)
            LegendDot(color: widget.colors[i], label: '${widget.labels[i]} · ${valueText(values[i])}'),
        ],
      ),
      child: StatusBarChart(
        values: values,
        labels: widget.labels.take(slots).toList(),
        colors: widget.colors.take(slots).toList(),
        formatValue: byTime && !manga ? (v) => anilistNumber(v, digits: 1) : null,
      ),
    );
  }
}

/// The ranked statistics read apart (tags, studios, voice actors, staff): one request when
/// this first builds, a retry line when it fails.
class _RankedCards extends StatefulWidget {
  final Future<AnilistStatsExtras> Function() load;
  final String category;
  final void Function(String title, AnilistStatsPart part, String key) onTitles;

  const _RankedCards({
    super.key,
    required this.load,
    required this.category,
    required this.onTitles,
  });

  @override
  State<_RankedCards> createState() => _RankedCardsState();
}

class _RankedCardsState extends State<_RankedCards> {
  late Future<AnilistStatsExtras> _future = widget.load();

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final manga = widget.category == 'manga';
    return FutureBuilder<AnilistStatsExtras>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: TextButton.icon(
                onPressed: () => setState(() => _future = widget.load()),
                icon: const Icon(Icons.refresh),
                label: Text(s.Prof_Retry),
              ),
            ),
          );
        }
        final extras = snapshot.data;
        if (extras == null) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: SizedBox.square(
                  dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
            ),
          );
        }
        AnilistBreakdownItem row(AnilistRankedStat r, AnilistStatsPart part) => AnilistBreakdownItem(
              label: r.name,
              count: r.count,
              mean: r.mean,
              amount: manga ? r.chapters : r.minutes,
              imageUrl: r.imageUrl,
              onTap: switch (part) {
                AnilistStatsPart.staff || AnilistStatsPart.voiceActors =>
                  r.id == null ? null : () => openAnilistStaff(context, r.id!),
                AnilistStatsPart.studios =>
                  r.id == null ? null : () => openAnilistStudio(context, r.id!),
                _ => r.mediaIds.isEmpty
                    ? null
                    : () => widget.onTitles(r.name, part, r.id == null ? r.name : '${r.id}'),
              },
            );
        Widget card(AnilistStatsPart part, String title, {bool people = false}) {
          final rows = extras[part];
          if (rows.isEmpty) return const SizedBox.shrink();
          return AnilistBreakdownCard(
            key: ValueKey('${part.name}_${widget.category}'),
            title: title,
            manga: manga,
            people: people,
            radar: part == AnilistStatsPart.tags,
            items: [for (final r in rows) row(r, part)],
          );
        }

        return Column(
          children: [
            card(AnilistStatsPart.tags, s.Alpp_Stats_Tags),
            if (!manga) card(AnilistStatsPart.studios, s.Prof_Dist_Studios),
            if (!manga) card(AnilistStatsPart.voiceActors, s.Alpp_Stats_Voice_Actors, people: true),
            card(AnilistStatsPart.staff, s.Alpp_Stats_Staff, people: true),
          ],
        );
      },
    );
  }
}

/// A small bar chart of labelled buckets (years, lengths, 5-star scores), scrolling sideways
/// when there are many; the count is printed over each bar. [scrollToEnd] starts on the last
/// buckets (the recent years).
class AnilistBarStrip extends StatelessWidget {
  final List<AnilistStatCount> items;
  final Color color;
  final double height;
  final bool scrollToEnd;

  const AnilistBarStrip({
    super.key,
    required this.items,
    required this.color,
    this.height = 140,
    this.scrollToEnd = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final max = items.fold<int>(1, (a, b) => b.count > a ? b.count : a);
    final labelStyle =
        theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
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
              message: item.mean > 0
                  ? '${item.label} · ${anilistNumber(item.count)} · '
                      '${S.of(context).Prof_Dist_Mean(anilistNumber(item.mean, digits: 2))}'
                  : '${item.label} · ${anilistNumber(item.count)}',
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(item.count == 0 ? '' : anilistNumber(item.count), style: labelStyle),
                  const SizedBox(height: 2),
                  // The bar takes what the two labels leave (they grow with the text size).
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionallySizedBox(
                        heightFactor: item.count == 0 ? 0 : (item.count / max).clamp(0.02, 1.0),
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
                  Text(item.label, maxLines: 1, style: labelStyle),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
