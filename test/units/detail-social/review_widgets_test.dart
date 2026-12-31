import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/show_reviews.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/blocked_reviewers.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_detail_page.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_filter_bar.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_item.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_logic.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_summary.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/reviews_feed.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/reviews_list_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/pump_app.dart';

AnimeReview sample({bool isSpoiler = false}) => AnimeReview(
      malId: 42,
      score: 8,
      review: 'A very long review text',
      isSpoiler: isSpoiler,
      isPreliminary: true,
      episodesWatched: 12,
      tags: const ['Recommended'],
      date: '2024-01-05T10:00:00+00:00',
      reactions: Reactions(nice: 4, loveIt: 9),
      user: User(username: 'bob'),
    );

void main() {
  setUpAll(() => S.load(const Locale('en')));
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    BlockedReviewers.instance.resetForTest();
    RevealedReviewSpoilers.instance.resetForTest();
  });
  tearDown(() {
    BlockedReviewers.instance.resetForTest();
    RevealedReviewSpoilers.instance.resetForTest();
    ReviewsFeed.resetLoaders();
  });

  test('normalizeReviewPreviewText preserves paragraph breaks and trims excess blank lines', () {
    expect(
      normalizeReviewPreviewText('First paragraph.\n\n\nSecond paragraph.'),
      'First paragraph.\n\nSecond paragraph.',
    );
  });

  test('formatReviewPreviewForBox places ellipsis on its own line when cut off at a blank line', () {
    const style = TextStyle(fontSize: 14, height: 1.4);
    // In Flutter's test Ahem font (1em per glyph), 'Line one.' is 126px wide and
    // fits on line 0 at maxWidth 280; line 1 is blank, line 2 overflows.
    const text = 'Line one.\n\nSecond paragraph that overflows the card.';
    final formatted = formatReviewPreviewForBox(
      text,
      style: style,
      maxWidth: 280,
      maxLines: 2,
    );
    expect(formatted, 'Line one.\n…');

    // Cutoff landing right before a blank paragraph separator (line 0 non-blank,
    // line 1 invisible blank) places ellipsis inline on the last visible text line.
    final beforeBlank = formatReviewPreviewForBox(
      text,
      style: style,
      maxWidth: 280,
      maxLines: 1,
    );
    expect(beforeBlank, 'Line one.…');

    // Non-blank cutoff line stays untouched for standard trailing ellipsis.
    const singleParagraph =
        'One continuous paragraph that is long enough to wrap onto multiple lines and overflow.';
    final normal = formatReviewPreviewForBox(
      singleParagraph,
      style: style,
      maxWidth: 160,
      maxLines: 2,
    );
    expect(normal, singleParagraph);
  });

  testWidgets('ReviewItem shows the reviewer, score top-right, recommendation, EP pill, Read more and footer emoji + time',
      (tester) async {
    var opened = false;
    final review = sample();
    final relTime = formatReviewRelativeTime(review.date);
    await pumpInApp(
      tester,
      SizedBox(width: 320, height: 240, child: ReviewItem(review: review, onTap: () => opened = true)),
    );
    expect(find.text('bob'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('Recommended'), findsOneWidget);
    expect(find.text('EP 12'), findsOneWidget);
    expect(find.text('A very long review text'), findsOneWidget);
    expect(find.text('Read more'), findsOneWidget);
    expect(find.textContaining('13'), findsOneWidget);
    expect(find.text(relTime), findsOneWidget);

    // Score sits top-right (same row as username, right of username).
    final nameRect = tester.getRect(find.text('bob'));
    final scoreRect = tester.getRect(find.text('8'));
    expect(scoreRect.left, greaterThan(nameRect.right));
    expect((scoreRect.center.dy - nameRect.center.dy).abs(), lessThan(8));

    // Relative time sits bottom-right on the footer row next to emoji summary.
    final readMoreRect = tester.getRect(find.text('Read more'));
    final timeRect = tester.getRect(find.text(relTime));
    expect(timeRect.left, greaterThan(readMoreRect.right));
    expect((timeRect.center.dy - readMoreRect.center.dy).abs(), lessThan(8));

    await tester.tap(find.text('A very long review text'));
    expect(opened, isTrue);
  });

  testWidgets('ReviewItem masks spoiler body until tapped and shares reveal state with ReviewDetailPage',
      (tester) async {
    final spoilerReview = sample(isSpoiler: true);
    await pumpInApp(
      tester,
      SizedBox(
        width: 320,
        height: 240,
        child: ReviewItem(review: spoilerReview, onTap: () {}),
      ),
    );
    expect(find.text('Spoiler'), findsOneWidget);
    expect(find.text('Contains spoilers · Tap to reveal'), findsOneWidget);
    expect(find.text('A very long review text'), findsNothing);

    await tester.tap(find.text('Contains spoilers · Tap to reveal'));
    await tester.pump();
    expect(find.text('A very long review text'), findsOneWidget);

    // Opening full view after revealing in preview should not show the spoiler block again.
    await pumpInApp(
      tester,
      SizedBox(width: 400, height: 700, child: ReviewDetailPage(review: spoilerReview)),
    );
    expect(find.text('This review contains spoilers'), findsNothing);
    expect(find.text('A very long review text'), findsOneWidget);
  });

  testWidgets('ReviewItem renders a blocked user card with one-tap Unblock', (tester) async {
    await BlockedReviewers.instance.block('bob');
    await pumpInApp(
      tester,
      SizedBox(width: 320, height: 240, child: ReviewItem(review: sample(), onTap: () {})),
    );
    expect(find.text('Blocked user'), findsOneWidget);
    expect(find.text('Review from bob is hidden'), findsOneWidget);
    expect(find.text('A very long review text'), findsNothing);

    await tester.tap(find.text('Unblock'));
    await tester.pump();
    expect(find.text('Blocked user'), findsNothing);
    expect(find.text('A very long review text'), findsOneWidget);
  });

  testWidgets('ReviewDetailPage has options menu (Report, Block, Share), emoji breakdown, relative time and progress',
      (tester) async {
    final review = sample();
    final relTime = formatReviewRelativeTime(review.date);
    await pumpInApp(tester, SizedBox(width: 400, height: 700, child: ReviewDetailPage(review: review)));
    expect(find.text('Review'), findsOneWidget);
    expect(find.text('12 episodes watched'), findsOneWidget);
    expect(find.byIcon(Icons.more_horiz_rounded), findsOneWidget);
    expect(find.text('❤️ Love it: 9'), findsOneWidget);
    expect(find.text('👍 Nice: 4'), findsOneWidget);
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    expect(find.byType(Divider), findsOneWidget);

    // Relative time sits right of the reaction summary pill (below header lockup).
    final pillRect = tester.getRect(find.textContaining(': 13'));
    final timeRect = tester.getRect(find.text(relTime));
    expect(timeRect.left, greaterThan(pillRect.right));
    expect((timeRect.center.dy - pillRect.center.dy).abs(), lessThan(8));

    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Report'), findsOneWidget);
    expect(find.text('Block'), findsOneWidget);
    expect(find.text(S.current.Social_Review_Share), findsOneWidget);
  });

  testWidgets('ReviewDetailPage says chapters for a manga', (tester) async {
    await pumpInApp(
      tester,
      SizedBox(width: 400, height: 700, child: ReviewDetailPage(review: sample(), category: 'manga')),
    );
    expect(find.text('CH 12'), findsOneWidget);
    expect(find.text('12 chapters read'), findsOneWidget);
  });

  testWidgets('ReviewDetailPage keeps spoiler blur notice centered in visible viewport on long reviews',
      (tester) async {
    final longText = List.filled(120, 'This is a long spoiler paragraph about the ending.').join('\n\n');
    final longSpoiler = AnimeReview(
      malId: 99,
      score: 9,
      review: longText,
      isSpoiler: true,
      tags: const ['Recommended', 'Spoiler'],
      user: User(username: 'alice'),
    );
    await pumpInApp(
      tester,
      SizedBox(width: 400, height: 600, child: ReviewDetailPage(review: longSpoiler)),
    );
    final noticeFinder = find.text('This review contains spoilers');
    expect(noticeFinder, findsOneWidget);
    final noticeCenter = tester.getCenter(noticeFinder);
    expect(noticeCenter.dy, greaterThan(100));
    expect(noticeCenter.dy, lessThan(580));
  });

  testWidgets('showReviewPager keeps top bar fixed, paginates feed on swipe, and drags down to dismiss',
      (tester) async {
    var requestedPages = <int>[];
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
      requestedPages.add(page);
      if (page == 1) {
        return AnimeReviewsResponse(
          data: [
            AnimeReview(malId: 1, review: 'Review one', user: User(username: 'u1'), score: 8),
            AnimeReview(malId: 2, review: 'Review two', user: User(username: 'u2'), score: 7),
          ],
          pagination: Pagination(hasNextPage: true, lastVisiblePage: 2),
        );
      }
      return AnimeReviewsResponse(
        data: [
          AnimeReview(malId: 3, review: 'Review three (page 2)', user: User(username: 'u3'), score: 9),
        ],
        pagination: Pagination(hasNextPage: false, lastVisiblePage: 2),
      );
    };

    final feed = ReviewsFeed(id: 52991, category: 'anime');
    await feed.start();
    expect(feed.reviews, hasLength(2));

    await pumpInApp(
      tester,
      Builder(
        builder: (context) => ElevatedButton(
          onPressed: () => showReviewPager(
            context,
            reviews: feed.reviews,
            feed: feed,
            initialIndex: 0,
            category: 'anime',
          ),
          child: const Text('Open pager'),
        ),
      ),
    );

    await tester.tap(find.text('Open pager'));
    await tester.pumpAndSettle();

    // Opening near end of page 1 prefetches page 2 automatically.
    expect(requestedPages, containsAll([1, 2]));
    expect(find.text('Review one'), findsOneWidget);

    final topBarBefore = tester.getTopLeft(find.text('Review'));
    await tester.drag(find.byType(PageView), const Offset(-380, 0));
    await tester.pumpAndSettle();
    expect(find.text('Review two'), findsOneWidget);
    // Pinned top bar does not travel horizontally with the page swipe.
    expect(tester.getTopLeft(find.text('Review')), topBarBefore);

    // Swipe into page 2 review!
    await tester.drag(find.byType(PageView), const Offset(-380, 0));
    await tester.pumpAndSettle();
    expect(find.text('Review three (page 2)'), findsOneWidget);

    // Drag down on pinned header to dismiss.
    await tester.fling(find.text('Review'), const Offset(0, 320), 900);
    await tester.pumpAndSettle();
    expect(find.text('Review three (page 2)'), findsNothing);
    feed.dispose();
  });

  testWidgets('ReviewsListScreen hides review count in scroll mode and renders redesigned filter bar',
      (tester) async {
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
    }) async =>
        AnimeReviewsResponse(
          data: [sample()],
          pagination: Pagination(hasNextPage: false, lastVisiblePage: 1),
        );

    await pumpInApp(tester, const ReviewsListScreen(id: 1, category: 'anime'));
    await tester.pumpAndSettle();

    expect(find.text('1 reviews'), findsNothing);
    expect(find.text(S.current.Social_Reviews_Count(1)), findsNothing);
    expect(find.byType(ReviewFilterBar), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);
  });

  group('ReviewSummaryEntry', () {
    testWidgets('renders nothing when the feature is off or there are no reviews', (tester) async {
      await pumpInApp(
        tester,
        ReviewSummaryEntry(id: 1, category: 'anime', texts: const ['a'], enabled: false, loader: (_, __, ___) async => null),
      );
      expect(find.text('AI summary'), findsNothing);
      await pumpInApp(
        tester,
        ReviewSummaryEntry(id: 1, category: 'anime', texts: const [], enabled: true, loader: (_, __, ___) async => null),
      );
      expect(find.text('AI summary'), findsNothing);
    });

    testWidgets('opens the sheet and shows verdict, pros and cons', (tester) async {
      List<String>? sent;
      await pumpInApp(
        tester,
        ReviewSummaryEntry(
          id: 5,
          category: 'manga',
          texts: const ['one', 'two'],
          enabled: true,
          loader: (id, category, texts) async {
            sent = texts;
            return const ReviewSummary(
              verdict: 'A fine series',
              pros: [SummaryPoint(title: 'Art', description: 'Lovely')],
              cons: [SummaryPoint(title: 'Pacing', description: 'Slow')],
            );
          },
        ),
      );
      await tester.tap(find.text('AI summary'));
      await tester.pumpAndSettle();
      expect(sent, ['one', 'two']);
      expect(find.text('A fine series'), findsOneWidget);
      expect(find.text('Art'), findsOneWidget);
      expect(find.text('Pacing'), findsOneWidget);
      expect(find.textContaining('Based on 2 reviews'), findsOneWidget);
    });

    testWidgets('a failed summary offers a retry that asks again', (tester) async {
      var calls = 0;
      await pumpInApp(
        tester,
        ReviewSummaryEntry(
          id: 5,
          category: 'anime',
          texts: const ['one'],
          enabled: true,
          loader: (_, __, ___) async {
            calls++;
            return calls == 1 ? null : const ReviewSummary(verdict: 'Second time');
          },
        ),
      );
      await tester.tap(find.text('AI summary'));
      await tester.pumpAndSettle();
      expect(find.text('The summary could not be generated'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('Second time'), findsOneWidget);
    });
  });
}
