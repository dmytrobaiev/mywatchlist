import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/simkl_home_settings_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_tmdb_feed_page.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/user/Simkl/simkl_home_preferences.dart';
import 'package:mywatchlist/user/Simkl/simkl_home_preferences_cubit.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/widgets/Simkl/home/simkl_home_card.dart';
import 'package:mywatchlist/widgets/Simkl/home/simkl_home_sections.dart';
import 'package:mywatchlist/widgets/Simkl/home/simkl_home_tmdb.dart';
import 'package:mywatchlist/widgets/Simkl/person/simkl_tmdb_person_card.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart' show HomeSectionCache;
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Object? body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, Object?> _page(int page, int totalPages, List<Map<String, Object?>> results) =>
    {'page': page, 'total_pages': totalPages, 'total_results': totalPages * 20, 'results': results};

Map<String, Object?> _movie(int id) => {'id': id, 'title': 'Movie $id', 'vote_average': 7.5, 'vote_count': 10};

Map<String, Object?> _person(int id) => {
      'id': id,
      'name': 'Person $id',
      'known_for_department': 'Acting',
      'known_for': [
        {'id': 1, 'media_type': 'movie', 'title': 'Known $id'},
      ],
    };

/// Fake metadata API answering `/tmdb/list/{feed}` pages; records every request.
class _FakeMeta {
  final Map<String, Map<int, Object?>> lists;
  final List<Uri> calls = [];
  bool down = false;

  _FakeMeta(this.lists);

  SimklTmdbClient client() => SimklTmdbClient(
        language: () => 'en',
        fetch: (uri) async {
          calls.add(uri);
          if (down) return http.Response('{}', 503);
          final feed = uri.pathSegments.last;
          final page = int.parse(uri.queryParameters['page'] ?? '1');
          final answer = lists[feed]?[page];
          return answer == null ? http.Response('{}', 404) : _json(answer);
        },
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => LanguageBloc.apply('en'));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    HomeSectionCache.clear();
    SimklHomePreferencesCubit.resetInstance();
  });

  group('preferences', () {
    test('a TMDB section round-trips its list', () {
      final prefs = SimklHomePreferences(sections: const [
        SimklHomeSection.tmdb(SimklTmdbFeed.topRatedTv, itemCount: 20, customTitle: 'Best TV'),
        SimklHomeSection(type: SimklHomeSectionType.best, kind: SimklHomeKind.anime),
      ]);
      final json = jsonDecode(jsonEncode(prefs.toJson()));
      expect((json['sections'] as List).first['tmdbFeed'], 'top_rated_tv');
      expect((json['sections'] as List)[1].containsKey('tmdbFeed'), isFalse);
      final back = SimklHomePreferences.fromJson(json);
      expect(back, prefs);
      expect(back.sections.first.feed, SimklTmdbFeed.topRatedTv);
      expect(back.sections.first.displayTitle, 'Best TV');
    });

    test('an old layout without TMDB lists still loads, in its own order', () {
      final old = {
        'sections': [
          {'type': 'best', 'kind': 'tv', 'enabled': true, 'itemCount': 15},
          {'type': 'airing', 'kind': 'all', 'enabled': false, 'itemCount': 10},
        ],
        'tileSize': 'm',
      };
      final prefs = SimklHomePreferences.fromJson(old);
      expect(prefs.sections.map((s) => s.type), [
        SimklHomeSectionType.best,
        SimklHomeSectionType.airing,
        SimklHomeSectionType.week,
        SimklHomeSectionType.tmdb,
        SimklHomeSectionType.tmdb,
      ]);
      // A layout saved before the TMDB lists gets their default sections once, at the end, and
      // "Airing this week" after "Airing today".
      expect(prefs.sections.skip(3).map((s) => s.tmdbFeed), [SimklTmdbFeed.trendingPersonWeek, SimklTmdbFeed.popularMovie]);
      expect(prefs.sections[1].enabled, isFalse);
    });

    test('a layout of version 2 gets "Airing this week" once, after "Airing today"', () {
      final prefs = SimklHomePreferences.fromJson({
        'layout': 2,
        'sections': [
          {'type': 'trending', 'kind': 'tv'},
          {'type': 'airing', 'kind': 'all'},
          {'type': 'tmdb', 'kind': 'all', 'tmdbFeed': 'popular_movie'},
        ],
      });
      expect(prefs.sections.map((s) => s.type), [
        SimklHomeSectionType.trending,
        SimklHomeSectionType.airing,
        SimklHomeSectionType.week,
        SimklHomeSectionType.tmdb,
      ]);
      final again = SimklHomePreferences.fromJson(prefs.copyWith(sections: prefs.sections.take(2).toList()).toJson());
      expect(again.sections.map((s) => s.type), [SimklHomeSectionType.trending, SimklHomeSectionType.airing]);
    });

    test('a layout saved with the TMDB lists keeps their removal', () {
      final saved = SimklHomePreferences(sections: const [
        SimklHomeSection(type: SimklHomeSectionType.best, kind: SimklHomeKind.tv),
      ]).toJson();
      final prefs = SimklHomePreferences.fromJson(saved);
      expect(prefs.sections.map((s) => s.type), [SimklHomeSectionType.best]);
    });

    test('a TMDB section with an unknown or missing list is skipped', () {
      final prefs = SimklHomePreferences.fromJson({
        'sections': [
          {'type': 'tmdb', 'kind': 'all', 'tmdbFeed': 'gone_list'},
          {'type': 'tmdb', 'kind': 'all'},
          {'type': 'tmdb', 'kind': 'movie', 'tmdbFeed': 'popular_person'},
        ],
        'layout': SimklHomePreferences.layoutVersion,
      });
      expect(prefs.sections, const [SimklHomeSection.tmdb(SimklTmdbFeed.popularPerson)]);
    });

    test('defaults end with trending people and popular movies, switched on', () {
      final sections = SimklHomePreferences().sections;
      final tmdb = sections.where((s) => s.type == SimklHomeSectionType.tmdb).toList();
      expect(tmdb.map((s) => s.feed), [SimklTmdbFeed.trendingPersonWeek, SimklTmdbFeed.popularMovie]);
      expect(tmdb.every((s) => s.enabled), isTrue);
      expect(sections.sublist(sections.length - 2), tmdb, reason: 'added at the end');
      expect(tmdb.first.displayTitle, 'Trending people this week');
    });

    test('every list has a name and sits in one group', () {
      final grouped = [for (final g in SimklTmdbFeedGroup.values) ...g.feeds];
      expect(grouped.toSet(), SimklTmdbFeed.values.toSet());
      expect(grouped.length, SimklTmdbFeed.values.length);
      for (final f in SimklTmdbFeed.values) {
        expect(f.label, isNotEmpty, reason: f.api);
      }
      expect(SimklTmdbFeedGroup.people.feeds.every((f) => f.isPeople), isTrue);
    });

    test('reset restores the defaults with the TMDB lists', () async {
      final cubit = SimklHomePreferencesCubit();
      await cubit.update(SimklHomePreferences(sections: const [
        SimklHomeSection(type: SimklHomeSectionType.best, kind: SimklHomeKind.tv),
      ]));
      await cubit.reset();
      expect(cubit.state.preferences.sections, SimklHomePreferences.defaultSections);
    });
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: child,
    ));
    await tester.pumpAndSettle();
  }

  group('settings dialog', () {
    testWidgets('choosing the TMDB source picks a list and hides the catalogue', (tester) async {
      final cubit = SimklHomePreferencesCubit();
      await cubit.update(SimklHomePreferences(sections: const [
        SimklHomeSection(type: SimklHomeSectionType.trending, kind: SimklHomeKind.tv),
        SimklHomeSection(type: SimklHomeSectionType.best, kind: SimklHomeKind.tv),
        SimklHomeSection(type: SimklHomeSectionType.airing, kind: SimklHomeKind.all),
      ]));
      await pump(tester, SimklHomeSettingsPage(preferences: cubit));

      await tester.tap(find.text('Add an item'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('simkl-home-kind')), findsOneWidget);
      expect(find.byKey(const ValueKey('simkl-home-tmdb-feed')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('simkl-home-type')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TMDB list').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('simkl-home-kind')), findsNothing, reason: 'the list decides');
      expect(find.byKey(const ValueKey('simkl-home-tmdb-feed')), findsOneWidget);
      Finder inFeedField(String text) =>
          find.descendant(of: find.byKey(const ValueKey('simkl-home-tmdb-feed')), matching: find.text(text));
      expect(inFeedField('Popular movies'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('simkl-home-tmdb-feed')));
      await tester.pumpAndSettle();
      expect(find.text('People'), findsOneWidget, reason: 'grouped lists');
      await tester.tap(find.text('Popular people').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Stars');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final added = cubit.state.preferences.sections.first;
      expect(added.type, SimklHomeSectionType.tmdb);
      expect(added.feed, SimklTmdbFeed.popularPerson);
      expect(added.customTitle, 'Stars');
      expect(find.text('Stars'), findsOneWidget);

      await tester.tap(find.byTooltip('Edit section').first);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byKey(const ValueKey('simkl-home-tmdb-feed')), matching: find.text('Popular people')),
        findsOneWidget,
        reason: 'editing keeps the list',
      );
    });
  });

  group('home section', () {
    Widget section(SimklHomeSection s, SimklTmdbClient client) => Scaffold(
          body: ListView(children: [
            SimklHomeTmdbSection(section: s, cardWidth: 120, cardHeight: 180, refresh: 0, client: client),
          ]),
        );

    testWidgets('movies show as poster cards, across pages up to the item count', (tester) async {
      final meta = _FakeMeta({
        'popular_movie': {
          1: _page(1, 5, [for (var i = 1; i <= 20; i++) _movie(i)]),
          2: _page(2, 5, [for (var i = 21; i <= 40; i++) _movie(i)]),
        },
      });
      await pump(tester, section(const SimklHomeSection.tmdb(SimklTmdbFeed.popularMovie, itemCount: 25), meta.client()));
      expect(find.text('Popular movies'), findsOneWidget);
      expect(find.text('on TMDB'), findsOneWidget);
      expect(find.byType(SimklHomeCard), findsWidgets);
      expect(find.text('Movie 1'), findsOneWidget);
      expect(meta.calls.map((u) => u.queryParameters['page']), ['1', '2']);
      expect(meta.calls.first.path, '/tmdb/list/popular_movie');
    });

    testWidgets('people show as person cards', (tester) async {
      final meta = _FakeMeta({
        'trending_person_week': {
          1: _page(1, 1, [_person(1), _person(2)]),
        },
      });
      await pump(tester, section(const SimklHomeSection.tmdb(SimklTmdbFeed.trendingPersonWeek), meta.client()));
      expect(find.text('Trending people this week'), findsOneWidget);
      expect(find.byType(SimklTmdbPersonCard), findsNWidgets(2));
      expect(find.text('Person 1'), findsOneWidget);
      expect(find.byType(SimklHomeCard), findsNothing);
    });

    testWidgets('an API that does not answer shows the retry, an empty list says so', (tester) async {
      final meta = _FakeMeta({
        'upcoming_movie': {1: _page(1, 0, [])},
      })
        ..down = true;
      final client = meta.client();
      await pump(tester, section(const SimklHomeSection.tmdb(SimklTmdbFeed.upcomingMovie), client));
      expect(find.text('Try again'), findsOneWidget);

      meta.down = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsNothing);
      expect(find.byType(SimklHomeCard), findsNothing);
    });

    testWidgets('the section view picks the TMDB section for a TMDB list', (tester) async {
      final meta = _FakeMeta({
        'popular_tv': {1: _page(1, 1, [_movie(7)])},
      });
      final previous = SimklTmdbClient.instance;
      SimklTmdbClient.instance = meta.client();
      addTearDown(() => SimklTmdbClient.instance = previous);
      await pump(
        tester,
        const Scaffold(
          body: SimklHomeSectionView(
            section: SimklHomeSection.tmdb(SimklTmdbFeed.popularTv),
            cardWidth: 120,
            cardHeight: 180,
            refresh: 0,
          ),
        ),
      );
      expect(find.byType(SimklHomeTmdbSection), findsOneWidget);
      expect(find.text('Movie 7'), findsOneWidget);
    });

    testWidgets('the header opens the paged list, which loads the next page near the end', (tester) async {
      final meta = _FakeMeta({
        'top_rated_movie': {
          1: _page(1, 2, [for (var i = 1; i <= 20; i++) _movie(i)]),
          2: _page(2, 2, [for (var i = 21; i <= 40; i++) _movie(i)]),
        },
      });
      await pump(tester, section(const SimklHomeSection.tmdb(SimklTmdbFeed.topRatedMovie, itemCount: 10), meta.client()));
      await tester.tap(find.text('Top rated movies'));
      await tester.pumpAndSettle();
      expect(find.byType(SimklTmdbFeedPage), findsOneWidget);
      expect(find.text('Movie 1'), findsOneWidget);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -6000));
      await tester.pumpAndSettle();
      expect(meta.calls.where((u) => u.queryParameters['page'] == '2'), isNotEmpty);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -6000));
      await tester.pumpAndSettle();
      expect(find.text('Movie 40'), findsOneWidget);
      expect(meta.calls.where((u) => u.queryParameters['page'] == '3'), isEmpty, reason: 'no page after the last');
    });

    testWidgets('the people list shows person tiles', (tester) async {
      final meta = _FakeMeta({
        'popular_person': {1: _page(1, 1, [_person(1), _person(2), _person(3)])},
      });
      await pump(tester, SimklTmdbFeedPage(feed: SimklTmdbFeed.popularPerson, client: meta.client()));
      expect(find.text('Popular people'), findsOneWidget);
      expect(find.byType(SimklTmdbPersonTile), findsNWidgets(3));
    });
  });
}
