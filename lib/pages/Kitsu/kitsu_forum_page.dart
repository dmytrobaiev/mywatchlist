import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_group_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_post_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_feed.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_feed_list.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_groups_list.dart';

/// The Kitsu community on MyAnimeList's forum layout (the AniList app's restyle): the tabs
/// Following (the timeline of the people the user follows, signed in), Global (the latest posts
/// of the site), News (the Kitsu News Network, group 596) and Groups (the directory, searchable).
/// Posts open their thread, groups their own feed, avatars the Kitsu profile; signed in, the
/// Following and Global tabs have a button to post.
///
/// With [showAppBar] it is a page of its own (app bar with a back button, the tabs under it);
/// without, the tabs alone under the host's bar (the Kitsu app's Feed tab).
class KitsuForumPage extends StatefulWidget {
  /// Source of the data; defaults to the shared Kitsu client.
  final KitsuFeed? feed;
  final bool showAppBar;
  const KitsuForumPage({super.key, this.feed, this.showAppBar = true});

  static const String siteUrl = KitsuFeed.siteUrl;

  @override
  State<KitsuForumPage> createState() => _KitsuForumPageState();
}

class _KitsuForumPageState extends State<KitsuForumPage> with SingleTickerProviderStateMixin {
  late final KitsuFeed _feed = widget.feed ?? KitsuFeed();
  late final bool _signedIn = _feed.service.signedIn;
  late final KitsuFeedController? _following = _signedIn ? _feed.following() : null;
  late final KitsuFeedController _global = _feed.latest();
  late final KitsuFeedController _news = _feed.news();
  late final TabController _tabs = TabController(length: _signedIn ? 4 : 3, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    _following?.dispose();
    _global.dispose();
    _news.dispose();
    super.dispose();
  }

  void _openGroup(String id, String name) => openKitsuGroup(context, id, name, feed: widget.feed);

  Widget _list(KitsuFeedController c, {KitsuPostTarget? compose, String? empty}) => _KeepAlive(
        child: KitsuFeedList(
          controller: c,
          service: _feed.service,
          compose: compose,
          emptyLabel: empty,
          onOpenPost: (p) => openKitsuPost(context, p.id, feed: widget.feed, controller: c),
          onOpenGroup: _openGroup,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final tabs = TabBar(
      controller: _tabs,
      tabs: [
        if (_signedIn) Tab(text: s.Als_Following),
        Tab(text: s.Als_Global),
        Tab(text: s.Kc_Tab_News),
        Tab(text: s.Kc_Tab_Groups),
      ],
    );
    final body = TabBarView(
      controller: _tabs,
      children: [
        if (_following != null)
          _list(_following, compose: KitsuPostTarget.feed, empty: s.Kso_Following_Empty),
        _list(_global, compose: KitsuPostTarget.feed),
        _list(_news),
        KitsuGroupsList(
          feed: _feed,
          onOpenGroup: (g) => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => KitsuGroupScreen(group: g, feed: widget.feed),
          )),
        ),
      ],
    );
    if (!widget.showAppBar) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Column(children: [tabs, Expanded(child: body)]),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(s.Hw_Tab_Forum), bottom: tabs),
      body: body,
    );
  }
}

class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
