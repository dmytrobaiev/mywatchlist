import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mwl_commons/mwl_commons.dart' show ImageSet, MalNodeRef, ReviewHtml;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/explore/views/explore_sections.dart'
    show ReviewCard, reviewHtmlToAnimeReview;
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/intereststackwidget.dart'
    show InterestStackPictures, InterestStackPosterFan;
import 'package:mywatchlist/ui/features/reviews/widgets/blocked_reviewers.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_detail_page.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(Widget child) => MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(body: child),
    );

void main() {
  setUpAll(() => S.load(const Locale('en')));
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    BlockedReviewers.instance.resetForTest();
    RevealedReviewSpoilers.instance.resetForTest();
  });
  tearDown(() {
    BlockedReviewers.instance.resetForTest();
    RevealedReviewSpoilers.instance.resetForTest();
  });

  group('MAL Review UI polish (Items 1a, 1b)', () {
    testWidgets('blurred spoiler text aligns with revealed review text (no horizontal/top shift)',
        (tester) async {
      final review = AnimeReview(
        malId: 77,
        score: 9,
        review: 'First line of a detailed spoiler review about the ending.',
        isSpoiler: true,
        tags: const ['Recommended', 'Spoiler'],
        date: '2026-05-01T12:00:00Z',
        user: User(username: 'reviewer'),
      );

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 390,
            height: 700,
            child: ReviewDetailPage(review: review, showTopBar: false),
          ),
        ),
      );
      await tester.pump();

      final blurredFinder = find.descendant(
        of: find.byType(ImageFiltered),
        matching: find.byType(Text),
      );
      expect(blurredFinder, findsOneWidget);
      final blurredRect = tester.getRect(blurredFinder);

      await tester.tap(find.text('This review contains spoilers'));
      await tester.pump();

      final revealedFinder = find.byType(SelectableText);
      expect(revealedFinder, findsOneWidget);
      final revealedRect = tester.getRect(revealedFinder);

      expect((blurredRect.left - revealedRect.left).abs(), lessThanOrEqualTo(1.5));
      expect((blurredRect.top - revealedRect.top).abs(), lessThanOrEqualTo(1.5));
    });

    testWidgets('reviewer nickname GestureDetector shrinks to text width instead of full row',
        (tester) async {
      final review = AnimeReview(
        malId: 78,
        score: 8,
        review: 'Great show.',
        tags: const ['Recommended'],
        user: User(username: 'bob'),
      );

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 380,
            height: 240,
            child: ReviewItem(review: review, onTap: () {}),
          ),
        ),
      );
      await tester.pump();

      final nameTextFinder = find.text('bob');
      final nameGestureFinder = find.ancestor(
        of: nameTextFinder,
        matching: find.byType(GestureDetector),
      ).first;
      final textRect = tester.getRect(nameTextFinder);
      final gestureRect = tester.getRect(nameGestureFinder);

      expect((gestureRect.width - textRect.width).abs(), lessThanOrEqualTo(2.0));
      expect(gestureRect.width, lessThan(120.0));
    });
  });

  group('Explore Reviews parity with Details (Item 5)', () {
    test('reviewHtmlToAnimeReview maps tags, reactions, score, user, and spoiler flags', () {
      const html = ReviewHtml(
        id: 1234,
        username: 'alice',
        userPicture: ImageSet(medium: 'https://example.com/u.jpg'),
        timeAdded: 'Oct 27, 2026',
        overallRating: '9',
        reviewText: 'Loved the soundtrack and pacing.',
        tags: ['Recommended', 'Spoiler', 'Preliminary'],
        reactions: {'Nice': 4, 'Love it': 6, 'Funny': 2},
        relatedNode: MalNodeRef(id: 5114, title: 'Fullmetal Alchemist', category: 'anime'),
      );

      final mapped = reviewHtmlToAnimeReview(html);
      expect(mapped.malId, 1234);
      expect(mapped.user?.username, 'alice');
      expect(mapped.score, 9);
      expect(mapped.isSpoiler, isTrue);
      expect(mapped.isPreliminary, isTrue);
      expect(mapped.reactions?.nice, 4);
      expect(mapped.reactions?.loveIt, 6);
      expect(mapped.reactions?.funny, 2);
      expect(mapped.reactions?.overall, 12);
    });

    testWidgets('Explore ReviewCard delegates to ReviewItem and opens ReviewDetailPage on tap',
        (tester) async {
      const html = ReviewHtml(
        id: 4001,
        username: 'explore_user',
        timeAdded: 'Oct 27, 2026',
        overallRating: '8',
        reviewText: 'Thoughtful review body for Explore.',
        tags: ['Recommended'],
        reactions: {'Nice': 3},
        relatedNode: MalNodeRef(id: 1, title: 'Cowboy Bebop', category: 'anime'),
      );

      await tester.pumpWidget(
        _wrap(
          const SizedBox(
            height: 264,
            child: ReviewCard(review: html, category: 'anime', width: 324),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(ReviewItem), findsOneWidget);
      expect(find.text('explore_user'), findsOneWidget);
      expect(find.text('Cowboy Bebop'), findsOneWidget);
      expect(find.text('Read more'), findsOneWidget);

      await tester.tap(find.text('Read more'));
      await tester.pumpAndSettle();

      expect(find.byType(ReviewDetailPage), findsOneWidget);
    });
  });

  group('Interest Stacks layer drop-shadow (Item 6)', () {
    testWidgets('InterestStackPosterFan and InterestStackPictures apply subtle BoxShadow to layers',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const Column(
            children: [
              InterestStackPosterFan(
                images: ['https://example.com/1.jpg', 'https://example.com/2.jpg'],
              ),
              SizedBox(
                width: 110,
                height: 150,
                child: InterestStackPictures(
                  images: ['https://example.com/1.jpg', 'https://example.com/2.jpg'],
                  showBackImages: true,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      List<BoxShadow> collectShadows(Finder root) {
        final boxes = tester.widgetList<DecoratedBox>(
          find.descendant(of: root, matching: find.byType(DecoratedBox)),
        );
        final out = <BoxShadow>[];
        for (final box in boxes) {
          final dec = box.decoration;
          if (dec is BoxDecoration && dec.boxShadow != null && dec.boxShadow!.isNotEmpty) {
            out.addAll(dec.boxShadow!);
          }
        }
        return out;
      }

      final fanShadows = collectShadows(find.byType(InterestStackPosterFan));
      final verticalShadows = collectShadows(find.byType(InterestStackPictures));
      expect(fanShadows.length, greaterThanOrEqualTo(2));
      expect(
        fanShadows.any((s) => s.offset.dx > 0),
        isTrue,
        reason: 'front fan card casts shadow rightwards onto the card behind it',
      );
      expect(verticalShadows.length, greaterThanOrEqualTo(2));
      expect(
        verticalShadows.any((s) => s.offset.dy < 0),
        isTrue,
        reason: 'front vertical cover casts upward depth shadow onto peeking back tab',
      );
    });
  });
}
