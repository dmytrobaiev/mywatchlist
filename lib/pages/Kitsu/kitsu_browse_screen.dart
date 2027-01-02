import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_search_service.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart';
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_ui.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_results.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_view.dart';

/// Opens the titles of [query] under [title] (a ranking, a format, a category, a season): the
/// Kitsu search in browse mode, its filters and order at hand.
Future<void> openKitsuBrowse(BuildContext context, String title, KitsuMediaQuery query, {String? trendingCategoryId}) =>
    AppRoutes.push<void>(context, KitsuBrowseScreen(title: title, query: query, trendingCategoryId: trendingCategoryId));

/// Opens Kitsu's trending anime or manga.
Future<void> openKitsuTrending(BuildContext context, {required bool isAnime, String? title}) =>
    AppRoutes.push<void>(context, KitsuTrendingScreen(isAnime: isAnime, title: title));

/// The titles of one Kitsu search as an endless list (a home row's "View all", a category, a
/// ranking), or, with [searchable], the search screen. Both are [KitsuSearchView]: the browse
/// page shows its title until something is typed, with the filter sheet and the layout toggle.
class KitsuBrowseScreen extends StatelessWidget {
  final String title;
  final KitsuMediaQuery query;
  final bool searchable;

  /// Kitsu category id: a "Trending in <title>" row tops the list.
  final String? trendingCategoryId;

  /// Test hook.
  final KitsuSearchService? service;

  const KitsuBrowseScreen({
    super.key,
    required this.title,
    required this.query,
    this.searchable = false,
    this.trendingCategoryId,
    this.service,
  });

  /// The search screen of the Kitsu catalogue.
  factory KitsuBrowseScreen.search({Key? key, bool isAnime = true}) => KitsuBrowseScreen(
        key: key,
        title: S.current.Kitsu_Search_Title,
        query: KitsuMediaQuery(isAnime: isAnime),
        searchable: true,
      );

  @override
  Widget build(BuildContext context) {
    if (searchable) return KitsuSearchView(query: query, service: service);
    final category = trendingCategoryId;
    return KitsuSearchView(
      title: title,
      query: query,
      browse: true,
      service: service,
      header: category == null
          ? null
          : KitsuTrendingRow(
              key: ValueKey('kse-trending-$category-${query.isAnime}'),
              title: S.current.Kitsu_Trending_In(title),
              isAnime: query.isAnime,
              categoryId: category,
              service: service,
            ),
    );
  }
}

/// A row of Kitsu's trending titles (of one category); nothing when Kitsu trends none.
class KitsuTrendingRow extends StatelessWidget {
  final String title;
  final bool isAnime;
  final String? categoryId;
  final KitsuSearchService? service;

  const KitsuTrendingRow({super.key, required this.title, required this.isAnime, this.categoryId, this.service});

  @override
  Widget build(BuildContext context) {
    return KitsuAsyncSection<List<KitsuMedia>>(
      reloadKey: '$isAnime|$categoryId',
      load: () => (service ?? KitsuSearchService.instance).trending(isAnime: isAnime, categoryId: categoryId),
      isEmpty: (items) => items.isEmpty,
      hideWhenEmpty: true,
      skeleton: KitsuStripSkeleton(itemHeight: kitsuStripCardHeight(context)),
      builder: (context, items) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KitsuSectionHeader(title: title),
          KitsuStrip(
            height: kitsuStripCardHeight(context),
            gap: 0,
            count: items.length,
            itemBuilder: (context, i) => SizedBox(
              width: kKitsuStripCardWidth + 12,
              child: KitsuTitleCard.media(items[i], key: ValueKey('kse-trending-${items[i].id}')),
            ),
          ),
        ],
      ),
    );
  }
}

/// Kitsu's trending anime or manga (one list of 20, Kitsu's order) as a grid of title cards.
class KitsuTrendingScreen extends StatefulWidget {
  final bool isAnime;
  final String? title;
  final KitsuSearchService? service;

  const KitsuTrendingScreen({super.key, required this.isAnime, this.title, this.service});

  @override
  State<KitsuTrendingScreen> createState() => _KitsuTrendingScreenState();
}

class _KitsuTrendingScreenState extends State<KitsuTrendingScreen> {
  late Future<List<KitsuMedia>> _items = _load();

  Future<List<KitsuMedia>> _load({bool force = false}) =>
      (widget.service ?? KitsuSearchService.instance).trending(isAnime: widget.isAnime, force: force);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title ?? (widget.isAnime ? s.Kitsu_Trending : s.Kitsu_Trending_Manga))),
      body: FutureBuilder<List<KitsuMedia>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: KitsuSectionNote(failed: true, onRetry: () => setState(() => _items = _load(force: true))),
            );
          }
          final items = snapshot.data;
          if (items == null) return const Center(child: CircularProgressIndicator());
          if (items.isEmpty) return const Center(child: KitsuSectionNote(failed: false));
          return RefreshIndicator(
            onRefresh: () async {
              final next = _load(force: true);
              setState(() => _items = next);
              await next.catchError((_) => const <KitsuMedia>[]);
            },
            child: CustomScrollView(
              slivers: [
                KitsuTitleSliverGrid(
                  itemCount: items.length,
                  itemBuilder: (context, i) => kitsuResultCard(
                    items[i],
                    key: ValueKey('kse-trending-grid-${items[i].id}'),
                    onOpen: () => openKitsuMedia(context, items[i]),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
