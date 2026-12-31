import 'package:flutter/material.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_popup_menu.dart';
import 'package:mywatchlist/ui/core/widgets/common/category_toggle.dart';
import 'package:mywatchlist/ui/features/profile/widgets/profile_badges.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType, gotoPage;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/character_screen.dart';
import 'package:mywatchlist/ui/features/profile/views/sections/profile_tab.dart';
import 'package:mywatchlist/ui/features/profile/views/user_insights.dart';
import 'package:mywatchlist/ui/features/profile/views/user_profile_data.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_connect.dart';
import 'package:mywatchlist/data/services/api/MAL/user_anime_statistics.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:mywatchlist/ui/core/widgets/charts/chart_card.dart';
import 'package:mywatchlist/ui/core/widgets/charts/chart_palette.dart';
import 'package:mywatchlist/ui/core/widgets/charts/distribution_radar.dart';
import 'package:mywatchlist/ui/core/widgets/charts/ranked_bar_list.dart';
import 'package:mywatchlist/ui/core/widgets/charts/score_stack_chart.dart';
import 'package:mywatchlist/ui/core/widgets/charts/status_bar_chart.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';
import 'package:mywatchlist/ui/features/profile/widgets/profile_format.dart';
import 'package:mywatchlist/ui/features/profile/widgets/profile_states.dart';
import 'package:mywatchlist/ui/features/profile/widgets/profile_header.dart';

/// The Stats tab: key numbers, the list status chart, and (loaded in the background) the
/// charts computed from the whole list. Anime and manga switch without leaving the tab.
class StatsSection extends StatefulWidget {
  final UserProfileData data;
  final bool isSelf;

  /// Asks Jikan again when the manga numbers could not be loaded.
  final VoidCallback? onRetryExtras;

  const StatsSection({super.key, required this.data, required this.isSelf, this.onRetryExtras});

  @override
  State<StatsSection> createState() => _StatsSectionState();
}

class _StatsSectionState extends State<StatsSection> with AutomaticKeepAliveClientMixin {
  String _category = 'anime';
  final Map<String, Future<UserInsights>> _insights = {};

  @override
  bool get wantKeepAlive => true;

  Future<UserInsights> _insightsFor(String category) => _insights.putIfAbsent(category, () {
        final force = _retry;
        _retry = false;
        return UserInsightsLoader.cached(widget.data.username, category, force: force);
      });

  /// The next load downloads the list again (after a failure).
  bool _retry = false;

  void _retryInsights() => setState(() {
        _retry = true;
        _insights.remove(_category);
      });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = S.of(context);
    final manga = _category == 'manga';
    final stats = manga ? widget.data.manga : widget.data.anime;
    final colors = themedStatusChartColors(
      AppColors.of(context),
      context.select((PreferencesBloc bloc) => bloc.state.general.statsChartColors),
    );
    // Manga numbers come from Jikan only: say they are coming (or failed) instead of "empty".
    final extras = widget.data.extras;
    final waitingForJikan = manga && stats.isEmpty && extras != ProfileExtras.ready;

    return ProfileTabScroll(
      storageKey: 'stats_${widget.data.username}',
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
        SliverToBoxAdapter(child: _SummaryCard(data: widget.data, stats: stats, manga: manga)),
        // MyAnimeList badges, under the summary and before the list charts; draws nothing
        // when the user has none.
        SliverToBoxAdapter(child: ProfileBadgesCard(username: widget.data.username)),
        if (waitingForJikan)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: extras == ProfileExtras.loading
                  ? ProfileLoading(label: s.Pp_Extras_Loading)
                  : ProfileMessage(
                      icon: Icons.cloud_off_outlined,
                      title: s.Pp_Extras_Unavailable,
                      actionLabel: widget.onRetryExtras == null ? null : s.Prof_Retry,
                      onAction: widget.onRetryExtras,
                    ),
            ),
          )
        else if (stats.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                s.Prof_Dist_Empty,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          )
        else
          SliverToBoxAdapter(
            child: _StatusCard(
              stats: stats,
              manga: manga,
              colors: colors,
              animeDays: widget.data.animeDays,
              // The per-status days exist for the signed-in user only.
              key: ValueKey('status_$_category'),
            ),
          ),
        FutureBuilder<UserInsights>(
          key: ValueKey('insights_$_category'),
          future: _insightsFor(_category),
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return SliverToBoxAdapter(
                child: ChartCard(
                  title: s.Prof_Score_Dist,
                  child: SizedBox(
                    height: 160,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 26,
                            height: 26,
                            child: CircularProgressIndicator(strokeWidth: 3),
                          ),
                          const SizedBox(height: 12),
                          Text(s.Prof_Insights_Loading),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }
            if (snapshot.hasError) {
              final expired = snapshot.error is MalSessionExpired;
              return SliverToBoxAdapter(
                child: ChartCard(
                  title: s.Prof_Score_Dist,
                  child: Column(
                    children: [
                      Text(
                        expired ? s.Prof_Session_Expired_Body : s.Prof_Insights_Error,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed:
                            expired ? () => AppRoutes.signInAgain(context, _mal) : _retryInsights,
                        child: Text(expired ? s.Prof_Sign_In : s.Prof_Retry),
                      ),
                    ],
                  ),
                ),
              );
            }
            return _InsightsSlivers(
              insights: snapshot.data!,
              category: _category,
              colors: colors,
            );
          },
        ),
      ],
    );
  }

  static const _mal = AccountType.myanimelist;
}

String _number(num value, {int digits = 0}) => profileNumber(value, digits: digits);

List<String> statusLabels(String category, S s) => [
      category == 'manga' ? s.Prof_Status_Reading : s.Prof_Status_Watching,
      s.Prof_Status_Completed,
      s.Prof_Status_On_Hold,
      s.Prof_Status_Dropped,
      category == 'manga' ? s.Prof_Status_Plan_Read : s.Prof_Status_Plan_Watch,
    ];

/// The key numbers on one flat card (no tile inside the card): value in large, label under
/// it, the mean score with the score colour; then the user's details.
class _SummaryCard extends StatelessWidget {
  final UserProfileData data;
  final ListStats stats;
  final bool manga;

  const _SummaryCard({required this.data, required this.stats, required this.manga});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppColors.of(context);
    final hasMean = (stats.meanScore ?? 0) > 0;
    final tiles = <(String, String, Color?)>[
      (s.Prof_Mean_Score, profileMean(stats.meanScore), hasMean ? tokens.score.color : null),
      (s.Prof_Entries_Label, _number(stats.totalEntries), null),
      (
        s.Prof_Days_Label,
        stats.days == null ? s.Pp_No_Value : _number(stats.days!, digits: 1),
        null,
      ),
      (manga ? s.Prof_Chapters_Label : s.Prof_Episodes_Label, _number(stats.progress), null),
      if (manga) (s.Prof_Volumes_Label, _number(stats.volumes), null),
    ];
    final birthday = formatProfileDate(data.birthday);
    final lastOnline = formatProfileLastOnline(data.lastOnline);
    final info = <(IconData, String, String)>[
      if (data.gender != null)
        (Icons.person_outline, s.Prof_Gender, profileGenderLabel(data.gender!)),
      if (data.location != null) (Icons.place_outlined, s.Prof_Location, data.location!),
      if (birthday != null) (Icons.cake_outlined, s.Prof_Birthday, birthday),
      if (lastOnline != null) (Icons.schedule_outlined, s.Prof_Last_Online, lastOnline),
    ];

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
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
                            Text(
                              value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: color ?? cs.onSurface,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
            if (info.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, color: cs.outlineVariant),
              ),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  // Labelled facts like DailyAL's tiles (Location, Birthday…), not bare icons.
                  for (final (icon, label, value) in info)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 18, color: cs.onSurfaceVariant),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                label,
                                style: theme.textTheme.labelSmall
                                    ?.copyWith(color: cs.onSurfaceVariant),
                              ),
                              Text(value, style: theme.textTheme.bodyMedium),
                            ],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusCard extends StatefulWidget {
  final ListStats stats;
  final bool manga;
  final List<Color> colors;
  final List<double?> animeDays;

  const _StatusCard({
    super.key,
    required this.stats,
    required this.manga,
    required this.colors,
    required this.animeDays,
  });

  @override
  State<_StatusCard> createState() => _StatusCardState();
}

class _StatusCardState extends State<_StatusCard> {
  bool _byDays = false;

  bool get _hasDays => !widget.manga && widget.animeDays.any((d) => (d ?? 0) > 0);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final labels = statusLabels(widget.manga ? 'manga' : 'anime', s);
    final byDays = _byDays && _hasDays;
    // Days exist for the four statuses that have watching time, not for "plan to watch".
    final slots = byDays ? 4 : 5;
    final values = byDays
        ? [for (var i = 0; i < 4; i++) widget.animeDays.elementAtOrNull(i) ?? 0.0]
        : [for (final c in widget.stats.statusCounts) c.toDouble()];

    return ChartCard(
      title: widget.manga ? s.Prof_Chart_Manga_Title : s.Prof_Chart_Anime_Title,
      actions: [
        if (_hasDays)
          SegmentedButton<bool>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              ButtonSegment(value: false, label: Text(s.Prof_Chart_By_Entries)),
              ButtonSegment(value: true, label: Text(s.Prof_Chart_By_Days)),
            ],
            selected: {byDays},
            onSelectionChanged: (v) => setState(() => _byDays = v.first),
          ),
      ],
      footer: Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          for (var i = 0; i < slots; i++)
            LegendDot(
              color: widget.colors[i],
              label:
                  '${labels[i]} · ${byDays ? s.Prof_Days_Count(_number(values[i], digits: 1)) : _number(values[i])}',
            ),
        ],
      ),
      child: StatusBarChart(
        values: values,
        labels: labels.take(slots).toList(),
        colors: widget.colors.take(slots).toList(),
        formatValue: byDays ? (v) => _number(v, digits: 1) : null,
      ),
    );
  }
}

class _InsightsSlivers extends StatelessWidget {
  final UserInsights insights;
  final String category;
  final List<Color> colors;

  const _InsightsSlivers({
    required this.insights,
    required this.category,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final manga = category == 'manga';
    final labels = statusLabels(category, s);
    final statusKeys = insights.statuses;
    final hasScores = insights.scoreByStatus.values.any((c) => c.any((n) => n > 0));
    final primary = Theme.of(context).colorScheme.primary;

    Widget distribution(InsightKind kind, String title, {void Function(DistributionItem)? onTap}) {
      return _DistributionCard(
        insights: insights,
        kind: kind,
        title: title,
        statusKeys: statusKeys,
        statusLabels: labels,
        statusColors: colors,
        color: primary,
        onItemTap: onTap,
      );
    }

    final children = <Widget>[
      if (hasScores)
        ChartCard(
          title: s.Prof_Score_Dist,
          subtitle: insights.unrated > 0 ? s.Prof_Unrated_Count(insights.unrated) : null,
          footer: Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              for (var i = 0; i < labels.length; i++) LegendDot(color: colors[i], label: labels[i]),
            ],
          ),
          child: ScoreStackChart(
            scoreByStatus: insights.scoreByStatus,
            labels: labels,
            colors: colors,
          ),
        ),
      if (insights.aboveMean.isNotEmpty)
        _AboveMeanShelf(entries: insights.aboveMean, category: category),
      if (hasScores) ...[
        distribution(InsightKind.genre, s.Prof_Dist_Genres),
        distribution(InsightKind.mediaType, s.Prof_Dist_Media),
        if (!manga) distribution(InsightKind.source, s.Prof_Dist_Sources),
        if (manga)
          distribution(
            InsightKind.author,
            s.Prof_Dist_Authors,
            onTap: (item) {
              if (item.id != 0) {
                gotoPage(
                  context: context,
                  newPage: CharacterScreen(id: item.id, category: 'person'),
                );
              }
            },
          )
        else
          distribution(InsightKind.studio, s.Prof_Dist_Studios),
      ] else
        ChartCard(
          title: s.Prof_Score_Dist,
          child: Text(s.Prof_Dist_Empty),
        ),
    ];

    return SliverList.builder(
      itemCount: children.length,
      itemBuilder: (context, i) => children[i],
    );
  }
}

class _DistributionCard extends StatefulWidget {
  final UserInsights insights;
  final InsightKind kind;
  final String title;
  final List<String> statusKeys;
  final List<String> statusLabels;

  /// One colour per status, in the order of [statusKeys] (the radar's shapes).
  final List<Color> statusColors;
  final Color color;
  final void Function(DistributionItem item)? onItemTap;

  const _DistributionCard({
    required this.insights,
    required this.kind,
    required this.title,
    required this.statusKeys,
    required this.statusLabels,
    required this.statusColors,
    required this.color,
    this.onItemTap,
  });

  @override
  State<_DistributionCard> createState() => _DistributionCardState();
}

class _DistributionCardState extends State<_DistributionCard> {
  String? _status;
  bool _byMean = false;

  /// This card's own view; null follows the preference (list or chart).
  bool? _chart;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final items = widget.insights.items(widget.kind, status: _status, byMean: _byMean);
    final onTap = widget.onItemTap;
    // Always selected (provider's rule), then this card's own choice wins.
    final preferred = context
        .select<PreferencesBloc, bool>((bloc) => bloc.state.general.statsBreakdownChart);
    final bool chart = _chart ?? preferred;

    return ChartCard(
      title: widget.title,
      actions: [
        IconButton(
          key: ValueKey('breakdown-view-${widget.kind.name}'),
          tooltip: chart ? s.Sbc_Show_List : s.Sbc_Show_Chart,
          icon: Icon(chart ? Icons.format_list_bulleted : Icons.donut_large_outlined),
          onPressed: () => setState(() => _chart = !chart),
        ),
        AppPopupMenu<bool>(
          tooltip: _byMean ? s.Prof_Dist_Sort_Mean : s.Prof_Dist_Sort_Count,
          icon: const Icon(Icons.sort),
          onSelected: (value) => setState(() => _byMean = value),
          itemBuilder: (_) => [
            AppMenuItem(
              value: false,
              label: s.Prof_Dist_Sort_Count,
              selected: !_byMean,
            ),
            AppMenuItem(
              value: true,
              label: s.Prof_Dist_Sort_Mean,
              selected: _byMean,
            ),
          ],
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _chip(s.Prof_Dist_All, null),
                for (var i = 0; i < widget.statusKeys.length; i++)
                  _chip(widget.statusLabels[i], widget.statusKeys[i]),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(s.Prof_Dist_Empty),
            )
          else if (chart)
            _radar(items)
          else
            RankedBarList(
              key: ValueKey('${widget.kind.name}_${_status}_$_byMean'),
              color: widget.color,
              items: [
                for (final item in items)
                  RankedBarItem(
                    label: _label(item.name),
                    count: item.count,
                    mean: item.mean,
                    onTap: onTap == null ? null : () => onTap(item),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _radar(List<DistributionItem> items) {
    final s = S.of(context);
    final data = breakdownRadarData(
      insights: widget.insights,
      kind: widget.kind,
      status: _status,
      byMean: _byMean,
      statusKeys: widget.statusKeys,
      statusColors: widget.statusColors,
      fallbackColor: widget.color,
    );
    if (data == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(s.Sbc_Not_Enough),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DistributionRadar(
          key: ValueKey('radar-${widget.kind.name}-${_status}_$_byMean'),
          axes: [for (final name in data.axes) _label(name)],
          series: data.series,
        ),
        if (data.statuses.length > 1)
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              for (var j = 0; j < data.series.length; j++)
                LegendDot(
                    color: data.series[j].color,
                    label: widget.statusLabels[data.statuses[j]]),
            ],
          ),
      ],
    );
  }

  Widget _chip(String label, String? status) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: _status == status,
        onSelected: (_) => setState(() => _status = status),
      ),
    );
  }

  /// MAL media types and sources are API values ("light_novel"): show them translated.
  String _label(String name) => switch (widget.kind) {
        InsightKind.mediaType => profileMediaTypeLabel(name),
        InsightKind.source => profileSourceLabel(name),
        _ => name,
      };
}

/// What a breakdown radar draws: the item names on the axes, the shapes, and for each
/// shape the index of its status in the status keys.
typedef BreakdownRadarData = ({
  List<String> axes,
  List<RadarSeries> series,
  List<int> statuses,
});

/// The radar of one breakdown: the top items of [status] (all statuses when null) as the
/// axes, at most [DistributionRadar.maxAxes]; with every status one shape per status that
/// has any of them, in its colour, else one shape. Values follow the sort: mean scores when
/// [byMean], else counts. Null below [DistributionRadar.minAxes] items.
@visibleForTesting
BreakdownRadarData? breakdownRadarData({
  required UserInsights insights,
  required InsightKind kind,
  required String? status,
  required bool byMean,
  required List<String> statusKeys,
  required List<Color> statusColors,
  required Color fallbackColor,
}) {
  final top = insights
      .items(kind, status: status, byMean: byMean)
      .take(DistributionRadar.maxAxes)
      .toList();
  if (top.length < DistributionRadar.minAxes) return null;
  double value(DistributionItem item) => byMean ? item.mean : item.count.toDouble();
  Color colorAt(int i) => i >= 0 && i < statusColors.length ? statusColors[i] : fallbackColor;

  final series = <RadarSeries>[];
  final statuses = <int>[];
  if (status == null) {
    for (var i = 0; i < statusKeys.length; i++) {
      final byName = {
        for (final item in insights.items(kind, status: statusKeys[i], byMean: byMean))
          item.name: value(item),
      };
      final values = [for (final item in top) byName[item.name] ?? 0.0];
      if (values.every((v) => v == 0)) continue;
      series.add(RadarSeries(colorAt(i), values));
      statuses.add(i);
    }
  } else {
    final i = statusKeys.indexOf(status);
    series.add(RadarSeries(colorAt(i), [for (final item in top) value(item)]));
    statuses.add(i);
  }
  return (axes: [for (final item in top) item.name], series: series, statuses: statuses);
}

class _AboveMeanShelf extends StatelessWidget {
  final List<AboveMeanEntry> entries;
  final String category;

  static const double _cardWidth = 104;
  static const double _imageHeight = 148;

  const _AboveMeanShelf({required this.entries, required this.category});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Text(s.Prof_Above_Mean, style: theme.textTheme.titleMedium),
        ),
        SizedBox(
          height: _imageHeight + 64,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: entries.length,
            itemBuilder: (context, i) {
              final entry = entries[i];
              return SizedBox(
                width: _cardWidth + 8,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => AppRoutes.openContent(context, id: entry.id, category: category),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppImage(
                          url: entry.pictureUrl,
                          width: _cardWidth,
                          height: _imageHeight,
                          borderRadius: BorderRadius.circular(10),
                          placeholderColor: theme.colorScheme.surfaceContainerHighest,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          entry.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium,
                        ),
                        Text(
                          s.Prof_Score_Compare(
                            '${entry.score}',
                            _number(entry.mean, digits: 2),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
