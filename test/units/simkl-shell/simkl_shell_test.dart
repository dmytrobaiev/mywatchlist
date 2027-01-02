import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/apps/simkl/simkl_app.dart';
import 'package:mywatchlist/apps/simkl/simkl_settings_page.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/simkl_calendar_screen.dart';
import 'package:mywatchlist/pages/Simkl/simkl_explore_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_home_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_search_all_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_user_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_user_profile_page.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_cdn.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/Simkl/simkl_home_preferences_cubit.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_app_bar.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_start_tab.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_user_list_adapter.dart';
import 'package:mywatchlist/widgets/common/bottomnavbar.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart';
import 'package:mywatchlist/widgets/user/list/user_list_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Object? body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// The Simkl app has MyAnimeList's shell: the same bottom bar (Home, Search, My List, Explore,
/// Profile), the same header with the calendar button, one list switched Movies / TV shows /
/// Anime. Nothing here reaches the network or a real Simkl account.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await LanguageBloc.apply('en');
    await initializeDateFormatting();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SimklHomePreferencesCubit.resetInstance();
    HomeSectionCache.clear();
    SimklCatalogue.instance.reset(SimklKind.anime);
    SimklStartTab.instance.reset();
    // Every Simkl answer is empty: the pages render their frames, no request leaves the test.
    SimklDiscoverService.instance = SimklDiscoverService(
      client: SimklClient(
        auth: (send, {idempotent}) async => null,
        publicGet: (uri, headers) async => _json([]),
        clientId: () => 'cid',
      ),
      cdn: SimklCdn(
        get: (uri, headers) async => _json([]),
        clientId: () => 'cid',
        appVersion: () async => '1.0.0',
      ),
      signedIn: () => false,
    );
  });

  Future<void> pumpApp(WidgetTester tester) async {
    final prefs = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    addTearDown(prefs.close);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => AccountBloc()),
        BlocProvider(create: (_) => HomePreferencesBloc()),
        BlocProvider.value(value: prefs),
      ],
      child: MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: const SimklApp(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder tab(String label) => find.descendant(of: find.byType(BottomNavBar), matching: find.byTooltip(label));

  testWidgets('the bottom bar is MyAnimeList\'s: Home, Search, My List, Explore, Profile', (tester) async {
    await pumpApp(tester);
    expect(find.byType(BottomNavBar), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing, reason: 'the old catalogue bar is gone');
    final bar = tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar));
    expect([for (final i in bar.items) i.label], ['Home', 'Search', 'My List', 'Explore', 'Profile']);
    expect(find.byType(SimklHomePage), findsOneWidget, reason: 'the app opens on Home');

    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    expect(find.byType(SimklSearchAllPage), findsOneWidget);

    await tester.tap(tab('My List'));
    await tester.pumpAndSettle();
    expect(find.byType(SimklUserPage), findsOneWidget);

    await tester.tap(tab('Explore'));
    await tester.pumpAndSettle();
    expect(find.byType(SimklExplorePage), findsOneWidget);

    await tester.tap(tab('Profile'));
    await tester.pumpAndSettle();
    expect(find.byType(SimklUserProfilePage), findsOneWidget);
  });

  testWidgets('Explore switches Movies / TV shows / Anime in that order; home mixes them', (tester) async {
    await pumpApp(tester);
    expect(find.byType(SimklKindToggle), findsNothing, reason: 'the home stacks every catalogue');
    await tester.tap(tab('Explore'));
    await tester.pumpAndSettle();
    final labels = find.descendant(of: find.byType(SimklKindToggle), matching: find.byType(Text));
    expect([for (final t in tester.widgetList<Text>(labels)) t.data], ['Movies', 'TV shows', 'Anime']);
    await tester.tap(find.descendant(of: find.byType(SimklKindToggle), matching: find.text('Movies')));
    await tester.pumpAndSettle();
    expect(SimklCatalogue.instance.value, SimklKind.movie);
  });

  testWidgets('the calendar is the header button, with its kind switch', (tester) async {
    await pumpApp(tester);
    expect(find.text('Calendar'), findsNothing, reason: 'no calendar tab any more');
    await tester.tap(find.byKey(const ValueKey('simkl-bar-calendar')));
    await tester.pumpAndSettle();
    expect(find.byType(SimklCalendarScreen), findsOneWidget);
    expect(find.byType(SimklKindSwitch), findsOneWidget);
    expect(tester.widget<SimklCalendarPage>(find.byType(SimklCalendarPage)).kind, SimklKind.anime,
        reason: 'opens on the catalogue in use');
    await tester.tap(find.descendant(of: find.byType(SimklKindSwitch), matching: find.text('TV shows')));
    await tester.pumpAndSettle();
    expect(tester.widget<SimklCalendarPage>(find.byType(SimklCalendarPage)).kind, SimklKind.tv);
  });

  testWidgets('the header opens the Simkl search and the Simkl settings', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const ValueKey('simkl-bar-search')));
    await tester.pumpAndSettle();
    expect(find.byType(SimklSearchAllPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('simkl-bar-settings')));
    await tester.pumpAndSettle();
    expect(find.byType(SimklSettingsPage), findsOneWidget);
  });

  testWidgets('the start page setting replaces the start catalogue and opens that tab', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const ValueKey('simkl-bar-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Open on'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('simkl-preferences')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('simkl-start-tab')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Explore').last);
    await tester.pumpAndSettle();
    expect(SimklStartTab.instance.value, SimklTab.explore);
    expect((await SharedPreferences.getInstance()).getString(SimklStartTab.key), 'explore');

    await tester.pumpWidget(const SizedBox());
    await pumpApp(tester);
    expect(find.byType(SimklExplorePage), findsOneWidget);
    expect(find.byType(SimklHomePage), findsNothing);
  });

  testWidgets('the app opens on the saved start page', (tester) async {
    SharedPreferences.setMockInitialValues({SimklStartTab.key: 'list'});
    SimklStartTab.instance.unload();
    await pumpApp(tester);
    expect(find.byType(SimklUserPage), findsOneWidget);
    expect(find.byType(SimklHomePage, skipOffstage: false), findsNothing,
        reason: 'Home is never built (nor its requests started) before the saved page is known');
  });

  testWidgets('a start page this build does not know, and the old start catalogue, open Home', (tester) async {
    SharedPreferences.setMockInitialValues({SimklStartTab.key: 'calendar', 'simkl_catalogue': 'movie'});
    SimklStartTab.instance.unload();
    await pumpApp(tester);
    expect(find.byType(SimklHomePage), findsOneWidget);
  });

  group('the list', () {
    late ListStatusCache cache;
    final seen = <String>[];

    setUp(() {
      seen.clear();
      cache = ListStatusCache(saveDelay: const Duration(days: 1));
    });
    tearDown(() => cache.dispose());

    Map<String, dynamic> item(String key, int id, String title) => {
          'status': 'watching',
          'watched_episodes_count': 0,
          'total_episodes_count': 10,
          'not_aired_episodes_count': 0,
          key: {
            'title': title,
            'year': 2024,
            'ids': {'simkl': id, 'slug': 'slug-$id'},
          },
        };

    SimklClient client() => SimklClient(
          auth: (send, {idempotent}) async => send(
              MockClient((request) async {
                seen.add(request.url.path);
                return switch (request.url.path) {
                  '/sync/all-items/shows' => _json({'shows': [item('show', 1, 'A TV show')]}),
                  '/sync/all-items/anime' => _json({'anime': [item('show', 2, 'An anime')]}),
                  '/sync/all-items/movies' => _json({
                      'movies': [
                        {...item('movie', 3, 'A movie'), 'status': 'plantowatch'}
                      ]
                    }),
                  _ => _json({}),
                };
              }),
              'token'),
          publicGet: (uri, headers) async => _json([]),
          clientId: () => 'cid',
        );

    testWidgets('one list, its toggle switches Movies / TV shows / Anime', (tester) async {
      final c = client();
      final adapter = SimklUserListAdapter(
        serviceOf: (kind) => SimklListService(kind: kind, client: c, owner: () => 'me'),
        owner: () => 'me',
      );
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: UserListView(
            adapter: adapter,
            cache: cache,
            // The header of the Simkl list page.
            titleBuilder: (context, categorySwitch) => SimklAppBar(
              titleWidget: categorySwitch,
              showSearch: false,
              showBookmarks: false,
              showCalendar: false,
              showSettings: false,
            ),
            categories: SimklUserPage.categories,
            categoryLabel: SimklUserPage.label,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      for (final label in ['Movies', 'TV shows', 'Anime']) {
        expect(find.text(label), findsWidgets, reason: label);
      }

      await tester.tap(find.text('TV shows'));
      await tester.pumpAndSettle();
      expect(find.text('A TV show'), findsOneWidget);
      expect(find.text('A movie'), findsNothing);

      await tester.tap(find.text('Movies'));
      await tester.pumpAndSettle();
      expect(find.text('A movie'), findsOneWidget);
      expect(find.text('A TV show'), findsNothing);

      await tester.tap(find.text('Anime'));
      await tester.pumpAndSettle();
      expect(find.text('An anime'), findsOneWidget);
      expect(seen, containsAll(['/sync/all-items/shows', '/sync/all-items/movies', '/sync/all-items/anime']));
      cache.resetForTest();
    });
  });

  test('the Simkl shell uses no MyAnimeList header or service', () {
    for (final path in [
      'lib/apps/simkl/simkl_app.dart',
      'lib/pages/Simkl/simkl_home_page.dart',
      'lib/pages/Simkl/simkl_explore_page.dart',
      'lib/pages/Simkl/simkl_user_page.dart',
      'lib/pages/Simkl/simkl_calendar_screen.dart',
      'lib/widgets/Simkl/simkl_app_bar.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, isNot(contains('widgets/MAL/')), reason: path);
      expect(source, isNot(contains('services/api/MAL/')), reason: path);
      expect(source, isNot(contains('AppRoutes.openSearch(')), reason: '$path: MAL\'s search');
    }
  });
}
