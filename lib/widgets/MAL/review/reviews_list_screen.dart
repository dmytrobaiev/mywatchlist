import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/section_states.dart';
import 'package:mywatchlist/services/api/MAL/web/review_write_api.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/MAL/content/show_reviews.dart';
import 'package:mywatchlist/widgets/MAL/review/review_filter_bar.dart';
import 'package:mywatchlist/widgets/MAL/review/review_item.dart';
import 'package:mywatchlist/widgets/MAL/review/reviews_feed.dart';
import 'package:mywatchlist/widgets/MAL/review/reviews_feed_host.dart';

/// Every review of a title in one vertical list: pinned app bar with the
/// filter row under the title, then the review cards; the next page loads
/// near the end of the list.
class ReviewsListScreen extends StatefulWidget {
  final int id;
  final String category;
  final bool isCurrentlyAiring;

  const ReviewsListScreen({
    super.key,
    required this.id,
    this.category = 'anime',
    this.isCurrentlyAiring = false,
  });

  @override
  State<ReviewsListScreen> createState() => _ReviewsListScreenState();
}

class _ReviewsListScreenState extends State<ReviewsListScreen>
    with ReviewsFeedHost<ReviewsListScreen> {
  static const double _cardHeight = 254;

  @override
  late final ReviewsFeed feed = ReviewsFeed(
    id: widget.id,
    category: widget.category,
  );
  @override
  final ScrollController scroll = ScrollController();
  @override
  double get loadMoreDistance => 800;

  String get _webUrl => 'https://myanimelist.net/${widget.category}/${widget.id}/x/reviews';

  @override
  Widget build(BuildContext context) {
    final hasContent = !feed.isEmpty;
    return Scaffold(
      body: CustomScrollView(
        controller: scroll,
        slivers: [
          SliverAppBar(
            pinned: true,
            floating: true,
            title: Text(S.current.Dh_Tab_Reviews),
            actions: [
              _WriteReviewButton(category: widget.category, id: widget.id),
              IconButton(
                tooltip: S.current.Social_Review_Open_Web,
                icon: const Icon(Icons.open_in_browser),
                onPressed: () => openInBrowser(context, _webUrl),
              ),
            ],
            bottom: showControls
                ? PreferredSize(
                    preferredSize: const Size.fromHeight(48),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ReviewFilterBar(
                        filters: filters,
                        tags: feed.tags,
                        onChanged: setFilters,
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                      ),
                    ),
                  )
                : null,
          ),
          ..._content(hasContent),
          const SliverToBoxAdapter(child: SizedBox(height: 80)),
        ],
      ),
    );
  }

  List<Widget> _content(bool hasContent) {
    if (feed.loading && !hasContent) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(10, 20, 0, 0),
          sliver: SliverFixedExtentList(
            itemExtent: _cardHeight,
            delegate: SliverChildBuilderDelegate((_, __) => const ReviewLoadingCard(), childCount: 2),
          ),
        ),
      ];
    }
    if (feed.failed) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: SectionMessage.error(
            height: 300,
            message: S.current.Social_Reviews_Failed,
            onRetry: () => feed.start(reset: true),
          ),
        ),
      ];
    }
    if (reviews.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ReviewsEmptyState(
            filtered: filters.narrowed,
            onClear: () => setFilters(filters.cleared()),
          ),
        ),
      ];
    }
    final showLoader = feed.hasMore && feed.loading;
    final showRetry = feed.moreFailed;
    return [
      const SliverToBoxAdapter(child: SizedBox(height: 8)),
      SliverPadding(
        padding: const EdgeInsetsDirectional.only(start: 10),
        sliver: SliverFixedExtentList(
          itemExtent: _cardHeight,
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              if (index == reviews.length) {
                return showRetry ? ReviewRetryCard(onRetry: feed.retryMore) : const ReviewLoadingCard();
              }
              return ReviewItem(
                review: reviews[index],
                category: widget.category,
                onTap: () => showReviewPager(
                  context,
                  reviews: reviews,
                  feed: feed,
                  initialIndex: index,
                  category: widget.category,
                ),
              );
            },
            childCount: reviews.length + (showLoader || showRetry ? 1 : 0),
          ),
        ),
      ),
    ];
  }
}

/// Opens MAL's own review form for the title; only with a MyAnimeList account.
class _WriteReviewButton extends StatelessWidget {
  const _WriteReviewButton({required this.category, required this.id});

  final String category;
  final int id;

  static bool _isMal(AccountState state) =>
      state is AccountLoaded && state.selectedAccountType == AccountType.myanimelist;

  @override
  Widget build(BuildContext context) {
    final AccountBloc bloc;
    try {
      bloc = context.read<AccountBloc>();
    } on Object {
      return const SizedBox.shrink();
    }
    return BlocBuilder<AccountBloc, AccountState>(
      bloc: bloc,
      buildWhen: (a, b) => _isMal(a) != _isMal(b),
      builder: (context, state) {
        if (!_isMal(state)) return const SizedBox.shrink();
        return IconButton(
          tooltip: S.current.Mww_Review_Write,
          icon: const Icon(Icons.rate_review_outlined),
          onPressed: () =>
              launchWebView(ReviewWriteApi.writeUrl(category: category, id: id), context: context),
        );
      },
    );
  }
}
