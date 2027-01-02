import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/music_routes.dart';
import 'package:mywatchlist/screens/music/pages/music_page_parts.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_service.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

/// The songs of one anime: its openings, endings and insert songs (with the episodes each
/// plays in), its franchises, and a way to its page on the active tracker. Reached by the
/// anime's AnimeThemes [slug] or its id on a tracker ([site] `MAL`, `ANILIST`, `KITSU` + [id]).
class MusicAnimeScreen extends StatefulWidget {
  const MusicAnimeScreen({super.key, this.slug, this.site, this.id, this.title});

  final String? slug;
  final String? site;
  final int? id;

  /// Shown while it loads.
  final String? title;

  @override
  State<MusicAnimeScreen> createState() => _MusicAnimeScreenState();
}

class _MusicAnimeScreenState
    extends MusicLoadState<MusicAnimeScreen, ({MusicAnime? anime, List<MusicTrack> tracks})> {
  @override
  Future<({MusicAnime? anime, List<MusicTrack> tracks})> fetch() {
    final slug = widget.slug;
    return slug != null
        ? MusicService.instance.animeBySlug(slug)
        : MusicService.instance.animeByExternal(widget.site!, widget.id!);
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return MusicPageSkeleton(title: widget.title);
    if (error != null) return MusicPageError(title: widget.title, onRetry: () => unawaited(reload()));
    final anime = data?.anime;
    if (anime == null) {
      return Scaffold(
        appBar: AppBar(title: widget.title == null ? null : Text(widget.title!)),
        body: Center(child: MusicPageEmpty(message: S.current.Mp_No_Songs)),
      );
    }
    return _AnimeBody(anime: anime, tracks: data!.tracks);
  }
}

class _AnimeBody extends StatelessWidget {
  const _AnimeBody({required this.anime, required this.tracks});

  final MusicAnime anime;
  final List<MusicTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final groups = <(String, List<MusicTrack>)>[
      (s.Mp_Openings, [for (final t in tracks) if (t.theme.type == 'OP') t]),
      (s.Mp_Endings, [for (final t in tracks) if (t.theme.type == 'ED') t]),
      (s.Mp_Inserts, [for (final t in tracks) if (t.theme.type != 'OP' && t.theme.type != 'ED') t]),
    ]..removeWhere((g) => g.$2.isEmpty);
    // The queue follows the page: openings, then endings, then insert songs.
    final ordered = [for (final g in groups) ...g.$2];
    final hasTrackerId = anime.malId != null || anime.anilistId != null || anime.kitsuId != null;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          MusicPageHeader(
            title: anime.title,
            background: anime.cover,
            artwork: MusicCover(url: anime.cover, size: 132, radius: 12, icon: Icons.album_outlined),
            lines: [musicAnimeLine(anime), if (tracks.isNotEmpty) s.Music_Track_Count(tracks.length)],
          ),
          if (ordered.isNotEmpty) SliverToBoxAdapter(child: MusicPlayButtons(tracks: ordered)),
          if (ordered.isEmpty) SliverToBoxAdapter(child: MusicPageEmpty(message: s.Mp_No_Songs)),
          for (final g in groups) ...[
            SliverToBoxAdapter(child: MusicSectionTitle(title: g.$1)),
            SliverList.builder(
              itemCount: g.$2.length,
              itemBuilder: (context, i) => MusicEpisodeTrackTile(track: g.$2[i], tracks: ordered),
            ),
          ],
          if (anime.series.isNotEmpty) ...[
            SliverToBoxAdapter(child: MusicSectionTitle(title: s.Mp_Franchises(anime.series.length))),
            SliverList.builder(
              itemCount: anime.series.length,
              itemBuilder: (context, i) {
                final series = anime.series[i];
                return _SeriesTile(
                  title: series.title,
                  onTap: () => unawaited(MusicRoutes.series(context, series.slug, title: series.title)),
                );
              },
            ),
          ],
          if (hasTrackerId)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
                child: Center(
                  child: OutlinedButton.icon(
                    onPressed: () => unawaited(_openOnTracker(context)),
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: Text(s.Music_Open_Title),
                  ),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: musicPageBottomPadding)),
        ],
      ),
    );
  }

  Future<void> _openOnTracker(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final opened = await openMusicAnimeOnTracker(context, anime);
    if (!opened) messenger?.showSnackBar(SnackBar(content: Text(S.current.Mp_Not_On_Tracker)));
  }
}

class _SeriesTile extends StatelessWidget {
  const _SeriesTile({required this.title, required this.onTap});
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Card.filled(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: onTap,
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(10)),
            child: Icon(Icons.collections_bookmark_outlined, color: scheme.onSecondaryContainer),
          ),
          title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: const Icon(Icons.chevron_right_rounded),
        ),
      ),
    );
  }
}
