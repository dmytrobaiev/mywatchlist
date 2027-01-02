import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_host.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_sections.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart' show regularEpisodes;
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_title.dart';
import 'package:mywatchlist/widgets/Simkl/detail/simkl_detail_widgets.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// Seasons of a show or an anime (TMDB): poster, name, episode count and year; a tap opens the
/// season, the arrow every season.
SimklDetailSection? simklSeasonsSection(SimklDetailData data, SimklDetailHost host) {
  final tm = data.tmdb;
  if (data.isMovie || tm == null || !tm.isTv) return null;
  final seasons = tm.orderedSeasons;
  if (seasons.isEmpty) return null;
  return SimklDetailSection(
    SimklSectionType.seasons,
    SizedBox(
      height: SimklSeasonCard.height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: simklDetailPadding),
        itemCount: seasons.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, i) => SimklSeasonCard(
          season: seasons[i],
          onTap: () => host.openSeason(seasons[i].number),
        ),
      ),
    ),
    onViewAll: (_) => host.openSeasons(),
  );
}

/// A season card: the season's poster, its name and "12 episodes · 2019".
class SimklSeasonCard extends StatelessWidget {
  final SimklTmdbSeasonSummary season;
  final VoidCallback onTap;
  static const double width = 122;

  const SimklSeasonCard({super.key, required this.season, required this.onTap});

  static const double height = width * 1.5 + 60;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.current;
    final name = season.isSpecials
        ? s.Skd_Specials
        : (season.name.trim().isEmpty ? s.Sks_Season_Number(season.number) : season.name);
    final meta = [
      if (season.episodeCount > 0) s.Skpe_Episodes(season.episodeCount),
      if (season.airDate != null) '${season.airDate!.year}',
    ].join(' · ');
    return Semantics(
      button: true,
      label: name,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppImage(
                url: season.posterUrl,
                width: width,
                height: width * 1.5,
                borderRadius: BorderRadius.circular(10),
                placeholderColor: scheme.surfaceContainerHighest,
              ),
              const SizedBox(height: 6),
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge),
              if (meta.isNotEmpty)
                Text(meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Whether the user has watched [e]: its place in the watch order is within the progress.
bool simklEpisodeWatched(SimklDetailData data, SimklEpisode e) {
  final entry = data.entry;
  final n = e.number;
  if (entry == null || entry.status == null || n == null || e.isSpecial) return false;
  if (e.season == null) return n <= entry.progress;
  final place = regularEpisodes(data.episodes ?? const []).indexOf(e) + 1;
  return place > 0 && place <= entry.progress;
}

/// Simkl's episodes in the MAL page's episode cards; the arrow opens the whole list.
SimklDetailSection? simklEpisodesSection(SimklDetailData data, SimklDetailHost host) {
  final episodes = data.episodes;
  if (data.isMovie || episodes == null || episodes.isEmpty) return null;
  final now = host.now();
  final shown = episodes.take(30).toList();
  return SimklDetailSection(
    SimklSectionType.episodes,
    SimklCardRow(
      count: shown.length,
      itemBuilder: (context, i) => SimklEpisodeTile(
        episode: shown[i],
        watched: simklEpisodeWatched(data, shown[i]),
        upcoming: shown[i].date?.isAfter(now) ?? false,
        onTap: () => host.openEpisode(shown[i]),
      ),
    ),
    onViewAll: (_) => host.openEpisodes(),
  );
}

/// One episode card (the MAL page's): still with its number (and a tick once watched), title,
/// air date.
class SimklEpisodeTile extends StatelessWidget {
  final SimklEpisode episode;
  final bool watched;
  final bool upcoming;
  final VoidCallback onTap;

  const SimklEpisodeTile({
    super.key,
    required this.episode,
    required this.onTap,
    this.watched = false,
    this.upcoming = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.current;
    final e = episode;
    final badge = e.number == null || e.isSpecial ? s.Smp_Specials : (e.season != null ? e.code : '${e.number}');
    final title = e.title.isNotEmpty
        ? e.title
        : (e.number != null && !e.isSpecial ? s.Smp_Episode_Number(e.number!) : s.Smp_Specials);
    final date = e.date;
    final line = date != null && (upcoming || !e.aired)
        ? SimklFormat.dateClock(date)
        : !e.aired
            ? s.Smp_Not_Aired
            : date == null
                ? ''
                : SimklFormat.episodeDate(date);
    return SizedBox(
      width: simklMediaCardWidth,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(children: [
              SimklWidePicture(url: e.imageUrl, number: e.number, dimmed: upcoming || !e.aired),
              Positioned(left: 6, bottom: 6, child: SimklPictureBadge(text: badge)),
              if (watched)
                Positioned(
                  right: 6,
                  top: 6,
                  child: SimklPictureBadge(
                    text: s.Skr_Watched,
                    icon: Icon(Icons.check_rounded, size: 14, color: AppColors.of(context).completed.color),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}
