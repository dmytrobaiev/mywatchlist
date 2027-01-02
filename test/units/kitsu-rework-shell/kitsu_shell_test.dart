import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_app.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_app_settings_page.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/theme/theme_bloc.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_app_bar.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_start_tab.dart';
import 'package:mywatchlist/widgets/common/bottomnavbar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

/// A tab of the test app: its name, under the Kitsu header on Home.
class _FakeTab extends StatelessWidget {
  const _FakeTab(this.tab);
  final KitsuTab tab;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: tab == KitsuTab.home ? const KitsuAppBar() : null,
        body: Center(child: Text('page:${tab.name}')),
      );
}

/// The Kitsu app has MyAnimeList's shell: the same bottom bar (Home, Search, My List,
/// Explore, Profile), the same header (search, bookmarks, calendar, bell, settings) and a start
/// page of its own. No page here reaches Kitsu.
void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    KitsuStartTab.instance.reset();
  });

  Future<void> pumpApp(WidgetTester tester) async {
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
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: KitsuApp(pageBuilder: (tab) => _FakeTab(tab)),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder tab(String label) => find.descendant(of: find.byType(BottomNavBar), matching: find.byTooltip(label));

  testWidgets('the bottom bar is MyAnimeList\'s: Home, Search, My List, Explore, Profile', (tester) async {
    await pumpApp(tester);
    expect(find.byType(NavigationBar), findsNothing, reason: 'the old Kitsu bar is gone');
    final bar = tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar));
    expect([for (final i in bar.items) i.label], ['Home', 'Search', 'My List', 'Explore', 'Profile']);
    expect(find.text('page:home'), findsOneWidget);
    for (final (label, name) in [
      ('Search', 'search'),
      ('My List', 'list'),
      ('Explore', 'explore'),
      ('Profile', 'profile'),
    ]) {
      await tester.tap(tab(label));
      await tester.pumpAndSettle();
      expect(find.text('page:$name'), findsOneWidget, reason: label);
    }
  });

  testWidgets('the header has music, bookmarks, calendar, the bell and settings (search is in the bottom bar)', (tester) async {
    await pumpApp(tester);
    for (final key in ['music', 'bookmarks', 'calendar', 'notifications', 'settings']) {
      expect(find.byKey(ValueKey('kitsu-bar-$key')), findsOneWidget, reason: key);
    }
    expect(find.byKey(const ValueKey('kitsu-bar-search')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('kitsu-bar-settings')));
    await tester.pumpAndSettle();
    expect(find.byType(KitsuAppSettingsPage), findsOneWidget);
  });

  testWidgets('the start page is picked in the Kitsu preferences and saved', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const ValueKey('kitsu-bar-settings')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('kitsu-preferences')), 200);
    await tester.tap(find.byKey(const ValueKey('kitsu-preferences')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kitsu-start-tab')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(SimpleDialog), matching: find.text('Explore')));
    await tester.pumpAndSettle();
    expect(KitsuStartTab.instance.value, KitsuTab.explore);
    final prefs = await tester.runAsync(SharedPreferences.getInstance) as SharedPreferences;
    expect(prefs.getString(KitsuStartTab.key), 'explore');

    await tester.pumpWidget(const SizedBox());
    await pumpApp(tester);
    expect(find.text('page:explore'), findsOneWidget);
    expect(find.text('page:home', skipOffstage: false), findsNothing);
  });

  testWidgets('the app waits for the saved start page before building a tab', (tester) async {
    SharedPreferences.setMockInitialValues({KitsuStartTab.key: 'list'});
    KitsuStartTab.instance.unload();
    await pumpApp(tester);
    expect(find.text('page:list'), findsOneWidget);
    expect(find.text('page:home', skipOffstage: false), findsNothing,
        reason: 'Home is never built (nor its requests started) before the saved page is known');
  });

  testWidgets('an unknown saved start page opens Home', (tester) async {
    SharedPreferences.setMockInitialValues({KitsuStartTab.key: 'forum'});
    KitsuStartTab.instance.unload();
    await pumpApp(tester);
    expect(find.text('page:home'), findsOneWidget);
  });

  test('the real tabs are the Kitsu pages; the Feed and Quick update tabs are gone', () {
    final app = File('lib/apps/kitsu/kitsu_app.dart').readAsStringSync();
    for (final page in [
      'KitsuHomePage(embedded: true)',
      'KitsuSearchPage()',
      'KitsuUserPage(embedded: true)',
      'KitsuExplorePage(embedded: true)',
      'KitsuUserProfilePage(',
      'isSelf: true',
      'BottomNavBar(',
      'CollapsibleNavBar(',
    ]) {
      expect(app, contains(page), reason: page);
    }
    for (final gone in ['KitsuForumPage', 'KitsuFeedTab', 'Kta_Tab_Quick_Update', 'NavigationBar(']) {
      expect(app, isNot(contains(gone)), reason: gone);
    }
    final search = File('lib/screens/search/search_tab_page.dart').readAsStringSync();
    expect(search, contains('return const KitsuSearchPage();'));
  });

  test('the shell, settings and notifications files never reach MyAnimeList, AniList or Simkl code', () {
    final files = [
      ...Directory('lib/apps/kitsu').listSync().whereType<File>(),
      ...Directory('lib/widgets/Kitsu/notifications').listSync().whereType<File>(),
      ...Directory('lib/widgets/Kitsu/settings').listSync().whereType<File>(),
      File('lib/widgets/Kitsu/kitsu_app_bar.dart'),
      File('lib/widgets/Kitsu/kitsu_start_tab.dart'),
      File('lib/pages/Kitsu/kitsu_notifications_page.dart'),
      File('lib/services/api/Kitsu/kitsu_notifications_service.dart'),
      File('lib/services/api/Kitsu/kitsu_account_settings_service.dart'),
    ];
    final forbidden = RegExp(
        r"import '[^']*/(MAL|Anilist|AniList|Simkl|SimKl|Jikan|mal_|anilist|simkl|jikan|tenrai|mwl_api|forum/|explore/|user_profile/)[^']*'");
    for (final f in files) {
      expect(forbidden.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
    }
  });
}
