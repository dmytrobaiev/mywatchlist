import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_catalog.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_search_history.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_search_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

// Every request goes to a fake AniList; shapes follow AniList's public answers.

Map<String, dynamic> _media(int id, {String type = 'ANIME', String? banner, String format = 'TV'}) => {
      'id': id,
      'type': type,
      'format': format,
      'status': 'RELEASING',
      'episodes': 12,
      'weightedScore': 80,
      'popularity': 1000,
      'isAdult': false,
      'title': {'romaji': 'Title $id'},
      'coverImage': {'large': 'https://img/$id.jpg'},
      'bannerImage': banner,
    };

Map<String, dynamic> _page(String field, List<Object> rows, {bool next = false}) => {
      'pageInfo': {'hasNextPage': next},
      field: rows,
    };

/// A fake AniList: [answer] gets the query and returns the `data` object.
AnilistGraphql _fake(List<String> log, Map<String, dynamic> Function(String query) answer) =>
    AnilistGraphql(sender: (body, {required auth}) async {
      final query = (jsonDecode(body) as Map<String, dynamic>)['query'] as String;
      log.add(query);
      return http.Response.bytes(utf8.encode(jsonEncode({'data': answer(query)})), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });

const _catalogAnswer = {
  'genres': ['Action', 'Drama', 'Hentai'],
  'tags': [
    {'id': 1, 'name': 'Isekai', 'category': 'Theme-Fantasy'},
  ],
  'anime': <Object>[],
  'manga': <Object>[],
};

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('search history', () {
    test('the search history keeps the newest first, without doubles', () async {
      final history = AnilistSearchHistory();
      await history.addQuery('frieren');
      await history.addQuery('Bocchi');
      await history.addQuery('FRIEREN');
      expect(history.queries.value, ['FRIEREN', 'Bocchi']);
      await history.addRecent(const AnilistMedia(id: 1, category: 'anime', title: 'A', coverUrl: 'c', score: 8.1));
      await history.addRecent(const AnilistMedia(id: 2, category: 'manga', title: 'B'));
      await history.addRecent(const AnilistMedia(id: 1, category: 'anime', title: 'A'));
      expect(history.recent.value.map((m) => m.id), [1, 2]);

      final reread = AnilistSearchHistory();
      await reread.load();
      expect(reread.queries.value, ['FRIEREN', 'Bocchi']);
      expect(reread.recent.value.map((m) => m.category), ['anime', 'manga']);
    });
  });

  group('screens', () {
    late List<String> log;
    late AnilistGraphql gql;
    late AnilistDiscoverService discover;

    Map<String, dynamic> answer(String q) {
      if (q.contains('GenreCollection')) return _catalogAnswer;
      if (q.contains('characters(search')) {
        return {
          'Page': _page('characters', [
            {
              'id': 7,
              'name': {'userPreferred': 'Frieren'},
              'favourites': 10,
            },
          ]),
        };
      }
      if (q.contains('media(')) {
        return {
          'Page': _page('media', [_media(1), _media(2)])
        };
      }
      return {};
    }

    setUp(() {
      log = [];
      gql = _fake(log, answer);
      discover = AnilistDiscoverService(client: gql, signedIn: () => false, appAdult: () => false, titleLang: () => 'ro');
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

    int searches() => log.where((q) => q.contains(r'Page(page: $page')).length;

    testWidgets('search: browse rows, autocomplete, results, kinds and history', (tester) async {
      final history = AnilistSearchHistory();
      await pump(
        tester,
        AnilistSearchView(
          service: discover,
          catalog: AnilistCatalog(client: gql),
          history: history,
        ),
      );
      // The six kinds, then MyAnimeList's search home: the season picker and the rankings of
      // both categories as picture cards, without a request.
      for (final k in AnilistSearchKind.values) {
        expect(find.byKey(ValueKey('alx-search-pill-${k.name}')), findsOneWidget);
      }
      expect(find.text('Search by season'), findsOneWidget);
      expect(find.text('Anime rankings'), findsOneWidget);
      expect(find.byKey(const ValueKey('alx-ranking-anime-upcoming')), findsOneWidget);
      // Explore's sections are not on the search home.
      expect(find.text('Popular tags'), findsNothing);
      expect(find.text('Most loved characters'), findsNothing);
      expect(log, isEmpty);

      // Typing: the autocomplete after a short pause.
      await tester.enterText(find.byKey(const ValueKey('alx-search-field')), 'title');
      await tester.pump(const Duration(milliseconds: 100));
      expect(searches(), 0);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('alx-suggestion-1')), findsOneWidget);

      // Submitting: the results as the cards of the list; the text goes to the history.
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('alx-result-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('alx-result-2')), findsOneWidget);
      expect(history.queries.value, ['title']);

      // Characters: the same text over characters, no filter button.
      await tester.tap(find.byKey(const ValueKey('alx-search-pill-characters')));
      await tester.pumpAndSettle();
      expect(find.text('Frieren'), findsOneWidget);
      expect(find.byKey(const ValueKey('alx-search-filters')), findsNothing);

      // Clearing goes back to the search home without a request.
      final sent = log.length;
      await tester.tap(find.byKey(const ValueKey('alx-search-clear')));
      await tester.pumpAndSettle();
      expect(find.text('Recent searches'), findsOneWidget);
      expect(log.length, sent);
    });

    testWidgets('search: a browse query with a filter runs at opening, the chip removes it', (tester) async {
      await pump(
        tester,
        AnilistSearchView(
          query: const AnilistMediaQuery(category: 'anime', sort: 'SEARCH_MATCH', genre: 'Drama'),
          service: discover,
          catalog: AnilistCatalog(client: gql),
          history: AnilistSearchHistory(),
        ),
      );
      expect(find.byKey(const ValueKey('alx-result-1')), findsOneWidget);
      expect(searches(), 1);
      expect(find.widgetWithText(InputChip, 'Drama'), findsOneWidget);
      await tester.tap(find.descendant(of: find.widgetWithText(InputChip, 'Drama'), matching: find.byType(Icon)));
      await tester.pumpAndSettle();
      // Without a text or filter: back to the search home, nothing searched.
      expect(find.widgetWithText(InputChip, 'Drama'), findsNothing);
      expect(searches(), 1);
      expect(find.text('Anime rankings'), findsOneWidget);
    });

    testWidgets('search: the filter sheet is MyAnimeList\'s and applies the genres picked', (tester) async {
      await pump(
        tester,
        AnilistSearchView(
          service: discover,
          catalog: AnilistCatalog(client: gql),
          history: AnilistSearchHistory(),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('alx-search-filters')));
      await tester.pumpAndSettle();
      expect(find.text('Search filters'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('alx-filter-row-genres')));
      await tester.pumpAndSettle();
      // Tap once: included; twice: excluded.
      await tester.tap(find.byKey(const ValueKey('alx-genre-pill-Action')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('alx-genre-pill-Drama')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('alx-genre-pill-Drama')));
      await tester.pumpAndSettle();
      expect(find.text('Apply (2)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('alx-filter-apply')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Action'), findsOneWidget);
      expect(find.widgetWithText(InputChip, 'Not Drama'), findsOneWidget);
      expect(find.byKey(const ValueKey('alx-result-1')), findsOneWidget);
    });

  });
}
