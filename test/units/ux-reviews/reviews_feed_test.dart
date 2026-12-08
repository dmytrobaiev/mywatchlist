import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_fallbacks.dart';
import 'package:mywatchlist/widgets/MAL/review/reviews_feed.dart';

AnimeReview _r(int id) => AnimeReview(malId: id, user: User(username: 'u$id'));

void main() {
  tearDown(JikanFallbacks.reset);

  test('MAL repeating the first page past the end: no duplicate, the feed ends (#493)', () async {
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
}
