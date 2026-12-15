import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/interest_stack_detail_screen.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/anime_detailed_html.dart' show InterestStack;
import 'package:mywatchlist/widgets/MAL/content/intereststackwidget.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart' show EntryListTile;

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
}
