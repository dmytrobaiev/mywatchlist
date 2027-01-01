import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/simkl_home_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_home_settings_page.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_cdn.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/user/Simkl/simkl_home_preferences.dart';
import 'package:mywatchlist/user/Simkl/simkl_home_preferences_cubit.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_feeds.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart' show HomeSectionCache;
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Object? body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// The Simkl home draws Simkl's own sections, in their order, from Simkl's own services.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final asked = <String>[];

  setUpAll(() async {
    await LanguageBloc.apply('en');
    await initializeDateFormatting();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    HomeSectionCache.clear();
    asked.clear();
    Map<String, Object?> title(String name, int id) => {
          'title': name,
          'ids': {'simkl_id': id},
          'ratings': {'simkl': {'rating': 8.2}},
        };
    SimklDiscoverService.instance = SimklDiscoverService(
      client: SimklClient(
        auth: (send, {idempotent}) async => null,
        publicGet: (uri, headers) async {
          asked.add(uri.path);
          return _json(switch (uri.path) {
            '/movies/trending' => [title('Movie trend', 2)],
            '/tv/trending' => [title('TV trend', 1)],
            '/tv/best/all' => [title('Best show', 4)],
            '/anime/premieres/new' => [title('New anime show', 5)],
            _ => [],
          });
        },
        clientId: () => 'cid',
      ),
      // The CDN is down: the API answers instead.
      cdn: SimklCdn(
        get: (uri, headers) async => throw const SocketException('offline'),
        clientId: () => 'cid',
        appVersion: () async => '1.0.0',
      ),
      signedIn: () => false,
    );
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    final prefs = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    addTearDown(prefs.close);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => AccountBloc()),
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
        home: page,
      ),
    ));
    await tester.pumpAndSettle();
  }

  double y(WidgetTester tester, String text) => tester.getTopLeft(find.text(text)).dy;

  testWidgets('the sections show in their order, disabled ones hidden, each from its catalogue', (tester) async {
    final cubit = SimklHomePreferencesCubit();
    await cubit.update(SimklHomePreferences(sections: const [
      SimklHomeSection(type: SimklHomeSectionType.trending, kind: SimklHomeKind.movie, customTitle: 'Films'),
      SimklHomeSection(type: SimklHomeSectionType.best, kind: SimklHomeKind.tv),
      SimklHomeSection(type: SimklHomeSectionType.trending, kind: SimklHomeKind.tv, enabled: false),
      SimklHomeSection(type: SimklHomeSectionType.premieres, kind: SimklHomeKind.anime),
      SimklHomeSection(type: SimklHomeSectionType.continueWatching, kind: SimklHomeKind.all),
    ]));
    await pump(tester, SimklHomePage(preferences: cubit));

    expect(find.text('Films'), findsOneWidget);
    expect(find.text('Best TV shows'), findsOneWidget);
    expect(find.text('New anime'), findsOneWidget);
    expect(y(tester, 'Films'), lessThan(y(tester, 'Best TV shows')));
    expect(y(tester, 'Best TV shows'), lessThan(y(tester, 'New anime')));
    expect(find.text('Trending TV shows'), findsNothing, reason: 'switched off');
    expect(find.text('TV trend'), findsNothing);
    expect(asked, isNot(contains('/tv/trending')));
    expect(find.text('Up next'), findsNothing, reason: 'the user\'s rows need a Simkl account');

    expect(find.text('Movie trend'), findsOneWidget);
    expect(find.text('Best show'), findsOneWidget);
    expect(find.text('New anime show'), findsOneWidget);

    await tester.tap(find.text('Best TV shows'));
    await tester.pumpAndSettle();
    final page = tester.widget<SimklFeedPage>(find.byType(SimklFeedPage));
    expect(page.feed, SimklFeed.best);
    expect(page.kind, SimklKind.tv);
  });

  testWidgets('a change in the settings shows on the home at once', (tester) async {
    final cubit = SimklHomePreferencesCubit();
    await cubit.update(SimklHomePreferences(sections: const [
      SimklHomeSection(type: SimklHomeSectionType.trending, kind: SimklHomeKind.movie),
    ]));
    await pump(tester, SimklHomePage(preferences: cubit));
    expect(find.text('Trending movies'), findsOneWidget);
    await cubit.update(cubit.state.preferences.copyWith(sections: const [
      SimklHomeSection(type: SimklHomeSectionType.best, kind: SimklHomeKind.tv),
    ]));
    await tester.pumpAndSettle();
    expect(find.text('Trending movies'), findsNothing);
    expect(find.text('Best TV shows'), findsOneWidget);
  });

  group('settings', () {
    testWidgets('switch, custom title and catalogue are saved', (tester) async {
      final cubit = SimklHomePreferencesCubit();
      await cubit.update(SimklHomePreferences(sections: const [
        SimklHomeSection(type: SimklHomeSectionType.trending, kind: SimklHomeKind.tv),
        SimklHomeSection(type: SimklHomeSectionType.best, kind: SimklHomeKind.tv),
        SimklHomeSection(type: SimklHomeSectionType.airing, kind: SimklHomeKind.all),
      ]));
      await pump(tester, SimklHomeSettingsPage(preferences: cubit));
      expect(find.text('Trending TV shows'), findsOneWidget);
      expect(find.text('Best TV shows'), findsOneWidget);

      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(cubit.state.preferences.sections.first.enabled, isFalse);

      await tester.tap(find.byTooltip('Edit section').at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anime').last);
      await tester.enterText(find.byType(TextFormField), 'My best');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final best = cubit.state.preferences.sections[1];
      expect(best.kind, SimklHomeKind.anime);
      expect(best.customTitle, 'My best');
      expect(find.text('My best'), findsOneWidget);

      final again = SimklHomePreferencesCubit();
      await again.ensureLoaded();
      expect(again.state.preferences, cubit.state.preferences, reason: 'saved at once');
    });
  });
}
