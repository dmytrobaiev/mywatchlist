import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/simkl_feed_browse_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_tmdb_feed_page.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_title_language.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_feeds.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../simkl-cdn-feeds/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// API answers held back, by "path:page".
  late Map<String, Completer<Object?>> gates;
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
    gates = {};
    asked = [];
    service = SimklDiscoverService(
      client: SimklClient(
        auth: (send, {idempotent}) async => null,
        publicGet: (uri, headers) async {
          final key = '${uri.path}:${uri.queryParameters['page']}';
          asked.add(key);
          final gate = gates[key];
          if (gate != null) await gate.future;
          final genre = uri.path.startsWith('/anime/genres/') ? uri.path.split('/')[3] : 'x';
          final page = uri.queryParameters['page'] ?? '1';
          final count = page == '1' ? 60 : 2;
          return http.Response.bytes(
            utf8.encode(jsonEncode([
              for (var i = 1; i <= count; i++)
                {
                  'title': 'Genre $genre p$page #$i',
                  'ids': {'simkl_id': genre.length * 10000 + int.parse(page) * 100 + i},
                },
            ])),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        },
        clientId: () => 'cid',
        appVersion: () async => '1.0.0',
      ),
      cdn: FakeCdn((path) => jsonResponse(trendingFile('Trend', count: 2))).cdn,
      signedIn: () => false,
    );
    SimklDiscoverService.instance = service;
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    final prefs = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    addTearDown(prefs.close);
    tester.view.physicalSize = const Size(1500, 2400);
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
    await tester.pump();
    await tester.pump();
  }

  testWidgets('B6: a list picked while another loads its next page loads its own', (tester) async {
    final allPage2 = Completer<Object?>();
    const allPath = '/anime/genres/all/all/all/all/popular-this-month';
    gates['$allPath:2'] = allPage2;
    await pump(tester, SimklFeedBrowsePage(initial: const SimklFeedQuery(SimklFeed.genres, kind: SimklKind.anime), service: service));
    await tester.pump();
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.byType(CircularProgressIndicator), 800, scrollable: scrollable);
    await tester.pump();
    await tester.pump();
    expect(asked, contains('$allPath:2'));

    await tester.scrollUntilVisible(find.text('All genres'), -800, scrollable: scrollable);
    await tester.tap(find.text('All genres'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Isekai'));
    await tester.pump();
    await tester.pump();
    // Its end is on screen: its next page goes out at once, the old one still pending.
    expect(asked, contains('/anime/genres/isekai/all/all/all/popular-this-month:2'),
        reason: 'the new list does not wait for the old one');
    allPage2.complete(null);
    await tester.pump();
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Genre isekai p2 #1'), 800, scrollable: scrollable);
    expect(find.text('Genre isekai p2 #1'), findsOneWidget);
  });

  testWidgets('B7: an older load that fails leaves the list on screen alone', (tester) async {
    final premieres = Completer<Object?>();
    gates['/anime/premieres/new:null'] = premieres;
    HomeSectionCache.put(SimklFeed.trending.cacheKeyOf(SimklKind.anime), const [
      SimklMedia(simklId: 1, title: 'Kept title'),
    ]);
    await pump(tester, SimklFeedBrowsePage(initial: const SimklFeedQuery(SimklFeed.premieres, kind: SimklKind.anime), service: service));
    expect(asked.where((a) => a.startsWith('/anime/premieres/')), isNotEmpty);
    await tester.tap(find.text(SimklFeed.trending.exploreTitleOf(SimklKind.anime)));
    await tester.pump();
    expect(find.text('Kept title'), findsOneWidget);

    premieres.completeError(const SocketException('offline'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Kept title'), findsOneWidget);
    expect(find.text(S.current.Hw_Section_Failed), findsNothing);
  });

  group('cache keys', () {
    tearDown(() => SimklTitlePreference.language = SimklTitleLanguage.english);

    test('B4: the CDN lists carry the title language, the API lists do not', () {
      final english = SimklFeed.trending.cacheKeyOf(SimklKind.anime);
      final best = SimklFeed.best.cacheKeyOf(SimklKind.anime);
      SimklTitlePreference.language = SimklTitleLanguage.romaji;
      expect(SimklFeed.trending.cacheKeyOf(SimklKind.anime), isNot(english));
      expect(SimklFeed.airing.cacheKeyOf(SimklKind.anime), contains('romaji'));
      expect(SimklFeed.best.cacheKeyOf(SimklKind.anime), best);
      expect(const SimklFeedQuery(SimklFeed.trending, kind: SimklKind.anime).cacheKey,
          SimklFeed.trending.cacheKeyOf(SimklKind.anime));
    });

    test('B14: today\'s schedule is another answer past midnight', () {
      expect(simklDayKey('k', DateTime(2027, 1, 1, 23, 59)), isNot(simklDayKey('k', DateTime(2027, 1, 2, 0, 1))));
      expect(simklDayKey('k', DateTime(2027, 1, 1, 1)), simklDayKey('k', DateTime(2027, 1, 1, 23)));
      expect(SimklFeed.airing.cacheKeyOf(SimklKind.tv), simklDayKey('simkl_feed_tv_airing'));
    });
  });

  testWidgets('B13: a load for an older key never replaces the data of the new one', (tester) async {
    final old = Completer<String>();
    HomeSectionCache.put('b', 'B data');
    Widget async(String key) => Directionality(
          textDirection: TextDirection.ltr,
          child: HomeAsync<String>(
            cacheKey: key,
            maxAge: const Duration(minutes: 5),
            load: () => key == 'a' ? old.future : Future.value('fresh $key'),
            loading: const Text('loading'),
            builder: (context, data) => Text(data),
          ),
        );
    await tester.pumpWidget(async('a'));
    expect(find.text('loading'), findsOneWidget);
    await tester.pumpWidget(async('b'));
    expect(find.text('B data'), findsOneWidget);
    old.complete('A data');
    await tester.pump();
    await tester.pump();
    expect(find.text('B data'), findsOneWidget);
    expect(find.text('A data'), findsNothing);
    expect(HomeSectionCache.fresh<String>('a', const Duration(minutes: 5)), 'A data', reason: 'kept for its own key');
  });

  testWidgets('B15: a failed TMDB page is asked again by the retry button, not by each scroll', (tester) async {
    final calls = <int>[];
    final client = SimklTmdbClient(
      language: () => 'en',
      fetch: (uri) async {
        final page = int.parse(uri.queryParameters['page'] ?? '1');
        calls.add(page);
        if (page > 1) return http.Response('{}', 503);
        return jsonResponse({
          'page': 1,
          'total_pages': 3,
          'total_results': 600,
          'results': [
            for (var i = 1; i <= 200; i++) {'id': i, 'media_type': 'movie', 'title': 'Movie $i'},
          ],
        });
      },
    );
    await pump(tester, SimklTmdbFeedPage(feed: SimklTmdbFeed.popularMovie, client: client));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -30000));
    await tester.pumpAndSettle();
    // Back and forth near the end: every tick is within reach of it.
    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 200));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
      await tester.pumpAndSettle();
    }
    expect(calls.where((p) => p == 2), hasLength(1));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -30000));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.current.Hw_Retry));
    await tester.pumpAndSettle();
    expect(calls.where((p) => p == 2), hasLength(2));
  });

  testWidgets('B16: "View all" can be pulled to refresh while it failed', (tester) async {
    var down = true;
    final api = SimklDiscoverService(
      client: SimklClient(
        auth: (send, {idempotent}) async => null,
        publicGet: (uri, headers) async {
          if (down) throw const SocketException('offline');
          return jsonResponse([
            {'title': 'Best one', 'ids': {'simkl_id': 3}},
          ]);
        },
        clientId: () => 'cid',
        appVersion: () async => '1.0.0',
      ),
      cdn: FakeCdn((path) => jsonResponse(trendingFile('Trend', count: 2))).cdn,
      signedIn: () => false,
    );
    await pump(tester, SimklFeedPage(feed: SimklFeed.best, kind: SimklKind.anime, service: api));
    await tester.pumpAndSettle();
    expect(find.text(S.current.Hw_Section_Failed), findsOneWidget);
    down = false;
    await tester.fling(find.text(S.current.Hw_Section_Failed), const Offset(0, 1200), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Best one'), findsOneWidget);
  });
}
