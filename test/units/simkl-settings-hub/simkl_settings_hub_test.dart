import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/apps/simkl/simkl_preferences_page.dart';
import 'package:mywatchlist/apps/simkl/simkl_settings_page.dart';
import 'package:mywatchlist/apps/simkl/simkl_settings_search_screen.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/theme_settings.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/theme/theme_bloc.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_start_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

/// The Simkl settings are a hub like MyAnimeList's: groups of tiles opening one page each,
/// and a search over the Simkl options and the MyWatchList pages it shows.
void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SimklStartTab.instance.reset();
  });

  Future<void> pumpHub(WidgetTester tester, {List<NavigatorObserver> observers = const []}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final prefs = await tester.runAsync(SharedPreferences.getInstance) as SharedPreferences;
    final theme = ThemeBloc(prefs: prefs, readDynamicAccent: () async => null, syncSystemBars: false);
    final preferences = PreferencesBloc(store: PreferencesStore(prefs));
    addTearDown(theme.close);
    addTearDown(preferences.close);
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => AccountBloc()),
        BlocProvider.value(value: theme),
        BlocProvider.value(value: preferences),
      ],
      child: MaterialApp(
          localizationsDelegates: const [S.delegate], navigatorObservers: observers, home: const SimklSettingsPage()),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the hub shows its groups and one tile per page', (tester) async {
    await pumpHub(tester);
    expect(find.byKey(const ValueKey('simkl-settings-search')), findsOneWidget);
    for (final header in ['Account', 'Simkl', 'Appearance', 'Content', 'Data and storage', 'Information']) {
      final found = find.widgetWithText(SimklSettingsHeader, header);
      await tester.scrollUntilVisible(found, 200);
      expect(found, findsOneWidget, reason: header);
    }
    await tester.dragUntilVisible(find.byKey(const ValueKey('simkl-account')), find.byType(CustomScrollView),
        const Offset(0, 300));
    expect(find.byKey(const ValueKey('simkl-account')), findsOneWidget);
    expect(find.byKey(const ValueKey('simkl-home-settings')), findsOneWidget);
    expect(find.byKey(const ValueKey('simkl-preferences')), findsOneWidget);
    // Loose options are not on the hub any more.
    expect(find.byKey(const ValueKey('simkl-start-tab')), findsNothing);
    expect(find.byKey(const ValueKey('simkl-quick-add-action')), findsNothing);
    expect(SimklSettingsPage.appSections, [
      SettingsSection.theme,
      SettingsSection.language,
      SettingsSection.notifications,
      SettingsSection.listPreferences,
      SettingsSection.backup,
      SettingsSection.storage,
      SettingsSection.about,
    ]);
  });

  testWidgets('Simkl preferences groups the Simkl options under headers', (tester) async {
    await pumpHub(tester);
    await tester.tap(find.byKey(const ValueKey('simkl-preferences')));
    await tester.pumpAndSettle();
    expect(find.byType(SimklPreferencesPage), findsOneWidget);
    expect(find.text('Display'), findsOneWidget);
    expect(find.text('Adding to your list'), findsOneWidget);
    expect(find.byKey(const ValueKey('simkl-start-tab')), findsOneWidget);
    expect(find.byKey(const ValueKey('simkl-quick-add-action')), findsOneWidget);
    expect(find.text('Status for added titles'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('simkl-account-on-site')), 200);
    expect(find.text('On simkl.com'), findsOneWidget);
    expect(find.byKey(const ValueKey('simkl-title-language')), findsOneWidget);
  });

  test('the search finds the add-to-list action and the theme, never a MyAnimeList page', () {
    final add = searchSimklSettings('add to list');
    expect(add.any((h) => h.target == SimklSettingsTarget.preferences && h.option == 'Add to list action'), isTrue,
        reason: add.map((h) => h.option ?? h.pageTitle).join(', '));
    final theme = searchSimklSettings('theme');
    expect(theme.any((h) => h.section == SettingsSection.theme), isTrue);
    for (final query in ['anime', 'dub', 'source', 'a']) {
      final hits = searchSimklSettings(query);
      expect(
          hits.where((h) => h.section != null && !SimklSettingsPage.appSections.contains(h.section)), isEmpty,
          reason: query);
    }
    expect(searchSimklSettings('  '), isEmpty);
  });

  testWidgets('a search result opens its page', (tester) async {
    final pushed = <Route<dynamic>>[];
    await pumpHub(tester, observers: [_Observer(pushed.add)]);
    await tester.tap(find.byKey(const ValueKey('simkl-settings-search')));
    await tester.pumpAndSettle();
    expect(find.byType(SimklSettingsSearchScreen), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'add to list');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to list action'));
    await tester.pumpAndSettle();
    expect(find.byType(SimklPreferencesPage), findsOneWidget);
    expect(find.byKey(const ValueKey('simkl-quick-add-action')), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'theme');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Theme Settings').first);
    // The pushed route builds MyWatchList's theme page (not pumped: it needs the whole app).
    final route = pushed.last as MaterialPageRoute<dynamic>;
    expect(route.builder(tester.element(find.byType(SimklSettingsSearchScreen))), isA<ThemeSettings>());
  });
}

class _Observer extends NavigatorObserver {
  _Observer(this.onPush);
  final void Function(Route<dynamic>) onPush;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => onPush(route);
}
