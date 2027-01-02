import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_post_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_profile.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_feed_parts.dart' show KitsuListFooter;
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_post_tile.dart' show KitsuFeedPostTile;
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_activity_tab.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_states.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_stats.dart' show KitsuHeatmap;

/// What the History tab lists.
enum KitsuHistoryView { library, feed }

/// History tab (MAL's History): the activity heatmap (Kitsu's activity history, read with the
/// profile) over either the library updates of the user or their feed (their posts and
/// comments). Each list reads its first page when first shown, kept like the profile.
class KitsuHistorySection extends StatefulWidget {
  final KitsuProfile profile;
  final KitsuProfiles? profiles;

  const KitsuHistorySection({super.key, required this.profile, this.profiles});

  @override
  State<KitsuHistorySection> createState() => _KitsuHistorySectionState();
}

class _KitsuHistorySectionState extends State<KitsuHistorySection> with AutomaticKeepAliveClientMixin {
  KitsuHistoryView _view = KitsuHistoryView.library;

  @override
  bool get wantKeepAlive => true;

  /// The anime and manga history on one map: a day counts every episode and chapter.
  List<KitsuActivityDay> get _days {
    final byDay = <DateTime, int>{};
    for (final d in [...widget.profile.anime.days, ...widget.profile.manga.days]) {
      byDay[d.date] = (byDay[d.date] ?? 0) + d.units;
    }
    return [for (final e in byDay.entries) KitsuActivityDay(e.key, units: e.value)]
      ..sort((a, b) => a.date.compareTo(b.date));
  }

  List<Widget> _header(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final days = _days;
    return [
      if (days.isNotEmpty)
        SliverToBoxAdapter(
          child: Card(
            margin: const EdgeInsets.fromLTRB(12, 10, 12, 2),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.Alpp_Activity_History, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 10),
                  KitsuHeatmap(days: days, color: theme.colorScheme.primary),
                ],
              ),
            ),
          ),
        ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            children: [
              for (final (view, label) in [
                (KitsuHistoryView.library, s.Kpr_History_Library),
                (KitsuHistoryView.feed, s.Kpr_History_Feed),
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: _view == view,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _view = view),
                  ),
                ),
            ],
          ),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final header = _header(context);
    final id = widget.profile.id;
    return switch (_view) {
      KitsuHistoryView.library =>
        KitsuActivityTab(key: const ValueKey('library'), userId: id, profiles: widget.profiles, header: header),
      KitsuHistoryView.feed =>
        _FeedList(key: const ValueKey('feed'), userId: id, profiles: widget.profiles, header: header),
    };
  }
}

/// The user's own feed under the profile's pinned header.
class _FeedList extends StatefulWidget {
  final String userId;
  final KitsuProfiles? profiles;
  final List<Widget> header;

  const _FeedList({super.key, required this.userId, required this.header, this.profiles});

  @override
  State<_FeedList> createState() => _FeedListState();
}

class _FeedListState extends State<_FeedList> {
  late final KitsuFeedController _feed = KitsuFeedController(
      (cursor) => (widget.profiles ?? KitsuProfiles.instance).userFeed(widget.userId, cursor: cursor));

  @override
  void initState() {
    super.initState();
    _feed.loadMore();
  }

  @override
  void dispose() {
    _feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return ListenableBuilder(
      listenable: _feed,
      builder: (context, _) {
        final Widget body;
        if (_feed.error != null) {
          body = kitsuTabFill(KitsuProfileMessage(
            icon: Icons.cloud_off_outlined,
            title: s.Prof_Error_Title,
            body: s.Prof_Error_Body,
            actionLabel: s.Prof_Retry,
            onAction: _feed.reload,
          ));
        } else if (_feed.length == 0 && !_feed.isLoaded) {
          body = kitsuTabFill(const KitsuProfileLoading());
        } else if (_feed.length == 0) {
          body = kitsuTabFill(KitsuProfileMessage(icon: Icons.forum_outlined, title: s.Kitsu_Posts_Empty));
        } else {
          body = SliverList.builder(
            itemCount: _feed.length + (_feed.hasMore ? 1 : 0),
            itemBuilder: (context, i) {
              if (i == _feed.length) {
                if (!_feed.isLoading && !_feed.loadMoreFailed) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _feed.loadMore();
                  });
                }
                return KitsuListFooter(loading: _feed.isLoading, failed: _feed.loadMoreFailed, onRetry: _feed.loadMore);
              }
              final post = _feed[i];
              return KitsuFeedPostTile(
                key: ValueKey(post.id),
                post: post,
                service: KitsuFeedService.instance,
                onTap: () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => KitsuPostPage(postId: post.id))),
              );
            },
          );
        }
        return KitsuProfileTabScroll(
          storageKey: 'kitsu_feed_${widget.userId}',
          slivers: [...widget.header, body],
        );
      },
    );
  }
}
