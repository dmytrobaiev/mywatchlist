import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_catalog.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_chips.dart' show openAnilistBrowse;
import 'package:mywatchlist/widgets/Anilist/explore/anilist_explore_images.dart';
import 'package:mywatchlist/widgets/Anilist/explore/anilist_explore_ui.dart';
import 'package:mywatchlist/widgets/Anilist/home/anilist_season_screen.dart' show anilistSeasonLabel;
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';

/// Size of a ranking, genre group or format card in a row (MyAnimeList's 140 x 104).
const double kAnilistCardWidth = 140;
const double kAnilistCardHeight = 104;

/// The ranking cards of the AniList Explore tab and search home (MyAnimeList's
/// `rankingEntries`, over AniList's sorts and filters).
enum AnilistRankingId {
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
  tvShort,
  ona,
  music,
  manga,
  oneShot,
  doujin,
  novel,
  manhwa,
  manhua,
}

/// One ranking card: what it shows and the titles it opens.
typedef AnilistRanking = ({AnilistRankingId id, String label, IconData icon, AnilistMediaQuery query, String? asset});

/// The rankings of [category] in the order the row shows them: MyAnimeList's (upcoming,
/// popular, top, airing, favourites, then by format) with AniList's trending and seasons.
/// [now] gives this and next season.
List<AnilistRanking> anilistRankings(String category, {DateTime? now}) {
  final s = S.current;
  final manga = category == 'manga';
  final c = manga ? 'manga' : 'anime';
  final (season, year) = AnilistDiscoverService.seasonOf(now ?? DateTime.now());
  final (next, nextYear) = AnilistFeedsService.nextSeason(season, year);
  AnilistRanking r(AnilistRankingId id, String label, IconData icon, AnilistMediaQuery query, {String? format}) => (
        id: id,
        label: label,
        icon: icon,
        query: query,
        asset: format != null ? AnilistExploreImages.format(c, format) : AnilistExploreImages.ranking(c, _word(id)),
      );
  AnilistMediaQuery q(String sort, {String? status, List<String> formats = const [], String? country}) =>
      AnilistMediaQuery(category: c, sort: sort, status: status, formats: formats, country: country);
  AnilistRanking byFormat(AnilistRankingId id, String label, String format) =>
      r(id, label, anilistFormatIcon(format), q('SCORE_DESC', formats: [format]), format: format);
  if (!manga) {
    return [
      r(AnilistRankingId.upcoming, s.Top_Upcoming_Anime, Icons.event_available_rounded,
          q('POPULARITY_DESC', status: 'NOT_YET_RELEASED')),
      r(AnilistRankingId.popular, s.Most_Popular_Anime, Icons.local_fire_department_rounded, q('POPULARITY_DESC')),
      r(AnilistRankingId.trending, s.Al_Sec_Trending, Icons.trending_up_rounded, q('TRENDING_DESC')),
      r(AnilistRankingId.top, s.Top_Anime_by_Score, Icons.emoji_events_rounded, q('SCORE_DESC')),
      r(AnilistRankingId.airing, s.Top_Airing_Anime, Icons.sensors_rounded, q('SCORE_DESC', status: 'RELEASING')),
      r(AnilistRankingId.season, s.Hw_Sec_Season(anilistSeasonLabel(season), '$year'), Icons.wb_sunny_outlined,
          AnilistMediaQuery(category: c, sort: 'POPULARITY_DESC', season: season, seasonYear: year)),
      r(AnilistRankingId.nextSeason, s.Hw_Sec_Season(anilistSeasonLabel(next), '$nextYear'), Icons.upcoming_outlined,
          AnilistMediaQuery(category: c, sort: 'POPULARITY_DESC', season: next, seasonYear: nextYear)),
      r(AnilistRankingId.favourites, s.All_time_Favorites, Icons.favorite_rounded, q('FAVOURITES_DESC')),
      byFormat(AnilistRankingId.movie, s.Top_Anime_Movies, 'MOVIE'),
      byFormat(AnilistRankingId.ova, s.Top_OVA, 'OVA'),
      byFormat(AnilistRankingId.special, s.Top_Specials, 'SPECIAL'),
      byFormat(AnilistRankingId.tv, s.Top_TV_Shows, 'TV'),
      byFormat(AnilistRankingId.tvShort, s.Alfx_Top_TV_Shorts, 'TV_SHORT'),
      byFormat(AnilistRankingId.ona, s.Top_ONA, 'ONA'),
      byFormat(AnilistRankingId.music, s.Alfx_Top_Music, 'MUSIC'),
    ];
  }
  return [
    r(AnilistRankingId.top, s.Top_All_Manga, Icons.emoji_events_rounded, q('SCORE_DESC')),
    r(AnilistRankingId.manga, s.Top_Manga, Icons.menu_book_rounded, q('SCORE_DESC', formats: ['MANGA'], country: 'JP'),
        format: 'MANGA'),
    byFormat(AnilistRankingId.oneShot, s.Top_Oneshots, 'ONE_SHOT'),
    r(AnilistRankingId.doujin, s.Top_Doujin, Icons.draw_rounded,
        const AnilistMediaQuery(category: 'manga', sort: 'POPULARITY_DESC', sources: ['DOUJINSHI'])),
    byFormat(AnilistRankingId.novel, s.Top_Light_Novels, 'NOVEL'),
    r(AnilistRankingId.manhwa, s.Top_Manhwa, Icons.translate_rounded, q('SCORE_DESC', country: 'KR'), format: 'MANHWA'),
    r(AnilistRankingId.manhua, s.Top_Manhua, Icons.translate_rounded, q('SCORE_DESC', country: 'CN'), format: 'MANHUA'),
    r(AnilistRankingId.popular, s.Top_Manga_Bypopularity, Icons.local_fire_department_rounded, q('POPULARITY_DESC')),
    r(AnilistRankingId.trending, s.Al_Sec_Trending, Icons.trending_up_rounded, q('TRENDING_DESC')),
    r(AnilistRankingId.publishing, s.Al_Sec_Publishing, Icons.sensors_rounded,
        q('POPULARITY_DESC', status: 'RELEASING')),
    r(AnilistRankingId.upcoming, s.Alx_Sec_Upcoming_Manga, Icons.event_available_rounded,
        q('POPULARITY_DESC', status: 'NOT_YET_RELEASED')),
    r(AnilistRankingId.favourites, s.Top_Favorite_Manga, Icons.favorite_rounded, q('FAVOURITES_DESC')),
  ];
}

/// `nextSeason` → `next_season`, the picture's file word.
String _word(Enum id) => id.name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');

Widget _rankingCard(BuildContext context, AnilistRanking e,
        {double width = kAnilistCardWidth, double height = kAnilistCardHeight}) =>
    AnilistPictureCard(
      key: ValueKey('alx-ranking-${e.query.category}-${e.id.name}'),
      asset: e.asset,
      icon: e.icon,
      label: e.label,
      width: width,
      height: height,
      onTap: () => openAnilistBrowse(context, e.label, e.query),
    );

/// The rankings of [category] as a row of picture cards (MyAnimeList's) that open the list of
/// that ranking.
class AnilistRankingsRow extends StatelessWidget {
  final String category;
  final DateTime Function()? now;

  const AnilistRankingsRow({super.key, required this.category, this.now});

  @override
  Widget build(BuildContext context) {
    final entries = anilistRankings(category, now: now?.call());
    return AnilistStrip(
      key: PageStorageKey('alx-rankings-$category'),
      height: kAnilistCardHeight,
      count: entries.length,
      itemBuilder: (context, i) => _rankingCard(context, entries[i]),
    );
  }
}

/// Every ranking of [category] as a grid of picture cards (the "view all" of the row).
class AnilistRankingsScreen extends StatelessWidget {
  final String category;

  const AnilistRankingsScreen({super.key, required this.category});

  @override
  Widget build(BuildContext context) {
    final entries = anilistRankings(category);
    return Scaffold(
      appBar: AppBar(title: Text(S.current.Explore_Rankings)),
      body: GridView.builder(
        padding: const EdgeInsets.all(kAnilistExplorePadding),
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

IconData anilistGenreIcon(String genre) => switch (genre) {
      'Action' => Icons.sports_martial_arts_rounded,
      'Adventure' => Icons.explore_rounded,
      'Comedy' => Icons.sentiment_very_satisfied_rounded,
      'Drama' => Icons.theater_comedy_rounded,
      'Ecchi' || 'Hentai' => Icons.local_fire_department_rounded,
      'Fantasy' || 'Mahou Shoujo' => Icons.auto_awesome_rounded,
      'Horror' => Icons.nightlight_rounded,
      'Mecha' || 'Sci-Fi' => Icons.rocket_launch_rounded,
      'Music' => Icons.music_note_rounded,
      'Mystery' || 'Psychological' || 'Thriller' => Icons.search_rounded,
      'Romance' => Icons.favorite_rounded,
      'Slice of Life' => Icons.local_cafe_rounded,
      'Sports' => Icons.sports_soccer_rounded,
      'Supernatural' => Icons.visibility_rounded,
      _ => Icons.category_rounded,
    };

IconData anilistFormatIcon(String format) => switch (format) {
      'TV' || 'TV_SHORT' => Icons.tv_rounded,
      'MOVIE' => Icons.movie_rounded,
      'SPECIAL' => Icons.star_rounded,
      'OVA' => Icons.album_rounded,
      'ONA' => Icons.public_rounded,
      'MUSIC' => Icons.music_note_rounded,
      'NOVEL' => Icons.auto_stories_rounded,
      'ONE_SHOT' => Icons.looks_one_rounded,
      'MANHWA' || 'MANHUA' => Icons.translate_rounded,
      _ => Icons.menu_book_rounded,
    };

/// MyAnimeList's genre groups (Genres, Themes, Demographics, Explicit genres) over AniList:
/// its genres, then its tags by their category (`Theme-…`, `Demographic`, `Cast-…`,
/// `Setting-…`, `Technical`, `Sexual Content`).
enum AnilistGenreGroupId {
  genres,
  themes,
  demographic,
  cast,
  setting,
  technical,
  sexualContent;

  /// Adult only (AniList hides these tags unless adult content is on).
  bool get isAdult => this == sexualContent;

  String get label {
    final s = S.current;
    return switch (this) {
      genres => s.Genres,
      themes => s.Explore_Genre_Themes,
      demographic => s.Explore_Genre_Demographics,
      cast => s.Alfx_Group_Cast,
      setting => s.Alfx_Group_Setting,
      technical => s.Alfx_Group_Technical,
      sexualContent => s.Alfx_Group_Sexual_Content,
    };
  }

  IconData get icon => switch (this) {
        genres => Icons.category_rounded,
        themes => Icons.palette_rounded,
        demographic => Icons.groups_rounded,
        cast => Icons.people_alt_rounded,
        setting => Icons.public_rounded,
        technical => Icons.movie_filter_rounded,
        sexualContent => Icons.eighteen_up_rating_rounded,
      };

  /// The group of an AniList tag category.
  static AnilistGenreGroupId ofTagCategory(String category) {
    final head = category.split('-').first.trim();
    return switch (head) {
      'Demographic' => demographic,
      'Cast' => cast,
      'Setting' => setting,
      'Technical' => technical,
      'Sexual Content' => sexualContent,
      _ => themes,
    };
  }
}

/// The genre groups as MyAnimeList's picture cards; a card opens the genres (or tags) of its
/// group. The row comes from the app's tables: it never waits for the network. The adult
/// group is listed only when [adult] allows it (as MyAnimeList's explicit genres).
class AnilistGenreGroupsRow extends StatelessWidget {
  final String category;
  final bool adult;
  final AnilistCatalog? catalog;

  const AnilistGenreGroupsRow({super.key, required this.category, required this.adult, this.catalog});

  @override
  Widget build(BuildContext context) {
    final groups = [
      for (final g in AnilistGenreGroupId.values)
        if (adult || !g.isAdult) g,
    ];
    return AnilistStrip(
      key: PageStorageKey('alx-genre-groups-$category'),
      height: kAnilistCardHeight,
      count: groups.length,
      itemBuilder: (context, i) {
        final g = groups[i];
        return AnilistPictureCard(
          key: ValueKey('alx-group-${g.name}'),
          asset: AnilistExploreImages.group(category, _word(g)),
          icon: g.icon,
          label: g.label,
          onTap: () => showAnilistGenreGroup(context, group: g, category: category, adult: adult, catalog: catalog),
        );
      },
    );
  }
}

/// Opens the genres (or the tags) of [group] in a sheet of picture cards, MyAnimeList's.
Future<void> showAnilistGenreGroup(
  BuildContext context, {
  required AnilistGenreGroupId group,
  required String category,
  required bool adult,
  AnilistCatalog? catalog,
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
        category: category,
        adult: adult,
        catalog: catalog ?? AnilistCatalog.instance,
        onPick: (label, query) {
          Navigator.of(sheetContext).pop();
          openAnilistBrowse(context, label, query);
        },
      ),
    ),
  );
}

class _GroupSheet extends StatefulWidget {
  final ScrollController controller;
  final AnilistGenreGroupId group;
  final String category;
  final bool adult;
  final AnilistCatalog catalog;
  final void Function(String label, AnilistMediaQuery query) onPick;

  const _GroupSheet({
    required this.controller,
    required this.group,
    required this.category,
    required this.adult,
    required this.catalog,
    required this.onPick,
  });

  @override
  State<_GroupSheet> createState() => _GroupSheetState();
}

class _GroupSheetState extends State<_GroupSheet> {
  // The genres and tags: kept a day on the device, so this is a request at most once a day.
  late final Future<AnilistCatalogData> _catalog = widget.catalog.load();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<AnilistCatalogData>(
      future: _catalog,
      initialData: widget.catalog.cached,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final slivers = <Widget>[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(kAnilistExplorePadding, 0, kAnilistExplorePadding, 12),
              child: Text(widget.group.label, style: theme.textTheme.titleLarge),
            ),
          ),
        ];
        if (widget.group == AnilistGenreGroupId.genres) {
          final genres = data == null || data.isFallback
              ? [...AnilistDiscoverService.genres, if (widget.adult) 'Hentai']
              : data.genresFor(adult: widget.adult);
          slivers.add(_grid(
            count: genres.length,
            extent: 100,
            builder: (context, i) => AnilistPictureCard(
              key: ValueKey('alx-genre-${genres[i]}'),
              asset: AnilistExploreImages.genre(widget.category, genres[i]),
              icon: anilistGenreIcon(genres[i]),
              label: genres[i],
              width: double.infinity,
              height: 100,
              onTap: () => widget.onPick(
                genres[i],
                AnilistMediaQuery(category: widget.category, sort: 'POPULARITY_DESC', genre: genres[i]),
              ),
            ),
          ));
        } else if (data == null) {
          slivers.add(const SliverToBoxAdapter(
            child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
          ));
        } else {
          // The tags of the group under their AniList sub-category (`Theme-Fantasy` → Fantasy).
          final byCategory = <String, List<AnilistTag>>{};
          for (final t in data.tagsFor(adult: widget.adult)) {
            if (AnilistGenreGroupId.ofTagCategory(t.category) != widget.group) continue;
            byCategory.putIfAbsent(t.category, () => []).add(t);
          }
          final categories = byCategory.keys.toList()..sort();
          if (categories.isEmpty) {
            slivers.add(const SliverToBoxAdapter(child: AnilistSectionNote(failed: false)));
          }
          for (final c in categories) {
            final tags = byCategory[c]!..sort((a, b) => a.name.compareTo(b.name));
            final dash = c.indexOf('-');
            final sub = dash < 0 ? c : c.substring(dash + 1);
            if (categories.length > 1) {
              slivers.add(SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(kAnilistExplorePadding, 8, kAnilistExplorePadding, 8),
                  child: Text(sub, style: theme.textTheme.titleSmall),
                ),
              ));
            }
            slivers.add(_grid(
              count: tags.length,
              extent: 64,
              builder: (context, i) => AnilistTagTile(
                key: ValueKey('alx-tag-${tags[i].name}'),
                label: tags[i].name,
                onTap: () => widget.onPick(
                  tags[i].name,
                  AnilistMediaQuery(category: widget.category, sort: 'POPULARITY_DESC', tag: tags[i].name),
                ),
              ),
            ));
          }
        }
        slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 24)));
        return CustomScrollView(controller: widget.controller, slivers: slivers);
      },
    );
  }

  Widget _grid({required int count, required double extent, required IndexedWidgetBuilder builder}) => SliverPadding(
        padding: const EdgeInsets.fromLTRB(kAnilistExplorePadding, 0, kAnilistExplorePadding, 12),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 220,
            mainAxisExtent: extent,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
          ),
          itemCount: count,
          itemBuilder: builder,
        ),
      );
}

/// A tag of a group sheet: MyAnimeList's tonal card without a picture, the name on it.
class AnilistTagTile extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const AnilistTagTile({super.key, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: scheme.onSecondaryContainer, fontSize: 14, height: 1.15),
            ),
          ),
        ),
      ),
    );
  }
}

/// The formats of [category] (TV, movie… or manga, light novel, one shot, manhwa, manhua).
List<({String format, String label, AnilistMediaQuery query})> anilistFormats(String category) {
  if (category != 'manga') {
    return [
      for (final f in AnilistFilterValues.animeFormats)
        (
          format: f,
          label: AnilistLabels.format(f),
          query: AnilistMediaQuery(category: 'anime', sort: 'POPULARITY_DESC', formats: [f]),
        ),
    ];
  }
  const m = 'manga';
  return [
    (
      format: 'MANGA',
      label: AnilistLabels.format('MANGA'),
      query: const AnilistMediaQuery(category: m, sort: 'POPULARITY_DESC', formats: ['MANGA'], country: 'JP'),
    ),
    (
      format: 'NOVEL',
      label: AnilistLabels.format('NOVEL'),
      query: const AnilistMediaQuery(category: m, sort: 'POPULARITY_DESC', formats: ['NOVEL']),
    ),
    (
      format: 'ONE_SHOT',
      label: AnilistLabels.format('ONE_SHOT'),
      query: const AnilistMediaQuery(category: m, sort: 'POPULARITY_DESC', formats: ['ONE_SHOT']),
    ),
    (
      format: 'MANHWA',
      label: S.current.Alh_Format_Manhwa,
      query: const AnilistMediaQuery(category: m, sort: 'POPULARITY_DESC', country: 'KR'),
    ),
    (
      format: 'MANHUA',
      label: S.current.Alh_Format_Manhua,
      query: const AnilistMediaQuery(category: m, sort: 'POPULARITY_DESC', country: 'CN'),
    ),
  ];
}

/// The formats of [category] as picture cards; each opens its titles by popularity.
class AnilistFormatsRow extends StatelessWidget {
  final String category;

  const AnilistFormatsRow({super.key, required this.category});

  @override
  Widget build(BuildContext context) {
    final formats = anilistFormats(category);
    return AnilistStrip(
      key: PageStorageKey('alx-formats-$category'),
      height: kAnilistCardHeight,
      count: formats.length,
      itemBuilder: (context, i) {
        final f = formats[i];
        return AnilistPictureCard(
          key: ValueKey('alx-format-${f.format}'),
          asset: AnilistExploreImages.format(category, f.format),
          icon: anilistFormatIcon(f.format),
          label: f.label,
          onTap: () => openAnilistBrowse(context, f.label, f.query),
        );
      },
    );
  }
}
