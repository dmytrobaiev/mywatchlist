import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_post_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_my_library.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_feed_list.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';

/// The posts about one episode or chapter (`feeds/episode_aggr`, `feeds/chapter_aggr`).
class KitsuUnitDiscussionPage extends StatefulWidget {
  final KitsuUnit unit;
  final KitsuMediaKind kind;
  final String mediaTitle;
  final KitsuMyLibrary? service;
  final KitsuFeed? feed;

  const KitsuUnitDiscussionPage({
    super.key,
    required this.unit,
    required this.kind,
    required this.mediaTitle,
    this.service,
    this.feed,
  });

  @override
  State<KitsuUnitDiscussionPage> createState() => _KitsuUnitDiscussionPageState();
}

class _KitsuUnitDiscussionPageState extends State<KitsuUnitDiscussionPage> {
  late final KitsuFeedController _controller =
      (widget.service ?? KitsuMyLibrary.instance).unitFeed(widget.kind, widget.unit.id);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(KitsuMediaFormat.unitName(widget.kind, widget.unit.number)),
            Text(widget.mediaTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
      body: KitsuFeedList(
        controller: _controller,
        emptyLabel: S.current.Kr_Unit_Discussion_Empty,
        onOpenPost: (post) => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => KitsuPostPage(postId: post.id, feed: widget.feed),
        )),
      ),
    );
  }
}
