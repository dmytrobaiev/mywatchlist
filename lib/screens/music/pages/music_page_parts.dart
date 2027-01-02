import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/home/music_seasons.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

// The pieces the anime, artist and franchise pages share: the collapsing header, the loading
// skeleton, the error and empty pages, and the labels of an anime (season, format).

/// A page's data, read once when it opens and again on "Try again" (never on a rebuild).
abstract class MusicLoadState<W extends StatefulWidget, T> extends State<W> {
  T? data;
  Object? error;
  bool loading = true;

  /// The page's one read of AnimeThemes (through [MusicService]).
  Future<T> fetch();

  @override
  void initState() {
    super.initState();
    unawaited(reload());
  }

  Future<void> reload() async {
    if (!loading) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      final d = await fetch();
      if (!mounted) return;
      setState(() {
        data = d;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e;
        loading = false;
      });
    }
  }
}

/// Room left under a page for the floating player.
const double musicPageBottomPadding = 96;

/// "Spring 2019 · TV" (the parts known).
String musicAnimeLine(MusicAnime anime) {
  final season = musicSeasonName(anime.season);
  final when = [if (season != null) season, if (anime.year != null) '${anime.year}'].join(' ');
  final format = musicFormatName(anime.format);
  return [if (when.isNotEmpty) when, if (format != null) format].join(' · ');
}

String? musicSeasonName(String? season) {
  final key = season?.toUpperCase();
  return MusicSeasonId.all.contains(key) ? MusicSeasonId.seasonName(key!) : null;
}

String? musicFormatName(String? format) => switch (format?.toUpperCase()) {
      null || 'UNKNOWN' || '' => null,
      'MOVIE' => S.current.Mp_Format_Movie,
      'SPECIAL' => S.current.Mp_Format_Special,
      'TV_SHORT' => S.current.Mp_Format_Tv_Short,
      final f => f,
    };

/// What [musicSeasonOrder] gives an unknown season.
const int musicSeasonUnknown = 4;

/// Order of a season inside a year (unknown last).
int musicSeasonOrder(String? season) => switch (season?.toUpperCase()) {
      'WINTER' => 0,
      'SPRING' => 1,
      'SUMMER' => 2,
      'FALL' => 3,
      _ => musicSeasonUnknown,
    };

/// Release order: year, then season (unknown years last).
int compareMusicAnimeRelease(MusicAnime a, MusicAnime b) {
  final y = (a.year ?? 9999).compareTo(b.year ?? 9999);
  return y != 0 ? y : musicSeasonOrder(a.season).compareTo(musicSeasonOrder(b.season));
}

/// "Episodes 1-12" / "Episode 19" for a song, or null when AnimeThemes does not say.
String? musicEpisodesLabel(MusicTrack track) {
  final range = track.theme.episodes?.trim();
  if (range == null || range.isEmpty) return null;
  return RegExp(r'^\d+$').hasMatch(range) ? S.current.Mp_Episode(range) : S.current.Mp_Episodes(range);
}

/// A music page's header: a blurred picture (or a band of the theme's colors) behind the
/// [artwork], the [title] and its [lines]; it collapses into an app bar showing the title.
class MusicPageHeader extends StatelessWidget {
  const MusicPageHeader({
    super.key,
    required this.title,
    required this.artwork,
    this.lines = const [],
    this.background,
    this.actions,
  });

  final String title;
  final Widget artwork;
  final List<String> lines;

  /// The picture blurred behind the header (none: a tinted band).
  final String? background;
  final List<Widget>? actions;

  static const double _expanded = 330;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final top = MediaQuery.paddingOf(context).top;
    final minHeight = top + kToolbarHeight;
    final maxHeight = top + _expanded;
    return SliverAppBar(
      pinned: true,
      expandedHeight: _expanded,
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      actions: actions,
      flexibleSpace: LayoutBuilder(builder: (context, box) {
        // 1 when open, 0 when collapsed.
        final t = ((box.maxHeight - minHeight) / (maxHeight - minHeight)).clamp(0.0, 1.0);
        final bg = background;
        return Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [scheme.primaryContainer, scheme.surface],
                ),
              ),
            ),
            if (bg != null && bg.isNotEmpty)
              ClipRect(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28, tileMode: TileMode.decal),
                  child: AppImage(url: bg, fit: BoxFit.cover, errorWidget: (_) => const SizedBox()),
                ),
              ),
            if (bg != null && bg.isNotEmpty)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [scheme.surface.withValues(alpha: 0.45), scheme.surface],
                  ),
                ),
              ),
            // The open header: artwork, title, lines.
            if (t > 0.3)
              Opacity(
                opacity: ((t - 0.3) / 0.7).clamp(0.0, 1.0),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(24, minHeight, 24, 16),
                  child: LayoutBuilder(
                    builder: (context, inner) => FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.bottomCenter,
                      child: SizedBox(
                        width: inner.maxWidth,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            artwork,
                            const SizedBox(height: 14),
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            for (final l in lines)
                              if (l.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    l,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium
                                        ?.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // The collapsed bar's title.
            if (t < 0.2)
              Positioned(
                top: top,
                left: 0,
                right: 0,
                height: kToolbarHeight,
                child: Opacity(
                  opacity: (1 - t / 0.2).clamp(0.0, 1.0),
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(start: 72, end: 16.0 + 48 * (actions?.length ?? 0)),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(title,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleLarge),
                    ),
                  ),
                ),
              ),
          ],
        );
      }),
    );
  }
}

/// A round picture of an artist, or their initials.
class MusicArtistAvatar extends StatelessWidget {
  const MusicArtistAvatar({super.key, required this.name, this.image, this.size = 132});

  final String name;
  final String? image;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initials = name
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w.characters.first.toUpperCase())
        .join();
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: scheme.secondaryContainer, shape: BoxShape.circle),
      child: Text(
        initials,
        style: TextStyle(
            fontSize: size * 0.36, fontWeight: FontWeight.w600, color: scheme.onSecondaryContainer),
      ),
    );
    final u = image;
    if (u == null || u.isEmpty) return fallback;
    return ClipOval(
      child: AppImage(
        url: u,
        width: size,
        height: size,
        person: true,
        errorWidget: (_) => fallback,
        placeholder: (_) => fallback,
      ),
    );
  }
}

/// A 2×2 mosaic of the first four covers (a franchise's anime, a playlist); with fewer,
/// the first cover fills it alone, or [icon] without any.
class MusicCoverMosaic extends StatelessWidget {
  const MusicCoverMosaic({
    super.key,
    required this.covers,
    this.size = 132,
    this.radius = 12,
    this.icon = Icons.collections_bookmark_outlined,
  });

  final List<String?> covers;
  final double size;
  final double radius;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final known = covers.whereType<String>().where((c) => c.isNotEmpty).toList();
    if (known.length < 4) {
      return MusicCover(url: known.firstOrNull, size: size, radius: radius, icon: icon);
    }
    final half = size / 2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: Wrap(
          children: [for (final c in known.take(4)) MusicCover(url: c, size: half, radius: 0)],
        ),
      ),
    );
  }
}

/// The page while AnimeThemes answers: the header's and the songs' shapes.
class MusicPageSkeleton extends StatelessWidget {
  const MusicPageSkeleton({super.key, this.title, this.round = false});

  final String? title;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget box(double w, double h, {double r = 6}) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(r),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: title == null ? null : Text(title!, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: ListView(
        key: const ValueKey('music-page-loading'),
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          Center(child: box(132, 132, r: round ? 66 : 12)),
          const SizedBox(height: 16),
          Center(child: box(180, 18)),
          const SizedBox(height: 8),
          Center(child: box(120, 14)),
          const SizedBox(height: 24),
          for (var i = 0; i < 6; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  box(48, 48),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [box(160, 14), const SizedBox(height: 8), box(100, 12)],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// AnimeThemes failed: the page's title and "Try again".
class MusicPageError extends StatelessWidget {
  const MusicPageError({super.key, this.title, required this.onRetry});
  final String? title;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: title == null ? null : Text(title!, maxLines: 1, overflow: TextOverflow.ellipsis)),
        body: MusicLoadError(onRetry: onRetry),
      );
}

/// A centered icon and [message] (nothing to list).
class MusicPageEmpty extends StatelessWidget {
  const MusicPageEmpty({super.key, required this.message, this.icon = Icons.music_off_rounded});
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
      );
}

/// A song with, under it, the episodes it plays in (when known).
class MusicEpisodeTrackTile extends StatelessWidget {
  const MusicEpisodeTrackTile({super.key, required this.track, required this.tracks, this.showAnime = false});

  final MusicTrack track;
  final List<MusicTrack> tracks;
  final bool showAnime;

  @override
  Widget build(BuildContext context) {
    final episodes = musicEpisodesLabel(track);
    final tile = MusicTrackTile(track: track, tracks: tracks, showAnime: showAnime);
    if (episodes == null) return tile;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tile,
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 80, end: 16, bottom: 6),
          child: Text(
            episodes,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// An anime as a card of a horizontal row: cover, title, year.
class MusicAnimeCard extends StatelessWidget {
  const MusicAnimeCard({super.key, required this.anime, required this.onTap, this.width = 128});

  final MusicAnime anime;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: width,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MusicCover(url: anime.cover, size: width - 8, radius: 8, icon: Icons.album_outlined),
              const SizedBox(height: 6),
              Text(anime.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
              if (anime.year != null)
                Text('${anime.year}',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}
