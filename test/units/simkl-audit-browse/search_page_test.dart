import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_filters.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_history.dart';
import 'package:mywatchlist/pages/Simkl/simkl_search_all_page.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../simkl-cdn-feeds/fakes.dart';

List<Map<String, Object?>> _hits(String name, int count, {String status = 'ended', int from = 1}) => [
      for (var i = from; i < from + count; i++)
        {
          'title': '$name $i',
          'year': 2001,
          'status': status,
          'ids': {'simkl_id': name.length * 1000 + i},
        },
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Answers of `GET /search/anime` by "query:page"; a completer holds the answer back.
  late Map<String, Object> answers;
  late List<String> asked;
  late SimklDiscoverService service;

  setUpAll(() async {
    await LanguageBloc.apply('en');
    await initializeDateFormatting();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    HomeSectionCache.clear();
    SimklCatalogue.instance.reset(SimklKind.anime);
    answers = {};
    asked = [];
    final cdn = FakeCdn((path) => jsonResponse(trendingFile('Trend', count: 2)));
    service = SimklDiscoverService(
      client: SimklClient(
        auth: (send, {idempotent}) async => null,
        publicGet: (uri, headers) async {
          if (!uri.path.startsWith('/search/')) return jsonResponse([]);
          final key = '${uri.queryParameters['q']}:${uri.queryParameters['page']}';
          asked.add(key);
          final a = answers[key];
          final body = a is Completer<Object> ? await a.future : a ?? const [];
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        },
        clientId: () => 'cid',
        appVersion: () async => '1.0.0',
      ),
      cdn: cdn.cdn,
      signedIn: () => false,
    );
    SimklDiscoverService.instance = service;
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    final prefs = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    addTearDown(prefs.close);
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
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
        home: page,
      ),
    ));
    await tester.pumpAndSettle();
  }

  final field = find.byKey(const ValueKey('simkl-search-field'));

  Future<void> submit(WidgetTester tester, String text) async {
    await tester.enterText(field, text);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
  }

  Widget animeSearch({SimklSearchFilters filters = const SimklSearchFilters(kind: SimklKind.anime)}) =>
      SimklSearchAllPage(service: service, history: SimklSearchHistory(), filters: filters);

  testWidgets('a search that answers late never writes into the current one', (tester) async {
    final naruto = Completer<Object>();
    final bleach = Completer<Object>();
    answers['naruto:1'] = naruto;
    answers['bleach:1'] = bleach;
    await pump(tester, animeSearch());

    await submit(tester, 'naruto');
    await submit(tester, 'bleach');
    bleach.complete(_hits('Bleach', 2));
    await tester.pump();
    naruto.complete(_hits('Naruto', 2));
    await tester.pumpAndSettle();

    expect(find.text('Bleach 1'), findsOneWidget);
    expect(find.text('Naruto 1'), findsNothing);
    // A later rebuild (the layout switch) still shows the current search only.
    await tester.tap(find.byKey(const ValueKey('simkl-search-layout')));
    await tester.pumpAndSettle();
    expect(find.text('Naruto 1'), findsNothing);
    expect(find.text('Bleach 1'), findsOneWidget);
  });

  testWidgets('a new search during a "Load more" shows its own "Load more"', (tester) async {
    final page2 = Completer<Object>();
    answers['one:1'] = _hits('One', SimklDiscoverService.searchPageSize);
    answers['one:2'] = page2;
    answers['two:1'] = _hits('Two', SimklDiscoverService.searchPageSize);
    await pump(tester, animeSearch());

    await submit(tester, 'one');
    await tester.pumpAndSettle();
    final more = find.text(S.current.Srch_Load_More);
    await tester.scrollUntilVisible(more, 600, scrollable: find.byType(Scrollable).last);
    await tester.tap(more);
    await tester.pump();

    await submit(tester, 'two');
    page2.complete(_hits('One', 3, from: 60));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(more, 600, scrollable: find.byType(Scrollable).last);
    expect(more, findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('the next pages are read when the filters leave page 1 empty', (tester) async {
    answers['x:1'] = _hits('Ended', SimklDiscoverService.searchPageSize);
    answers['x:2'] = _hits('Airing', 1, status: 'airing');
    await pump(
      tester,
      animeSearch(filters: const SimklSearchFilters(kind: SimklKind.anime, status: SimklSearchStatus.airing)),
    );

    await submit(tester, 'x');
    await tester.pumpAndSettle();
    expect(asked, ['x:1', 'x:2']);
    expect(find.text('Airing 1'), findsOneWidget);
    expect(find.text('No results found'), findsNothing);
  });

  testWidgets('the empty page look-ahead is bounded', (tester) async {
    for (var p = 1; p <= 5; p++) {
      answers['y:$p'] = _hits('Ended', SimklDiscoverService.searchPageSize);
    }
    await pump(
      tester,
      animeSearch(filters: const SimklSearchFilters(kind: SimklKind.anime, status: SimklSearchStatus.airing)),
    );
    await submit(tester, 'y');
    await tester.pumpAndSettle();
    expect(asked, ['y:1', 'y:2', 'y:3']);
    expect(find.text('No results found'), findsOneWidget);
  });
}
