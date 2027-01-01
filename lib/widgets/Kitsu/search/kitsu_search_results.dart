import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_person_routes.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_search_service.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_labels.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// `TV · 28 eps · 2023` (anime) or `Manga · 120 ch · 2019`.
String kitsuTypeLine(KitsuMedia m) {
  final s = S.current;
  final length = m.total > 0
      ? (m.isAnime ? s.Srch_Episodes_Short(m.total) : s.Als_Chapters_Short(m.total))
      : (!m.isAnime && m.totalVolumes > 0 ? s.Srch_Volumes_Short(m.totalVolumes) : null);
  final year = m.startDate != null && m.startDate!.length >= 4 ? m.startDate!.substring(0, 4) : null;
  return [
    if (m.subtype != null) KitsuLabels.subtype(m.subtype!),
    if (length != null) length,
    if (year != null) year,
  ].join(' · ');
}

/// Kitsu's approval of [m] (0-100), null when nobody rated it.
int? kitsuApproval(KitsuMedia m) => m.meanScore == null ? null : (m.meanScore! * 10).round();

/// The card of a title of the search: the shared [KitsuTitleCard] (its status / "+" corner),
/// [onOpen] on a tap.
KitsuTitleCard kitsuResultCard(KitsuMedia m, {required VoidCallback onOpen, Key? key}) => KitsuTitleCard.media(
      m,
      key: key,
      layout: KitsuTitleCardLayout.comfortable,
      subtitle: kitsuTypeLine(m),
      onTap: onOpen,
    );

/// The titles found, as a sliver: a grid of [KitsuTitleCard]s or rows, built lazily.
Widget kitsuMediaResultsSliver({
  required List<KitsuMedia> items,
  required bool grid,
  required void Function(KitsuMedia media) onOpen,
}) {
  if (!grid) {
    return SliverFixedExtentList.builder(
      itemExtent: KitsuResultRow.height,
      itemCount: items.length,
      itemBuilder: (_, i) => KitsuResultRow(
        key: ValueKey('kse-result-${items[i].category}-${items[i].id}'),
        media: items[i],
        onOpen: () => onOpen(items[i]),
      ),
    );
  }
  return KitsuTitleSliverGrid(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    itemCount: items.length,
    itemBuilder: (_, i) => kitsuResultCard(
      items[i],
      key: ValueKey('kse-result-${items[i].category}-${items[i].id}'),
      onOpen: () => onOpen(items[i]),
    ),
  );
}

final Map<String, NumberFormat> _compact = {};
String _compactOf(int n) => _compact.putIfAbsent(Intl.getCurrentLocale(), NumberFormat.compact).format(n);

/// A title of the search as a row (MyAnimeList's list row): the cover with the status / "+"
/// corner, the title, the type line, Kitsu's approval and the members. Fixed height.
class KitsuResultRow extends StatelessWidget {
  static const double height = 112;

  final KitsuMedia media;
  final VoidCallback onOpen;

  const KitsuResultRow({super.key, required this.media, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final m = media;
    final score = kitsuApproval(m);
    final title = KitsuCardTitle(
      id: m.id,
      category: m.category,
      title: m.title,
      posterUrl: m.largePosterUrl ?? m.posterUrl,
      subtype: m.subtype,
      total: m.total,
    );
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 67,
              height: 100,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppImage(
                    url: m.posterUrl ?? m.largePosterUrl,
                    borderRadius: BorderRadius.circular(KitsuTitleCard.radius),
                    placeholderColor: scheme.surfaceContainerHighest,
                    semanticLabel: m.title,
                  ),
                  PositionedDirectional(end: 0, bottom: 0, child: KitsuCardCorner(title: title, size: 26)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    kitsuTypeLine(m),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (score != null) ...[
                        Icon(Icons.favorite_rounded, size: 14, color: kitsuScoreRole(context, score).color),
                        const SizedBox(width: 3),
                        Text('$score%', style: theme.textTheme.labelMedium),
                        const SizedBox(width: 12),
                      ],
                      if (m.userCount > 0) ...[
                        Icon(Icons.people_alt_outlined, size: 14, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 3),
                        Text(_compactOf(m.userCount),
                            style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Where a tap on a character, person or user of the search goes: their Kitsu page in the
/// app, a user's Kitsu profile.
Future<void> openKitsuSearchHit(BuildContext context, KitsuSearchHit hit) {
  switch (hit.kind) {
    case KitsuSearchKind.users:
      return AppRoutes.openUserProfile(context, tracker: AccountType.kitsu, username: hit.slug ?? hit.name);
    case KitsuSearchKind.characters:
      return openKitsuCharacter(context, hit.id);
    case KitsuSearchKind.people:
      return openKitsuPerson(context, hit.id);
    case KitsuSearchKind.anime:
    case KitsuSearchKind.manga:
      return Future.value();
  }
}

/// Width and picture height of a person card of the grid.
const double kKitsuHitCardWidth = 110;
const double kKitsuHitCardImage = 156;

/// The characters, people or users found, as a sliver: rows, or a grid of cards.
Widget kitsuHitResultsSliver({required List<KitsuSearchHit> hits, required bool grid}) {
  if (!grid) {
    return SliverFixedExtentList.builder(
      itemExtent: KitsuHitRow.height,
      itemCount: hits.length,
      itemBuilder: (_, i) => KitsuHitRow(key: ValueKey('kse-hit-${hits[i].kind.name}-${hits[i].id}'), hit: hits[i]),
    );
  }
  return SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    sliver: SliverLayoutBuilder(builder: (context, constraints) {
      const spacing = 10.0;
      final width = constraints.crossAxisExtent;
      final columns = ((width + spacing) / (kKitsuHitCardWidth + spacing)).floor().clamp(2, 8);
      final cell = (width - spacing * (columns - 1)) / columns;
      final image = cell * kKitsuHitCardImage / kKitsuHitCardWidth;
      return SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: spacing,
          mainAxisSpacing: 12,
          mainAxisExtent: image + 8 + MediaQuery.textScalerOf(context).scale(36),
        ),
        itemCount: hits.length,
        itemBuilder: (context, i) => KitsuHitCard(
          key: ValueKey('kse-hit-${hits[i].kind.name}-${hits[i].id}'),
          hit: hits[i],
          width: cell,
          imageHeight: image,
        ),
      );
    }),
  );
}

/// A character, person or user of the search as a card: picture and name.
class KitsuHitCard extends StatelessWidget {
  final KitsuSearchHit hit;
  final double width;
  final double imageHeight;

  const KitsuHitCard({super.key, required this.hit, required this.width, required this.imageHeight});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final round = hit.kind == KitsuSearchKind.users;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => openKitsuSearchHit(context, hit),
      child: Column(
        crossAxisAlignment: round ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          AppImage(
            url: hit.imageUrl,
            width: round ? width * 0.9 : width,
            height: round ? width * 0.9 : imageHeight,
            borderRadius: BorderRadius.circular(round ? width : 12),
            placeholderColor: scheme.surfaceContainerHighest,
            person: true,
          ),
          const SizedBox(height: 6),
          Text(
            hit.name,
            maxLines: 2,
            textAlign: round ? TextAlign.center : TextAlign.start,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// A character, person or user of the search as a row. Fixed height.
class KitsuHitRow extends StatelessWidget {
  static const double height = 84;

  final KitsuSearchHit hit;
  const KitsuHitRow({super.key, required this.hit});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = cs.onSurfaceVariant;
    final round = hit.kind == KitsuSearchKind.users;
    return InkWell(
      onTap: () => openKitsuSearchHit(context, hit),
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              SizedBox(
                width: 56,
                child: Center(
                  child: AppImage(
                    url: hit.imageUrl,
                    width: round ? 56 : 52,
                    height: round ? 56 : 72,
                    borderRadius: BorderRadius.circular(round ? 28 : 8),
                    placeholderColor: cs.surfaceContainerHighest,
                    errorWidget: (_) => ColoredBox(
                      color: cs.surfaceContainerHighest,
                      child: Icon(Icons.person_outline_rounded, color: muted),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(hit.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w400)),
                    if (hit.detail != null)
                      Text(hit.detail!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
