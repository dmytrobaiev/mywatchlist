import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/simkl_explore_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_media_page.dart';
import 'package:mywatchlist/services/api/SimKl/scrapper/simkl_web_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_cdn.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/search/simkl_search_controller.dart';
import 'package:mywatchlist/widgets/Simkl/search/simkl_search_history.dart';
import 'package:mywatchlist/widgets/Simkl/search/simkl_search_screen.dart';
import 'package:mywatchlist/widgets/Simkl/search/simkl_search_widgets.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

/// Saved-style Simkl `/search/anime` response items (no poster URLs so zero image network calls).
List<Map<String, Object?>> _sampleSearchResponse() => [
      {
        'title': 'Frieren: Beyond Journey\'s End',
        'title_romaji': 'Sousou no Frieren',
        'year': 2023,
        'anime_type': 'tv',
        'total_episodes': 28,
        'rank': 1,
        'ratings': {
          'simkl': {'rating': 9.2, 'votes': 6535},
        },
        'ids': {'simkl_id': 1990194, 'slug': 'sousou-no-frieren', 'mal': 52991},
      },
      {
        'title': 'Suzume',
        'title_romaji': 'Suzume no Tojimari',
        'year': 2022,
        'anime_type': 'movie',
        'total_episodes': 1,
        'rank': 42,
        'ratings': {
          'simkl': {'rating': 8.4, 'votes': 4100},
        },
        'ids': {'simkl_id': 1850001, 'slug': 'suzume', 'mal': 50594},
      },
      {
        'title': 'Frieren Mini Specials',
        'year': 2024,
        'anime_type': 'ova',
        'total_episodes': 6,
        'ratings': {
          'simkl': {'rating': 7.8, 'votes': 520},
        },
        'ids': {'simkl_id': 2055002, 'slug': 'frieren-mini-specials'},
      },
      {
        'title': 'Cyberpunk: Edgerunners',
        'year': 2022,
        'anime_type': 'ona',
        'total_episodes': 10,
        'rank': 19,
        'ratings': {
          'simkl': {'rating': 8.8, 'votes': 8200},
        },
        'ids': {'simkl_id': 1590003, 'slug': 'cyberpunk-edgerunners', 'mal': 42310},
      },
    ];

class _FakeSimklBackend {
  _FakeSimklBackend(this.handler);

  final FutureOr<http.Response> Function(Uri uri) handler;
  final List<Uri> seen = [];

  SimklClient get client => SimklClient(
        publicGet: (uri, _) async {
          seen.add(uri);
          return await handler(uri);
        },
        auth: (send, {idempotent}) async => null,
        clientId: () => 'test-client',
        appVersion: () async => '1.0.0',
      );

  SimklCdn get cdn => SimklCdn(
        get: (uri, _) async => jsonResponse([]),
      );

  SimklDiscoverService discover() => SimklDiscoverService(
        client: client,
        cdn: cdn,
        signedIn: () => false,
      );

  static Future<R> _inlineRunner<Q, R>(R Function(Q input) parse, Q input) async => parse(input);

  SimklDetailService details() => SimklDetailService(
        client: client,
        web: SimklWebClient(
          get: (_, __) async => http.Response('', 404),
          sleep: (_) async {},
        ),
        runner: _inlineRunner,
      );

  static http.Response jsonResponse(Object? body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
}

class _FakeListService extends SimklListService {
  _FakeListService(this.entries) : super(owner: () => 'test');

  final List<ListEntryView> entries;

  @override
  Future<List<ListEntryView>> anime({bool force = false}) async => entries;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    forbidNetwork();
    await LanguageBloc.apply('en');
    await initializeDateFormatting();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SimklSearchHistory.instance.resetCache();
    HomeSectionCache.clear();
    await LanguageBloc.apply('en');
  });

  Future<void> pumpApp(
    WidgetTester tester,
    Widget page, {
    Locale locale = const Locale('en'),
  }) async {
    final prefs = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    addTearDown(prefs.close);
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => AccountBloc()),
          BlocProvider(create: (_) => HomePreferencesBloc()),
          BlocProvider.value(value: prefs),
        ],
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('SimklSearchHistory (unit)', () {
    test('persists under simkl_search_history_v1, deduplicates, caps, removes, and clears', () async {
      final history = SimklSearchHistory(maxEntries: 3);
      addTearDown(history.dispose);

      await history.load();
      expect(history.queries, isEmpty);

      await history.add('  Frieren  ');
      await history.add('Naruto');
      await history.add('frieren'); // case-insensitive dedupe moves to top
      expect(history.queries, ['frieren', 'Naruto']);

      await history.add('Bleach');
      await history.add('Gintama'); // exceeds cap of 3
      expect(history.queries, ['Gintama', 'Bleach', 'frieren']);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(SimklSearchHistory.storageKey), ['Gintama', 'Bleach', 'frieren']);
      expect(prefs.getStringList('search_query_history'), isNull, reason: 'isolated from MAL search history');

      // Fresh instance reads persisted history.
      final reloaded = SimklSearchHistory(maxEntries: 3);
      addTearDown(reloaded.dispose);
      await reloaded.load();
      expect(reloaded.queries, ['Gintama', 'Bleach', 'frieren']);

      await reloaded.remove('BLEACH');
      expect(reloaded.queries, ['Gintama', 'frieren']);

      await reloaded.clear();
      expect(reloaded.queries, isEmpty);
      expect(prefs.getStringList(SimklSearchHistory.storageKey), isNull);
    });
  });

  group('SimklSearchController & SimklSearchKind (unit)', () {
    test('SimklSearchKind.matches filters anime formats accurately', () {
      const tv = SimklMedia(simklId: 1, title: 'TV Show', animeType: 'tv');
      const movie = SimklMedia(simklId: 2, title: 'Movie', animeType: 'movie');
      const ova = SimklMedia(simklId: 3, title: 'OVA', animeType: 'OVA');
      const ona = SimklMedia(simklId: 4, title: 'ONA', animeType: 'ona');
      const untyped = SimklMedia(simklId: 5, title: 'Untyped');

      expect(SimklSearchKind.all.matches(untyped), isTrue);
      expect(SimklSearchKind.tv.matches(tv), isTrue);
      expect(SimklSearchKind.tv.matches(movie), isFalse);
      expect(SimklSearchKind.tv.matches(untyped), isFalse);
      expect(SimklSearchKind.movies.matches(movie), isTrue);
      expect(SimklSearchKind.ova.matches(ova), isTrue);
      expect(SimklSearchKind.ona.matches(ona), isTrue);
    });

    test('debounces rapid queries, discards stale responses, filters locally, and retries errors', () async {
      final slowFirst = Completer<http.Response>();
      var failNext = false;
      final backend = _FakeSimklBackend((uri) {
        if (failNext) return _FakeSimklBackend.jsonResponse({}, 503);
        if (uri.queryParameters['q'] == 'first') return slowFirst.future;
        return _FakeSimklBackend.jsonResponse(_sampleSearchResponse());
      });
      final history = SimklSearchHistory();
      addTearDown(history.dispose);
      final controller = SimklSearchController(
        service: backend.discover(),
        history: history,
        debounceDuration: const Duration(milliseconds: 50),
      );
      addTearDown(controller.dispose);

      // Rapid typing only fires the last query after debounce.
      controller.onQueryChanged('f');
      controller.onQueryChanged('fr');
      controller.onQueryChanged('frieren');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(backend.seen.map((u) => u.queryParameters['q']), ['frieren']);
      expect(controller.phase, SimklSearchPhase.ready);
      expect(controller.results, hasLength(4));

      // Kind filter applies locally with zero additional requests.
      controller.setKind(SimklSearchKind.movies);
      expect(controller.results.map((m) => m.title), ['Suzume']);
      expect(backend.seen, hasLength(1));

      // Hide in my list filters locally too.
      controller.resetFilters();
      controller.setListById({
        1990194: const ListEntryView(
          id: 1990194,
          category: 'anime',
          title: 'Frieren',
          status: ListEntryStatus.current,
          progress: 12,
          total: 28,
        ),
      });
      controller.setHideInMyList(true);
      expect(controller.results.any((m) => m.simklId == 1990194), isFalse);
      expect(controller.results, hasLength(3));

      // Out-of-order response from an earlier query is ignored.
      controller.resetFilters();
      final firstFuture = controller.search('first');
      await controller.submit('second');
      slowFirst.complete(_FakeSimklBackend.jsonResponse([
        {'title': 'Stale', 'ids': {'simkl_id': 999}},
      ]));
      await firstFuture;
      expect(controller.query, 'second');
      expect(controller.results.any((m) => m.title == 'Stale'), isFalse);
      expect(history.queries, ['second']);

      // Error state and retry recovery.
      failNext = true;
      await controller.submit('broken');
      expect(controller.phase, SimklSearchPhase.failed);
      failNext = false;
      await controller.retry();
      expect(controller.phase, SimklSearchPhase.ready);
      expect(controller.results, hasLength(4));
    });
  });

  group('SimklSearchScreen (widget)', () {
    testWidgets('submits query, filters by kind and list, handles empty/error states, and manages history',
        (tester) async {
      var shouldFail = false;
      final backend = _FakeSimklBackend((uri) {
        if (shouldFail) return _FakeSimklBackend.jsonResponse({}, 503);
        final q = uri.queryParameters['q'];
        if (q == 'zzz') return _FakeSimklBackend.jsonResponse([]);
        return _FakeSimklBackend.jsonResponse(_sampleSearchResponse());
      });
      final history = SimklSearchHistory();
      addTearDown(history.dispose);
      final listService = _FakeListService(const [
        ListEntryView(
          id: 1990194,
          category: 'anime',
          title: 'Frieren: Beyond Journey\'s End',
          status: ListEntryStatus.current,
          progress: 12,
          total: 28,
        ),
      ]);

      await pumpApp(
        tester,
        SimklSearchScreen(
          service: backend.discover(),
          listService: listService,
          history: history,
        ),
      );

      // Idle state without history shows empty search hint.
      expect(find.text('Search Simkl'), findsOneWidget);
      expect(find.text('Search Simkl anime by title.'), findsOneWidget);

      // Submit query via keyboard action -> immediate search + history saved.
      await tester.enterText(find.byType(SearchBar), 'frieren');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(find.text('4 results'), findsOneWidget);
      expect(find.text("Frieren: Beyond Journey's End"), findsOneWidget);
      expect(find.text('Sousou no Frieren'), findsOneWidget);
      expect(find.text('TV · 2023 · 28 eps'), findsOneWidget);
      expect(find.text('Watching · 12/28'), findsOneWidget);
      expect(find.text('Suzume'), findsOneWidget);
      expect(history.queries, ['frieren']);

      // Filter by Movies kind chip.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Movies'));
      await tester.pumpAndSettle();
      expect(find.text('1 result'), findsOneWidget);
      expect(find.text('Suzume'), findsOneWidget);
      expect(find.text("Frieren: Beyond Journey's End"), findsNothing);

      // Filter by Hide in my list + TV -> filtered empty state with Show all action.
      await tester.tap(find.widgetWithText(ChoiceChip, 'TV'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Hide in my list'));
      await tester.pumpAndSettle();
      expect(find.text('No results match the current filter.'), findsOneWidget);
      await tester.tap(find.text('Show all'));
      await tester.pumpAndSettle();
      expect(find.text('4 results'), findsOneWidget);

      // Toggle grid view and back.
      await tester.tap(find.byTooltip('Grid view'));
      await tester.pumpAndSettle();
      expect(find.byType(SimklMediaGrid), findsOneWidget);
      await tester.tap(find.byTooltip('List view'));
      await tester.pumpAndSettle();
      expect(find.byType(SimklSearchResultTile), findsWidgets);

      // Empty API result shows Sk_Search_Empty.
      await tester.enterText(find.byType(SearchBar), 'zzz');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.textContaining('No anime found'), findsOneWidget);

      // Error state shows retry button and recovers.
      shouldFail = true;
      await tester.enterText(find.byType(SearchBar), 'errorcase');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      shouldFail = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('4 results'), findsOneWidget);

      // Clearing search returns to idle and shows recent search history chips.
      await tester.tap(find.byTooltip('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Recent searches'), findsOneWidget);
      expect(find.widgetWithText(InputChip, 'frieren'), findsOneWidget);

      // Tapping a history chip re-runs the search.
      await tester.tap(find.widgetWithText(InputChip, 'frieren'));
      await tester.pumpAndSettle();
      expect(find.text('4 results'), findsOneWidget);

      // Clearing history removes all recent chips.
      await tester.tap(find.byTooltip('Clear'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Recent searches'), findsNothing);
      expect(find.text('Search Simkl anime by title.'), findsOneWidget);
    });

    testWidgets('initialQuery and initialKind search immediately on open', (tester) async {
      final backend = _FakeSimklBackend((_) => _FakeSimklBackend.jsonResponse(_sampleSearchResponse()));
      final history = SimklSearchHistory();
      addTearDown(history.dispose);

      await pumpApp(
        tester,
        SimklSearchScreen(
          initialQuery: 'frieren',
          initialKind: SimklSearchKind.movies,
          service: backend.discover(),
          history: history,
        ),
      );

      expect(backend.seen.single.queryParameters['q'], 'frieren');
      expect(find.text('Suzume'), findsOneWidget);
      expect(find.text("Frieren: Beyond Journey's End"), findsNothing);
    });

    testWidgets('tapping a result opens native SimklMediaPage and records query history', (tester) async {
      final backend = _FakeSimklBackend((uri) {
        if (uri.path == '/search/anime') {
          return _FakeSimklBackend.jsonResponse(_sampleSearchResponse());
        }
        if (uri.path == '/anime/1990194') {
          return _FakeSimklBackend.jsonResponse({
            'title': 'Frieren: Beyond Journey\'s End',
            'en_title': 'Frieren: Beyond Journey\'s End',
            'year': 2023,
            'anime_type': 'tv',
            'total_episodes': 28,
            'ids': {'simkl': 1990194, 'slug': 'sousou-no-frieren', 'mal': 52991},
          });
        }
        if (uri.path == '/anime/episodes/1990194') {
          return _FakeSimklBackend.jsonResponse([]);
        }
        return _FakeSimklBackend.jsonResponse([]);
      });
      final previousDetails = SimklDetailService.instance;
      SimklDetailService.instance = backend.details();
      addTearDown(() => SimklDetailService.instance = previousDetails);

      final history = SimklSearchHistory();
      addTearDown(history.dispose);

      await pumpApp(
        tester,
        SimklSearchScreen(
          service: backend.discover(),
          history: history,
        ),
      );

      // Type and let debounce fire (without pressing submit).
      await tester.enterText(find.byType(SearchBar), 'frieren');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();

      await tester.tap(find.text("Frieren: Beyond Journey's End"));
      await tester.pumpAndSettle();

      expect(find.byType(SimklMediaPage), findsOneWidget);
      expect(history.queries, ['frieren']);
    });

    testWidgets('speaks French with no untranslated UI strings', (tester) async {
      await LanguageBloc.apply('fr_FR');
      addTearDown(() => LanguageBloc.apply('en'));

      final backend = _FakeSimklBackend((_) => _FakeSimklBackend.jsonResponse(_sampleSearchResponse()));
      final history = SimklSearchHistory();
      addTearDown(history.dispose);
      await history.add('frieren');

      await pumpApp(
        tester,
        SimklSearchScreen(
          service: backend.discover(),
          history: history,
        ),
        locale: const Locale('fr', 'FR'),
      );

      for (final expected in [
        'Rechercher sur Simkl',
        'Rechercher un animé sur Simkl',
        'Tout',
        'TV',
        'Films',
        'Recherches récentes',
        'Effacer',
      ]) {
        expect(find.text(expected), findsOneWidget, reason: expected);
      }

      await tester.tap(find.widgetWithText(InputChip, 'frieren'));
      await tester.pumpAndSettle();
      expect(find.text('4 résultats'), findsOneWidget);
    });
  });

  group('SimklExplorePage shared inline search (widget)', () {
    testWidgets('inline search shares kind filters, records history, and opens SimklMediaPage', (tester) async {
      final backend = _FakeSimklBackend((uri) {
        if (uri.path == '/search/anime') {
          return _FakeSimklBackend.jsonResponse(_sampleSearchResponse());
        }
        if (uri.path == '/anime/1850001') {
          return _FakeSimklBackend.jsonResponse({
            'title': 'Suzume',
            'year': 2022,
            'anime_type': 'movie',
            'ids': {'simkl': 1850001, 'slug': 'suzume'},
          });
        }
        if (uri.path == '/anime/episodes/1850001') {
          return _FakeSimklBackend.jsonResponse([]);
        }
        return _FakeSimklBackend.jsonResponse([
          {'title': 'Trending Feed Title', 'ids': {'simkl_id': 1}},
        ]);
      });
      final previousDetails = SimklDetailService.instance;
      SimklDetailService.instance = backend.details();
      addTearDown(() => SimklDetailService.instance = previousDetails);

      final history = SimklSearchHistory();
      addTearDown(history.dispose);

      await pumpApp(
        tester,
        SimklExplorePage(service: backend.discover(), history: history),
      );

      await tester.enterText(find.byType(SearchBar), 'suzume');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();

      // Shared kind filter bar appears during inline search.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Movies'));
      await tester.pumpAndSettle();
      expect(find.text('Suzume'), findsOneWidget);
      expect(find.text("Frieren: Beyond Journey's End"), findsNothing);

      await tester.tap(find.text('Suzume'));
      await tester.pumpAndSettle();
      expect(find.byType(SimklMediaPage), findsOneWidget);
      expect(history.queries, ['suzume']);
    });
  });
}
