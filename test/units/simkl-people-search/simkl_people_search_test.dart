import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_history.dart';
import 'package:mywatchlist/pages/Simkl/simkl_search_all_page.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/person/simkl_tmdb_person_card.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../simkl-cdn-feeds/fakes.dart';

/// A TMDB person entry without a picture (no image request in a widget test).
Map<String, Object?> person(int id, String name) => {
      'id': id,
      'name': name,
      'known_for_department': 'Acting',
      'known_for': [
        {'id': id * 10, 'media_type': 'movie', 'title': 'Film of $name'},
      ],
    };

Map<String, Object?> pageOf(List<Map<String, Object?>> people, {int page = 1, int totalPages = 1}) =>
    {'page': page, 'total_pages': totalPages, 'total_results': people.length * totalPages, 'results': people};

/// Fake metadata API: answers by path and query, records every request.
class FakeTmdb {
  FakeTmdb(this.answer);

  /// Null: the API fails (404).
  Object? Function(Uri uri) answer;
  final List<Uri> calls = [];

  late final SimklTmdbClient client = SimklTmdbClient(
    language: () => 'en',
    fetch: (uri) async {
      calls.add(uri);
      final body = answer(uri);
      if (body == null) return http.Response('{"error":"not found"}', 404);
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    },
  );

  List<Uri> get searches => [
        for (final c in calls)
          if (c.path == '/tmdb/search/person') c
      ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeApi api;
  late FakeTmdb tmdb;

  setUpAll(() async {
    await LanguageBloc.apply('en');
    await initializeDateFormatting();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    HomeSectionCache.clear();
    SimklCatalogue.instance.reset(SimklKind.anime);
    final cdn = FakeCdn((path) => jsonResponse(trendingFile('Trend', count: 2)));
    api = FakeApi((url) {
      if (url.path.startsWith('/search/')) {
        final kind = url.path.split('/').last;
        return jsonResponse([
          {
            'title': 'Matrix $kind',
            'year': 1999,
            'status': 'ended',
            'ids': {'simkl_id': kind.length}
          },
        ]);
      }
      return jsonResponse([]);
    });
    SimklDiscoverService.instance = SimklDiscoverService(client: api.client, cdn: cdn.cdn, signedIn: () => false);
    tmdb = FakeTmdb((uri) {
      if (uri.path == '/tmdb/list/trending_person_week') {
        return pageOf([person(1, 'Trendy Star')]);
      }
      if (uri.path == '/tmdb/search/person') {
        final q = uri.queryParameters['q'];
        if (q == 'nobody') return pageOf([]);
        if (q == 'broken') return null;
        final page = int.parse(uri.queryParameters['page'] ?? '1');
        return pageOf(
          [for (var i = 0; i < 20; i++) person(page * 100 + i, '$q $page-$i')],
          page: page,
          totalPages: 2,
        );
      }
      return null;
    });
    SimklTmdbClient.instance = tmdb.client;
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
  final peoplePill = find.byKey(const ValueKey('simkl-search-pill-people'));

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(field, text);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
  }

  testWidgets('People searches TMDB people, hides the title filters and saves the query', (tester) async {
    final history = SimklSearchHistory();
    await pump(tester, SimklSearchAllPage(history: history, tmdb: tmdb.client));
    expect(find.byKey(const ValueKey('simkl-search-filters')), findsOneWidget);

    await tester.tap(peoplePill);
    await tester.pumpAndSettle();
    expect(find.text('Search people'), findsOneWidget, reason: 'the hint of the field');
    expect(find.byKey(const ValueKey('simkl-search-filters')), findsNothing);
    expect(find.text('Browse by year'), findsNothing, reason: 'title rows are hidden over people');

    await search(tester, 'keanu');
    expect(tmdb.searches.last.queryParameters, containsPair('q', 'keanu'));
    expect(find.byType(SimklTmdbPersonTile), findsWidgets);
    expect(find.text('keanu 1-0'), findsOneWidget);
    expect(find.text('Acting'), findsWidgets);
    expect(api.seen.where((s) => s.url.path.startsWith('/search/')), isEmpty, reason: 'no Simkl title search');
    expect(history.queries.value, ['keanu']);
  });

  testWidgets('scrolling near the end loads the next page of people', (tester) async {
    await pump(tester, SimklSearchAllPage(history: SimklSearchHistory(), tmdb: tmdb.client));
    await tester.tap(peoplePill);
    await tester.pumpAndSettle();
    await search(tester, 'anna');
    expect(tmdb.searches.map((u) => u.queryParameters['page']), ['1']);

    await tester.scrollUntilVisible(find.text('anna 2-19'), 400, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(tmdb.searches.map((u) => u.queryParameters['page']), ['1', '2']);
    expect(find.text('anna 2-19'), findsOneWidget);
  });

  testWidgets('empty and failed people searches', (tester) async {
    await pump(tester, SimklSearchAllPage(history: SimklSearchHistory(), tmdb: tmdb.client));
    await tester.tap(peoplePill);
    await tester.pumpAndSettle();

    await search(tester, 'nobody');
    expect(find.text('No results found'), findsOneWidget);

    await search(tester, 'broken');
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('switching from People to a catalogue runs the title search again', (tester) async {
    await pump(tester, SimklSearchAllPage(history: SimklSearchHistory(), tmdb: tmdb.client));
    await tester.tap(peoplePill);
    await tester.pumpAndSettle();
    await search(tester, 'matrix');
    expect(find.byType(SimklTmdbPersonTile), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('simkl-search-pill-movie')));
    await tester.pumpAndSettle();
    expect(find.byType(SimklTmdbPersonTile), findsNothing);
    expect(find.text('Matrix movie'), findsOneWidget);
    expect(find.byKey(const ValueKey('simkl-search-filters')), findsOneWidget);

    await tester.tap(peoplePill);
    await tester.pumpAndSettle();
    expect(find.text('matrix 1-0'), findsOneWidget);
    expect(find.text('Matrix movie'), findsNothing);

    await tester.tap(peoplePill);
    await tester.pumpAndSettle();
    expect(find.byType(SimklTmdbPersonTile), findsNothing, reason: 'a second tap searches every catalogue');
  });

  testWidgets('the grid layout shows people as cards', (tester) async {
    await pump(tester, SimklSearchAllPage(history: SimklSearchHistory(), tmdb: tmdb.client));
    await tester.tap(find.byKey(const ValueKey('simkl-search-layout')));
    await tester.tap(peoplePill);
    await tester.pumpAndSettle();
    await search(tester, 'keanu');
    expect(find.byType(SimklTmdbPersonCard), findsWidgets);
    expect(find.byType(SimklTmdbPersonTile), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('typing over People suggests people after the debounce', (tester) async {
    await pump(tester, SimklSearchAllPage(history: SimklSearchHistory(), tmdb: tmdb.client));
    await tester.tap(peoplePill);
    await tester.pumpAndSettle();
    await tester.enterText(field, 'zoe');
    await tester.pump(const Duration(milliseconds: 100));
    expect(tmdb.searches, isEmpty);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(tmdb.searches.single.queryParameters['q'], 'zoe');
    expect(find.byType(SimklTmdbPersonTile), findsNWidgets(6));
  });

  testWidgets('the search home shows the trending people over all catalogues and people only', (tester) async {
    await pump(tester, SimklSearchAllPage(history: SimklSearchHistory(), tmdb: tmdb.client));
    expect(find.text('Trending people'), findsOneWidget);
    expect(find.text('Trendy Star'), findsOneWidget);
    expect(tmdb.calls.single.path, '/tmdb/list/trending_person_week');

    await tester.tap(find.byKey(const ValueKey('simkl-search-pill-tv')));
    await tester.pumpAndSettle();
    expect(find.text('Trending people'), findsNothing);

    await tester.tap(peoplePill);
    await tester.pumpAndSettle();
    expect(find.text('Trending people'), findsOneWidget);
  });

  testWidgets('no trending row when the metadata API does not answer', (tester) async {
    tmdb.answer = (_) => null;
    await pump(tester, SimklSearchAllPage(history: SimklSearchHistory(), tmdb: tmdb.client));
    expect(find.text('Trending people'), findsNothing);
    expect(find.text('Browse by year'), findsOneWidget);
  });
}
