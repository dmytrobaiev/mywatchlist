import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/widgets/MAL/review/blocked_reviewers.dart';
import 'package:mywatchlist/widgets/MAL/review/review_detail_page.dart';
import 'package:mywatchlist/widgets/MAL/review/review_item.dart';
import 'package:mywatchlist/widgets/MAL/review/review_logic.dart';
import 'package:mywatchlist/widgets/MAL/review/review_summary.dart';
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
  });

  test('compactReviewPreviewText collapses blank lines so ellipsis always shows', () {
    expect(compactReviewPreviewText('First paragraph.\n\n\nSecond paragraph.'),
        'First paragraph. Second paragraph.');
  });

  testWidgets('ReviewItem shows the reviewer, score, recommendation, EP pill, Read more and emoji total',
      (tester) async {
    var opened = false;
    await pumpInApp(
      tester,
      SizedBox(width: 320, height: 240, child: ReviewItem(review: sample(), onTap: () => opened = true)),
    );
    expect(find.text('bob'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('Recommended'), findsOneWidget);
    expect(find.text('EP 12'), findsOneWidget);
    expect(find.text('A very long review text'), findsOneWidget);
    expect(find.text('Read more'), findsOneWidget);
    expect(find.textContaining('13'), findsOneWidget);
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

  testWidgets('ReviewDetailPage has options menu (Report, Block, Share), emoji breakdown and progress',
      (tester) async {
    await pumpInApp(tester, SizedBox(width: 400, height: 700, child: ReviewDetailPage(review: sample())));
    expect(find.text('Review'), findsOneWidget);
    expect(find.text('12 episodes watched'), findsOneWidget);
    expect(find.byIcon(Icons.more_horiz_rounded), findsOneWidget);
    expect(find.text('❤️ Love it: 9'), findsOneWidget);
    expect(find.text('👍 Nice: 4'), findsOneWidget);
    expect(find.byType(SingleChildScrollView), findsOneWidget);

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
