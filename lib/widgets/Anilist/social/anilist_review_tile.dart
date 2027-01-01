import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_review_page.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_forum_common.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// "73 %" of the voters found it helpful; empty without votes.
String anilistHelpfulText(AnilistReview review) => review.ratingAmount <= 0
    ? ''
    : S.current.Als_Review_Helpful_Short((review.rating * 100 / review.ratingAmount).round());

/// A review in a feed as a MyAnimeList review card: the reviewer (picture, name) with the
/// score on the end side, the title reviewed (cover and name, in everyone's feeds), the
/// summary, then the date and the helpful share. A tap opens the whole review; [showMedia]
/// false (a title's own reviews) drops the title.
class AnilistReviewTile extends StatelessWidget {
  const AnilistReviewTile({
    super.key,
    required this.review,
    this.showMedia = true,
    this.onChanged,
  });

  final AnilistReview review;
  final bool showMedia;

  /// Called with the review as the page left it (votes).
  final ValueChanged<AnilistReview>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.of(context);
    final media = review.media;
    final helpful = anilistHelpfulText(review);
    final muted = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final meta = [
      formatAnilistTime(review.createdAt),
      if (helpful.isNotEmpty) helpful,
    ].where((t) => t.isNotEmpty).join(' \u00b7 ');
    final name = review.user?.name ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            final updated = await openAnilistReview(context, review.id, initial: review);
            if (updated != null) onChanged?.call(updated);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AnilistAvatar(username: name, url: review.user?.avatarUrl, size: 38),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (review.isPrivate)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: Icon(Icons.lock_outline,
                            size: 16, semanticLabel: s.Als_Private, color: scheme.onSurfaceVariant),
                      ),
                    AnilistScorePill(score: review.score),
                  ],
                ),
                if (showMedia && media != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      AppImage(
                        url: media.coverUrl,
                        width: 36,
                        height: 52,
                        borderRadius: BorderRadius.circular(6),
                        placeholderColor: scheme.surfaceContainerHighest,
                        semanticLabel: media.title,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          media.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  review.summary,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurface, height: 1.35),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
