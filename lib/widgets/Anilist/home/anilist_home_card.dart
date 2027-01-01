import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_media_page.dart' show openAnilistMediaPage;
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/widgets/Anilist/cards/anilist_title_card.dart' show AnilistTitleCard;
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

/// Opens the AniList title page of [media] (its title and cover show while it loads).
void openAnilistHomeTitle(BuildContext context, AnilistMedia media) =>
    openAnilistMediaPage(context, id: media.id, title: media.title, coverUrl: media.coverUrl);

/// Title row of an AniList home section, drawn like MyAnimeList's home headers: the title and,
/// when [onTap] opens the whole list, the "View all" arrow. The whole row is the tap target.
class AnilistHomeHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onTap;

  const AnilistHomeHeader({super.key, required this.title, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ),
          if (onTap != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: Icon(
                Icons.arrow_forward_rounded,
                size: 22,
                color: theme.colorScheme.onSurfaceVariant,
                semanticLabel: S.current.Hw_View_All,
              ),
            ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}

/// Placeholder of a home row while it loads (one shared shimmer).
class AnilistHomeRowSkeleton extends StatelessWidget {
  final double cardWidth;
  final double cardHeight;

  const AnilistHomeRowSkeleton({super.key, required this.cardWidth, required this.cardHeight});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ShimmerColor(
      Container(
        height: cardHeight,
        padding: const EdgeInsets.all(8),
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 6,
          itemExtent: cardWidth + 12,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          itemBuilder: (_, __) => Padding(
            padding: const EdgeInsets.only(top: 4, left: 6, right: 6),
            child: DecoratedBox(
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(AnilistTitleCard.radius)),
            ),
          ),
        ),
      ),
    );
  }
}
