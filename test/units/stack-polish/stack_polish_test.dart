import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/interest_stack_detail_screen.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/anime_detailed_html.dart';
import 'package:mywatchlist/widgets/common/avatar_widget.dart';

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

    test('keeps text it cannot read and strips duplicate leading labels', () {
      expect(formatStackDate(' 3 days ago ', 'fr_FR'), '3 days ago');
      expect(formatStackDate('Updated Yesterday, 10:05 AM', 'en'), 'Yesterday, 10:05 AM');
      expect(formatStackDate('Created Yesterday, 10:05 AM', 'en'), 'Yesterday, 10:05 AM');
    });
  });

  group('InterestStackDetailScreen grace window', () {
    Widget wrap(Widget child) => MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: child,
        );

    testWidgets('waits within grace window for MwlApi before dismissing skeleton', (tester) async {
      final mwlCompleter = Completer<Map<String, dynamic>?>();
      final tenraiCompleter = Completer<Map<String, dynamic>?>();

      await tester.pumpWidget(wrap(InterestStackDetailScreen(
        stack: InterestStack(url: '/stacks/42', title: 'Fantasy starter pack', username: 'Liza0920'),
        mwlGraceTimeout: const Duration(milliseconds: 200),
        mwlLoader: (_, {bool fromCache = false}) => mwlCompleter.future,
        tenraiLoader: (_) => tenraiCompleter.future,
      )));

      // Tenrai returns immediately with partial data, but MwlApi is still within grace.
      tenraiCompleter.complete({
        'title': 'Fantasy starter pack',
        'items': [
          {'malId': 1, 'title': 'Partial Entry', 'category': 'anime'},
        ],
      });
      await tester.pump(const Duration(milliseconds: 50));

      // Still showing skeleton rather than partial Tenrai layout.
      expect(find.text('Partial Entry'), findsNothing);

      // MwlApi completes inside grace window with full metadata + tabs.
      mwlCompleter.complete({
        'title': 'Fantasy starter pack',
        'updatedAt': 'Updated Yesterday, 10:05 AM',
        'items': [
          {'malId': 1, 'title': 'Full Entry', 'category': 'anime', 'score': 8.46, 'members': '481K'},
        ],
        'similarStacks': [
          {'title': 'Another Stack', 'url': '/stacks/99'},
        ],
      });
      await tester.pumpAndSettle();

      expect(find.text('Full Entry'), findsOneWidget);
      expect(find.textContaining('Updated Updated'), findsNothing);
    });

    testWidgets('falls back to Tenrai when MwlApi exceeds grace window, then merges late MwlApi',
        (tester) async {
      final mwlCompleter = Completer<Map<String, dynamic>?>();
      final tenraiCompleter = Completer<Map<String, dynamic>?>();

      await tester.pumpWidget(wrap(InterestStackDetailScreen(
        stack: InterestStack(url: '/stacks/42', title: 'Fantasy starter pack', username: 'Liza0920'),
        mwlGraceTimeout: const Duration(milliseconds: 120),
        mwlLoader: (_, {bool fromCache = false}) => mwlCompleter.future,
        tenraiLoader: (_) => tenraiCompleter.future,
      )));

      tenraiCompleter.complete({
        'title': 'Fantasy starter pack',
        'items': [
          {'malId': 1, 'title': 'Tenrai Entry', 'category': 'anime'},
        ],
      });
      // Advance past grace timeout so Tenrai renders.
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.text('Tenrai Entry'), findsOneWidget);

      // Late MwlApi arrives and upgrades silently.
      mwlCompleter.complete({
        'title': 'Fantasy starter pack',
        'items': [
          {'malId': 1, 'title': 'Upgraded Entry', 'category': 'anime', 'score': 8.5},
        ],
      });
      await tester.pumpAndSettle();
      expect(find.text('Upgraded Entry'), findsOneWidget);
    });
  });

  testWidgets('an entry cover is 100 x 150 and the date is French under fr_FR', (tester) async {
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
    expect(tester.getSize(find.byType(AvatarWidget)), const Size(100, 150));
    expect(S.current.StackPolish_Created('27 oct. 2026'), 'Créée le 27 oct. 2026');
  });
}
