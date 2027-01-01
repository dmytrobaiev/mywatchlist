import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_profile_service.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_actions.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_favourites.dart' show FavouriteImage;
import 'package:mywatchlist/widgets/Anilist/profile/profile_format.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_states.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_links.dart' show openAnilistTitle;
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart' show anilistErrorText;
import 'package:mywatchlist/widgets/charts/chart_card.dart';
import 'package:mywatchlist/widgets/charts/distribution_radar.dart';
import 'package:mywatchlist/widgets/charts/ranked_bar_list.dart';
import 'package:mywatchlist/widgets/common/app_popup_menu.dart';

/// One row of a breakdown: a genre, tag, format, studio or person, with its count, mean
/// score (0-10) and time (minutes watched or chapters read).
@immutable
class AnilistBreakdownItem {
  final String label;
  final int count;
  final double mean;
  final int amount;
  final String? imageUrl;
  final VoidCallback? onTap;

  const AnilistBreakdownItem({
    required this.label,
    required this.count,
    this.mean = 0,
    this.amount = 0,
    this.imageUrl,
    this.onTap,
  });
}

enum AnilistBreakdownSort { count, mean, time }

/// A breakdown card of the Stats tab, MAL's: the rows as bars (or, for the genres, tags and
/// formats, a radar of the top ones), sorted by count, mean score or time from the sort
/// menu. [people] draws each row with its picture (staff, voice actors).
class AnilistBreakdownCard extends StatefulWidget {
  final String title;
  final List<AnilistBreakdownItem> items;
  final bool people;
  final bool manga;

  /// The card can switch to a radar.
  final bool radar;

  const AnilistBreakdownCard({
    super.key,
    required this.title,
    required this.items,
    required this.manga,
    this.people = false,
    this.radar = false,
  });

  @override
  State<AnilistBreakdownCard> createState() => _AnilistBreakdownCardState();
}

class _AnilistBreakdownCardState extends State<AnilistBreakdownCard> {
  AnilistBreakdownSort _sort = AnilistBreakdownSort.count;

  /// This card's own view; null follows the preference (list or chart).
  bool? _chart;

  List<AnilistBreakdownItem> get _sorted {
    final rows = [...widget.items];
    switch (_sort) {
      case AnilistBreakdownSort.count:
        rows.sort((a, b) => b.count.compareTo(a.count));
      case AnilistBreakdownSort.mean:
        rows.sort((a, b) => b.mean.compareTo(a.mean));
      case AnilistBreakdownSort.time:
        rows.sort((a, b) => b.amount.compareTo(a.amount));
    }
    return rows;
  }

  String _sortLabel(S s, AnilistBreakdownSort sort) => switch (sort) {
        AnilistBreakdownSort.count => s.Prof_Dist_Sort_Count,
        AnilistBreakdownSort.mean => s.Prof_Dist_Sort_Mean,
        AnilistBreakdownSort.time => s.Alpp_Sort_Time,
      };

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final color = Theme.of(context).colorScheme.primary;
    final preferred = context.select<PreferencesBloc?, bool>(
        (bloc) => bloc?.state.general.statsBreakdownChart ?? false);
    final canChart = widget.radar && widget.items.length >= DistributionRadar.minAxes;
    final chart = canChart && (_chart ?? preferred);
    final rows = _sorted;
    return ChartCard(
      title: widget.title,
      actions: [
        if (canChart)
          IconButton(
            tooltip: chart ? s.Sbc_Show_List : s.Sbc_Show_Chart,
            icon: Icon(chart ? Icons.format_list_bulleted : Icons.donut_large_outlined),
            onPressed: () => setState(() => _chart = !chart),
          ),
        AppPopupMenu<AnilistBreakdownSort>(
          tooltip: _sortLabel(s, _sort),
          icon: const Icon(Icons.sort),
          onSelected: (value) => setState(() => _sort = value),
          itemBuilder: (_) => [
            for (final sort in AnilistBreakdownSort.values)
              AppMenuItem(value: sort, label: _sortLabel(s, sort), selected: sort == _sort),
          ],
        ),
      ],
      child: chart
          ? DistributionRadar(
              key: ValueKey('radar_${_sort.name}'),
              axes: [for (final r in rows.take(DistributionRadar.maxAxes)) r.label],
              series: [
                RadarSeries(color, [
                  for (final r in rows.take(DistributionRadar.maxAxes))
                    switch (_sort) {
                      AnilistBreakdownSort.count => r.count.toDouble(),
                      AnilistBreakdownSort.mean => r.mean,
                      AnilistBreakdownSort.time => r.amount.toDouble(),
                    },
                ]),
              ],
            )
          : widget.people
              ? _PeopleBars(key: ValueKey(_sort), items: rows, manga: widget.manga)
              : RankedBarList(
                  key: ValueKey(_sort),
                  color: color,
                  items: [
                    for (final r in rows)
                      RankedBarItem(label: r.label, count: r.count, mean: r.mean, onTap: r.onTap),
                  ],
                ),
    );
  }
}

/// People as rows with their picture, the count as a bar and the mean score and time under
/// the name; eight shown, "Show all" for the rest.
class _PeopleBars extends StatefulWidget {
  final List<AnilistBreakdownItem> items;
  final bool manga;

  const _PeopleBars({super.key, required this.items, required this.manga});

  @override
  State<_PeopleBars> createState() => _PeopleBarsState();
}

class _PeopleBarsState extends State<_PeopleBars> {
  static const int _collapsed = 8;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final items = widget.items;
    final shown = _expanded ? items : items.take(_collapsed).toList();
    final max = items.fold<int>(1, (a, b) => b.count > a ? b.count : a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final r in shown)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: r.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  AnilistAvatar(name: r.label, url: r.imageUrl, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(r.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium),
                            ),
                            Text(anilistNumber(r.count), style: theme.textTheme.labelLarge),
                          ],
                        ),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (r.count / max).clamp(0.0, 1.0),
                            minHeight: 6,
                            color: cs.primary,
                            backgroundColor: cs.primary.withValues(alpha: 0.12),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (r.mean > 0) s.Prof_Dist_Mean(anilistNumber(r.mean, digits: 2)),
                            if (r.amount > 0)
                              widget.manga
                                  ? s.Alpp_Chapters_Count(r.amount)
                                  : anilistWatchTime(r.amount),
                          ].join(' · '),
                          style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (items.length > _collapsed)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => setState(() => _expanded = !_expanded),
              child: Text(_expanded ? s.Prof_Dist_Show_Less : s.Prof_Dist_Show_All(items.length)),
            ),
          ),
      ],
    );
  }
}

/// The titles a statistic counted ([mediaIds]), most popular first, in a sheet; a tap opens
/// the AniList title.
Future<void> showAnilistStatTitles(
  BuildContext context, {
  required String title,
  required String category,
  required Future<List<int>> Function() mediaIds,
  AnilistProfileService? service,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _TitlesSheet(
        title: title,
        mediaIds: mediaIds,
        service: service,
        // The page under the sheet opens the title: the sheet is gone by then.
        onOpen: (f) => openAnilistTitle(context,
            category: f.url.contains('/manga/') ? 'manga' : category,
            id: f.id,
            title: f.title,
            coverUrl: f.imageUrl),
      ),
    );

class _TitlesSheet extends StatefulWidget {
  final String title;
  final Future<List<int>> Function() mediaIds;
  final AnilistProfileService? service;
  final ValueChanged<AnilistFavorite> onOpen;

  const _TitlesSheet({
    required this.title,
    required this.mediaIds,
    required this.onOpen,
    this.service,
  });

  @override
  State<_TitlesSheet> createState() => _TitlesSheetState();
}

class _TitlesSheetState extends State<_TitlesSheet> {
  late Future<List<AnilistFavorite>> _future = _fetch();

  Future<List<AnilistFavorite>> _fetch() async {
    final ids = await widget.mediaIds();
    return (widget.service ?? AnilistProfileService.instance).titlesById(ids);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, controller) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(widget.title, style: theme.textTheme.titleMedium),
          ),
          Expanded(
            child: FutureBuilder<List<AnilistFavorite>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return AnilistProfileMessage(
                    icon: Icons.cloud_off_outlined,
                    title: anilistErrorText(snapshot.error!),
                    actionLabel: s.Prof_Retry,
                    onAction: () => setState(() => _future = _fetch()),
                  );
                }
                final items = snapshot.data;
                if (items == null) return AnilistProfileLoading(label: s.Prof_Loading);
                if (items.isEmpty) {
                  return AnilistProfileMessage(icon: Icons.inbox_outlined, title: s.Prof_Dist_Empty);
                }
                return ListView.builder(
                  controller: controller,
                  itemCount: items.length,
                  itemBuilder: (context, i) => ListTile(
                    leading: SizedBox(
                        width: 40, height: 56, child: FavouriteImage(favorite: items[i], width: 40)),
                    title: Text(items[i].title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.onOpen(items[i]);
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
