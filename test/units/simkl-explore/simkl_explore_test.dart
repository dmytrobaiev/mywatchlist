import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_filters.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_history.dart';
import 'package:mywatchlist/pages/Simkl/simkl_explore_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_feed_browse_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_search_all_page.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/explore/simkl_explore_sections.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../simkl-cdn-feeds/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeApi api;
  late FakeCdn cdn;

  setUpAll(() async {
    await LanguageBloc.apply('en');
    await initializeDateFormatting();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    HomeSectionCache.clear();
    SimklCatalogue.instance.reset(SimklKind.anime);
    cdn = FakeCdn((path) => jsonResponse(trendingFile('Trend ${path.split('/').last.split('_').first}', count: 2)));
    api = FakeApi((url) {
      final path = url.path;
      if (path.startsWith('/search/')) {
        final kind = path.split('/').last;
        if (kind == 'anime') return jsonResponse([]);
        return jsonResponse([
          {'title': 'Dune $kind', 'year': 2021, 'status': 'ended', 'ids': {'simkl_id': kind == 'tv' ? 1 : 2}},
          {'title': 'Old $kind', 'year': 1984, 'status': 'ended', 'ids': {'simkl_id': kind == 'tv' ? 3 : 4}},
        ]);
      }
      return jsonResponse([
        {'title': 'Item ${path.split('/')[1]} ${path.split('/')[2]}', 'ids': {'simkl_id': 9}},
      ]);
    });
    SimklDiscoverService.instance = SimklDiscoverService(client: api.client, cdn: cdn.cdn, signedIn: () => false);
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

  group('explore', () {
    test('sections follow the MAL layout over what each catalogue has', () {
      expect(simklExploreSections(SimklKind.anime), [
        SimklExploreSection.random,
        SimklExploreSection.trending,
        SimklExploreSection.best,
        SimklExploreSection.premieres,
        SimklExploreSection.soon,
        SimklExploreSection.airing,
        SimklExploreSection.genres,
        SimklExploreSection.formats,
      ]);
      expect(simklExploreSections(SimklKind.tv), isNot(contains(SimklExploreSection.formats)));
      expect(simklExploreSections(SimklKind.movie), [
        SimklExploreSection.random,
        SimklExploreSection.trending,
        SimklExploreSection.best,
        SimklExploreSection.airing,
        SimklExploreSection.genres,
      ]);
      expect(SimklRandomSource.of(SimklKind.movie), [SimklRandomSource.anywhere, SimklRandomSource.planned]);
    });

    testWidgets('the tab shows the sections in order and a header opens the whole list', (tester) async {
      await pump(tester, const SimklExplorePage());
      double y(String text) => tester.getTopLeft(find.text(text).first).dy;
      expect(find.text('Random'), findsOneWidget);
      expect(y('Trending'), lessThan(y('Best anime')));
      expect(y('Best anime'), lessThan(y('New premieres')));
      expect(find.text('Trend today 1'), findsOneWidget);

      await tester.tap(find.text('This week'));
      await tester.pumpAndSettle();
      expect(find.text('Trend week 1'), findsOneWidget);

      await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('simkl-explore-header-trending')),
        matching: find.byIcon(Icons.arrow_forward_outlined),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(SimklFeedBrowsePage), findsOneWidget);
      expect(find.text('Trend week 2'), findsOneWidget, reason: 'opens on the period picked in the section');
    });

    testWidgets('movies have no premieres and their best list is the top ranked browse', (tester) async {
      SimklCatalogue.instance.reset(SimklKind.movie);
      await pump(tester, const SimklExplorePage());
      expect(find.text('New premieres'), findsNothing);
      expect(find.text('Best movies'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Item movies genres'), 300, scrollable: find.byType(Scrollable).first);
      expect(api.seen.map((s) => s.url.path), contains('/movies/genres/all/all-types/all-countries/all-years/rank'));
    });
  });

  group('search', () {
    testWidgets('searches every catalogue by default, one tab per catalogue with results', (tester) async {
      final history = SimklSearchHistory();
      await pump(tester, SimklSearchAllPage(history: history, initialQuery: 'dune'));
      expect(api.seen.map((s) => s.url.path).toSet(), {'/search/tv', '/search/anime', '/search/movie'});
      expect(find.widgetWithText(Tab, 'Movies'), findsOneWidget);
      expect(find.widgetWithText(Tab, 'TV shows'), findsOneWidget);
      expect(find.widgetWithText(Tab, 'Anime'), findsNothing, reason: 'no anime matches');
      expect(find.text('Dune movie'), findsOneWidget);
      expect(history.queries.value, ['dune']);
    });

    testWidgets('a catalogue pill narrows the search', (tester) async {
      await pump(tester, SimklSearchAllPage(history: SimklSearchHistory()));
      await tester.tap(find.byKey(const ValueKey('simkl-search-pill-tv')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('simkl-search-field')), 'dune');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(api.seen.where((s) => s.url.queryParameters['limit'] == '50').map((s) => s.url.path), ['/search/tv']);
      expect(find.byType(TabBar), findsNothing);
      expect(find.text('Dune tv'), findsOneWidget);
    });

    testWidgets('filters a text search on the fields Simkl answers with', (tester) async {
      await pump(tester, SimklSearchAllPage(
        history: SimklSearchHistory(),
        initialQuery: 'dune',
        filters: const SimklSearchFilters(kind: SimklKind.movie, year: '1980s'),
      ));
      expect(find.text('Old movie'), findsOneWidget);
      expect(find.text('Dune movie'), findsNothing);
    });

    test('without a text the filters browse the genre API', () async {
      const filters = SimklSearchFilters(
        kind: SimklKind.tv,
        genre: 'drama',
        year: '2019',
        network: 'netflix',
        sort: SimklGenreSort.rank,
      );
      await filters.load(SimklDiscoverService.instance, query: '', kind: SimklKind.tv);
      expect(api.seen.single.url.path, '/tv/genres/drama/all-types/all-countries/netflix/2019/rank');
      expect(filters.activeCount(searching: false), 4);
      expect(filters.activeCount(searching: true), 1, reason: 'only the year applies to a text search');
      expect(filters.forKind(SimklKind.movie).network, 'all');
    });

    test('year options match years and decades', () {
      expect(SimklSearchFilters.yearMatches('2010s', 2015), isTrue);
      expect(SimklSearchFilters.yearMatches('2010s', 2020), isFalse);
      expect(SimklSearchFilters.yearMatches('this-year', 2026, now: DateTime(2026)), isTrue);
      expect(simklYearOptions(DateTime(2026)).take(3), ['all', 'this-year', '2025']);
      expect(simklYearOptions(DateTime(2026)), containsAll(['2020s', '1960s']));
    });

    test('the history is saved under Simkl keys and read back', () async {
      final first = SimklSearchHistory();
      await first.addQuery('dune');
      await first.addQuery('frieren');
      await first.addQuery('Dune');
      await first.addRecent(const SimklMedia(simklId: 7, kind: SimklKind.movie, title: 'Dune', year: 2021));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(SimklSearchHistory.queriesKey), ['Dune', 'frieren']);
      expect(prefs.getKeys().where((k) => k.startsWith('simkl_search_')).toSet(),
          {SimklSearchHistory.queriesKey, SimklSearchHistory.recentKey});

      final again = SimklSearchHistory();
      await again.load();
      expect(again.queries.value, ['Dune', 'frieren']);
      expect(again.recent.value.single.kind, SimklKind.movie);
      expect(again.recent.value.single.year, 2021);
      await again.removeRecent(7);
      expect(again.recent.value, isEmpty);
    });

    testWidgets('before typing: recent searches and recently opened titles', (tester) async {
      final history = SimklSearchHistory();
      await history.addQuery('frieren');
      await history.addRecent(const SimklMedia(simklId: 5, kind: SimklKind.tv, title: 'Arcane'));
      await pump(tester, SimklSearchAllPage(history: history));
      expect(find.text('Recent searches'), findsOneWidget);
      expect(find.text('frieren'), findsOneWidget);
      expect(find.text('Recently opened titles'), findsOneWidget);
      expect(find.text('Arcane'), findsOneWidget);
      expect(find.text('Browse by year'), findsOneWidget);
      expect(api.seen, isEmpty, reason: 'nothing is asked before a search');
    });
  });

  test('the Simkl search and explore never import MyAnimeList code', () {
    final files = [
      'lib/pages/Simkl/simkl_explore_page.dart',
      'lib/pages/Simkl/simkl_feed_browse_page.dart',
      'lib/pages/Simkl/simkl_search_all_page.dart',
      'lib/widgets/Simkl/explore/simkl_explore_sections.dart',
      ...Directory('lib/pages/Simkl/search').listSync().whereType<File>().map((f) => f.path),
    ];
    for (final path in files) {
      final imports = File(path).readAsLinesSync().where((l) => l.startsWith('import '));
      for (final line in imports) {
        expect(line, isNot(matches(RegExp(r'/MAL/|Jikan|/Anilist/|tenrai|screens/search/|screens/explore/explore_sections|random_picker|explore_data|mal_'))),
            reason: '$path: $line');
      }
    }
  });
}
