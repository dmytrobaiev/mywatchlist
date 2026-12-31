import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/interest_stack_detail_screen.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/anime_detailed_html.dart' show InterestStack;
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_response.dart';
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_stack_hydrator.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/intereststackwidget.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/cards/entry_cards.dart' show EntryListTile;

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
  });

  group('formatStackDate', () {
    test('follows the locale', () {
      expect(formatStackDate('Oct 27 2026, 1:37 AM', 'en'), 'Oct 27, 2026 1:37 AM');
      final fr = formatStackDate('Oct 27 2026, 1:37 AM', 'fr_FR');
      expect(fr, contains('27'));
      expect(fr, contains('oct'));
      expect(fr, contains('01:37'));
      expect(fr, isNot(contains('AM')));
    });

    test('reads PM, a bare date and a leading label', () {
      expect(formatStackDate('Created Dec 3 2025, 12:05 PM', 'fr_FR'), contains('12:05'));
      expect(formatStackDate('Dec 3 2025, 11:05 PM', 'fr_FR'), contains('23:05'));
      expect(formatStackDate('Dec 3 2025', 'fr_FR'), allOf(contains('3'), contains('déc'), contains('2025')));
    });

    test('keeps text it cannot read', () {
      expect(formatStackDate(' 3 days ago ', 'fr_FR'), '3 days ago');
    });
  });

  testWidgets('a stack entry uses the unified EntryListTile and French dates', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('fr', 'FR'),
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: const Scaffold(
        body: StackEntryTile(item: {'title': 'Frieren', 'malId': 52991}, category: 'anime'),
      ),
    ));
    await tester.pump();
    expect(find.byType(EntryListTile), findsOneWidget);
    expect(find.text('Frieren'), findsOneWidget);
    expect(S.current.StackPolish_Created('27 oct. 2026'), 'Créée le 27 oct. 2026');
  });

  testWidgets('InterestStackPictures uses BoxFit.cover and vertical stack cards support Show more / Show less',
      (tester) async {
    await S.load(const Locale('en'));
    final stack = InterestStack(
      title: 'Test Stack',
      username: 'tester',
      entries: 10,
      reStacks: 2,
      imageUrls: const ['https://example.com/a.jpg'],
      description: 'Line one of a very long stack description that spans multiple lines.\n'
          'Line two with even more details about the shows inside this stack.\n'
          'Line three explaining why these titles belong together.\n'
          'Line four that should initially be collapsed behind Show more.',
    );
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(
        body: SizedBox(
          width: 360,
          child: InterestStackCard(stack: stack, isHoriz: false),
        ),
      ),
    ));
    await tester.pump();

    final frontImage = tester.widget<AppImage>(
      find.descendant(of: find.byType(InterestStackPictures), matching: find.byType(AppImage)).last,
    );
    expect(frontImage.fit, BoxFit.cover);

    expect(find.text(S.current.Social_Show_More), findsOneWidget);
    await tester.tap(find.text(S.current.Social_Show_More));
    await tester.pumpAndSettle();
    expect(find.text(S.current.Social_Show_Less), findsOneWidget);
  });

  testWidgets('horizontal InterestStackCard renders fanned posters sized to real images and compact metadata',
      (tester) async {
    await S.load(const Locale('en'));
    Widget wrap(Widget child) => MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: Scaffold(body: child),
        );

    final twoImageStack = InterestStack(
      title: 'The Best Shonen Anime of All Time',
      username: 'animefan',
      entries: 14,
      reStacks: 67,
      imageUrls: const ['https://example.com/1.jpg', 'https://example.com/2.jpg'],
    );
    await tester.pumpWidget(wrap(
      InterestStackContentList(
        horizPadding: 15,
        interestStacks: [twoImageStack],
      ),
    ));
    await tester.pump();

    expect(find.byType(InterestStackPosterFan), findsOneWidget);
    expect(find.byType(AppImage), findsNWidgets(2));
    expect(find.byKey(const ValueKey('interest-stack-fan-back-2')), findsNothing);
    expect(find.byKey(const ValueKey('interest-stack-fan-last')), findsOneWidget);
    expect(find.text('The Best Shonen Anime of All Time'), findsOneWidget);
    final titleText = tester.widget<Text>(find.text('The Best Shonen Anime of All Time'));
    expect(titleText.maxLines, 3);
    expect(find.text('animefan'), findsOneWidget);
    expect(find.text(S.current.Social_Stack_Entries(14)), findsOneWidget);
    expect(find.text(S.current.Social_Stack_Restacks(67)), findsNothing);

    final zeroImageStack = InterestStack(
      title: 'Empty Stack',
      username: 'curator',
      entries: 0,
      imageUrls: const [],
    );
    await tester.pumpWidget(wrap(
      InterestStackCard(stack: zeroImageStack, isHoriz: true),
    ));
    await tester.pump();

    expect(find.byType(AppImage), findsNothing);
    expect(find.byKey(const ValueKey('interest-stack-fan-back-0')), findsOneWidget);
    expect(find.byIcon(Icons.collections_bookmark_outlined), findsOneWidget);
    expect(find.byKey(const ValueKey('interest-stack-fan-last')), findsNothing);

    final oneImageStack = InterestStack(
      title: 'Single Poster Stack',
      username: 'curator',
      entries: 1,
      imageUrls: const ['https://example.com/only.jpg'],
    );
    await tester.pumpWidget(wrap(
      InterestStackCard(stack: oneImageStack, isHoriz: true),
    ));
    await tester.pump();

    expect(find.byType(AppImage), findsOneWidget);
    expect(find.byKey(const ValueKey('interest-stack-fan-back-0')), findsNothing);
    expect(find.byKey(const ValueKey('interest-stack-fan-last')), findsNothing);

    final fourImageStack = InterestStack(
      title: 'Four Poster Fan',
      username: 'curator',
      entries: 20,
      imageUrls: const [
        'https://example.com/1.jpg',
        'https://example.com/2.jpg',
        'https://example.com/3.jpg',
        'https://example.com/4.jpg',
      ],
    );
    await tester.pumpWidget(wrap(
      InterestStackCard(stack: fourImageStack, isHoriz: true),
    ));
    await tester.pump();

    expect(find.byType(AppImage), findsNWidgets(4));
    expect(find.byKey(const ValueKey('interest-stack-fan-back-2')), findsNothing);
    expect(find.byKey(const ValueKey('interest-stack-fan-back-3')), findsNothing);
    expect(find.byKey(const ValueKey('interest-stack-fan-last')), findsOneWidget);
  });

  group('TenraiStackCoverHydrator lazy cover hydration', () {
    test('extractStackIdFromUrl and extractStackCoversFromTenraiDetail parse Tenrai payloads', () {
      expect(extractStackIdFromUrl('/stacks/60123'), 60123);
      expect(extractStackIdFromUrl('https://myanimelist.net/stacks/42?foo=bar'), 42);
      expect(extractStackIdFromUrl(''), isNull);

      final covers = extractStackCoversFromTenraiDetail({
        'entries': [
          {
            'images': {
              'jpg': {'large_image_url': 'https://cdn.myanimelist.net/images/anime/1/100l.jpg'},
            },
          },
          {
            'images': {
              'jpg': {'large_image_url': 'https://cdn.myanimelist.net/images/anime/1/100l.jpg'},
            },
          },
          {
            'images': {
              'jpg': {'image_url': 'https://cdn.myanimelist.net/images/anime/2/200.jpg'},
            },
          },
          {
            'images': {
              'webp': {'large_image_url': 'https://cdn.myanimelist.net/images/anime/3/300l.webp'},
            },
          },
          {
            'images': {
              'jpg': {'image_url': 'https://cdn.myanimelist.net/images/anime/4/400.jpg'},
            },
          },
        ],
      });
      expect(covers, [
        'https://cdn.myanimelist.net/images/anime/1/100l.jpg',
        'https://cdn.myanimelist.net/images/anime/2/200.jpg',
        'https://cdn.myanimelist.net/images/anime/3/300l.webp',
      ]);
    });

    test('hydrator deduplicates concurrent calls and caches covers & raw details', () async {
      var calls = 0;
      final hydrator = TenraiStackCoverHydrator(
        loader: (id) async {
          calls++;
          return {
            'mal_id': id,
            'title': 'Fall Picks',
            'entries': [
              {'images': {'jpg': {'image_url': 'https://example.com/1.jpg'}}},
              {'images': {'jpg': {'image_url': 'https://example.com/2.jpg'}}},
              {'images': {'jpg': {'image_url': 'https://example.com/3.jpg'}}},
            ],
          };
        },
      );

      final results = await Future.wait([
        hydrator.hydrate(99),
        hydrator.hydrate(99),
      ]);
      expect(calls, 1);
      expect(results[0], hasLength(3));
      expect(results[1], results[0]);
      expect(hydrator.peekCovers(99), hasLength(3));
      expect(hydrator.peekDetail(99)?['title'], 'Fall Picks');

      // interestStacksFromTenrai picks up already-cached covers synchronously.
      final parsed = interestStacksFromTenrai(
        const TenraiResponse({
          'data': [
            {
              'mal_id': 99,
              'title': 'Fall Picks',
              'author_username': 'curator',
              'entry_count': 12,
            },
          ],
        }),
        hydrator: hydrator,
      );
      expect(parsed.single.imageUrls, hasLength(3));
    });

    testWidgets('InterestStackCard lazily hydrates 3 posters from TenraiStackCoverHydrator',
        (tester) async {
      await S.load(const Locale('en'));
      final original = TenraiStackCoverHydrator.instance;
      var fetchCount = 0;
      TenraiStackCoverHydrator.instance = TenraiStackCoverHydrator(
        loader: (id) async {
          fetchCount++;
          return {
            'mal_id': id,
            'entries': [
              {'images': {'jpg': {'image_url': 'https://example.com/a.jpg'}}},
              {'images': {'jpg': {'image_url': 'https://example.com/b.jpg'}}},
              {'images': {'jpg': {'image_url': 'https://example.com/c.jpg'}}},
            ],
          };
        },
      );
      addTearDown(() => TenraiStackCoverHydrator.instance = original);

      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: Scaffold(
          body: InterestStackCard(
            stack: InterestStack(
              url: '/stacks/777',
              title: 'Tenrai Stack',
              username: 'curator',
              entries: 10,
              imageUrls: const [],
            ),
            isHoriz: true,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(fetchCount, 1);
      expect(find.byType(AppImage), findsNWidgets(3));
      expect(find.byKey(const ValueKey('interest-stack-fan-last')), findsOneWidget);
    });
  });
}
