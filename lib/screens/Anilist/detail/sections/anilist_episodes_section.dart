import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_host.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_sections.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_widgets.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_format.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';

/// Whether the user has seen [e]: its number is within their progress.
bool anilistEpisodeWatched(AnilistMediaDetail d, AnilistEpisode e) {
  final entry = d.entry;
  final n = e.number;
  if (entry == null || entry.status == null || n == null) return false;
  return entry.status == 'COMPLETED' || n <= entry.progress;
}

/// "Fri 3 Jan 2025" (and the time for an episode still to air) in the app's language.
String anilistEpisodeDate(DateTime at, {bool withTime = false}) {
  final locale = Intl.getCurrentLocale();
  final local = at.toLocal();
  final day = DateFormat.yMMMEd(locale).format(local);
  return withTime ? '$day · ${DateFormat.Hm(locale).format(local)}' : day;
}

/// Episodes: AniList's official streaming episodes (title, thumbnail) and the airing
/// schedule (dates of the aired ones and the ones to come), in the MAL page's cards; the
/// last aired one first when the user has not started, else the next one to watch. A tap opens
/// the episode sheet, the arrow every episode.
AnilistDetailSection? anilistEpisodesSection(AnilistDetailData data, AnilistDetailHost host) {
  final d = data.detail;
  if (d == null || !d.isAnime) return null;
  final episodes = anilistEpisodes(d);
  if (episodes.isEmpty) return null;
  final now = host.now();
  final start = _startIndex(d, episodes);
  final shown = episodes.length <= 30 ? episodes : episodes.sublist(start, (start + 30).clamp(0, episodes.length));
  return AnilistDetailSection(
    AnilistSectionType.episodes,
    AnilistCardRow(
      count: shown.length,
      itemBuilder: (context, i) => AnilistEpisodeCard(
        episode: shown[i],
        fallbackUrl: d.bannerUrl ?? d.coverLargeUrl,
        watched: anilistEpisodeWatched(d, shown[i]),
        now: now,
        onTap: () => host.openEpisode(shown[i]),
      ),
    ),
    onViewAll: (_) => host.openEpisodes(),
  );
}

/// Where a long list starts: a little before the user's next episode.
int _startIndex(AnilistMediaDetail d, List<AnilistEpisode> episodes) {
  final progress = d.entry?.progress ?? 0;
  if (progress <= 0) return 0;
  final i = episodes.indexWhere((e) => (e.number ?? 0) > progress);
  if (i < 0) return (episodes.length - 30).clamp(0, episodes.length);
  return (i - 2).clamp(0, episodes.length);
}

/// One episode card (the MAL page's): thumbnail with its number (and a tick once seen),
/// title, date or countdown.
class AnilistEpisodeCard extends StatelessWidget {
  final AnilistEpisode episode;
  final String? fallbackUrl;
  final bool watched;
  final DateTime now;
  final VoidCallback onTap;

  const AnilistEpisodeCard({
    super.key,
    required this.episode,
    required this.onTap,
    required this.now,
    this.fallbackUrl,
    this.watched = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.current;
    final e = episode;
    final upcoming = !e.airedAt(now);
    final title = e.title ?? (e.number != null ? s.Ep_Number(e.number!) : '');
    final at = e.airingAt;
    final countdown = at == null || !upcoming ? null : AnilistMediaFormat.countdown(at, now: now);
    final line = countdown != null
        ? s.Alt_Airs_In(countdown)
        : at != null
            ? anilistEpisodeDate(at)
            : (e.site ?? '');
    return SizedBox(
      width: anilistMediaCardWidth,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(children: [
              AnilistWidePicture(url: e.thumbnail, fallbackUrl: fallbackUrl, number: e.number, dimmed: upcoming),
              if (e.number != null) Positioned(left: 6, bottom: 6, child: AnilistPictureBadge(text: '${e.number}')),
              if (watched)
                Positioned(
                  right: 6,
                  top: 6,
                  child: AnilistPictureBadge(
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
                style: theme.textTheme.bodySmall?.copyWith(color: upcoming ? scheme.primary : scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

/// Every episode of the title in a list: thumbnail, number and title, date; a tap opens the
/// sheet.
class AnilistEpisodesScreen extends StatelessWidget {
  final AnilistMediaDetail detail;
  final String title;
  final DateTime now;
  final void Function(AnilistEpisode episode) onOpen;

  const AnilistEpisodesScreen({
    super.key,
    required this.detail,
    required this.title,
    required this.now,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final episodes = anilistEpisodes(detail);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.current;
    return Scaffold(
      appBar: AppBar(title: Text(s.Ep_Tab_Episodes)),
      body: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: episodes.length,
        itemExtent: 96,
        itemBuilder: (context, i) {
          final e = episodes[i];
          final upcoming = !e.airedAt(now);
          final at = e.airingAt;
          final name = e.title ?? (e.number != null ? s.Ep_Number(e.number!) : '');
          final countdown = at == null || !upcoming ? null : AnilistMediaFormat.countdown(at, now: now);
          return InkWell(
            onTap: () => onOpen(e),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: anilistDetailPadding, vertical: 6),
              child: Row(children: [
                AnilistWidePicture(
                  url: e.thumbnail,
                  fallbackUrl: detail.bannerUrl ?? detail.coverLargeUrl,
                  number: e.number,
                  width: 150,
                  height: 84,
                  dimmed: upcoming,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.number == null || e.title == null ? name : '${e.number}. $name',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        countdown != null ? s.Alt_Airs_In(countdown) : (at != null ? anilistEpisodeDate(at) : e.site ?? ''),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: upcoming ? scheme.primary : scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (anilistEpisodeWatched(detail, e))
                  Icon(Icons.check_circle_rounded, color: AppColors.of(context).completed.color, size: 20),
              ]),
            ),
          );
        },
      ),
    );
  }
}
