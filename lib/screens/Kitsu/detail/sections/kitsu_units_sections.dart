import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_data.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_format.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_host.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_sections.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_widgets.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';

/// Episodes (anime): Kitsu's episodes (title, thumbnail, air date) in the MAL page's cards,
/// from the first one, or around the user's next episode once they have started. A tap opens
/// the episode sheet, the arrow every episode.
KitsuDetailSection? kitsuEpisodesSection(KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail;
  if (d == null || !d.isAnime) return null;
  return _unitsSection(KitsuSectionType.episodes, data, host);
}

/// Chapters (manga), in the same cards.
KitsuDetailSection? kitsuChaptersSection(KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail;
  if (d == null || d.isAnime) return null;
  return _unitsSection(KitsuSectionType.chapters, data, host);
}

KitsuDetailSection? _unitsSection(KitsuSectionType type, KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail!;
  final units = host.shownUnits.nodes;
  if (units.isEmpty) return null;
  final now = host.now();
  final fallback = d.banner?.url ?? d.poster?.url;
  return KitsuDetailSection(
    type,
    KitsuCardRow(
      count: units.length,
      itemBuilder: (context, i) => KitsuUnitCard(
        unit: units[i],
        kind: d.kind,
        fallbackUrl: fallback,
        watched: data.watched(units[i].number),
        now: now,
        onTap: () => host.openUnit(units[i]),
      ),
    ),
    onViewAll: (_) => host.openUnits(),
  );
}

/// Volumes (manga): Kitsu's volumes with their cover and release date.
KitsuDetailSection? kitsuVolumesSection(KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail;
  if (d == null || d.isAnime || d.volumes.isEmpty) return null;
  final volumes = d.volumes;
  return KitsuDetailSection(
    KitsuSectionType.volumes,
    Builder(builder: (context) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      const width = 110.0;
      const picture = width * 1.5;
      return SizedBox(
        height: picture + MediaQuery.textScalerOf(context).scale(44),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: kitsuDetailPadding),
          itemCount: volumes.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (context, i) {
            final v = volumes[i];
            return SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KitsuWidePicture(
                    url: v.thumbnail?.url,
                    fallbackUrl: d.poster?.url,
                    number: v.number,
                    width: width,
                    height: picture,
                  ),
                  const SizedBox(height: 6),
                  Text(KitsuMediaFormat.unitName(d.kind, v.number, volume: true),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                  if (v.releasedAt != null)
                    Text(KitsuMediaFormat.date(v.releasedAt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
            );
          },
        ),
      );
    }),
  );
}

/// Whether [u] is still to come at [now].
bool kitsuUnitUpcoming(KitsuUnit u, DateTime now) => u.releasedAt != null && u.releasedAt!.isAfter(now);

/// The line under a unit: its countdown when still to come, else its date.
String kitsuUnitLine(KitsuUnit u, DateTime now) {
  final at = u.releasedAt;
  if (at == null) return '';
  final countdown = at.isAfter(now) ? KitsuDetailFormat.countdown(at, now: now) : null;
  return countdown != null ? S.current.Alt_Airs_In(countdown) : KitsuDetailFormat.day(at);
}

/// One episode or chapter card (the MAL page's): thumbnail with its number (and a tick once
/// seen), title, date or countdown.
class KitsuUnitCard extends StatelessWidget {
  final KitsuUnit unit;
  final KitsuMediaKind kind;
  final String? fallbackUrl;
  final bool watched;
  final DateTime now;
  final VoidCallback onTap;

  const KitsuUnitCard({
    super.key,
    required this.unit,
    required this.kind,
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
    final u = unit;
    final upcoming = kitsuUnitUpcoming(u, now);
    final title = u.title ?? KitsuMediaFormat.unitName(kind, u.number);
    return SizedBox(
      width: kitsuMediaCardWidth,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(children: [
              KitsuWidePicture(url: u.thumbnail?.url, fallbackUrl: fallbackUrl, number: u.number, dimmed: upcoming),
              Positioned(left: 6, bottom: 6, child: KitsuPictureBadge(text: '${u.number}')),
              if (watched)
                Positioned(
                  right: 6,
                  top: 6,
                  child: KitsuPictureBadge(
                    key: const ValueKey('kitsu-unit-watched'),
                    text: kind == KitsuMediaKind.anime ? s.Kr_Watched : s.Kti_Read,
                    icon: Icon(Icons.check_rounded, size: 14, color: AppColors.of(context).completed.color),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(kitsuUnitLine(u, now),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: upcoming ? scheme.primary : scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

/// One row of every episode or chapter: thumbnail, number and title, date; a tick once seen.
class KitsuUnitListRow extends StatelessWidget {
  final KitsuUnit unit;
  final KitsuMediaKind kind;
  final String? fallbackUrl;
  final bool watched;
  final DateTime now;
  final VoidCallback onTap;

  const KitsuUnitListRow({
    super.key,
    required this.unit,
    required this.kind,
    required this.now,
    required this.onTap,
    this.fallbackUrl,
    this.watched = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final u = unit;
    final upcoming = kitsuUnitUpcoming(u, now);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: kitsuDetailPadding, vertical: 6),
        child: Row(children: [
          KitsuWidePicture(
            url: u.thumbnail?.url,
            fallbackUrl: fallbackUrl,
            number: u.number,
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
                Text(KitsuDetailFormat.unitHeading(kind, u),
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(kitsuUnitLine(u, now),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: upcoming ? scheme.primary : scheme.onSurfaceVariant)),
              ],
            ),
          ),
          if (watched) Icon(Icons.check_circle_rounded, color: AppColors.of(context).completed.color, size: 20),
        ]),
      ),
    );
  }
}
