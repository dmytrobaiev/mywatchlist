import 'package:flutter/material.dart';
import 'package:mywatchlist/apps/anilist/anilist_top_bar.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_catalog.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_explore_feed.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart' show AnilistReview;
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_chips.dart' show openAnilistSearch;
import 'package:mywatchlist/widgets/Anilist/explore/anilist_explore_categories.dart';
import 'package:mywatchlist/widgets/Anilist/explore/anilist_explore_sections.dart';
import 'package:mywatchlist/widgets/Anilist/explore/anilist_explore_ui.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_reviews_feed.dart';
import 'package:mywatchlist/widgets/common/category_toggle.dart';

/// The Explore tab of the AniList app: MyAnimeList's Explore page, section for section, over
/// AniList's data. The Anime / Manga toggle, the random picks, the rankings, the genre groups
/// (genres and AniList's tag categories) and the formats as bundled picture cards, the
/// seasonal picker and the studios (anime), the latest recommendations and reviews, then
/// AniList's own: who was born today, the most loved characters and staff, and the community
/// (forum, reviews, recommendations, activity).
///
/// Nothing above the strips asks AniList anything. The strips load when they come near the
/// screen, all of a category in ONE request ([loadAnilistExploreStrip]), kept 30 minutes in
/// the app's shared cache: leaving the tab and coming back sends nothing until they expire or
/// the page is pulled to refresh. Searching lives in the search screen, as on MyAnimeList.
class AnilistExplorePage extends StatefulWidget {
  const AnilistExplorePage({
    super.key,
    this.service,
    this.catalog,
    this.embedded = false,
    this.now,
  });

  /// The AniList app's tab (no back button); a pushed page gets one.
  final bool embedded;

  /// Replaced in tests.
  final AnilistFeedsService? service;
  final AnilistCatalog? catalog;
  final DateTime Function()? now;

  @override
  State<AnilistExplorePage> createState() => _AnilistExplorePageState();
}

class _AnilistExplorePageState extends State<AnilistExplorePage> {
  String _category = 'anime';
  int _refresh = 0;
  final _scrolled = ValueNotifier<bool>(false);
  late final Future<bool> _adult = _service.discover.adultAllowed().catchError((_) => false);

  AnilistFeedsService get _service => widget.service ?? AnilistFeedsService.instance;

  @override
  void dispose() {
    _scrolled.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) _scrolled.value = n.metrics.extentBefore > 0;
    return false;
  }

  Future<List<Object>> _load(AnilistExploreStrip strip, {bool force = false}) =>
      loadAnilistExploreStrip(_service, _category, strip, force: force);

  /// Pull to refresh: every strip of the category asked again (one request), then shown.
  Future<void> _onRefresh() async {
    try {
      await _load(AnilistExploreStrip.recommendations, force: true);
    } catch (_) {
      // Each strip shows its own failure.
    }
    if (mounted) setState(() => _refresh++);
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final s = S.of(context);
    final category = _category;
    final isAnime = category == 'anime';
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
        title: Row(
          children: [
            Expanded(child: Text(s.Explore_Title, style: Theme.of(context).textTheme.titleLarge)),
            const AnilistBarActions(),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kAnilistExplorePadding, 14, kAnilistExplorePadding, 14),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: CategoryToggle<String>(
              key: const ValueKey('alx-explore-toggle'),
              fontSize: 19,
              items: [
                CategoryToggleItem(value: 'anime', label: s.Explore_Anime),
                CategoryToggleItem(value: 'manga', label: s.Explore_Manga),
              ],
              selected: category,
              onSelected: (v) => setState(() => _category = v),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
        key: const PageStorageKey('alx-explore-random'),
        child: AnilistRandomRow(category: category, service: _service.discover),
      ),
      SliverToBoxAdapter(
        child: AnilistSectionHeader(
          title: s.Explore_Rankings,
          onViewAll: () => AppRoutes.push<void>(context, AnilistRankingsScreen(category: category)),
        ),
      ),
      SliverToBoxAdapter(child: AnilistRankingsRow(category: category, now: widget.now)),
      SliverToBoxAdapter(child: AnilistSectionHeader(title: s.Genres)),
      SliverToBoxAdapter(
        child: FutureBuilder<bool>(
          future: _adult,
          builder: (context, adult) => AnilistGenreGroupsRow(
            category: category,
            adult: adult.data ?? false,
            catalog: widget.catalog,
          ),
        ),
      ),
      SliverToBoxAdapter(child: AnilistSectionHeader(title: s.Sxp_Formats)),
      SliverToBoxAdapter(child: AnilistFormatsRow(category: category)),
      if (isAnime) ...[
        SliverToBoxAdapter(child: AnilistSectionHeader(title: s.Seasonal)),
        SliverToBoxAdapter(child: AnilistSeasonPicker(now: widget.now)),
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: kAnilistExplorePadding),
            child: AnilistEntryCard(
              key: const ValueKey('alx-explore-studios'),
              icon: Icons.business_rounded,
              title: s.Exp_Studios,
              onTap: () =>
                  openAnilistSearch(context, kind: AnilistSearchKind.studios, browse: true, title: s.Exp_Studios),
            ),
          ),
        ),
      ],
      // A lazy list: a strip is built (and asks its data) only when it comes near the screen.
      SliverList.list(
        children: [
          ..._strip(
            AnilistExploreStrip.recommendations,
            s.Recommendations,
            () => openAnilistRecommendations(context, service: widget.service),
          ),
          ..._strip(AnilistExploreStrip.reviews, s.Reviews, () => openAnilistReviews(context, title: s.Reviews)),
          ..._strip(AnilistExploreStrip.birthdayCharacters, s.Alx_Birthdays_Characters, null),
          ..._strip(AnilistExploreStrip.birthdayStaff, s.Alx_Birthdays_Staff, null),
          ..._strip(
            AnilistExploreStrip.topCharacters,
            s.Ahx_Sec_Top_Characters,
            () => openAnilistSearch(context,
                kind: AnilistSearchKind.characters, browse: true, title: s.Ahx_Sec_Top_Characters),
          ),
          ..._strip(
            AnilistExploreStrip.topStaff,
            s.Ahx_Sec_Top_Staff,
            () => openAnilistSearch(context, kind: AnilistSearchKind.staff, browse: true, title: s.Ahx_Sec_Top_Staff),
          ),
          AnilistSectionHeader(title: s.Alx_Sec_Community),
          AnilistCommunityBlock(category: category),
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
              child: CustomScrollView(key: PageStorageKey('alx-explore-$category'), slivers: slivers),
            ),
          ),
          PositionedDirectional(top: 0, start: 0, end: 0, child: AnilistStatusBarScrim(scrolled: _scrolled)),
        ],
      ),
    );
  }

  List<Widget> _strip(AnilistExploreStrip strip, String title, VoidCallback? onViewAll) => [
        AnilistSectionHeader(
          key: ValueKey('alx-explore-header-${strip.name}'),
          title: title,
          onViewAll: onViewAll,
        ),
        KeyedSubtree(
          key: PageStorageKey('alx-explore-strip-${strip.name}'),
          child: AnilistAsyncSection<List<Object>>(
            reloadKey: '${strip.perCategory ? _category : 'all'}|$_refresh',
            load: () => _load(strip),
            isEmpty: (rows) => rows.isEmpty,
            skeleton: _skeleton(strip),
            builder: (context, rows) => _body(strip, rows),
          ),
        ),
      ];

  Widget _skeleton(AnilistExploreStrip strip) => switch (strip) {
        AnilistExploreStrip.reviews => const AnilistStripSkeleton(
            itemWidth: AnilistReviewCard.cardWidth,
            itemHeight: AnilistReviewCard.cardHeight,
            height: AnilistReviewCard.cardHeight),
        AnilistExploreStrip.recommendations => const AnilistStripSkeleton(
            itemWidth: AnilistRecommendationCard.cardWidth,
            itemHeight: AnilistRecommendationCard.cardHeight,
            height: AnilistRecommendationCard.cardHeight),
        _ => AnilistStripSkeleton(itemWidth: 110, itemHeight: 156, height: AnilistPersonTile.heightFor(context)),
      };

  Widget _body(AnilistExploreStrip strip, List<Object> rows) {
    switch (strip) {
      case AnilistExploreStrip.reviews:
        final items = rows.cast<AnilistReview>();
        return AnilistStrip(
          height: AnilistReviewCard.cardHeight,
          count: items.length,
          itemBuilder: (_, i) => AnilistReviewCard(review: items[i]),
        );
      case AnilistExploreStrip.recommendations:
        final items = rows.cast<AnilistRecommendationPair>();
        return AnilistStrip(
          height: AnilistRecommendationCard.cardHeight,
          count: items.length,
          itemBuilder: (_, i) => AnilistRecommendationCard(item: items[i]),
        );
      case AnilistExploreStrip.birthdayCharacters:
      case AnilistExploreStrip.birthdayStaff:
      case AnilistExploreStrip.topCharacters:
      case AnilistExploreStrip.topStaff:
        return AnilistPeopleStrip(items: rows.cast<AnilistPersonCard>());
    }
  }
}
