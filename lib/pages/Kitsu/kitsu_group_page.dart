import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_post_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_feed_list.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_feed_parts.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_groups_list.dart';

/// Opens group [id] (a group tag of a post: only its id and name are known).
Future<void> openKitsuGroup(BuildContext context, String id, String name, {KitsuFeed? feed}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => KitsuGroupScreen(group: KitsuGroup(id: id, name: name), feed: feed),
    ));

/// One Kitsu group, as a MyAnimeList forum board: its picture, members and tagline, then the
/// feed of its posts; signed in, a button posts in it (Kitsu refuses it to non-members).
class KitsuGroupScreen extends StatefulWidget {
  final KitsuGroup group;
  final KitsuFeed? feed;
  const KitsuGroupScreen({super.key, required this.group, this.feed});

  @override
  State<KitsuGroupScreen> createState() => _KitsuGroupScreenState();
}

class _KitsuGroupScreenState extends State<KitsuGroupScreen> {
  late final KitsuFeed _feed = widget.feed ?? KitsuFeed();
  late final KitsuFeedController _controller = _feed.group(widget.group.id);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final g = widget.group;
    final tagline = g.tagline?.trim() ?? '';
    final news = g.id == KitsuFeed.newsGroupId;
    return Scaffold(
      appBar: AppBar(
        title: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: s.Open_In_Browser,
            icon: const Icon(Icons.open_in_browser),
            onPressed: () => openLink(context, KitsuFeed.groupUrl(g.slug ?? g.id), confirm: false),
          ),
        ],
      ),
      body: KitsuFeedList(
        controller: _controller,
        service: _feed.service,
        emptyLabel: s.Kc_Group_Posts_Empty,
        // The Kitsu News Network is written by Kitsu's staff only.
        compose: news ? null : KitsuPostTarget(groupId: g.id),
        onOpenPost: (post) => openKitsuPost(context, post.id, feed: widget.feed, controller: _controller),
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              KitsuGroupAvatar(url: g.avatarUrl, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (g.membersCount > 0)
                      KitsuStatChip(icon: Icons.person_outline, label: s.Kc_Member_Count(g.membersCount)),
                    if (tagline.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(tagline,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ],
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
