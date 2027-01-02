import 'package:flutter/material.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_data.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_host.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_sections.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_cards.dart';

/// Reactions (Kitsu's short reviews, in place of MAL's reviews): the most liked ones in a
/// column like MAL's reviews section (a tap opens the whole text); the arrow every reaction.
KitsuDetailSection? kitsuReactionsSection(KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail;
  if (d == null || d.reactions.nodes.isEmpty) return null;
  return KitsuDetailSection(
    KitsuSectionType.reactions,
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: kitsuDetailPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final r in d.reactions.nodes.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SizedBox(height: 170, child: KitsuReactionCard(reaction: r, kind: d.kind, width: null)),
            ),
        ],
      ),
    ),
    onViewAll: (_) => host.openAllReactions(),
  );
}

/// Posts: the latest posts about the title (the media feed); a tap opens the post, the arrow the
/// whole discussion.
KitsuDetailSection? kitsuPostsSection(KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail;
  if (d == null || d.posts.nodes.isEmpty) return null;
  return KitsuDetailSection(
    KitsuSectionType.posts,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final p in d.posts.nodes.take(3)) KitsuPostTile(post: p, onTap: () => host.openPost(p))],
    ),
    onViewAll: (_) => host.openPosts(),
  );
}

/// Quotes: the characters' lines Kitsu keeps for the title.
KitsuDetailSection? kitsuQuotesSection(KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail;
  if (d == null || d.quotes.nodes.isEmpty) return null;
  return KitsuDetailSection(
    KitsuSectionType.quotes,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final q in d.quotes.nodes) if (q.lines.isNotEmpty) KitsuQuoteTile(q)],
    ),
  );
}
