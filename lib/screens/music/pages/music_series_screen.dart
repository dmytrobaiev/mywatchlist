import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/music_routes.dart';
import 'package:mywatchlist/screens/music/pages/music_page_parts.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_service.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

/// A franchise ("saga"): its anime in release order, each with its songs; playing it plays
/// the whole franchise chronologically.
class MusicSeriesScreen extends StatefulWidget {
  const MusicSeriesScreen({super.key, required this.slug, this.title});

  final String slug;

  /// Shown while it loads.
  final String? title;

  @override
  State<MusicSeriesScreen> createState() => _MusicSeriesScreenState();
}

class _MusicSeriesScreenState extends MusicLoadState<MusicSeriesScreen, MusicSeries?> {
  @override
  Future<MusicSeries?> fetch() => MusicService.instance.series(widget.slug);

  @override
  Widget build(BuildContext context) {
    if (loading) return MusicPageSkeleton(title: widget.title);
    if (error != null) return MusicPageError(title: widget.title, onRetry: () => unawaited(reload()));
    final series = data;
    if (series == null) {
      return Scaffold(
        appBar: AppBar(title: widget.title == null ? null : Text(widget.title!)),
        body: Center(child: MusicPageEmpty(message: S.current.Mp_Not_Found)),
      );
    }
    return _SeriesBody(series: series);
  }
}

/// The franchise's anime in release order (year, then season; the model only sorts by year).
@visibleForTesting
List<({MusicAnime anime, List<MusicTrack> tracks})> musicSeriesEntries(MusicSeries series) =>
    [...series.entries]..sort((a, b) => compareMusicAnimeRelease(a.anime, b.anime));

class _SeriesBody extends StatelessWidget {
  const _SeriesBody({required this.series});
  final MusicSeries series;

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final entries = musicSeriesEntries(series);
    final ordered = [for (final e in entries) ...e.tracks];
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          MusicPageHeader(
            title: series.title,
            background: entries.map((e) => e.anime.cover).whereType<String>().firstOrNull,
            artwork: MusicCoverMosaic(covers: [for (final e in entries) e.anime.cover]),
            lines: [
              [s.Mp_Anime_Count(entries.length), s.Music_Track_Count(ordered.length)].join(' · '),
            ],
          ),
          if (ordered.isNotEmpty) SliverToBoxAdapter(child: MusicPlayButtons(tracks: ordered)),
          if (ordered.isEmpty) SliverToBoxAdapter(child: MusicPageEmpty(message: s.Music_Empty)),
          for (final e in entries) ...[
            SliverToBoxAdapter(
              child: _EntryHeader(
                anime: e.anime,
                onTap: () => unawaited(MusicRoutes.anime(context, slug: e.anime.slug, title: e.anime.title)),
              ),
            ),
            SliverList.builder(
              itemCount: e.tracks.length,
              itemBuilder: (context, i) => MusicTrackTile(track: e.tracks[i], tracks: ordered, showAnime: false),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: musicPageBottomPadding)),
        ],
      ),
    );
  }
}

/// An anime of the franchise: its cover, title and season; opens its songs' page.
class _EntryHeader extends StatelessWidget {
  const _EntryHeader({required this.anime, required this.onTap});
  final MusicAnime anime;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final line = musicAnimeLine(anime);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
          child: Row(
            children: [
              MusicCover(url: anime.cover, size: 56, radius: 8, icon: Icons.album_outlined),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(anime.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                    if (line.isNotEmpty)
                      Text(line,
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}
