import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_fallbacks.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_params.dart';
import 'package:mywatchlist/widgets/MAL/review/reviews_feed.dart';

AnimeReview _r(int id) => AnimeReview(malId: id, user: User(username: 'u$id'));

void main() {
  tearDown(() {
    JikanFallbacks.reset();
    ReviewsFeed.resetLoaders();
  });

  test('MAL repeating the first page past the end: no duplicate, the feed ends', () async {
    final asked = <int>[];
    // 6 reviews: MAL answers every later page with the same 6.
    JikanFallbacks.reviews = (id, category, page) async {
      asked.add(page);
      return [for (var i = 1; i <= 6; i++) _r(i)];
    };
    final feed = ReviewsFeed(id: 61987);
    await feed.start();
    await feed.loadMore();
    await feed.loadMore();
    expect(feed.reviews.map((r) => r.malId), [1, 2, 3, 4, 5, 6]);
    expect(feed.hasMore, isFalse);
    expect(asked, [1, 2]);
  });

  test('real next pages still load, overlapping entries dropped', () async {
    final pages = {
      1: [_r(1), _r(2)],
      2: [_r(2), _r(3)],
      3: <AnimeReview>[],
    };
    JikanFallbacks.reviews = (id, category, page) async => pages[page]!;
    final feed = ReviewsFeed(id: 1);
    await feed.start();
    await feed.loadMore();
    expect(feed.reviews.map((r) => r.malId), [1, 2, 3]);
    expect(feed.hasMore, isTrue);
    await feed.loadMore();
    expect(feed.hasMore, isFalse);
  });

  test('Default feed sends preliminary=true & spoilers=true; chips narrow to only and reactions',
      () async {
    TenraiTriState? seenPrelim;
    TenraiTriState? seenSpoiler;
    List<TenraiReviewReaction>? seenReactions;
    TenraiReviewOrderBy? seenOrderBy;
    ReviewsFeed.tenraiLoader = ({
      required id,
      required category,
      required page,
      required sort,
      sentiments,
      reactions,
      orderBy,
      preliminary,
      spoilers,
    }) async {
      seenPrelim = preliminary;
      seenSpoiler = spoilers;
      seenReactions = reactions;
      seenOrderBy = orderBy;
      return AnimeReviewsResponse(
        pagination: Pagination(lastVisiblePage: 1, hasNextPage: false),
        data: const [],
      );
    };

    final unfiltered = ReviewsFeed(id: 99);
    await unfiltered.start();
    expect(seenPrelim, TenraiTriState.yes);
    expect(seenSpoiler, TenraiTriState.yes);
    expect(seenReactions, isNull);
    expect(unfiltered.hasLoadedOnce, isTrue);

    await unfiltered.setQuery(tags: const {'Preliminary', 'Spoiler', 'Creative'});
    expect(seenPrelim, TenraiTriState.only);
    expect(seenSpoiler, TenraiTriState.only);
    expect(seenReactions, [TenraiReviewReaction.creative]);
    expect(seenOrderBy, TenraiReviewOrderBy.creative);
    unfiltered.dispose();
  });

  test('a failed later page waits for a retry instead of ending the list', () async {
    var failPage2 = true;
    ReviewsFeed.tenraiLoader = ({
      required id,
      required category,
      required page,
      required sort,
      sentiments,
      reactions,
      orderBy,
      preliminary,
      spoilers,
    }) async {
      if (page == 2 && failPage2) throw Exception('offline');
      return AnimeReviewsResponse(
        pagination: Pagination(hasNextPage: page < 2),
        data: [_r(page)],
      );
    };
    // With a tag selected, no Jikan fallback (network) is tried.
    JikanFallbacks.reviewsQuery = (id, category, page,
            {sort, filterCheck, preliminary, spoiler}) async =>
        throw Exception('offline');
    final feed = ReviewsFeed(id: 7, initialTags: const {'Funny'});
    await feed.start();
    await feed.loadMore();
    expect(feed.moreFailed, isTrue);
    expect(feed.hasMore, isTrue);
    expect(feed.failed, isFalse);

    await feed.loadMore();
    expect(feed.reviews.map((r) => r.malId), [1]);

    failPage2 = false;
    await feed.retryMore();
    expect(feed.moreFailed, isFalse);
    expect(feed.reviews.map((r) => r.malId), [1, 2]);
    expect(feed.hasMore, isFalse);
    feed.dispose();
  });
}
