import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/sections/section_states.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/blocked_reviewers.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_detail_page.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_filter_bar.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_item.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_logic.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_summary.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/reviews_feed.dart';
import 'package:mywatchlist/ui/core/widgets/common/draggable_reading_sheet.dart';
import 'package:mywatchlist/ui/core/widgets/loading/shimmercolor.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

/// Reviews section of a detail page, laid out like DailyAL's: the AI summary
/// row, the filter row (score distribution, score, sort, tags) and a
/// horizontal list of 320 dp review cards that loads the next page near its
/// end. A tap on a review opens a swipeable sheet with the full text; the
/// section's arrow opens [ReviewsListScreen].
///
/// Source: [ReviewsFeed] (Jikan raced against the mwl-api `reviews` route).
class ShowAnimeReviews extends StatefulWidget {
  final int animeId;
  final String category;
  final bool isCurrentlyAiring;

  const ShowAnimeReviews({
    super.key,
    required this.animeId,
    this.category = 'anime',
    this.isCurrentlyAiring = false,
  });

  @override
  State<ShowAnimeReviews> createState() => _ShowAnimeReviewsState();
}

class _ShowAnimeReviewsState extends State<ShowAnimeReviews> with AutomaticKeepAliveClientMixin {
  static const _cardWidth = 324.0;
  static const _listHeight = 250.0;
  static const _loadMoreDistance = 240.0;

  @override
  bool get wantKeepAlive => true;

  late final ReviewsFeed _feed = ReviewsFeed(
    id: widget.animeId,
    category: widget.category,
  );
  ReviewFilters _filters = const ReviewFilters();
  List<AnimeReview> _visible = const [];

  // One controller drives the list, the "near the end" listener and the jump made when the
  // user swipes between full reviews.
  final AutoScrollController _scroll = AutoScrollController(axis: Axis.horizontal);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    BlockedReviewers.instance.ensureLoaded();
    BlockedReviewers.instance.addListener(_onFeed);
    // Started before listening: the feed's synchronous "loading" notice must not call
    // setState inside initState.
    _feed.start();
    _feed.addListener(_onFeed);
  }

  @override
  void dispose() {
    BlockedReviewers.instance.removeListener(_onFeed);
    _feed.removeListener(_onFeed);
    _feed.dispose();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onFeed() => setState(() => _visible = _filtered());

  void _onScroll() {
    if (!_scroll.hasClients || _feed.loading || !_feed.hasMore) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - _loadMoreDistance) _feed.loadMore();
  }

  List<AnimeReview> _filtered() => _feed.reviews;

  void _setFilters(ReviewFilters filters) {
    setState(() {
      _filters = filters;
    });
    _feed.setQuery(sort: filters.sort, tags: filters.tags);
  }

  void _showReview(int index) {
    showReviewPager(
      context,
      reviews: _visible,
      feed: _feed,
      initialIndex: index,
      category: widget.category,
      onPageChanged: (page) {
        if (_scroll.hasClients && page < _visible.length) {
          _scroll.scrollToIndex(page, duration: const Duration(milliseconds: 200));
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final reviews = _feed.reviews;
    final hasContent = reviews.isNotEmpty;
    final showControls = hasContent ||
        _feed.hasLoadedOnce ||
        _feed.everLoaded ||
        _filters.narrowed ||
        _filters.sort != ReviewSort.helpful;
    final Widget body;
    if (_feed.loading && !hasContent) {
      body = SizedBox(height: _listHeight, child: _buildLoadingState());
    } else if (_feed.failed) {
      body = SectionMessage.error(
        height: 200,
        message: S.current.Social_Reviews_Failed,
        onRetry: () => _feed.start(reset: true),
      );
    } else if (_visible.isEmpty) {
      body = SizedBox(height: 200, child: _buildEmptyState(filtered: _filters.narrowed));
    } else {
      body = SizedBox(height: _listHeight, child: _buildReviewList());
    }
    return Column(
      children: [
        if (hasContent)
          ReviewSummaryEntry(
            id: widget.animeId,
            category: widget.category,
            texts: reviewTextsForSummary(reviews),
          ),
        if (showControls)
          ReviewFilterBar(
            filters: _filters,
            distribution: _feed.distribution,
            tags: _feed.tags,
            onChanged: _setFilters,
          ),
        if (showControls) const SizedBox(height: 12),
        body,
      ],
    );
  }

  Widget _buildReviewList() {
    final showLoader = _feed.hasMore && _feed.loading;
    return ListView.builder(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 13),
      itemExtent: _cardWidth,
      itemCount: _visible.length + (showLoader ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _visible.length) return const ReviewLoadingCard();
        return AutoScrollTag(
          key: ValueKey(index),
          controller: _scroll,
          index: index,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ReviewItem(
              review: _visible[index],
              category: widget.category,
              onTap: () => _showReview(index),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLoadingState() {
    return ListView.builder(
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 13),
      itemExtent: _cardWidth,
      itemCount: 3,
      itemBuilder: (_, __) => const Padding(
        padding: EdgeInsets.only(bottom: 17),
        child: ReviewLoadingCard(),
      ),
    );
  }

  Widget _buildEmptyState({required bool filtered}) {
    return ReviewsEmptyState(
      filtered: filtered,
      onClear: () => _setFilters(_filters.cleared()),
    );
  }
}

/// Opens the full reviews in a draggable single-snap sheet the user swipes
/// through horizontally, starting at [initialIndex].
///
/// The top bar (`×`, `"Review"`, `...`) stays pinned while only the review body
/// slides horizontally. When [feed] is supplied, swiping near the end of loaded
/// reviews automatically triggers [ReviewsFeed.loadMore] and appends new pages
/// live.
Future<void> showReviewPager(
  BuildContext context, {
  required List<AnimeReview> reviews,
  ReviewsFeed? feed,
  required int initialIndex,
  required String category,
  ValueChanged<int>? onPageChanged,
  String? Function(int index)? mediaTitleAt,
  VoidCallback? Function(int index)? onMediaTapAt,
}) {
  return showDraggableReadingSheet<void>(
    context: context,
    heightFraction: 0.88,
    builder: (sheetContext, controls) => _ReviewPagerSheet(
      initialReviews: reviews,
      feed: feed,
      initialIndex: initialIndex,
      category: category,
      controls: controls,
      onPageChanged: onPageChanged,
      mediaTitleAt: mediaTitleAt,
      onMediaTapAt: onMediaTapAt,
    ),
  );
}

class _ReviewPagerSheet extends StatefulWidget {
  final List<AnimeReview> initialReviews;
  final ReviewsFeed? feed;
  final int initialIndex;
  final String category;
  final ReadingSheetControls controls;
  final ValueChanged<int>? onPageChanged;
  final String? Function(int index)? mediaTitleAt;
  final VoidCallback? Function(int index)? onMediaTapAt;

  const _ReviewPagerSheet({
    required this.initialReviews,
    required this.feed,
    required this.initialIndex,
    required this.category,
    required this.controls,
    this.onPageChanged,
    this.mediaTitleAt,
    this.onMediaTapAt,
  });

  @override
  State<_ReviewPagerSheet> createState() => _ReviewPagerSheetState();
}

class _ReviewPagerSheetState extends State<_ReviewPagerSheet> {
  static const int _prefetchThreshold = 3;

  late final PageController _controller;
  late int _currentIndex;

  List<AnimeReview> get _reviews => widget.feed?.reviews ?? widget.initialReviews;
  bool get _hasMore => widget.feed?.hasMore ?? false;

  @override
  void initState() {
    super.initState();
    final maxIdx = _reviews.isEmpty ? 0 : _reviews.length - 1;
    _currentIndex = widget.initialIndex.clamp(0, maxIdx);
    _controller = PageController(initialPage: _currentIndex);
    widget.feed?.addListener(_onFeedChanged);
    _maybePrefetch(_currentIndex);
  }

  @override
  void dispose() {
    widget.feed?.removeListener(_onFeedChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onFeedChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _maybePrefetch(int index) {
    final feed = widget.feed;
    if (feed == null || feed.loading || !feed.hasMore) return;
    if (index >= _reviews.length - _prefetchThreshold) {
      feed.loadMore();
    }
  }

  void _handlePageChanged(int index) {
    setState(() => _currentIndex = index);
    if (index < _reviews.length) {
      widget.onPageChanged?.call(index);
    }
    _maybePrefetch(index);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reviews = _reviews;
    final hasMore = _hasMore;
    final totalPages = reviews.length + (hasMore ? 1 : 0);
    final activeReview =
        (_currentIndex >= 0 && _currentIndex < reviews.length) ? reviews[_currentIndex] : null;

    return Column(
      children: [
        ReadingSheetDragHeader(
          controls: widget.controls,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.outlineVariant.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              ReviewSheetTopBar(
                review: activeReview,
                onClose: widget.controls.dismiss,
                currentIndex: _currentIndex,
                totalCount: reviews.length,
                hasMore: hasMore,
              ),
            ],
          ),
        ),
        Expanded(
          child: PageView.builder(
            controller: _controller,
            itemCount: totalPages,
            onPageChanged: _handlePageChanged,
            itemBuilder: (_, i) {
              if (i >= reviews.length) {
                return SingleChildScrollView(
                  physics: widget.controls.bodyScrollPhysics,
                  child: const SizedBox(
                    height: 320,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                );
              }
              return ReviewDetailPage(
                review: reviews[i],
                category: widget.category,
                showTopBar: false,
                scrollPhysics: widget.controls.bodyScrollPhysics,
                mediaTitle: widget.mediaTitleAt?.call(i),
                onMediaTap: widget.onMediaTapAt?.call(i),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// No review at all, or none left by the filters (with button to clear).
class ReviewsEmptyState extends StatelessWidget {
  final bool filtered;
  final VoidCallback onClear;

  const ReviewsEmptyState({
    super.key,
    required this.filtered,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.rate_review_outlined, size: 40, color: color),
          const SizedBox(height: 12),
          Text(
            filtered ? S.current.Social_Reviews_Empty_Filtered : S.current.Social_Reviews_Empty,
            textAlign: TextAlign.center,
            style: TextStyle(color: color),
          ),
          if (filtered) ...[
            const SizedBox(height: 8),
            TextButton(onPressed: onClear, child: Text(S.current.Social_Reviews_Clear_Filter)),
          ],
        ],
      ),
    );
  }
}

/// Skeleton of a review card while reviews load.
class ReviewLoadingCard extends StatelessWidget {
  const ReviewLoadingCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The shimmer paints over the shapes; any opaque theme colour works.
    final fill = scheme.onSurface;
    Widget bar(double height, double? width, [double radius = 4]) => Container(
          height: height,
          width: width,
          decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(radius)),
        );
    return Card(
      margin: const EdgeInsetsDirectional.only(end: 10, bottom: 4, top: 4),
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ShimmerColor(
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  bar(38, 38, 19),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [bar(13, 110), const SizedBox(height: 6), bar(11, 80)],
                  ),
                  const Spacer(),
                  bar(12, 28),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(child: bar(double.infinity, double.infinity, 8)),
              const SizedBox(height: 10),
              Row(
                children: [
                  bar(12, 64),
                  const Spacer(),
                  bar(12, 56),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
