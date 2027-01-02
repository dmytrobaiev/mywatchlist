import 'package:flutter/material.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_top_bar.dart' show KitsuBarActions;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_search_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_explore_feed.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart' show KitsuCardScope;
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_categories.dart';
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_sections.dart';
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_ui.dart';
import 'package:mywatchlist/widgets/common/category_toggle.dart';

/// The Explore tab of the Kitsu app: MyAnimeList's Explore page, section for section, over
/// Kitsu's data. The Anime / Manga toggle, the random picks, the rankings, Kitsu's category
/// groups and the formats as bundled picture cards, the seasonal picker (anime), then Kitsu's
/// own: the most liked reactions of the titles trending now, what the people the user follows
/// are watching, and the community (feed, news, groups). Kitsu gives no popularity for
/// characters or people, so there is no "top characters" strip.
///
/// Nothing above the strips asks Kitsu anything. The strips load when they come near the
/// screen, all of them in ONE GraphQL request ([KitsuExploreFeed.strips]), kept 30 minutes in
/// memory and on the device: leaving the tab and coming back (or restarting the app) sends
/// nothing until they expire or the page is pulled to refresh. Searching lives in the search
/// screen (the search button of the bar), as on MyAnimeList.
class KitsuExplorePage extends StatefulWidget {
  const KitsuExplorePage({
    super.key,
    this.embedded = false,
    this.feed,
    this.catalog,
    this.now,
    this.barActions = const KitsuBarActions(showSearch: false),
  });

  /// The Kitsu buttons of the bar (settings, account); replaced in tests.
  final Widget barActions;

  /// The Kitsu app's tab (no back button); a pushed page gets one.
  final bool embedded;

  /// Replaced in tests.
  final KitsuExploreFeed? feed;
  final KitsuCatalog? catalog;
  final DateTime Function()? now;

  @override
  State<KitsuExplorePage> createState() => _KitsuExplorePageState();
}

class _KitsuExplorePageState extends State<KitsuExplorePage> {
  bool _isAnime = true;
  int _refresh = 0;
  final _scrolled = ValueNotifier<bool>(false);

  KitsuExploreFeed get _feed => widget.feed ?? KitsuExploreFeed.instance;

  @override
  void dispose() {
    _scrolled.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) _scrolled.value = n.metrics.extentBefore > 0;
    return false;
  }

  Future<KitsuExploreStrips> _load({bool force = false}) =>
      _feed.strips(isAnime: _isAnime, signedIn: KitsuCardScope.of(context).signedIn, force: force);

  /// Pull to refresh: the strips asked again (one request), then shown.
  Future<void> _onRefresh() async {
    try {
      await _load(force: true);
    } catch (_) {
      // Each strip shows its own failure.
    }
    if (mounted) setState(() => _refresh++);
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final s = S.of(context);
    final isAnime = _isAnime;
    final signedIn = KitsuCardScope.of(context).signedIn;
    final canPop = !widget.embedded && (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);
    final slivers = <Widget>[
      SliverAppBar(
        automaticallyImplyLeading: canPop,
        // Empty list does not suppress the automatic endDrawer button; a placeholder does.
        actions: const [SizedBox.shrink()],
        floating: true,
        snap: true,
        titleSpacing: canPop ? 0 : 16,
        toolbarHeight: kToolbarHeight,
        backgroundColor: Colors.transparent,
        title: Row(
          children: [
            Expanded(child: Text(s.Explore_Title, style: Theme.of(context).textTheme.titleLarge)),
            IconButton(
              key: const ValueKey('kse-explore-search'),
              tooltip: s.Search,
              icon: const Icon(Icons.search_rounded),
              onPressed: () => AppRoutes.push<void>(context, const KitsuSearchPage()),
            ),
            widget.barActions,
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kKitsuExplorePadding, 14, kKitsuExplorePadding, 14),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: CategoryToggle<bool>(
              key: const ValueKey('kse-explore-toggle'),
              fontSize: 19,
              items: [
                CategoryToggleItem(value: true, label: s.Explore_Anime),
                CategoryToggleItem(value: false, label: s.Explore_Manga),
              ],
              selected: isAnime,
              onSelected: (v) => setState(() => _isAnime = v),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
        key: const PageStorageKey('kse-explore-random'),
        child: KitsuRandomRow(isAnime: isAnime, feed: widget.feed, catalog: widget.catalog),
      ),
      SliverToBoxAdapter(
        child: KitsuSectionHeader(
          title: s.Explore_Rankings,
          onViewAll: () => AppRoutes.push<void>(context, KitsuRankingsScreen(isAnime: isAnime)),
        ),
      ),
      SliverToBoxAdapter(child: KitsuRankingsRow(isAnime: isAnime, now: widget.now)),
      SliverToBoxAdapter(child: KitsuSectionHeader(title: s.Kitsu_Categories)),
      SliverToBoxAdapter(child: KitsuCategoryGroupsRow(isAnime: isAnime, feed: widget.feed)),
      SliverToBoxAdapter(child: KitsuSectionHeader(title: s.Sxp_Formats)),
      SliverToBoxAdapter(child: KitsuFormatsRow(isAnime: isAnime)),
      if (isAnime) ...[
        SliverToBoxAdapter(child: KitsuSectionHeader(title: s.Seasonal)),
        SliverToBoxAdapter(child: KitsuSeasonPicker(now: widget.now)),
      ],
      // A lazy list: a strip is built (and asks its data) only when it comes near the screen;
      // both strips share the one request.
      SliverList.list(
        children: [
          // A list always builds its first child, even far below the screen: an empty one keeps
          // the first strip (and its request) waiting until it comes near.
          const SizedBox.shrink(),
          KeyedSubtree(
            key: PageStorageKey('kse-explore-strip-reactions-$isAnime'),
            child: _strip(
              key: 'reactions',
              title: s.Kse_Sec_Reactions,
              skeleton: const KitsuStripSkeleton(
                  itemWidth: KitsuReactionCard.cardWidth, itemHeight: KitsuReactionCard.cardHeight),
              isEmpty: (d) => d.reactions.isEmpty,
              builder: (d) => KitsuReactionsStrip(items: d.reactions),
            ),
          ),
          if (signedIn)
            KeyedSubtree(
              key: PageStorageKey('kse-explore-strip-following-$isAnime'),
              child: _strip(
                key: 'following',
                title: s.Kitsu_Following_Trending,
                skeleton: KitsuStripSkeleton(itemHeight: kitsuStripCardHeight(context)),
                isEmpty: (d) => d.following.isEmpty,
                builder: (d) => KitsuExploreTitleStrip(items: d.following),
              ),
            ),
          KitsuSectionHeader(title: s.Alx_Sec_Community),
          const KitsuCommunityBlock(),
        ],
      ),
      SliverToBoxAdapter(child: SizedBox(height: 96 + MediaQuery.paddingOf(context).bottom)),
    ];
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: RefreshIndicator(
              onRefresh: _onRefresh,
              child: CustomScrollView(key: PageStorageKey('kse-explore-$isAnime'), slivers: slivers),
            ),
          ),
          PositionedDirectional(top: 0, start: 0, end: 0, child: KitsuStatusBarScrim(scrolled: _scrolled)),
        ],
      ),
    );
  }

  /// A strip of the bottom: its header and its data, drawn only when Kitsu has some (a header
  /// over nothing is useless text).
  Widget _strip({
    required String key,
    required String title,
    required Widget skeleton,
    required bool Function(KitsuExploreStrips data) isEmpty,
    required Widget Function(KitsuExploreStrips data) builder,
  }) =>
      KitsuAsyncSection<KitsuExploreStrips>(
        key: ValueKey('kse-explore-$key-$_isAnime'),
        reloadKey: '$_isAnime|$_refresh',
        load: _load,
        isEmpty: isEmpty,
        hideWhenEmpty: true,
        skeleton: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [KitsuSectionHeader(title: title), skeleton],
        ),
        builder: (context, data) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [KitsuSectionHeader(key: ValueKey('kse-explore-header-$key'), title: title), builder(data)],
        ),
      );
}
