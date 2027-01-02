import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/music_routes.dart';
import 'package:mywatchlist/screens/music/pages/music_page_parts.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_service.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

/// An artist's page: their picture and names, what AnimeThemes says about them, the anime
/// they sing for, and every song they perform, newest first by year.
class MusicArtistScreen extends StatefulWidget {
  const MusicArtistScreen({super.key, required this.slug, this.name});

  final String slug;

  /// Shown while it loads.
  final String? name;

  @override
  State<MusicArtistScreen> createState() => _MusicArtistScreenState();
}

class _MusicArtistScreenState extends MusicLoadState<MusicArtistScreen, MusicArtist?> {
  @override
  Future<MusicArtist?> fetch() => MusicService.instance.artist(widget.slug);

  @override
  Widget build(BuildContext context) {
    if (loading) return MusicPageSkeleton(title: widget.name, round: true);
    if (error != null) return MusicPageError(title: widget.name, onRetry: () => unawaited(reload()));
    final artist = data;
    if (artist == null) {
      return Scaffold(
        appBar: AppBar(title: widget.name == null ? null : Text(widget.name!)),
        body: Center(child: MusicPageEmpty(message: S.current.Mp_Not_Found, icon: Icons.person_off_outlined)),
      );
    }
    return _ArtistBody(artist: artist);
  }
}

/// The artist's songs by year, newest first; inside a year by season (latest first), anime,
/// then openings before endings. Songs without a year come last.
@visibleForTesting
List<({int? year, List<MusicTrack> tracks})> musicArtistYears(List<MusicTrack> tracks) {
  final byYear = <int?, List<MusicTrack>>{};
  for (final t in tracks) {
    (byYear[t.anime.year] ??= []).add(t);
  }
  final years = byYear.keys.toList()..sort((a, b) => (b ?? -1).compareTo(a ?? -1));
  return [
    for (final y in years)
      (
        year: y,
        tracks: byYear[y]!
          ..sort((a, b) {
            // Latest season first, an unknown season after the known ones.
            int latest(MusicTrack t) {
              final order = musicSeasonOrder(t.anime.season);
              return order == musicSeasonUnknown ? -1 : order;
            }

            final season = latest(b).compareTo(latest(a));
            if (season != 0) return season;
            final anime = a.anime.title.toLowerCase().compareTo(b.anime.title.toLowerCase());
            return anime != 0 ? anime : MusicTrack.compareTracks(a, b);
          }),
      ),
  ];
}

class _ArtistBody extends StatelessWidget {
  const _ArtistBody({required this.artist});
  final MusicArtist artist;

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final years = musicArtistYears(artist.tracks);
    final ordered = [for (final y in years) ...y.tracks];
    final seen = <String>{};
    final anime = [
      for (final t in ordered)
        if (seen.add(t.anime.slug)) t.anime,
    ];
    final native = artist.nameNative;
    final about = artist.information;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          MusicPageHeader(
            title: artist.name,
            background: artist.image,
            artwork: MusicArtistAvatar(name: artist.name, image: artist.image),
            lines: [
              if (native != null && native != artist.name) native,
              s.Music_Track_Count(ordered.length),
            ],
          ),
          if (ordered.isNotEmpty) SliverToBoxAdapter(child: MusicPlayButtons(tracks: ordered)),
          if (about != null) SliverToBoxAdapter(child: _About(text: about)),
          if (anime.isNotEmpty) ...[
            SliverToBoxAdapter(child: MusicSectionTitle(title: s.Mp_Anime)),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 196,
                child: ListView.separated(
                  key: const ValueKey('music-artist-anime'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: anime.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 4),
                  itemBuilder: (context, i) => MusicAnimeCard(
                    anime: anime[i],
                    onTap: () =>
                        unawaited(MusicRoutes.anime(context, slug: anime[i].slug, title: anime[i].title)),
                  ),
                ),
              ),
            ),
          ],
          if (ordered.isEmpty) SliverToBoxAdapter(child: MusicPageEmpty(message: s.Music_Empty)),
          if (ordered.isNotEmpty) SliverToBoxAdapter(child: MusicSectionTitle(title: s.Mp_Songs)),
          for (final y in years) ...[
            if (years.length > 1)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 2),
                  child: Text(
                    y.year == null ? s.Mp_Other_Year : '${y.year}',
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(color: Theme.of(context).colorScheme.primary),
                  ),
                ),
              ),
            SliverList.builder(
              itemCount: y.tracks.length,
              itemBuilder: (context, i) => MusicTrackTile(track: y.tracks[i], tracks: ordered),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: musicPageBottomPadding)),
        ],
      ),
    );
  }
}

/// "About": the artist's information, three lines until tapped.
class _About extends StatefulWidget {
  const _About({required this.text});
  final String text;

  @override
  State<_About> createState() => _AboutState();
}

class _AboutState extends State<_About> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Card.filled(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(S.current.About, style: theme.textTheme.titleMedium)),
                    Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded),
                  ],
                ),
                const SizedBox(height: 6),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: Text(
                      widget.text,
                      maxLines: _open ? null : 3,
                      overflow: _open ? TextOverflow.visible : TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
