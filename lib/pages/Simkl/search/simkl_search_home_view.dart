import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_filters.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_history.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_people.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/widgets/Simkl/explore/simkl_explore_sections.dart' show SimklRankingsRow;
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/Simkl/person/simkl_tmdb_person_card.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// What the autocomplete knows right now.
@immutable
class SimklSuggestions {
  final String query;
  final List<SimklSearchHit> items;

  /// The first people matching [query] when the search is over people.
  final List<SimklTmdbListItem> people;
  final bool loading;

  const SimklSuggestions({this.query = '', this.items = const [], this.people = const [], this.loading = false});

  bool get isEmpty => items.isEmpty && people.isEmpty;

  static const idle = SimklSuggestions();

  bool get isActive => query.isNotEmpty;
}

/// The screen shown before a search, MyAnimeList's: the autocomplete while typing, then the
/// recent searches, the recently opened titles, the years to browse and the rankings of each
/// catalogue ([kind] alone when one is picked), and the people trending this week. Over
/// people ([people]), only the autocomplete, the recent searches and the trending people.
class SimklSearchHomeView extends StatelessWidget {
  final SimklSearchHistory history;
  final ValueListenable<SimklSuggestions> suggestions;
  final SimklKind? kind;

  /// The search is over people (TMDB's) instead of titles.
  final bool people;

  /// Test hook for the trending people; defaults to [SimklTmdbClient.instance].
  final SimklTmdbClient? tmdb;

  /// Runs [query] as typed (a past search, "Search for").
  final ValueChanged<String> onQuery;

  /// Browses the catalogue of a year option (`this-year`, `2019`, `2010s`).
  final ValueChanged<String> onYear;

  /// A title was picked (suggestion or recent).
  final void Function(SimklMedia media) onOpen;
  final double topPadding;
  final ScrollController? controller;

  const SimklSearchHomeView({
    super.key,
    required this.history,
    required this.suggestions,
    required this.kind,
    this.people = false,
    this.tmdb,
    required this.onQuery,
    required this.onYear,
    required this.onOpen,
    this.topPadding = 0,
    this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final kinds = kind == null ? simklToggleOrder : [kind!];
    return CustomScrollView(
      controller: controller,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (topPadding > 0) SliverToBoxAdapter(child: SizedBox(height: topPadding)),
        _SuggestionsSliver(suggestions: suggestions, onQuery: onQuery, onOpen: onOpen),
        _QueriesSliver(history: history, onQuery: onQuery),
        if (!people) _RecentSliver(history: history, onOpen: onOpen),
        if (people || kind == null)
          SliverToBoxAdapter(
            child: SimklTrendingPeopleRow(
              client: tmdb,
              header: (_) => _Header(S.current.Sps_Trending_People),
            ),
          ),
        if (!people) ...[
          _SectionHeader(S.current.Sxp_By_Year),
          SliverToBoxAdapter(child: _YearsRow(onYear: onYear)),
          for (final k in kinds) ...[
            _SectionHeader(S.current.Sxp_Rankings_Of(simklKindLabel(k))),
            SliverToBoxAdapter(child: SimklRankingsRow(kind: k)),
          ],
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 80)),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onClear;

  const _SectionHeader(this.title, {this.onClear});

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(child: _Header(title, onClear: onClear));
}

class _Header extends StatelessWidget {
  final String title;
  final VoidCallback? onClear;

  const _Header(this.title, {this.onClear});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Row(
        children: [
          Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
          if (onClear != null)
            TextButton(
              onPressed: onClear,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(S.current.Srch_Clear),
            ),
        ],
      ),
    );
  }
}

class _SuggestionsSliver extends StatelessWidget {
  final ValueListenable<SimklSuggestions> suggestions;
  final ValueChanged<String> onQuery;
  final void Function(SimklMedia media) onOpen;

  const _SuggestionsSliver({required this.suggestions, required this.onQuery, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SimklSuggestions>(
      valueListenable: suggestions,
      builder: (context, state, _) {
        if (!state.isActive) return const SliverToBoxAdapter(child: SizedBox.shrink());
        final theme = Theme.of(context);
        return SliverMainAxisGroup(
          slivers: [
            _SectionHeader(S.current.Srch_Suggestions),
            SliverToBoxAdapter(
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.search_rounded),
                title: Text(S.current.Srch_Search_For(state.query)),
                trailing: state.loading
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : null,
                onTap: () => onQuery(state.query),
              ),
            ),
            SliverList.builder(
              itemCount: state.items.length,
              itemBuilder: (context, i) => _SuggestionTile(hit: state.items[i], onOpen: onOpen),
            ),
            SliverList.builder(
              itemCount: state.people.length,
              itemBuilder: (context, i) => SimklTmdbPersonTile(person: state.people[i]),
            ),
            if (!state.loading && state.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text(
                    S.current.Srch_No_Suggestions,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SuggestionTile extends StatelessWidget {
  final SimklSearchHit hit;
  final void Function(SimklMedia media) onOpen;

  const _SuggestionTile({required this.hit, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = hit.media;
    final line = [
      simklKindLabel(m.kind),
      if (hit.format != null && m.kind == SimklKind.anime) hit.format!.toUpperCase(),
      if (m.year != null) '${m.year}',
    ].join(' · ');
    return InkWell(
      onTap: () => onOpen(m),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Row(
          children: [
            AppImage(
              url: m.posterUrl,
              width: 40,
              height: 56,
              borderRadius: BorderRadius.circular(6),
              placeholderColor: theme.colorScheme.surfaceContainerHigh,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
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

class _QueriesSliver extends StatelessWidget {
  final SimklSearchHistory history;
  final ValueChanged<String> onQuery;

  const _QueriesSliver({required this.history, required this.onQuery});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<String>>(
      valueListenable: history.queries,
      builder: (context, queries, _) {
        if (queries.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
        final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5);
        return SliverMainAxisGroup(
          slivers: [
            _SectionHeader(S.current.Srch_History, onClear: history.clearQueries),
            SliverList.builder(
              itemCount: queries.length,
              itemBuilder: (context, i) {
                final query = queries[i];
                return ListTile(
                  dense: true,
                  leading: Icon(Icons.history_rounded, size: 20, color: muted),
                  title: Text(query),
                  trailing: IconButton(
                    tooltip: S.current.Srch_Remove,
                    icon: Icon(Icons.close_rounded, size: 18, color: muted),
                    onPressed: () => history.removeQuery(query),
                  ),
                  onTap: () => onQuery(query),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _RecentSliver extends StatelessWidget {
  final SimklSearchHistory history;
  final void Function(SimklMedia media) onOpen;

  const _RecentSliver({required this.history, required this.onOpen});

  static const double _cardWidth = 108;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<SimklMedia>>(
      valueListenable: history.recent,
      builder: (context, items, _) {
        if (items.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
        final scheme = Theme.of(context).colorScheme;
        return SliverMainAxisGroup(
          slivers: [
            _SectionHeader(S.current.Sxp_Recent_Titles, onClear: history.clearRecent),
            SliverToBoxAdapter(
              child: SizedBox(
                height: SimklPosterRow.heightFor(context, _cardWidth),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, i) {
                    final m = items[i];
                    return Stack(
                      children: [
                        SimklPosterCard(media: m, width: _cardWidth, onTap: () => onOpen(m)),
                        PositionedDirectional(
                          top: 2,
                          end: 2,
                          child: Material(
                            color: scheme.surface.withValues(alpha: 0.8),
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => history.removeRecent(m.simklId),
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: Icon(Icons.close_rounded, size: 16, semanticLabel: S.current.Srch_Remove),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The years to browse (MyAnimeList's season picker has no Simkl equivalent: Simkl browses by
/// year and decade).
class _YearsRow extends StatelessWidget {
  final ValueChanged<String> onYear;

  const _YearsRow({required this.onYear});

  @override
  Widget build(BuildContext context) {
    final years = simklYearOptions().where((y) => y != 'all').toList();
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: years.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) => Center(
          child: ActionChip(
            label: Text(SimklFilterLabels.year(years[i])),
            onPressed: () => onYear(years[i]),
          ),
        ),
      ),
    );
  }
}
