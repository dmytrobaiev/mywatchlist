import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/widgets/MAL/review/blocked_reviewers.dart';
import 'package:mywatchlist/widgets/MAL/review/review_filter_bar.dart';
import 'package:mywatchlist/widgets/MAL/review/review_logic.dart';
import 'package:mywatchlist/widgets/MAL/review/reviews_feed.dart';

/// Wiring shared by the review lists: starts [feed], rebuilds on its changes
/// and on blocked-reviewer changes, and loads the next page once [scroll] is
/// within [loadMoreDistance] of the end.
mixin ReviewsFeedHost<T extends StatefulWidget> on State<T> {
  ReviewsFeed get feed;
  ScrollController get scroll;
  double get loadMoreDistance;

  ReviewFilters filters = const ReviewFilters();

  /// The loaded reviews, refreshed on each feed change.
  List<AnimeReview> reviews = const [];

  /// The filter row shows once a page answered, or while filters are set.
  bool get showControls =>
      feed.hasLoadedOnce || filters.narrowed || filters.sort != ReviewSort.helpful;

  @override
  void initState() {
    super.initState();
    scroll.addListener(_onScroll);
    BlockedReviewers.instance.ensureLoaded();
    BlockedReviewers.instance.addListener(_onFeed);
    // Started before listening: the feed's synchronous "loading" notice must
    // not call setState inside initState.
    feed.start();
    feed.addListener(_onFeed);
  }

  @override
  void dispose() {
    BlockedReviewers.instance.removeListener(_onFeed);
    feed.removeListener(_onFeed);
    feed.dispose();
    scroll.removeListener(_onScroll);
    scroll.dispose();
    super.dispose();
  }

  void _onFeed() => setState(() => reviews = feed.reviews);

  void _onScroll() {
    if (!scroll.hasClients || feed.loading || !feed.hasMore) return;
    final position = scroll.position;
    if (position.pixels >= position.maxScrollExtent - loadMoreDistance) feed.loadMore();
  }

  void setFilters(ReviewFilters next) {
    setState(() => filters = next);
    feed.setQuery(sort: next.sort, tags: next.tags);
  }
}

/// End of a review list whose next page failed: a button to try it again.
class ReviewRetryCard extends StatelessWidget {
  final VoidCallback onRetry;

  const ReviewRetryCard({super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: IconButton.filledTonal(
        tooltip: S.current.Mrv_Retry,
        icon: const Icon(Icons.refresh_rounded),
        onPressed: onRetry,
      ),
    );
  }
}
