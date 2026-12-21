import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/section_states.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/services/api/MAL/web/review_write_api.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/MAL/content/show_reviews.dart';
import 'package:mywatchlist/widgets/MAL/review/blocked_reviewers.dart';
import 'package:mywatchlist/widgets/MAL/review/review_filter_bar.dart';
import 'package:mywatchlist/widgets/MAL/review/review_item.dart';
import 'package:mywatchlist/widgets/MAL/review/review_logic.dart';
import 'package:mywatchlist/widgets/MAL/review/reviews_feed.dart';

/// Every review of a title in one vertical list (DailyAL's "view all"
/// reviews page): pinned app bar with the filter row under the title, the
/// number of reviews shown, then 400 dp cards; the next page loads near the
/// end of the list.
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

class _ReviewsListScreenState extends State<ReviewsListScreen> {
  static const double _cardHeight = 254;
  static const double _loadMoreDistance = 800;

  late final ReviewsFeed _feed = ReviewsFeed(
    id: widget.id,
    category: widget.category,
  );
  final ScrollController _scroll = ScrollController();
  ReviewFilters _filters = const ReviewFilters();
  List<AnimeReview> _visible = const [];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    BlockedReviewers.instance.ensureLoaded();
    BlockedReviewers.instance.addListener(_onFeed);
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

  List<AnimeReview> _filtered() => _feed.reviews
      .where((r) => !BlockedReviewers.instance.isBlocked(r.user?.username))
      .toList(growable: false);

  void _setFilters(ReviewFilters filters) {
    setState(() {
      _filters = filters;
    });
    _feed.setQuery(sort: filters.sort, tags: filters.tags);
  }

  String get _webUrl => 'https://myanimelist.net/${widget.category}/${widget.id}/x/reviews';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasContent = !_feed.isEmpty;
    final showControls = hasContent ||
        _feed.hasLoadedOnce ||
        _feed.everLoaded ||
        _filters.narrowed ||
        _filters.sort != ReviewSort.helpful;
    return Scaffold(
      body: CustomScrollView(
        controller: _scroll,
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
                    preferredSize: const Size.fromHeight(46),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ReviewFilterBar(
                        filters: _filters,
                        distribution: _feed.distribution,
                        tags: _feed.tags,
                        onChanged: _setFilters,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      ),
                    ),
                  )
                : null,
          ),
          ..._content(theme, hasContent),
          const SliverToBoxAdapter(child: SizedBox(height: 80)),
        ],
      ),
    );
  }

  List<Widget> _content(ThemeData theme, bool hasContent) {
    if (_feed.loading && !hasContent) {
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
    if (_feed.failed) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: SectionMessage.error(
            height: 300,
            message: S.current.Social_Reviews_Failed,
            onRetry: () => _feed.start(reset: true),
          ),
        ),
      ];
    }
    if (_visible.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ReviewsEmptyState(
            filtered: _filters.narrowed,
            onClear: () => _setFilters(_filters.cleared()),
          ),
        ),
      ];
    }
    final showLoader = _feed.hasMore && _feed.loading;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Text(
            S.current.Social_Reviews_Count(_visible.length),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsetsDirectional.only(start: 10),
        sliver: SliverFixedExtentList(
          itemExtent: _cardHeight,
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              if (index == _visible.length) return const ReviewLoadingCard();
              return ReviewItem(
                review: _visible[index],
                category: widget.category,
                onTap: () => showReviewPager(
                  context,
                  reviews: _visible,
                  initialIndex: index,
                  category: widget.category,
                ),
              );
            },
            childCount: _visible.length + (showLoader ? 1 : 0),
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
