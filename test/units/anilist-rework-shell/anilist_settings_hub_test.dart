import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/apps/anilist/anilist_app_settings_page.dart';
import 'package:mywatchlist/apps/anilist/anilist_preferences_page.dart';
import 'package:mywatchlist/apps/anilist/anilist_settings_search_screen.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_settings_page.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/theme/theme_bloc.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_start_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import '../anilist-settings/anilist_settings_page_test.dart' show FakeService;

/// The AniList settings are a hub: groups of tiles opening one page each,
/// and a search over the AniList options and the MyWatchList pages it shows.
void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AnilistStartTab.instance.reset();
  });

  Future<void> pumpPage(WidgetTester tester, Widget page) async {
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
      child: MaterialApp(localizationsDelegates: const [S.delegate], home: page),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the hub shows its groups and one tile per page', (tester) async {
    await pumpPage(tester, const AnilistAppSettingsPage());
    expect(find.byKey(const ValueKey('anilist-settings-search')), findsOneWidget);
    for (final header in ['Account', 'On AniList', 'AniList', 'Appearance', 'Content', 'Data and storage', 'Information']) {
      final found = find.widgetWithText(AnilistSettingsHeader, header);
      await tester.scrollUntilVisible(found, 200);
      expect(found, findsOneWidget, reason: header);
    }
    await tester.dragUntilVisible(
        find.byKey(const ValueKey('anilist-account')), find.byType(CustomScrollView), const Offset(0, 300));
    for (final part in AnilistSettingsPart.values) {
      expect(find.byKey(ValueKey('anilist-settings-${part.name}')), findsOneWidget, reason: part.name);
    }
    expect(find.byKey(const ValueKey('anilist-preferences')), findsOneWidget);
    expect(find.byKey(const ValueKey('anilist-home-settings')), findsOneWidget,
        reason: "AniList's own home settings");
  });

  test('the hub has no MyAnimeList-only page and no MyAnimeList home layout', () {
    const malOnly = {
      SettingsSection.animeManga,
      SettingsSection.dub,
      SettingsSection.dataSources,
      SettingsSection.userPreferences,
      SettingsSection.homePage,
    };
    expect(AnilistAppSettingsPage.appSections.where(malOnly.contains), isEmpty);
  });

  testWidgets('the preferences page has the start page, trailers and add statuses', (tester) async {
    await pumpPage(tester, const AnilistPreferencesPage());
    expect(find.text('AniList preferences'), findsOneWidget);
    expect(find.byKey(const ValueKey('anilist-start-tab')), findsOneWidget);
    expect(find.text('Status for added anime'), findsOneWidget);
    expect(find.text('Status for added manga'), findsOneWidget);
  });

  testWidgets('each account page shows only its part', (tester) async {
    await pumpPage(tester, AnilistSettingsPage(service: FakeService(), part: AnilistSettingsPart.notifications, signedIn: () => true));
    expect(find.text('AniList notifications'), findsOneWidget);
    expect(find.text('Airing notifications'), findsOneWidget);
    expect(find.text('Score format'), findsNothing);

    await pumpPage(tester, AnilistSettingsPage(service: FakeService(), part: AnilistSettingsPart.lists, signedIn: () => true));
    expect(find.text('Score format'), findsOneWidget);
    expect(find.text('Airing notifications'), findsNothing);
  });

  test('the search finds AniList options and the MyWatchList pages of the hub only', () {
    final airing = searchAnilistSettings('airing');
    expect(airing.any((h) => h.part == AnilistSettingsPart.notifications && h.option == 'Airing notifications'),
        isTrue);
    final start = searchAnilistSettings('start page');
    expect(start.any((h) => h.target == AnilistSettingsTarget.preferences), isTrue);
    final theme = searchAnilistSettings('theme');
    expect(theme.any((h) => h.section == SettingsSection.theme), isTrue);
    expect(searchAnilistSettings('dub').where((h) => h.section == SettingsSection.dub), isEmpty);
    expect(searchAnilistSettings(''), isEmpty);
  });

  testWidgets('a search hit opens its page', (tester) async {
    await pumpPage(tester, const AnilistSettingsSearchScreen());
    await tester.enterText(find.byType(TextField), 'start page');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start page').first);
    await tester.pumpAndSettle();
    expect(find.byType(AnilistPreferencesPage), findsOneWidget);
  });
}
