import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/explore/explore_widgets.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/widgets/Simkl/explore/simkl_explore_sections.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_app_bar.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_feeds.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart' show HomeSectionCache;

/// The Explore tab of the Simkl app, MyAnimeList's Explore page over Simkl's catalogue: the
/// Movies / TV shows / Anime toggle (shared with the home tab), then a random pick, trending
/// (today, this week, this month), the best titles, new premieres and coming soon, what airs
/// today (movies: what comes out), the genres and, for anime, the formats
/// ([simklExploreSections]).
///
/// Every strip loads when it scrolls near the viewport and its answer is kept for 30 minutes
/// (shared with the home rows); each header opens the whole list ([SimklFeedBrowsePage]) on
/// the same options. Searching lives in the search tab, as on MyAnimeList.
class SimklExplorePage extends StatefulWidget {
  const SimklExplorePage({super.key, this.service});

  /// Test hook; defaults to the shared Simkl discover service.
  final SimklDiscoverService? service;

  @override
  State<SimklExplorePage> createState() => _SimklExplorePageState();
}

class _SimklExplorePageState extends State<SimklExplorePage> {
  SimklKind _kind = SimklCatalogue.instance.value;
  SimklTrendingWindow _window = SimklTrendingWindow.today;
  SimklBest _best = SimklBest.all;
  SimklGenreSort _movieBest = simklMovieBestSorts.first;
  final _scrolled = ValueNotifier<bool>(false);

  SimklDiscoverService get _service => widget.service ?? SimklDiscoverService.instance;

  @override
  void initState() {
    super.initState();
    SimklCatalogue.instance.addListener(_onCatalogue);
    SimklCatalogue.instance.ensureLoaded().then((_) {
      if (mounted) _onCatalogue();
    });
  }

  @override
  void dispose() {
    SimklCatalogue.instance.removeListener(_onCatalogue);
    _scrolled.dispose();
    super.dispose();
  }

  void _onCatalogue() {
    final kind = SimklCatalogue.instance.value;
    if (kind != _kind) setState(() => _kind = kind);
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) _scrolled.value = n.metrics.extentBefore > 0;
    return false;
  }

  /// The list a section shows (and its header opens).
  SimklFeedQuery _queryOf(SimklExploreSection section) => switch (section) {
        SimklExploreSection.trending => SimklFeedQuery(SimklFeed.trending, kind: _kind, window: _window),
        SimklExploreSection.best => _kind == SimklKind.movie
            ? SimklFeedQuery(SimklFeed.genres, kind: _kind, sort: _movieBest)
            : SimklFeedQuery(SimklFeed.best, kind: _kind, best: _best),
        SimklExploreSection.premieres => SimklFeedQuery(SimklFeed.premieres, kind: _kind),
        SimklExploreSection.soon => SimklFeedQuery(SimklFeed.soon, kind: _kind),
        SimklExploreSection.airing => SimklFeedQuery(SimklFeed.airing, kind: _kind),
        SimklExploreSection.genres ||
        SimklExploreSection.formats ||
        SimklExploreSection.random =>
          SimklFeedQuery(SimklFeed.genres, kind: _kind),
      };

  /// The first page of [query], kept 30 minutes.
  Future<List<SimklMedia>> _load(SimklFeedQuery query) async {
    final kept = HomeSectionCache.fresh<List<SimklMedia>>(query.cacheKey, const Duration(minutes: 30));
    if (kept != null) return kept;
    final items = await query.loadAll(_service);
    HomeSectionCache.put(query.cacheKey, items);
    return items;
  }

  void _open(SimklFeedQuery query) => openSimklFeed(context, query, service: widget.service);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: CustomScrollView(
              key: PageStorageKey('simkl-explore-${_kind.name}'),
              slivers: [
                SliverAppBar(
                  automaticallyImplyLeading: false,
                  // Empty list does not suppress the automatic endDrawer button; a placeholder does.
                  actions: const [SizedBox.shrink()],
                  floating: true,
                  snap: true,
                  titleSpacing: 0,
                  toolbarHeight: kToolbarHeight,
                  title: SimklAppBar(title: S.of(context).Hw_Tab_Explore, transparent: true),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(kExplorePadding, 14, kExplorePadding, 14),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: SimklKindToggle(value: _kind, onChanged: SimklCatalogue.instance.pick),
                    ),
                  ),
                ),
                for (final section in simklExploreSections(_kind)) ..._section(context, section),
                SliverToBoxAdapter(child: SizedBox(height: 96 + MediaQuery.paddingOf(context).bottom)),
              ],
            ),
          ),
          PositionedDirectional(top: 0, start: 0, end: 0, child: _StatusBarScrim(scrolled: _scrolled)),
        ],
      ),
    );
  }

  List<Widget> _section(BuildContext context, SimklExploreSection section) {
    final kind = _kind;
    Widget header(String title, {bool viewAll = true}) => SliverToBoxAdapter(
          key: ValueKey('simkl-explore-header-${section.name}'),
          child: ExploreSectionHeader(title: title, onViewAll: viewAll ? () => _open(_queryOf(section)) : null),
        );
    Widget strip() {
      final query = _queryOf(section);
      return SliverToBoxAdapter(
        key: PageStorageKey('simkl-explore-strip-${section.name}'),
        child: SimklPosterStrip(reloadKey: query.cacheKey, load: () => _load(query)),
      );
    }

    switch (section) {
      case SimklExploreSection.random:
        return [
          SliverToBoxAdapter(
            key: const ValueKey('simkl-explore-random'),
            child: SimklRandomRow(kind: kind, service: widget.service),
          ),
        ];
      case SimklExploreSection.trending:
        return [
          header(S.current.Sk_Feed_Trending),
          SliverToBoxAdapter(
            child: SimklSectionChips<SimklTrendingWindow>(
              values: SimklTrendingWindow.values,
              selected: _window,
              labelOf: SimklFeedLabels.window,
              onSelected: (w) => setState(() => _window = w),
            ),
          ),
          strip(),
        ];
      case SimklExploreSection.best:
        return [
          header(simklBestTitle(kind)),
          SliverToBoxAdapter(
            child: kind == SimklKind.movie
                ? SimklSectionChips<SimklGenreSort>(
                    values: simklMovieBestSorts,
                    selected: _movieBest,
                    labelOf: SimklFeedLabels.sort,
                    onSelected: (v) => setState(() => _movieBest = v),
                  )
                : SimklSectionChips<SimklBest>(
                    values: SimklBest.values,
                    selected: _best,
                    labelOf: SimklFeedLabels.best,
                    onSelected: (b) => setState(() => _best = b),
                  ),
          ),
          strip(),
        ];
      case SimklExploreSection.premieres:
        return [header(S.current.Sk_Feed_Premieres), strip()];
      case SimklExploreSection.soon:
        return [header(S.current.Scf_Feed_Soon), strip()];
      case SimklExploreSection.airing:
        return [header(SimklFeed.airing.titleOf(kind)), strip()];
      case SimklExploreSection.genres:
        return [
          header(S.current.Genres),
          SliverToBoxAdapter(
            key: PageStorageKey('simkl-explore-strip-genres-${kind.name}'),
            child: SimklGenresRow(kind: kind, service: widget.service),
          ),
        ];
      case SimklExploreSection.formats:
        return [
          header(S.current.Sxp_Formats, viewAll: false),
          SliverToBoxAdapter(
            key: const PageStorageKey('simkl-explore-strip-formats'),
            child: SimklFormatsRow(service: widget.service),
          ),
        ];
    }
  }
}

/// Paints the status bar area with the app bar's colour, scrolled under or not (MyAnimeList's
/// Explore keeps the status bar tinted so no card is drawn under the clock).
class _StatusBarScrim extends StatelessWidget {
  final ValueListenable<bool> scrolled;

  const _StatusBarScrim({required this.scrolled});

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.paddingOf(context).top;
    if (height <= 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final bar = theme.appBarTheme;
    final base = bar.backgroundColor ?? theme.colorScheme.surface;
    final tint = bar.surfaceTintColor;
    final under = tint == null ? base : ElevationOverlay.applySurfaceTint(base, tint, bar.scrolledUnderElevation ?? 3);
    return IgnorePointer(
      child: ValueListenableBuilder<bool>(
        valueListenable: scrolled,
        builder: (context, isScrolled, _) => AnimatedContainer(
          duration: kThemeChangeDuration,
          height: height,
          color: isScrolled ? under : base,
        ),
      ),
    );
  }
}
