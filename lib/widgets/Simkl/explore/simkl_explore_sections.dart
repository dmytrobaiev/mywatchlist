import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_filters.dart';
import 'package:mywatchlist/pages/Simkl/simkl_feed_browse_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_search_all_page.dart';
import 'package:mywatchlist/screens/explore/explore_widgets.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/widgets/Simkl/explore/simkl_explore_images.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_feeds.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_states.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/custombutton.dart' show ShadowButton;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The sections of the Simkl Explore tab, in the order they are shown.
enum SimklExploreSection { random, trending, best, premieres, soon, airing, genres, formats }

/// The sections of [kind]: the MyAnimeList Explore tab's layout (a random pick first, then the
/// rankings and the genres) over what Simkl has for that catalogue. Movies have no premieres,
/// no coming soon list and no formats; their best list is the top ranked genre browse.
List<SimklExploreSection> simklExploreSections(SimklKind kind) => switch (kind) {
      SimklKind.anime => SimklExploreSection.values,
      SimklKind.tv => const [
          SimklExploreSection.random,
          SimklExploreSection.trending,
          SimklExploreSection.best,
          SimklExploreSection.premieres,
          SimklExploreSection.soon,
          SimklExploreSection.airing,
          SimklExploreSection.genres,
        ],
      SimklKind.movie => const [
          SimklExploreSection.random,
          SimklExploreSection.trending,
          SimklExploreSection.best,
          SimklExploreSection.airing,
          SimklExploreSection.genres,
        ],
    };

/// The orders the "Best" section of movies offers (Simkl has no best list of movies: the genre
/// browse sorted).
const List<SimklGenreSort> simklMovieBestSorts = [
  SimklGenreSort.rank,
  SimklGenreSort.voted,
  SimklGenreSort.popularAll,
];

/// Title of the "Best" section of [kind].
String simklBestTitle(SimklKind kind) => switch (kind) {
      SimklKind.anime => S.current.Scf_Feed_Best,
      SimklKind.tv => S.current.Sxp_Best_Shows,
      SimklKind.movie => S.current.Sxp_Best_Movies,
    };

/// Opens the whole list of a section ([SimklFeedBrowsePage]) on [query].
Future<void> openSimklFeed(BuildContext context, SimklFeedQuery query, {SimklDiscoverService? service}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SimklFeedBrowsePage(initial: query, service: service),
    ));

/// A horizontal list at the Explore margins.
class SimklStrip extends StatelessWidget {
  final double height;
  final int count;
  final double gap;
  final IndexedWidgetBuilder itemBuilder;

  const SimklStrip({super.key, required this.height, required this.count, required this.itemBuilder, this.gap = 10});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: kExplorePadding),
          itemCount: count,
          separatorBuilder: (_, __) => SizedBox(width: gap),
          itemBuilder: itemBuilder,
        ),
      );
}

/// A strip of posters of one Simkl list, loaded when it is first built.
class SimklPosterStrip extends StatelessWidget {
  final String reloadKey;
  final Future<List<SimklMedia>> Function() load;
  final void Function(SimklMedia media)? onOpen;

  const SimklPosterStrip({super.key, required this.reloadKey, required this.load, this.onOpen});

  static const double cardWidth = 116;

  @override
  Widget build(BuildContext context) {
    return AsyncSection<List<SimklMedia>>(
      reloadKey: reloadKey,
      load: load,
      isEmpty: (list) => list.isEmpty,
      skeleton: const SimklRowSkeleton(cardWidth: cardWidth),
      builder: (context, list) {
        final shown = list.take(30).toList();
        return SimklStrip(
          height: SimklPosterRow.heightFor(context, cardWidth),
          count: shown.length,
          itemBuilder: (context, i) => SimklPosterCard(
            media: shown[i],
            width: cardWidth,
            onTap: () => onOpen != null ? onOpen!(shown[i]) : openSimklMedia(context, shown[i]),
          ),
        );
      },
    );
  }
}

/// A row of small choice chips under a section header (trending period, best bucket).
class SimklSectionChips<T> extends StatelessWidget {
  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onSelected;

  const SimklSectionChips({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 44,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(kExplorePadding, 0, kExplorePadding, 6),
          itemCount: values.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) => Center(
            child: ChoiceChip(
              label: Text(labelOf(values[i])),
              selected: values[i] == selected,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onSelected(values[i]),
            ),
          ),
        ),
      );
}

/// Where a Simkl random pick comes from.
enum SimklRandomSource {
  /// Any title of the catalogue's trending and best lists.
  anywhere,

  /// The user's Watching list (not for movies).
  inProgress,

  /// The user's Plan to watch list.
  planned,

  /// The user's On hold list (not for movies).
  onHold;

  ListEntryStatus? get status => switch (this) {
        anywhere => null,
        inProgress => ListEntryStatus.current,
        planned => ListEntryStatus.planned,
        onHold => ListEntryStatus.onHold,
      };

  String get label => switch (this) {
        anywhere => S.current.Random,
        inProgress => S.current.Watching,
        planned => S.current.Plan_To_Watch,
        onHold => S.current.On_Hold,
      };

  /// The sources of [kind]: a movie is never in progress nor on hold.
  static List<SimklRandomSource> of(SimklKind kind) =>
      kind == SimklKind.movie ? const [anywhere, planned] : values;
}

/// The pool a random pick of [source] draws from: the catalogue's trending titles of the month
/// and its best titles, or the user's list of that status.
Future<List<SimklMedia>> simklRandomPool(
  SimklKind kind,
  SimklRandomSource source, {
  SimklDiscoverService? service,
  SimklListService? list,
}) async {
  final status = source.status;
  if (status == null) {
    final s = service ?? SimklDiscoverService.instance;
    final best = kind == SimklKind.movie
        ? s.byGenre(kind: kind, sort: SimklGenreSort.rank).then((p) => p.items)
        : s.best(kind: kind);
    final lists = await Future.wait([
      s.trending(window: SimklTrendingWindow.month, kind: kind),
      best.catchError((Object _) => const <SimklMedia>[]),
    ]);
    final seen = <int>{};
    return [
      for (final l in lists)
        for (final m in l)
          if (seen.add(m.simklId)) m,
    ];
  }
  final entries = await (list ?? SimklListService.of(kind)).entries();
  return [
    for (final e in entries)
      if (e.status == status)
        SimklMedia(simklId: e.id, kind: kind, title: e.title, posterUrl: e.imageUrl),
  ];
}

/// Row of "surprise me" buttons, MyAnimeList's: any title, then one of the user's Watching,
/// Plan to watch and On hold lists.
class SimklRandomRow extends StatelessWidget {
  final SimklKind kind;
  final SimklDiscoverService? service;

  const SimklRandomRow({super.key, required this.kind, this.service});

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.of(context);
    Widget button(SimklRandomSource source) {
      final (icon, color) = switch (source) {
        SimklRandomSource.anywhere => (Icons.shuffle_rounded, tokens.success.color),
        SimklRandomSource.inProgress => (Icons.tv_rounded, tokens.score.color),
        SimklRandomSource.planned => (Icons.history_rounded, tokens.planned.color),
        SimklRandomSource.onHold => (Icons.pause_circle_outline_rounded, tokens.onHold.color),
      };
      return ShadowButton(
        onPressed: () => pickSimklRandom(context, kind, source, service: service),
        elevation: 2,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 26, color: color),
            const SizedBox(width: 10),
            Text(source.label, style: const TextStyle(fontSize: 13)),
          ],
        ),
      );
    }

    final sources = SimklRandomSource.of(kind);
    return Center(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: kExplorePadding, vertical: 3),
        child: Row(
          children: [
            for (var i = 0; i < sources.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              button(sources[i]),
            ],
          ],
        ),
      ),
    );
  }
}

/// Picks a random title of [kind] from [source] and opens it, with a progress dialog while the
/// pool loads and a message when it fails or is empty.
Future<void> pickSimklRandom(
  BuildContext context,
  SimklKind kind,
  SimklRandomSource source, {
  SimklDiscoverService? service,
  math.Random? random,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (source.status != null && !simklSignedIn) {
    messenger.showSnackBar(SnackBar(content: Text(S.current.Sxp_Sign_In_To_Pick), behavior: SnackBarBehavior.floating));
    return;
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  final text = source == SimklRandomSource.anywhere
      ? S.current.Sxp_Picking_Random
      : S.current.Explore_Picking_From(source.label);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
            const SizedBox(width: 20),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    ),
  );
  SimklMedia? picked;
  String? error;
  try {
    final pool = await simklRandomPool(kind, source, service: service);
    if (pool.isEmpty) {
      error = source == SimklRandomSource.anywhere
          ? S.current.Couldnt_connect_network
          : S.current.Explore_Nothing_In_List(source.label);
    } else {
      picked = pool[(random ?? math.Random()).nextInt(pool.length)];
    }
  } catch (_) {
    error = S.current.Couldnt_connect_network;
  }
  navigator.pop();
  if (!context.mounted) return;
  if (picked != null) {
    await openSimklMedia(context, picked);
  } else if (error != null) {
    messenger.showSnackBar(SnackBar(content: Text(error), behavior: SnackBarBehavior.floating));
  }
}

/// The rankings of [kind] as MyAnimeList's ranking cards: each opens the Simkl search on the
/// genre browse in that order (and, for anime, of that format).
List<({String label, IconData icon, SimklSearchFilters filters})> simklRankings(SimklKind kind) => [
      (
        label: S.current.Scf_Sort_Rank,
        icon: Icons.emoji_events_rounded,
        filters: SimklSearchFilters(kind: kind, sort: SimklGenreSort.rank),
      ),
      (
        label: S.current.Scf_Sort_Popular_Month,
        icon: Icons.local_fire_department_rounded,
        filters: SimklSearchFilters(kind: kind, sort: SimklGenreSort.popularMonth),
      ),
      (
        label: S.current.Scf_Sort_Popular_All,
        icon: Icons.groups_rounded,
        filters: SimklSearchFilters(kind: kind, sort: SimklGenreSort.popularAll),
      ),
      (
        label: S.current.Scf_Best_Voted,
        icon: Icons.how_to_vote_rounded,
        filters: SimklSearchFilters(kind: kind, sort: SimklGenreSort.voted),
      ),
      (
        label: S.current.Scf_Sort_Newest,
        icon: Icons.new_releases_rounded,
        filters: SimklSearchFilters(kind: kind, sort: SimklGenreSort.releaseDate),
      ),
      if (kind == SimklKind.anime)
        for (final f in const [SimklFormat.tv, SimklFormat.movies, SimklFormat.ovas, SimklFormat.onas])
          (
            label: SimklFeedLabels.format(f),
            icon: switch (f) {
              SimklFormat.tv => Icons.tv_rounded,
              SimklFormat.movies => Icons.movie_rounded,
              SimklFormat.ovas => Icons.album_rounded,
              _ => Icons.public_rounded,
            },
            filters: SimklSearchFilters(kind: kind, sort: SimklGenreSort.rank, format: f),
          ),
    ];

/// Size of a ranking or genre card in a row.
const double kSimklCardWidth = 140;
const double kSimklCardHeight = 104;

/// The rankings of [kind] as a row of picture cards (MyAnimeList's) that open the Simkl search.
class SimklRankingsRow extends StatelessWidget {
  final SimklKind kind;

  const SimklRankingsRow({super.key, required this.kind});

  @override
  Widget build(BuildContext context) {
    final entries = simklRankings(kind);
    return SimklStrip(
      height: kSimklCardHeight,
      count: entries.length,
      itemBuilder: (context, i) {
        final e = entries[i];
        final f = e.filters;
        return ExplorePictureCard(
          asset: f.format != SimklFormat.all
              ? SimklExploreImages.format(f.format)
              : SimklExploreImages.ranking(kind, f.sort ?? SimklGenreSort.rank),
          icon: e.icon,
          label: e.label,
          hue: 18.0 + i * 34,
          width: kSimklCardWidth,
          height: kSimklCardHeight,
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => SimklSearchAllPage.browse(filters: e.filters, title: '${simklKindLabel(kind)} · ${e.label}'),
          )),
        );
      },
    );
  }
}

IconData _genreIcon(String slug) => switch (slug) {
      'action' || 'martial-arts' || 'samurai' => Icons.sports_martial_arts_rounded,
      'adventure' || 'travel' => Icons.explore_rounded,
      'comedy' || 'gag-humor' || 'parody' => Icons.sentiment_very_satisfied_rounded,
      'drama' || 'soap' => Icons.theater_comedy_rounded,
      'fantasy' || 'magic' || 'isekai' || 'mythology' => Icons.auto_awesome_rounded,
      'horror' || 'gore' || 'vampire' => Icons.nightlight_rounded,
      'romance' || 'shoujo-ai' || 'shounen-ai' || 'yaoi' || 'yuri' => Icons.favorite_rounded,
      'sci-fi' || 'science-fiction' || 'space' || 'mecha' => Icons.rocket_launch_rounded,
      'mystery' || 'thriller' || 'suspense' || 'crime' || 'psychological' => Icons.search_rounded,
      'sports' || 'sport' || 'racing' => Icons.sports_soccer_rounded,
      'music' || 'musical' || 'idol' => Icons.music_note_rounded,
      'school' || 'educational' => Icons.school_rounded,
      'kids' || 'children' || 'family' => Icons.child_care_rounded,
      'history' || 'historical' || 'war' || 'military' || 'western' => Icons.history_edu_rounded,
      'documentary' || 'news' => Icons.videocam_rounded,
      'animation' => Icons.animation_rounded,
      'food' || 'home-and-garden' => Icons.restaurant_rounded,
      _ => Icons.category_rounded,
    };

/// The genres of [kind] as a row of picture cards: each opens the paged genre browse of that genre.
class SimklGenresRow extends StatelessWidget {
  final SimklKind kind;
  final SimklDiscoverService? service;

  const SimklGenresRow({super.key, required this.kind, this.service});

  @override
  Widget build(BuildContext context) {
    final genres = simklGenresOf(kind).where((g) => g != 'all').toList();
    return SimklStrip(
      height: kSimklCardHeight,
      count: genres.length,
      itemBuilder: (context, i) => ExplorePictureCard(
        asset: SimklExploreImages.genre(kind, genres[i]),
        icon: _genreIcon(genres[i]),
        label: SimklFeedLabels.genre(genres[i]),
        hue: 200.0 + i * 23,
        width: kSimklCardWidth,
        height: kSimklCardHeight,
        onTap: () => openSimklFeed(
          context,
          SimklFeedQuery(SimklFeed.genres, kind: kind, genre: genres[i]),
          service: service,
        ),
      ),
    );
  }
}

/// The anime formats (TV, movies, OVAs, ONAs) as picture cards: each opens the genre browse
/// of that format.
class SimklFormatsRow extends StatelessWidget {
  final SimklDiscoverService? service;

  const SimklFormatsRow({super.key, this.service});

  @override
  Widget build(BuildContext context) {
    const formats = [SimklFormat.tv, SimklFormat.movies, SimklFormat.ovas, SimklFormat.onas];
    return SimklStrip(
      height: kSimklCardHeight,
      count: formats.length,
      itemBuilder: (context, i) => ExplorePictureCard(
        asset: SimklExploreImages.format(formats[i]),
        icon: switch (formats[i]) {
          SimklFormat.tv => Icons.tv_rounded,
          SimklFormat.movies => Icons.movie_rounded,
          SimklFormat.ovas => Icons.album_rounded,
          _ => Icons.public_rounded,
        },
        label: SimklFeedLabels.format(formats[i]),
        hue: 120.0 + i * 40,
        width: kSimklCardWidth,
        height: kSimklCardHeight,
        onTap: () => openSimklFeed(
          context,
          SimklFeedQuery(SimklFeed.genres, kind: SimklKind.anime, format: formats[i]),
          service: service,
        ),
      ),
    );
  }
}
