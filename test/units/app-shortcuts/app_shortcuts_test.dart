import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/shell/home_screen.dart' show HomeShell, HomeTab;
import 'package:mywatchlist/data/services/app_shortcuts/app_shortcuts.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';

void main() {
  setUpAll(() async => S.load(const Locale('en')));

  test('every tracker gets its list, calendar and search; MyAnimeList adds messages', () {
    expect(shortcutsFor(AccountType.anilist).map((s) => s.id), ['mylist', 'calendar', 'search']);
    expect(shortcutsFor(AccountType.myanimelist).map((s) => s.id),
        ['mylist', 'calendar', 'search', 'messages']);
    expect(shortcutsFor(AccountType.none), isEmpty);
    expect(shortcutsFor(AccountType.kitsu).first.label, 'My list');
  });

  test('the shortcut payloads are routes', () {
    expect(NotificationRoute.parse('mylist')?.kind, NotificationRouteKind.myList);
    expect(NotificationRoute.parse('search')?.kind, NotificationRouteKind.search);
    expect(NotificationRoute.parse('calendar')?.kind, NotificationRouteKind.calendar);
    expect(NotificationRoute.parse('messages')?.kind, NotificationRouteKind.malMessages);
  });

  testWidgets('My list closes the pages above the shell and selects the list tab', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    int? selected;
    HomeShell.selectActive = (i) => selected = i;
    addTearDown(() => HomeShell.selectActive = null);
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator, home: const Text('shell')));
    navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Text('page')));
    await tester.pumpAndSettle();
    expect(find.text('page'), findsOneWidget);

    await AppRoutes.openFromNotification(navigator.currentContext!, 'mylist');
    await tester.pumpAndSettle();
    expect(find.text('page'), findsNothing);
    expect(selected, HomeTab.userList);
  });
}
