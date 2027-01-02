import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_feed_parts.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_social_ui.dart';

/// One comment of a post in MyAnimeList's post look (the AniList app's forum comment): picture,
/// name and time, like, the text under the name, then Reply and the fold toggle of its replies.
/// Replies ([depth] 1: Kitsu threads are two levels deep) hang on a guide line. Own comments get
/// Delete in the menu.
class KitsuCommentTile extends StatelessWidget {
  const KitsuCommentTile({
    super.key,
    required this.comment,
    required this.depth,
    required this.isLiked,
    required this.likes,
    required this.onLike,
    required this.onReply,
    required this.onDelete,
    required this.onToggleFold,
    this.replyCount = 0,
    this.folded = false,
    this.mine = false,
    this.canReply = true,
  });

  final KitsuComment comment;
  final int depth;
  final bool isLiked;
  final int likes;

  /// Replies under the comment (shown or not).
  final int replyCount;
  final bool folded;
  final bool mine;
  final bool canReply;
  final VoidCallback onLike;
  final VoidCallback onReply;
  final VoidCallback onDelete;
  final VoidCallback onToggleFold;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    final avatar = depth == 0 ? 40.0 : 30.0;
    final bodyStart = avatar + 10;
    final a = comment.author;
    final content = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KitsuByline(
            name: a.name,
            avatarUrl: a.avatar?.url,
            userId: a.id,
            slug: a.slug,
            at: comment.createdAt,
            avatarSize: avatar,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                KitsuLikeButton(isLiked: isLiked, count: likes, onToggle: onLike),
                if (mine)
                  PopupMenuButton<int>(
                    tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                    icon: Icon(Icons.more_vert, size: 20, color: scheme.onSurfaceVariant),
                    onSelected: (_) => onDelete(),
                    itemBuilder: (_) => [PopupMenuItem(value: 0, child: Text(s.Delete))],
                  ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsetsDirectional.only(start: bodyStart, top: 2, end: 8),
            child: KitsuBody(text: comment.content, html: comment.contentHtml),
          ),
          Padding(
            padding: EdgeInsetsDirectional.only(start: bodyStart - 8),
            child: Row(
              children: [
                if (canReply)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: scheme.onSurfaceVariant,
                    ),
                    onPressed: onReply,
                    icon: const Icon(Icons.reply_rounded, size: 18),
                    label: Text(s.Als_Reply),
                  ),
                if (replyCount > 0)
                  TextButton.icon(
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: onToggleFold,
                    icon: Icon(folded ? Icons.expand_more : Icons.expand_less, size: 18),
                    label: Text(folded ? s.Al_Replies(replyCount) : s.Als_Hide_Replies),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: depth == 0 ? Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))) : null,
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: depth * 14.0),
        child: depth == 0
            ? content
            : DecoratedBox(
                decoration: BoxDecoration(
                  border: BorderDirectional(start: BorderSide(color: scheme.outlineVariant, width: 2)),
                ),
                child: content,
              ),
      ),
    );
  }
}
