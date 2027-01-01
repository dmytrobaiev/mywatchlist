import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_data.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_format.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_host.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_sections.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_widgets.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart' show kitsuScoreRole;
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_cards.dart' show KitsuRatingHistogram;
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';

/// Stats: Kitsu's rankings (a tap opens the ranking), the members and the favourites.
KitsuDetailSection? kitsuStatsSection(KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail;
  if (d == null) return null;
  final rated = d.averageRatingRank;
  final popular = d.userCountRank;
  final members = d.userCount ?? 0;
  final favourites = data.favourites;
  if (rated == null && popular == null && members <= 0 && favourites <= 0) return null;
  return KitsuDetailSection(
    KitsuSectionType.stats,
    Builder(builder: (context) {
      final theme = Theme.of(context);
      final colors = AppColors.of(context);
      const padding = EdgeInsets.symmetric(horizontal: kitsuDetailPadding + 10);
      final s = S.current;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (rated != null)
            ListTile(
              dense: true,
              contentPadding: padding,
              leading: Icon(Icons.star_rounded, color: colors.score.color),
              title: Text(s.Kmp_Rank_Rated(KitsuDetailFormat.number(rated)), style: theme.textTheme.bodyMedium),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => host.openRanking(KitsuRanking.rated),
            ),
          if (popular != null)
            ListTile(
              dense: true,
              contentPadding: padding,
              leading: Icon(Icons.favorite_rounded, color: colors.danger.color),
              title: Text(s.Kmp_Rank_Popular(KitsuDetailFormat.number(popular)), style: theme.textTheme.bodyMedium),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => host.openRanking(KitsuRanking.popular),
            ),
          if (members > 0)
            ListTile(
              dense: true,
              contentPadding: padding,
              leading: Icon(Icons.group_rounded, color: theme.colorScheme.primary),
              title: Text(KitsuMediaFormat.users(members), style: theme.textTheme.bodyMedium),
            ),
          if (favourites > 0)
            ListTile(
              dense: true,
              contentPadding: padding,
              leading: Icon(Icons.favorite_border_rounded, color: colors.dropped.color),
              title: Text(KitsuMediaFormat.favorites(favourites), style: theme.textTheme.bodyMedium),
            ),
        ],
      );
    }),
  );
}

/// Score stats: Kitsu's approval in a ring, then the rating histogram in the account's rating
/// system, read when the section comes near (JSON:API: GraphQL has no `ratingFrequencies`).
KitsuDetailSection? kitsuScoreStatsSection(KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail;
  if (d == null || (d.averageRating == null && (data.ratings?.total ?? 0) == 0)) return null;
  final average = d.averageRating;
  return KitsuDetailSection(
    KitsuSectionType.scoreStats,
    Builder(builder: (context) {
      final theme = Theme.of(context);
      final score = average?.round();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (score != null)
            Center(
              child: Column(children: [
                KitsuScoreRing(
                  score: score,
                  color: kitsuScoreRole(context, score).color,
                  size: 72,
                  label: Text(
                    KitsuMediaFormat.score(average!),
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 8),
                Text(S.current.Kti_Approval,
                    style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ]),
            ),
          const SizedBox(height: 18),
          KitsuLazyLoad<KitsuRatingFrequencies>(
            key: ValueKey(('kitsu-ratings', d.id, host.generation)),
            load: host.ratings,
            builder: (context, ratings, done) {
              if (!done) return const KitsuBlockSkeletonBox(height: 150);
              if (ratings == null || ratings.total == 0) return const SizedBox.shrink();
              return KitsuRatingHistogram(ratings);
            },
          ),
        ],
      );
    }),
  );
}
