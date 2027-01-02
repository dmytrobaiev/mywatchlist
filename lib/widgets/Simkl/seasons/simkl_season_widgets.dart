import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_season.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/media_cards.dart';

/// `Oct 4, 2026` in the reader's language; empty without a date.
String simklSeasonDate(BuildContext context, DateTime? date) {
  if (date == null) return '';
  return DateFormat('MMM d, y', Localizations.localeOf(context).toString()).format(date);
}

/// The name of a season, `Season N` when TMDB has none.
String simklSeasonName(int number, String name) =>
    name.trim().isNotEmpty ? name : (number == 0 ? S.current.Smp_Specials : S.current.Sks_Season_Number(number));

/// A star and a score out of 10 (`8.4`).
class SimklStarScore extends StatelessWidget {
  final double score;
  final TextStyle? style;
  final double size;

  const SimklStarScore(this.score, {super.key, this.style, this.size = 16});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.star_rounded, size: size, color: AppColors.of(context).score.color),
      const SizedBox(width: 2),
      Text(score.toStringAsFixed(1), style: style ?? theme.textTheme.labelLarge),
    ]);
  }
}

/// A small colored label (Latest, Up next, Finale), like the Filler tag of MAL's episodes.
class SimklEpisodeTag extends StatelessWidget {
  final String label;
  final AppColorRole role;

  const SimklEpisodeTag(this.label, this.role, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: role.container, borderRadius: BorderRadius.circular(6)),
        child: Text(label,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: role.onContainer, fontWeight: FontWeight.bold)),
      );
}

/// A season poster (2:3), a plain block with the number without one.
class SimklSeasonPoster extends StatelessWidget {
  final String? url;
  final int number;
  final double width;
  final double height;

  const SimklSeasonPoster({super.key, required this.url, required this.number, this.width = 70, this.height = 105});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(8);
    final plain = DecoratedBox(
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: radius),
      child: Center(
        child: number == 0
            ? Icon(Icons.auto_awesome_outlined, color: scheme.onSurfaceVariant)
            : Text('$number',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: scheme.onSurfaceVariant)),
      ),
    );
    return SizedBox(
      width: width,
      height: height,
      child: url == null
          ? plain
          : AppImage(
              url: url,
              width: width,
              height: height,
              fit: BoxFit.cover,
              borderRadius: radius,
              placeholderColor: scheme.surfaceContainerHighest,
              errorWidget: (_) => plain,
            ),
    );
  }
}

/// One row of the seasons list: poster, name, year and episode count, rating, overview.
class SimklSeasonTile extends StatelessWidget {
  final SimklTmdbSeasonSummary season;
  final bool current;

  /// Watched episodes of the season, when the user's progress maps to it.
  final int? watched;
  final VoidCallback onTap;

  const SimklSeasonTile({super.key, required this.season, required this.onTap, this.current = false, this.watched});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final s = season;
    final metaStyle = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final meta = [
      if (s.airDate != null) '${s.airDate!.year}',
      S.current.Sks_Episode_Count(s.episodeCount),
    ].join(' · ');
    final w = watched;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SimklSeasonPoster(url: s.posterUrl, number: s.number),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(simklSeasonName(s.number, s.name),
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                    ),
                    if (s.voteAverage != null) ...[const SizedBox(width: 8), SimklStarScore(s.voteAverage!)],
                  ]),
                  const SizedBox(height: 2),
                  Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(meta, style: metaStyle),
                    if (current) SimklEpisodeTag(S.current.Sks_Current_Season, colors.success),
                  ]),
                  if (w != null && s.episodeCount > 0) ...[
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: (w / s.episodeCount).clamp(0, 1).toDouble(),
                            minHeight: 4,
                            backgroundColor: scheme.surfaceContainerHighest,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(S.current.Sks_Watched_Count(w, s.episodeCount), style: theme.textTheme.labelSmall),
                    ]),
                  ],
                  if (s.overview != null) ...[
                    const SizedBox(height: 6),
                    Text(s.overview!, maxLines: 3, overflow: TextOverflow.ellipsis, style: metaStyle),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A season card of the title page's row: poster, name, episode count.
class SimklSeasonCard extends StatelessWidget {
  final SimklTmdbSeasonSummary season;
  final bool current;
  final VoidCallback onTap;

  static const double width = 120;
  static const double posterHeight = 180;

  const SimklSeasonCard({super.key, required this.season, required this.onTap, this.current = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = season;
    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(children: [
              SimklSeasonPoster(url: s.posterUrl, number: s.number, width: width, height: posterHeight),
              if (current)
                Positioned(
                  left: 6,
                  top: 6,
                  child: SimklEpisodeTag(S.current.Sks_Current_Season, AppColors.of(context).success),
                ),
            ]),
            const SizedBox(height: 6),
            Text(simklSeasonName(s.number, s.name),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
            Text(
              [if (s.airDate != null) '${s.airDate!.year}', S.current.Sks_Episode_Count(s.episodeCount)].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// One row of a season's episodes, in the look of MAL's episode rows: the 16:9 still, number
/// and title, date and runtime, tags, the rating and the watched check.
class SimklEpisodeTile extends StatelessWidget {
  final SimklTmdbEpisode episode;
  final bool watched;
  final bool next;
  final bool latest;

  /// Shown instead of a missing still (the season poster).
  final String? fallbackUrl;
  final VoidCallback onTap;

  const SimklEpisodeTile({
    super.key,
    required this.episode,
    required this.onTap,
    this.watched = false,
    this.next = false,
    this.latest = false,
    this.fallbackUrl,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final e = episode;
    final date = simklSeasonDate(context, e.airDate);
    final metaStyle = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final aired = e.airedBy(DateTime.now());
    final title = e.name.isNotEmpty ? e.name : S.current.Ep_Number(e.number);
    return ListTile(
      onTap: onTap,
      leading: Stack(children: [
        EpisodePicture(url: e.stillUrl, fallbackUrl: fallbackUrl, number: e.number, width: 96, height: 54),
        if (watched)
          Positioned(
            right: 3,
            bottom: 3,
            child: Container(
              decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
              padding: const EdgeInsets.all(2),
              child: Icon(Icons.check_rounded, size: 14, color: scheme.onPrimary, semanticLabel: S.current.Sks_Watched),
            ),
          ),
      ]),
      title: Text('${e.number}. $title', maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (date.isNotEmpty) Text(date, style: metaStyle),
          if (e.runtime != null && e.runtime! > 0) Text(S.current.Smp_Minutes(e.runtime!), style: metaStyle),
          if (!aired) SimklEpisodeTag(S.current.Smp_Not_Aired, colors.warning),
          if (next) SimklEpisodeTag(S.current.Sks_Up_Next, colors.success),
          if (latest) SimklEpisodeTag(S.current.Sks_Latest, colors.success),
          if (e.isFinale) SimklEpisodeTag(S.current.Sks_Finale, colors.warning),
        ],
      ),
      trailing: e.voteAverage == null ? null : SimklStarScore(e.voteAverage!),
    );
  }
}
