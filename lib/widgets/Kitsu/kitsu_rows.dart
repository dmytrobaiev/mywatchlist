import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuFeedPost, KitsuReaction;
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_feed_parts.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// Size of a news card of the Kitsu home.
abstract final class KitsuNewsCards {
  static const double width = 290;
  static const double height = 150;
}

/// Size of a reaction card of the Kitsu home.
abstract final class KitsuReactionCards {
  static const double width = 280;
  static const double height = 132;
}

/// One news post in the home row: author and time, then the first lines of text.
class KitsuNewsCard extends StatelessWidget {
  final KitsuFeedPost post;
  final VoidCallback onTap;

  const KitsuNewsCard({super.key, required this.post, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final user = post.user;
    return SizedBox(
      width: KitsuNewsCards.width,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KitsuByline(
                  name: user?.name ?? '?',
                  avatarUrl: user?.avatarUrl,
                  at: post.createdAt,
                  nsfw: post.isNsfw,
                  avatarSize: 30,
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ClipRect(
                    child: KitsuGuardedBody(
                      text: post.content,
                      isSpoiler: post.isSpoiler,
                      isNsfw: post.isNsfw,
                      maxLines: 4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One reaction of the home: the title's poster, the reaction, its author and its votes. A tap
/// opens the title's Kitsu page.
class KitsuHomeReactionCard extends StatelessWidget {
  final KitsuReaction reaction;

  const KitsuHomeReactionCard({super.key, required this.reaction});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final media = reaction.media;
    return SizedBox(
      width: KitsuReactionCards.width,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: media == null
              ? null
              : () => openKitsuTitle(context,
                  kind: media.kind, id: media.id, slug: media.slug, title: media.titles.display, posterUrl: media.poster?.url),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppImage(
                url: media?.poster?.url,
                width: 80,
                placeholderColor: scheme.surfaceContainerHighest,
                semanticLabel: media?.titles.display,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (media != null)
                        Text(media.titles.display,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge),
                      const SizedBox(height: 4),
                      Expanded(
                        child: Text(reaction.text,
                            maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(reaction.author.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                          ),
                          Icon(Icons.arrow_upward_rounded, size: 14, color: scheme.primary),
                          Text('${reaction.likes}',
                              semanticsLabel: S.current.Kr_Reaction_Votes(reaction.likes),
                              style: theme.textTheme.labelSmall?.copyWith(color: scheme.primary)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
