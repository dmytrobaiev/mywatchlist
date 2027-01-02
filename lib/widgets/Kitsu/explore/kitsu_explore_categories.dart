import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_browse_screen.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_explore_feed.dart';
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_images.dart';
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_ui.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';

/// Size of a ranking, category group or format card in a row (MyAnimeList's 140 x 104).
const double kKitsuCardWidth = 140;
const double kKitsuCardHeight = 104;

/// Kitsu's seasons in the year's order (`filter[season]` values).
const List<String> kKitsuSeasons = ['winter', 'spring', 'summer', 'fall'];

/// The season of [date] and its year (January to March is winter).
(String, int) kitsuSeasonOf(DateTime date) => (kKitsuSeasons[(date.month - 1) ~/ 3], date.year);

/// The season after [season] of [year].
(String, int) kitsuNextSeason(String season, int year) {
  final i = kKitsuSeasons.indexOf(season);
  return i >= 3 || i < 0 ? ('winter', year + 1) : (kKitsuSeasons[i + 1], year);
}

/// The translated name of a Kitsu season.
String kitsuSeasonLabel(String season) {
  final s = S.current;
  return switch (season) {
    'winter' => s.Explore_Season_Winter,
    'spring' => s.Explore_Season_Spring,
    'summer' => s.Explore_Season_Summer,
    'fall' => s.Explore_Season_Fall,
    _ => season,
  };
}

/// The query of the titles of [season] [year], most followed first.
KitsuMediaQuery kitsuSeasonQuery(String season, int year) =>
    KitsuMediaQuery(isAnime: true, filters: {'season': season, 'seasonYear': '$year'}, sort: '-userCount');

/// The ranking cards of the Kitsu Explore tab and search home (MyAnimeList's
/// `rankingEntries`, over Kitsu's sorts and filters).
enum KitsuRankingId {
  upcoming,
  popular,
  trending,
  top,
  airing,
  publishing,
  season,
  nextSeason,
  favourites,
  movie,
  ova,
  special,
  tv,
  ona,
  music,
  manga,
  oneshot,
  doujin,
  novel,
  manhwa,
  manhua,
  oel,
}

/// One ranking card: what it shows and the titles it opens ([trending]: Kitsu's trending list,
/// not a search).
typedef KitsuRanking = ({
  KitsuRankingId id,
  String label,
  IconData icon,
  KitsuMediaQuery query,
  bool trending,
  String? asset,
});

/// The anime subtypes of Kitsu (`filter[subtype]` values) in the Formats row's order.
const List<String> kKitsuAnimeSubtypes = ['TV', 'movie', 'OVA', 'ONA', 'special', 'music'];

/// The manga subtypes of Kitsu in the Formats row's order.
const List<String> kKitsuMangaSubtypes = ['manga', 'novel', 'manhua', 'manhwa', 'oneshot', 'doujin', 'oel'];

/// The rankings of [isAnime] in the order the row shows them: MyAnimeList's (upcoming, popular,
/// top, airing, favourites, then by format) with Kitsu's trending and seasons. [now] gives this
/// and next season.
List<KitsuRanking> kitsuRankings(bool isAnime, {DateTime? now}) {
  final s = S.current;
  final (season, year) = kitsuSeasonOf(now ?? DateTime.now());
  final (next, nextYear) = kitsuNextSeason(season, year);
  KitsuRanking r(KitsuRankingId id, String label, IconData icon, KitsuMediaQuery query,
          {String? subtype, bool trending = false}) =>
      (
        id: id,
        label: label,
        icon: icon,
        query: query,
        trending: trending,
        asset: subtype != null ? KitsuExploreImages.format(isAnime, subtype) : KitsuExploreImages.ranking(isAnime, _word(id)),
      );
  KitsuMediaQuery q(String sort, {String? status, String? subtype}) => KitsuMediaQuery(
        isAnime: isAnime,
        sort: sort,
        filters: {if (status != null) 'status': status, if (subtype != null) 'subtype': subtype},
      );
  KitsuRanking bySubtype(KitsuRankingId id, String label, String subtype) =>
      r(id, label, kitsuSubtypeIcon(subtype), q('ratingRank', subtype: subtype), subtype: subtype);
  if (isAnime) {
    return [
      r(KitsuRankingId.upcoming, s.Top_Upcoming_Anime, Icons.event_available_rounded, q('-userCount', status: 'upcoming')),
      r(KitsuRankingId.popular, s.Most_Popular_Anime, Icons.local_fire_department_rounded, q('-userCount')),
      r(KitsuRankingId.trending, s.Kitsu_Trending, Icons.trending_up_rounded, q('-userCount'), trending: true),
      r(KitsuRankingId.top, s.Top_Anime_by_Score, Icons.emoji_events_rounded, q('ratingRank')),
      r(KitsuRankingId.airing, s.Top_Airing_Anime, Icons.sensors_rounded, q('ratingRank', status: 'current')),
      r(KitsuRankingId.season, s.Hw_Sec_Season(kitsuSeasonLabel(season), '$year'), Icons.wb_sunny_outlined,
          kitsuSeasonQuery(season, year)),
      r(KitsuRankingId.nextSeason, s.Hw_Sec_Season(kitsuSeasonLabel(next), '$nextYear'), Icons.upcoming_outlined,
          kitsuSeasonQuery(next, nextYear)),
      r(KitsuRankingId.favourites, s.All_time_Favorites, Icons.favorite_rounded, q('-favoritesCount')),
      bySubtype(KitsuRankingId.movie, s.Top_Anime_Movies, 'movie'),
      bySubtype(KitsuRankingId.ova, s.Top_OVA, 'OVA'),
      bySubtype(KitsuRankingId.special, s.Top_Specials, 'special'),
      bySubtype(KitsuRankingId.tv, s.Top_TV_Shows, 'TV'),
      bySubtype(KitsuRankingId.ona, s.Top_ONA, 'ONA'),
      bySubtype(KitsuRankingId.music, s.Alfx_Top_Music, 'music'),
    ];
  }
  return [
    r(KitsuRankingId.top, s.Top_All_Manga, Icons.emoji_events_rounded, q('ratingRank')),
    bySubtype(KitsuRankingId.manga, s.Top_Manga, 'manga'),
    bySubtype(KitsuRankingId.oneshot, s.Top_Oneshots, 'oneshot'),
    bySubtype(KitsuRankingId.doujin, s.Top_Doujin, 'doujin'),
    bySubtype(KitsuRankingId.novel, s.Top_Light_Novels, 'novel'),
    bySubtype(KitsuRankingId.manhwa, s.Top_Manhwa, 'manhwa'),
    bySubtype(KitsuRankingId.manhua, s.Top_Manhua, 'manhua'),
    bySubtype(KitsuRankingId.oel, s.Kse_Top_Oel, 'oel'),
    r(KitsuRankingId.popular, s.Top_Manga_Bypopularity, Icons.local_fire_department_rounded, q('-userCount')),
    r(KitsuRankingId.trending, s.Kitsu_Trending_Manga, Icons.trending_up_rounded, q('-userCount'), trending: true),
    r(KitsuRankingId.publishing, s.Al_Sec_Publishing, Icons.sensors_rounded, q('-userCount', status: 'current')),
    r(KitsuRankingId.upcoming, s.Alx_Sec_Upcoming_Manga, Icons.event_available_rounded,
        q('-userCount', status: 'upcoming')),
    r(KitsuRankingId.favourites, s.Top_Favorite_Manga, Icons.favorite_rounded, q('-favoritesCount')),
  ];
}

/// `nextSeason` → `next_season`, the picture's file word.
String _word(Enum id) => id.name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');

/// Opens the titles of a ranking card.
void openKitsuRanking(BuildContext context, KitsuRanking e) => e.trending
    ? openKitsuTrending(context, isAnime: e.query.isAnime, title: e.label)
    : openKitsuBrowse(context, e.label, e.query);

Widget _rankingCard(BuildContext context, KitsuRanking e,
        {double width = kKitsuCardWidth, double height = kKitsuCardHeight}) =>
    KitsuPictureCard(
      key: ValueKey('kse-ranking-${e.query.isAnime ? 'anime' : 'manga'}-${e.id.name}'),
      asset: e.asset,
      icon: e.icon,
      label: e.label,
      width: width,
      height: height,
      onTap: () => openKitsuRanking(context, e),
    );

/// The rankings of [isAnime] as a row of picture cards (MyAnimeList's) that open the list of
/// that ranking.
class KitsuRankingsRow extends StatelessWidget {
  final bool isAnime;
  final DateTime Function()? now;

  const KitsuRankingsRow({super.key, required this.isAnime, this.now});

  @override
  Widget build(BuildContext context) {
    final entries = kitsuRankings(isAnime, now: now?.call());
    return KitsuStrip(
      key: PageStorageKey('kse-rankings-$isAnime'),
      height: kKitsuCardHeight,
      count: entries.length,
      itemBuilder: (context, i) => _rankingCard(context, entries[i]),
    );
  }
}

/// Every ranking of [isAnime] as a grid of picture cards (the "view all" of the row).
class KitsuRankingsScreen extends StatelessWidget {
  final bool isAnime;

  const KitsuRankingsScreen({super.key, required this.isAnime});

  @override
  Widget build(BuildContext context) {
    final entries = kitsuRankings(isAnime);
    return Scaffold(
      appBar: AppBar(title: Text(S.current.Explore_Rankings)),
      body: GridView.builder(
        padding: const EdgeInsets.all(kKitsuExplorePadding),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 220,
          mainAxisExtent: 112,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: entries.length,
        itemBuilder: (context, i) => _rankingCard(context, entries[i], width: double.infinity, height: 112),
      ),
    );
  }
}

IconData kitsuSubtypeIcon(String subtype) => switch (subtype.toLowerCase()) {
      'tv' => Icons.tv_rounded,
      'movie' => Icons.movie_rounded,
      'special' => Icons.star_rounded,
      'ova' => Icons.album_rounded,
      'ona' => Icons.public_rounded,
      'music' => Icons.music_note_rounded,
      'novel' => Icons.auto_stories_rounded,
      'oneshot' => Icons.looks_one_rounded,
      'manhwa' || 'manhua' => Icons.translate_rounded,
      'doujin' => Icons.draw_rounded,
      'oel' => Icons.language_rounded,
      _ => Icons.menu_book_rounded,
    };

/// MyAnimeList's genre groups over Kitsu's category tree: the root categories that hold the
/// others (Elements, Themes, Setting, Target demographics, Dynamic). Kitsu's other roots are
/// loose adult tags or content warnings: left out, as MyAnimeList leaves out its explicit
/// genres.
enum KitsuCategoryGroup {
  elements('elements'),
  themes('themes'),
  setting('setting'),
  demographics('target-demographics'),
  dynamic('dynamic');

  const KitsuCategoryGroup(this.slug);

  /// Kitsu slug of the root category.
  final String slug;

  String get label {
    final s = S.current;
    return switch (this) {
      elements => s.Kse_Group_Elements,
      themes => s.Explore_Genre_Themes,
      setting => s.Alfx_Group_Setting,
      demographics => s.Explore_Genre_Demographics,
      dynamic => s.Kse_Group_Dynamic,
    };
  }

  IconData get icon => switch (this) {
        elements => Icons.category_rounded,
        themes => Icons.palette_rounded,
        setting => Icons.public_rounded,
        demographics => Icons.groups_rounded,
        dynamic => Icons.auto_graph_rounded,
      };
}

/// The query of the titles of category [slug], most followed first.
KitsuMediaQuery kitsuCategoryQuery(bool isAnime, String slug) =>
    KitsuMediaQuery(isAnime: isAnime, filters: {'categories': slug}, sort: '-userCount');

/// The category groups as MyAnimeList's picture cards; a card opens the categories of its
/// group. The row comes from the app's tables: it never waits for the network.
class KitsuCategoryGroupsRow extends StatelessWidget {
  final bool isAnime;
  final KitsuExploreFeed? feed;

  const KitsuCategoryGroupsRow({super.key, required this.isAnime, this.feed});

  @override
  Widget build(BuildContext context) {
    const groups = KitsuCategoryGroup.values;
    return KitsuStrip(
      key: PageStorageKey('kse-groups-$isAnime'),
      height: kKitsuCardHeight,
      count: groups.length,
      itemBuilder: (context, i) {
        final g = groups[i];
        return KitsuPictureCard(
          key: ValueKey('kse-group-${g.name}'),
          asset: KitsuExploreImages.group(isAnime, g.name),
          icon: g.icon,
          label: g.label,
          onTap: () => showKitsuCategoryGroup(context, group: g, isAnime: isAnime, feed: feed),
        );
      },
    );
  }
}

/// Opens the categories of [group] in a sheet of tiles (MyAnimeList's genre sheet): its
/// categories, then those that hold others under their own heading.
Future<void> showKitsuCategoryGroup(
  BuildContext context, {
  required KitsuCategoryGroup group,
  required bool isAnime,
  KitsuExploreFeed? feed,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (_, controller) => _GroupSheet(
        controller: controller,
        group: group,
        feed: feed ?? KitsuExploreFeed.instance,
        onPick: (c) {
          Navigator.of(sheetContext).pop();
          openKitsuBrowse(context, c.title, kitsuCategoryQuery(isAnime, c.slug), trendingCategoryId: c.id);
        },
      ),
    ),
  );
}

class _GroupSheet extends StatefulWidget {
  final ScrollController controller;
  final KitsuCategoryGroup group;
  final KitsuExploreFeed feed;
  final ValueChanged<KitsuCategoryNode> onPick;

  const _GroupSheet({required this.controller, required this.group, required this.feed, required this.onPick});

  @override
  State<_GroupSheet> createState() => _GroupSheetState();
}

class _GroupSheetState extends State<_GroupSheet> {
  // The tree: kept a week in memory and on the device, so this is a request at most once a week.
  late Future<KitsuCategoryTree> _tree = widget.feed.categoryTree();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<KitsuCategoryTree>(
      future: _tree,
      builder: (context, snapshot) {
        final slivers = <Widget>[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(kKitsuExplorePadding, 0, kKitsuExplorePadding, 12),
              child: Text(widget.group.label, style: theme.textTheme.titleLarge),
            ),
          ),
        ];
        final tree = snapshot.data;
        if (snapshot.hasError) {
          slivers.add(SliverToBoxAdapter(
            child: KitsuSectionNote(
              failed: true,
              onRetry: () => setState(() => _tree = widget.feed.categoryTree()),
            ),
          ));
        } else if (tree == null) {
          slivers.add(const SliverToBoxAdapter(
            child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
          ));
        } else {
          final top = tree.childrenOf(widget.group.slug);
          if (top.isEmpty) slivers.add(const SliverToBoxAdapter(child: KitsuSectionNote(failed: false)));
          slivers.add(_grid(top));
          for (final parent in top) {
            final kids = tree.childrenOf(parent.slug);
            if (kids.isEmpty) continue;
            slivers.add(SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(kKitsuExplorePadding, 8, kKitsuExplorePadding, 8),
                child: Text(parent.title, style: theme.textTheme.titleSmall),
              ),
            ));
            slivers.add(_grid(kids));
          }
        }
        slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 24)));
        return CustomScrollView(controller: widget.controller, slivers: slivers);
      },
    );
  }

  Widget _grid(List<KitsuCategoryNode> items) => SliverPadding(
        padding: const EdgeInsets.fromLTRB(kKitsuExplorePadding, 0, kKitsuExplorePadding, 12),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 220,
            mainAxisExtent: 64,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
          ),
          itemCount: items.length,
          itemBuilder: (context, i) => KitsuTagTile(
            key: ValueKey('kse-category-${items[i].slug}'),
            label: items[i].title,
            onTap: () => widget.onPick(items[i]),
          ),
        ),
      );
}

/// The formats of [isAnime] as picture cards; each opens its titles by popularity.
class KitsuFormatsRow extends StatelessWidget {
  final bool isAnime;

  const KitsuFormatsRow({super.key, required this.isAnime});

  @override
  Widget build(BuildContext context) {
    final subtypes = isAnime ? kKitsuAnimeSubtypes : kKitsuMangaSubtypes;
    return KitsuStrip(
      key: PageStorageKey('kse-formats-$isAnime'),
      height: kKitsuCardHeight,
      count: subtypes.length,
      itemBuilder: (context, i) {
        final f = subtypes[i];
        final label = KitsuMediaFormat.subtype(f);
        return KitsuPictureCard(
          key: ValueKey('kse-format-$f'),
          asset: KitsuExploreImages.format(isAnime, f),
          icon: kitsuSubtypeIcon(f),
          label: label,
          onTap: () => openKitsuBrowse(
            context,
            label,
            KitsuMediaQuery(isAnime: isAnime, filters: {'subtype': f}, sort: '-userCount'),
          ),
        );
      },
    );
  }
}
