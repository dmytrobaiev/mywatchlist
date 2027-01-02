import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_feed_parts.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_social_ui.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';

/// One post of a feed in MyAnimeList's forum post look (the AniList app's activity row): author
/// and time, the text under the name (behind a tap when it is a spoiler or sensitive), the title
/// and group it is in, then the comments and the like. The row opens the post; the menu copies
/// its link, opens it on kitsu.app and deletes the user's own post.
class KitsuFeedPostTile extends StatelessWidget {
  /// Where the text starts: past the 40 dp picture and its gap.
  static const double _bodyStart = 50;

  const KitsuFeedPostTile({
    super.key,
    required this.post,
    required this.service,
    required this.onTap,
    this.extras = KitsuPostExtras.none,
    this.likeId,
    this.viewerId,
    this.onLike,
    this.onDeleted,
    this.onOpenGroup,
  });

  final KitsuFeedPost post;
  final KitsuPostExtras extras;
  final KitsuFeedService service;
  final VoidCallback onTap;

  /// The user's like of the post (null: not liked).
  final String? likeId;
  final String? viewerId;
  final void Function(String? likeId, int count)? onLike;
  final VoidCallback? onDeleted;
  final void Function(String groupId, String name)? onOpenGroup;

  bool get _mine => viewerId != null && post.user?.id == viewerId;

  Future<void> _menu(BuildContext context, _PostAction action) async {
    final s = S.of(context);
    final url = KitsuFeed.postUrl(post.id);
    switch (action) {
      case _PostAction.open:
        onTap();
      case _PostAction.copyLink:
        await Clipboard.setData(ClipboardData(text: url));
        if (context.mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.Als_Link_Copied)));
        }
      case _PostAction.browser:
        await openLink(context, url, confirm: false);
      case _PostAction.delete:
        if (!await confirmKitsuDelete(context, s.Kso_Delete_Post) || !context.mounted) return;
        final done = await runKitsuWrite(context, service, () async {
          await service.deletePost(post.id);
          return true;
        });
        if (done == true) onDeleted?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.of(context);
    final user = post.user;
    final media = extras.media;
    final group = extras.groupName;
    final menu = PopupMenuButton<_PostAction>(
      icon: Icon(Icons.more_vert, size: 20, color: scheme.onSurfaceVariant),
      tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
      onSelected: (action) => _menu(context, action),
      itemBuilder: (_) => [
        PopupMenuItem(value: _PostAction.open, child: Text(s.Kso_Open_Post)),
        PopupMenuItem(value: _PostAction.copyLink, child: Text(s.Als_Copy_Link)),
        PopupMenuItem(value: _PostAction.browser, child: Text(s.Open_In_Browser)),
        if (_mine) PopupMenuItem(value: _PostAction.delete, child: Text(s.Delete)),
      ],
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KitsuByline(
              name: user?.name ?? '',
              avatarUrl: user?.avatarUrl,
              userId: user?.id,
              slug: user?.slug,
              at: post.createdAt,
              nsfw: post.isNsfw,
              avatarSize: 40,
              trailing: menu,
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: _bodyStart, top: 2, end: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KitsuGuardedBody(
                    text: post.content,
                    isSpoiler: post.isSpoiler,
                    isNsfw: post.isNsfw,
                    maxLines: 8,
                  ),
                  if (media != null || group != null) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (media != null)
                          KitsuTag(
                            label: media.title,
                            icon: media.kind == KitsuMediaKind.manga ? Icons.menu_book_outlined : Icons.tv,
                            onTap: () => openKitsuTitle(
                              context,
                              kind: media.kind,
                              id: media.id,
                              slug: media.slug,
                              title: media.title,
                              posterUrl: media.posterUrl,
                            ),
                          ),
                        if (group != null)
                          KitsuTag(
                            label: group,
                            icon: Icons.groups_outlined,
                            onTap: onOpenGroup == null || extras.groupId == null
                                ? null
                                : () => onOpenGroup!(extras.groupId!, group),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: _bodyStart - 8),
              child: Row(
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.onSurfaceVariant,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: onTap,
                    icon: const Icon(Icons.mode_comment_outlined, size: 18),
                    label: Text(
                      post.commentsCount > 0 ? '${post.commentsCount}' : s.Als_Reply,
                      semanticsLabel: s.Kc_Comment_Count(post.commentsCount),
                    ),
                  ),
                  const Spacer(),
                  KitsuLikeButton(
                    isLiked: likeId != null,
                    count: post.likesCount,
                    onToggle: () => toggleKitsuLike(
                      context,
                      service: service,
                      likeId: likeId,
                      count: post.likesCount,
                      like: () => service.likePost(post.id),
                      unlike: service.unlikePost,
                      apply: (id, count) => onLike?.call(id, count),
                    ),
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

enum _PostAction { open, copyLink, browser, delete }
