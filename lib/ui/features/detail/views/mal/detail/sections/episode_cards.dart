import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/episodes/episodes_screen.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_videos.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/episodes_page.dart';
import 'package:mywatchlist/data/services/api/meta/meta_api.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';
import 'package:mywatchlist/ui/core/widgets/common/media_cards.dart';

const _radius = BorderRadius.all(Radius.circular(8));

/// Pictures and localized texts of an anime's episodes, by number: the metadata API's
/// (TMDB, Cinemeta), else the episode videos of the Jikan source (Jikan or Tenrai,
/// whichever serves the session), else the anime's [cover].
class EpisodeExtras {
  final Map<int, MetaEpisode> meta;
  final Map<int, String> jikanThumbs;

  /// The anime's cover, shown (darkened) for an episode without a picture.
  final String? cover;

  /// True while `MetaApi.malEpisodes` is still in flight so cards hold a clean
  /// placeholder instead of flashing Tenrai thumbnails before `meta` resolves.
  final bool pendingMeta;

  const EpisodeExtras({
    this.meta = const {},
    this.jikanThumbs = const {},
    this.cover,
    this.pendingMeta = false,
  });

  static const empty = EpisodeExtras();

  factory EpisodeExtras.of(
    Map<int, MetaEpisode> meta,
    AnimeVideos? videos, {
    String? cover,
    bool pendingMeta = false,
  }) =>
      EpisodeExtras(
        meta: meta,
        cover: (cover ?? '').isEmpty ? null : cover,
        pendingMeta: pendingMeta,
        jikanThumbs: {
          for (final v in videos?.episodes ?? const <EpisodeVideo>[])
            if (v.malId != null && (v.images?.jpg?.imageUrl ?? '').isNotEmpty)
              v.malId!: v.images!.jpg!.imageUrl!,
        },
      );

  bool get hasPictures =>
      pendingMeta || cover != null || jikanThumbs.isNotEmpty || meta.values.any((e) => e.thumbnail != null);

  String? thumbnail(int number) =>
      pendingMeta ? null : (meta[number]?.thumbnail ?? jikanThumbs[number]);

  /// MAL's (English) title, unless the app speaks another language the API has a title in.
  String title(EpisodeEntry e) {
    final local = meta[e.number]?.title;
    if (local != null && (e.title.isEmpty || !MetaApi.language.startsWith('en'))) return local;
    return e.title.isEmpty ? S.current.Ep_Number(e.number) : e.title;
  }
}

/// One episode of the row: picture, number and score over it, title and date under it.
class EpisodeCard extends StatelessWidget {
  final int animeId;
  final EpisodeEntry episode;
  final EpisodeExtras extras;
  final List<EpisodeEntry>? episodes;

  const EpisodeCard({
    super.key,
    required this.animeId,
    required this.episode,
    required this.extras,
    this.episodes,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final e = episode;
    final date = episodeDate(context, e);
    final colors = AppColors.of(context);
    return SizedBox(
      width: mediaCardWidth,
      child: InkWell(
        borderRadius: _radius,
        onTap: () => showEpisodeSheet(
          context,
          animeId,
          e,
          meta: extras.meta[e.number],
          thumbnail: extras.thumbnail(e.number),
          episodes: episodes,
          extras: extras,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(children: [
              EpisodePicture(
                url: extras.thumbnail(e.number),
                fallbackUrl: extras.cover,
                number: e.number,
                width: mediaCardWidth,
                height: mediaPictureHeight,
                loading: extras.pendingMeta,
              ),
              Positioned(left: 6, bottom: 6, child: _Badge(text: '${e.number}')),
              if (e.score != null)
                Positioned(
                  right: 6,
                  top: 6,
                  child: _Badge(
                    icon: Icon(Icons.star_rounded, size: 14, color: colors.score.container),
                    text: e.score!.toStringAsFixed(1),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            Text(extras.title(e),
                maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(
              [
                if (date.isNotEmpty) date,
                if (e.filler) S.of(context).Ep_Filler,
                if (e.recap) S.of(context).Ep_Recap,
              ].join('  ·  '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small dark label over a picture.
class _Badge extends StatelessWidget {
  final String text;
  final Widget? icon;
  const _Badge({required this.text, this.icon});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: .65),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[icon!, const SizedBox(width: 2)],
            Text(text,
                style: Theme.of(context)
                    .textTheme
                    .labelMedium
                    ?.copyWith(color: Colors.white, fontWeight: FontWeight.bold)),
          ]),
        ),
      );
}
