import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_stats_service.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart' show SimklFormat;
import 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_data.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_states.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_feeds.dart' show SimklFeedLabels;
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart' show openSimklTitle;
import 'package:mywatchlist/widgets/charts/chart_card.dart';
import 'package:mywatchlist/widgets/charts/chart_palette.dart';
import 'package:mywatchlist/widgets/charts/ranked_bar_list.dart';
import 'package:mywatchlist/widgets/charts/score_stack_chart.dart';
import 'package:mywatchlist/widgets/charts/status_bar_chart.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/app_popup_menu.dart';
import 'package:mywatchlist/widgets/common/category_toggle.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

String _number(num value, {int digits = 0}) =>
    (digits == 0 ? NumberFormat.decimalPattern() : NumberFormat.decimalPatternDigits(decimalDigits: digits))
        .format(value);

/// The status labels of the charts, in [SimklListStats.statusOrder].
List<String> simklStatusLabels(S s) => [
      s.Prof_Status_Watching,
      s.Prof_Status_Completed,
      s.Prof_Status_On_Hold,
      s.Prof_Status_Dropped,
      s.Prof_Status_Plan_Watch,
    ];

/// The chart slots a catalogue uses: a movie is never watching or on hold.
List<int> simklStatusSlots(SimklKind kind) => kind.hasEpisodes ? const [0, 1, 2, 3, 4] : const [1, 3, 4];

/// The Stats tab (MAL's): the catalogue switch, what the user watches now, the watch time, the
/// key numbers, the list status chart, the score distribution, the titles rated above the
/// community and the genre and media type breakdowns, all from Simkl.
class SimklOverviewSection extends StatefulWidget {
  final SimklProfileData data;
  final String storageKey;

  const SimklOverviewSection({super.key, required this.data, required this.storageKey});

  @override
  State<SimklOverviewSection> createState() => _SimklOverviewSectionState();
}

class _SimklOverviewSectionState extends State<SimklOverviewSection> with AutomaticKeepAliveClientMixin {
  /// The catalogue shown, the one picked on the home and Explore tabs at first.
  late SimklKind _kind =
      widget.data.kinds.contains(SimklCatalogue.instance.value) ? SimklCatalogue.instance.value : widget.data.kinds.first;

  @override
  bool get wantKeepAlive => true;

  @override
  void didUpdateWidget(SimklOverviewSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.data.kinds.contains(_kind)) _kind = widget.data.kinds.first;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = S.of(context);
    final data = widget.data;
    final kinds = data.kinds;
    final kind = kinds.contains(_kind) ? _kind : kinds.first;
    final part = data.of(kind);
    final stats = part.stats;
    final watch = part.watch;
    final cover = data.nowWatching;
    final colors = themedStatusChartColors(
      AppColors.of(context),
      context.select((PreferencesBloc bloc) => bloc.state.general.statsChartColors),
    );
    final labels = simklStatusLabels(s);
    final above = simklAboveMeanOf(part.entries);
    return SimklProfileTabScroll(
      storageKey: widget.storageKey,
      slivers: [
        if (kinds.length > 1)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                // Three catalogues (MAL has two): shrinks rather than overflows.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: CategoryToggle<SimklKind>(
                    fontSize: 19,
                    items: [for (final k in kinds) CategoryToggleItem(value: k, label: simklKindLabel(k))],
                    selected: kind,
                    onSelected: (k) => setState(() => _kind = k),
                  ),
                ),
              ),
            ),
          )
        else
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
        if (cover != null && cover.title.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: _NowWatchingCard(cover: cover),
            ),
          ),
        // Simkl's unit is time: watch time, what is left and the last seven days come first.
        if (watch != null && !watch.isEmpty) SliverToBoxAdapter(child: _TimeCard(watch: watch, movies: !kind.hasEpisodes)),
        SliverToBoxAdapter(child: _SummaryCard(data: data, stats: stats, kind: kind)),
        if (stats.entries == 0)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                s.Sk_Profile_Empty,
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          )
        else ...[
          SliverToBoxAdapter(
            child: _StatusCard(
              key: ValueKey('status_${kind.name}'),
              title: data.byKind.isEmpty ? s.Prof_Chart_Anime_Title : simklKindLabel(kind),
              kind: kind,
              stats: stats,
              episodesByStatus: part.episodesByStatus,
              labels: labels,
              colors: colors,
            ),
          ),
          if (stats.scoreByStatus.isNotEmpty)
            SliverToBoxAdapter(
              child: ChartCard(
                title: s.Prof_Score_Dist,
                subtitle: s.Sk_Profile_Rated(stats.scored),
                footer: Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    for (final i in simklStatusSlots(kind)) _Legend(color: colors[i], label: labels[i]),
                  ],
                ),
                child: ScoreStackChart(scoreByStatus: stats.scoreByStatus, labels: labels, colors: colors),
              ),
            ),
          if (above.isNotEmpty) SliverToBoxAdapter(child: _AboveMeanShelf(entries: above)),
          for (final by in SimklBreakdown.values)
            if (simklBreakdownOf(part.entries, by).isNotEmpty)
              SliverToBoxAdapter(
                child: _BreakdownCard(
                  key: ValueKey('breakdown_${by.name}_${kind.name}'),
                  entries: part.entries,
                  by: by,
                  kind: kind,
                  labels: labels,
                ),
              ),
        ],
      ],
    );
  }
}

/// "Now watching": the last title the user watched (tap = its title page).
class _NowWatchingCard extends StatelessWidget {
  final SimklNowWatching cover;

  const _NowWatchingCard({required this.cover});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final id = cover.simklId;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: id == null
            ? null
            : () => openSimklTitle(context, simklId: id, kind: cover.kind, title: cover.title, posterUrl: cover.posterUrl),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              AppImage(
                url: cover.posterUrl,
                width: 40,
                height: 58,
                borderRadius: BorderRadius.circular(6),
                placeholderColor: scheme.surfaceContainerHighest,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(S.of(context).Skr_Now_Watching, style: theme.textTheme.labelMedium?.copyWith(color: scheme.primary)),
                    Text(cover.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                  ],
                ),
              ),
              if (id != null) Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// Watch time (big), what is left to watch (episodes and time) and the last seven days.
class _TimeCard extends StatelessWidget {
  final SimklWatchStats watch;

  /// Movies: what is left is the planned movies (no episodes).
  final bool movies;

  const _TimeCard({required this.watch, this.movies = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.of(context);
    Widget cell(String label, String value, [String? extra]) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
              Text(value, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              if (extra != null) Text(extra, style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ),
        );
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.Skr_Watch_Time, style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary)),
            Text(simklDuration(watch.totalMins), style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                cell(
                  s.Skp_Left_To_Watch,
                  simklDuration(watch.leftMins),
                  watch.leftEpisodes > 0 && !movies ? s.Skr_Episodes_Left(watch.leftEpisodes) : null,
                ),
                const SizedBox(width: 12),
                cell(s.Last_Week, simklDuration(watch.lastWeekMins)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// MAL's key numbers card: mean score, entries, episodes (or movies watched), then the
/// account's details and bio.
class _SummaryCard extends StatelessWidget {
  final SimklProfileData data;
  final SimklListStats stats;
  final SimklKind kind;

  const _SummaryCard({required this.data, required this.stats, required this.kind});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppColors.of(context);
    final mean = stats.meanScore;
    final tiles = <(String, String, Color?)>[
      (s.Prof_Mean_Score, mean == null ? '-' : mean.toStringAsFixed(2), mean == null ? null : tokens.score.color),
      (s.Prof_Entries_Label, _number(stats.entries), null),
      // A movie has no episodes: the completed ones are the movies watched.
      if (kind.hasEpisodes)
        (s.Prof_Episodes_Label, _number(stats.episodesWatched), null)
      else
        (s.Skm_Movies_Watched, _number(stats.byStatus[ListEntryStatus.completed] ?? 0), null),
    ];
    final account = data.account;
    final info = <(IconData, String, String)>[
      if (account != null && account.gender.isNotEmpty) (Icons.person_outline, s.Prof_Gender, account.gender),
      if (account != null && account.age.isNotEmpty) (Icons.cake_outlined, s.Alp_Age, account.age),
      if (account != null && account.location.isNotEmpty) (Icons.place_outlined, s.Prof_Location, account.location),
    ];
    final bio = account?.bio ?? '';
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, (label, value, color)) in tiles.indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: color ?? cs.onSurface),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            if (info.isNotEmpty || bio.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, color: cs.outlineVariant),
              ),
            if (info.isNotEmpty)
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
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
                              Text(label, style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                              Text(value, style: theme.textTheme.bodyMedium),
                            ],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            if (bio.isNotEmpty) ...[
              if (info.isNotEmpty) const SizedBox(height: 12),
              Text(bio, style: theme.textTheme.bodyMedium),
            ],
          ],
        ),
      ),
    );
  }
}

/// MAL's list chart: a bar per status, by entries or (shows and anime) by episodes watched.
class _StatusCard extends StatefulWidget {
  final String title;
  final SimklKind kind;
  final SimklListStats stats;
  final Map<ListEntryStatus, int> episodesByStatus;
  final List<String> labels;
  final List<Color> colors;

  const _StatusCard({
    super.key,
    required this.title,
    required this.kind,
    required this.stats,
    required this.episodesByStatus,
    required this.labels,
    required this.colors,
  });

  @override
  State<_StatusCard> createState() => _StatusCardState();
}

class _StatusCardState extends State<_StatusCard> {
  bool _byEpisodes = false;

  bool get _hasEpisodes => widget.kind.hasEpisodes && widget.episodesByStatus.values.any((n) => n > 0);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final byEpisodes = _byEpisodes && _hasEpisodes;
    final slots = simklStatusSlots(widget.kind);
    final statuses = SimklListStats.statusOrder;
    final values = [
      for (final i in slots)
        (byEpisodes ? widget.episodesByStatus[statuses[i]] ?? 0 : widget.stats.byStatus[statuses[i]] ?? 0).toDouble(),
    ];
    return ChartCard(
      title: widget.title,
      actions: [
        if (_hasEpisodes)
          SegmentedButton<bool>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              ButtonSegment(value: false, label: Text(s.Prof_Chart_By_Entries)),
              ButtonSegment(value: true, label: Text(s.Prof_Episodes_Label)),
            ],
            selected: {byEpisodes},
            onSelectionChanged: (v) => setState(() => _byEpisodes = v.first),
          ),
      ],
      footer: Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          for (final (j, i) in slots.indexed)
            _Legend(
              color: widget.colors[i],
              label: '${widget.labels[i]} · ${byEpisodes ? s.Smp_Episodes_Short(values[j].toInt()) : _number(values[j])}',
            ),
        ],
      ),
      child: StatusBarChart(
        values: values,
        labels: [for (final i in slots) widget.labels[i]],
        colors: [for (final i in slots) widget.colors[i]],
      ),
    );
  }
}

/// MAL's "Rated above the community": the user's score against Simkl's.
class _AboveMeanShelf extends StatelessWidget {
  final List<ListEntryView> entries;

  static const double _cardWidth = 104;
  static const double _imageHeight = 148;

  const _AboveMeanShelf({required this.entries});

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
              final e = entries[i];
              return SizedBox(
                width: _cardWidth + 8,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => openSimklTitle(
                    context,
                    simklId: e.id,
                    kind: SimklKind.ofCategory(e.category),
                    title: e.title,
                    posterUrl: e.imageUrl,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppImage(
                          url: e.imageUrl,
                          width: _cardWidth,
                          height: _imageHeight,
                          borderRadius: BorderRadius.circular(10),
                          placeholderColor: theme.colorScheme.surfaceContainerHighest,
                        ),
                        const SizedBox(height: 6),
                        Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelMedium),
                        Text(
                          s.Prof_Score_Compare('${e.score}', _number(e.meanScore!, digits: 2)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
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

/// MAL's genre and media type breakdowns: a status filter, a sort, a ranked bar per item.
class _BreakdownCard extends StatefulWidget {
  final List<ListEntryView> entries;
  final SimklBreakdown by;
  final SimklKind kind;
  final List<String> labels;

  const _BreakdownCard({
    super.key,
    required this.entries,
    required this.by,
    required this.kind,
    required this.labels,
  });

  @override
  State<_BreakdownCard> createState() => _BreakdownCardState();
}

class _BreakdownCardState extends State<_BreakdownCard> {
  ListEntryStatus? _status;
  bool _byMean = false;

  /// Simkl's genre names ("Sci-Fi", "Slice of Life") and media types, translated when the app
  /// knows them.
  String _label(String name) {
    if (widget.by == SimklBreakdown.mediaType) return SimklFormat.type(name) ?? name;
    final slug = name.toLowerCase().replaceAll(' ', '-');
    final label = SimklFeedLabels.genre(slug);
    return label == slug ? name : label;
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final items = simklBreakdownOf(widget.entries, widget.by, status: _status, byMean: _byMean);
    final statuses = SimklListStats.statusOrder;
    return ChartCard(
      title: widget.by == SimklBreakdown.genre ? s.Prof_Dist_Genres : s.Prof_Dist_Media,
      actions: [
        AppPopupMenu<bool>(
          tooltip: _byMean ? s.Prof_Dist_Sort_Mean : s.Prof_Dist_Sort_Count,
          icon: const Icon(Icons.sort),
          onSelected: (value) => setState(() => _byMean = value),
          itemBuilder: (_) => [
            AppMenuItem(value: false, label: s.Prof_Dist_Sort_Count, selected: !_byMean),
            AppMenuItem(value: true, label: s.Prof_Dist_Sort_Mean, selected: _byMean),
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
                for (final i in simklStatusSlots(widget.kind)) _chip(widget.labels[i], statuses[i]),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text(s.Prof_Dist_Empty))
          else
            RankedBarList(
              key: ValueKey('${widget.by.name}_${_status}_$_byMean'),
              color: Theme.of(context).colorScheme.primary,
              items: [for (final item in items) RankedBarItem(label: _label(item.name), count: item.count, mean: item.mean)],
            ),
        ],
      ),
    );
  }

  Widget _chip(String label, ListEntryStatus? status) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: _status == status,
          onSelected: (_) => setState(() => _status = status),
        ),
      );
}

/// A chart's legend entry (a dot and its label) whose label wraps instead of overflowing on a
/// narrow phone with long translations.
class _Legend extends StatelessWidget {
  final Color color;
  final String label;

  const _Legend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: const SizedBox(width: 10, height: 10),
        ),
        const SizedBox(width: 6),
        Flexible(child: Text(label, style: Theme.of(context).textTheme.labelMedium)),
      ],
    );
  }
}
