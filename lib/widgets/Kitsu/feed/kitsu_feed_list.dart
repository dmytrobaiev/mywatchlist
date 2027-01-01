import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart' show KitsuSessionExpired;
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_feed_parts.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_post_tile.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_social_ui.dart';

/// Where a new post of a list goes: the user's own feed, a group, or a title's discussion.
@immutable
class KitsuPostTarget {
  final String? groupId;
  final KitsuMediaKind? mediaKind;
  final String? mediaId;
  const KitsuPostTarget({this.groupId, this.mediaKind, this.mediaId});

  /// The signed-in user's own feed.
  static const KitsuPostTarget feed = KitsuPostTarget();
}

/// The posts of a [KitsuFeedController] as MyAnimeList's forum rows (flat, thin dividers): loads
/// on first build (the kept answer when there is one), more near the end, pull to refresh,
/// retry on error. Tapping a post calls [onOpenPost]; likes write at once (signed in). With
/// [compose], a button posts there (Kitsu allows three posts a minute).
class KitsuFeedList extends StatefulWidget {
  final KitsuFeedController controller;
  final void Function(KitsuFeedPost post) onOpenPost;

  /// Shown above the posts (a group header).
  final Widget? header;
  final String? emptyLabel;
  final IconData emptyIcon;

  /// Reads the viewer and writes the likes; the shared service by default.
  final KitsuFeedService? service;
  final KitsuPostTarget? compose;
  final void Function(String groupId, String name)? onOpenGroup;

  const KitsuFeedList({
    super.key,
    required this.controller,
    required this.onOpenPost,
    this.header,
    this.emptyLabel,
    this.emptyIcon = Icons.forum_outlined,
    this.service,
    this.compose,
    this.onOpenGroup,
  });

  @override
  State<KitsuFeedList> createState() => _KitsuFeedListState();
}

class _KitsuFeedListState extends State<KitsuFeedList> {
  String? _viewerId;

  KitsuFeedService get _service => widget.service ?? KitsuFeedService.instance;

  @override
  void initState() {
    super.initState();
    if (!widget.controller.isLoaded && !widget.controller.isLoading) widget.controller.loadMore();
    if (_service.signedIn) {
      _service.viewerId().then((id) {
        if (mounted && id != _viewerId) setState(() => _viewerId = id);
      });
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.extentAfter < 600) widget.controller.loadMore();
    return false;
  }

  Future<void> _compose() async {
    final target = widget.compose;
    if (target == null) return;
    final s = S.of(context);
    await showKitsuComposer(
      context,
      service: _service,
      title: s.Kso_New_Post,
      sendLabel: s.Kso_Send_Post,
      flags: true,
      submit: (draft) async {
        final post = await _service.createPost(
          content: draft.text,
          spoiler: draft.spoiler,
          nsfw: draft.nsfw,
          groupId: target.groupId,
          mediaKind: target.mediaKind,
          mediaId: target.mediaId,
        );
        widget.controller.insert(post);
      },
    );
  }

  Widget _withHeader(Widget body) =>
      widget.header == null ? body : Column(children: [widget.header!, Expanded(child: body)]);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = widget.controller;
    final list = ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        if (c.error != null) {
          return _withHeader(RefreshIndicator(
            onRefresh: c.reload,
            child: KitsuStateMessage(
              icon: Icons.cloud_off_outlined,
              title: s.Kc_Error_Title,
              body: c.error is KitsuSessionExpired ? kitsuErrorText(c.error!) : null,
              actionLabel: s.Kc_Retry,
              onAction: c.reload,
            ),
          ));
        }
        if (c.isFirstLoad || (!c.isLoaded && c.length == 0)) {
          return _withHeader(const KitsuSkeleton());
        }
        if (c.length == 0) {
          return _withHeader(RefreshIndicator(
            onRefresh: c.reload,
            child: KitsuStateMessage(icon: widget.emptyIcon, title: widget.emptyLabel ?? s.Kc_Empty),
          ));
        }
        final head = widget.header == null ? 0 : 1;
        final divider = Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5);
        return RefreshIndicator(
          onRefresh: c.reload,
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(bottom: widget.compose == null ? 24 : 88),
              itemCount: head + c.length + 1,
              separatorBuilder: (_, i) => i < head ? const SizedBox.shrink() : Divider(height: 1, color: divider),
              itemBuilder: (context, i) {
                if (i < head) return widget.header!;
                final index = i - head;
                if (index == c.length) {
                  return KitsuListFooter(loading: c.isLoading, failed: c.loadMoreFailed, onRetry: c.loadMore);
                }
                final post = c[index];
                return KitsuFeedPostTile(
                  key: ValueKey(post.id),
                  post: post,
                  extras: c.extrasOf(post.id),
                  likeId: c.likeOf(post.id),
                  viewerId: _viewerId,
                  service: _service,
                  onTap: () => widget.onOpenPost(post),
                  onLike: (id, count) => c.setLike(post.id, id, count),
                  onDeleted: () => c.remove(post.id),
                  onOpenGroup: widget.onOpenGroup,
                );
              },
            ),
          ),
        );
      },
    );
    if (widget.compose == null || !_service.signedIn) return list;
    return Stack(
      children: [
        Positioned.fill(child: list),
        PositionedDirectional(
          end: 16,
          bottom: 16,
          child: FloatingActionButton(
            heroTag: null,
            tooltip: s.Kso_New_Post,
            onPressed: _compose,
            child: const Icon(Icons.edit_outlined),
          ),
        ),
      ],
    );
  }
}
