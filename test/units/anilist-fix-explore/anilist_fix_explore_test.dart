import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_explore_page.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_catalog.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_explore_feed.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/explore/anilist_explore_categories.dart';
import 'package:mywatchlist/widgets/Anilist/explore/anilist_explore_images.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_search_history.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_search_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

// Every request goes to a fake AniList that answers each alias of a batch by what it asks;
// the tests count the requests.

Map<String, dynamic> _media(int id, {String type = 'ANIME'}) => {
      'id': id,
      'type': type,
      'format': 'TV',
      'status': 'RELEASING',
      'isAdult': false,
      'title': {'romaji': 'Title $id'},
      'coverImage': {'large': 'https://img/$id.jpg'},
    };

Map<String, dynamic> _person(int id, String name) => {
      'id': id,
      'name': {'userPreferred': name},
      'favourites': 100 + id,
    };

/// The answer of one alias, read from its part.
Object _part(String part) {
  if (part.contains('reviews(')) {
    final manga = part.contains('mediaType: MANGA');
    return {
      'reviews': [
        {
          'id': manga ? 2 : 1,
          'summary': manga ? 'Manga review' : 'Anime review',
          'score': 80,
          'user': {'id': 1, 'name': 'Reviewer'},
          'media': {
            'id': 5,
            'type': manga ? 'MANGA' : 'ANIME',
            'title': {'userPreferred': 'Reviewed'}
          },
        },
      ],
    };
  }
  if (part.contains('recommendations(')) {
    return {
      'recommendations': [
        {
          'id': 9,
          'rating': 12,
          'media': {
            'id': 3,
            'type': 'ANIME',
            'title': {'userPreferred': 'Liked'}
          },
          'mediaRecommendation': _media(4),
        },
      ],
    };
  }
  final birthday = part.contains('isBirthday');
  if (part.contains('characters(')) {
    return {
      'characters': [_person(birthday ? 11 : 12, birthday ? 'Born Character' : 'Loved Character')]
    };
  }
  if (part.contains('staff(')) {
    return {
      'staff': [_person(birthday ? 21 : 22, birthday ? 'Born Staff' : 'Loved Staff')]
    };
  }
  return {};
}

final RegExp _line = RegExp(r'^  ([A-Za-z_][A-Za-z0-9_]*): (.*)$', multiLine: true);

/// A fake AniList: every request is logged.
AnilistGraphql _fake(List<String> log) => AnilistGraphql(sender: (body, {required auth}) async {
      final query = (jsonDecode(body) as Map<String, dynamic>)['query'] as String;
      log.add(query);
      Map<String, dynamic> data;
      if (query.contains(r'Page(page: $page')) {
        data = {
          'Page': {
            'pageInfo': {'hasNextPage': false},
            'media': [_media(1), _media(2)],
          },
        };
      } else {
        data = {for (final m in _line.allMatches(query)) m.group(1)!: _part(m.group(2)!)};
      }
      return http.Response.bytes(utf8.encode(jsonEncode({'data': data})), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });

int _aliasCount(String query) => _line.allMatches(query).length;

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  late List<String> log;
  late AnilistGraphql gql;
  late AnilistDiscoverService discover;
  late AnilistFeedsService feeds;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    QueryCache.instance = QueryCache();
    log = [];
    gql = _fake(log);
    discover = AnilistDiscoverService(client: gql, signedIn: () => false, appAdult: () => false, titleLang: () => 'ro');
    feeds = AnilistFeedsService(client: gql, discover: discover, signedIn: () => false, titleLang: () => 'ro');
  });

  group('explore strips', () {
    test('the first strip asked brings every strip of the category in one request', () async {
      final reviews = await loadAnilistExploreStrip(feeds, 'anime', AnilistExploreStrip.reviews, titleLang: 'ro');
      expect(reviews, hasLength(1));
      expect(log, hasLength(1));
      expect(_aliasCount(log.single), AnilistExploreStrip.values.length);
      // Only what the cards draw: no description, relations or characters of the titles.
      expect(log.single, isNot(contains('description')));
      expect(log.single, isNot(contains('relations')));

      // Every other strip is in the cache: nothing more is sent.
      for (final s in AnilistExploreStrip.values) {
        await loadAnilistExploreStrip(feeds, 'anime', s, titleLang: 'ro');
      }
      expect(log, hasLength(1));

      // Manga: only its reviews are new (one alias); the people and the recommendations are
      // shared by both categories.
      final manga = await loadAnilistExploreStrip(feeds, 'manga', AnilistExploreStrip.topStaff, titleLang: 'ro');
      expect(manga, hasLength(1));
      await loadAnilistExploreStrip(feeds, 'manga', AnilistExploreStrip.reviews, titleLang: 'ro');
      expect(log, hasLength(2));
      expect(_aliasCount(log.last), 1);
      expect(log.last, contains('mediaType: MANGA'));
    });

    test('asks made together share one request; pull to refresh asks once again', () async {
      await Future.wait([
        for (final s in AnilistExploreStrip.values) loadAnilistExploreStrip(feeds, 'anime', s, titleLang: 'ro'),
        loadAnilistExploreStrip(feeds, 'anime', AnilistExploreStrip.reviews, titleLang: 'ro'),
      ]);
      expect(log, hasLength(1));
      await loadAnilistExploreStrip(feeds, 'anime', AnilistExploreStrip.reviews, force: true, titleLang: 'ro');
      expect(log, hasLength(2));
      expect(_aliasCount(log.last), AnilistExploreStrip.values.length);
    });
  });

  group('pictures', () {
    test('every card of the rankings, genre groups, genres and formats has a bundled picture', () {
      for (final c in ['anime', 'manga']) {
        for (final r in anilistRankings(c, now: DateTime(2027, 1, 1))) {
          expect(r.asset, isNotNull, reason: '$c ranking ${r.id.name}');
        }
        for (final g in AnilistGenreGroupId.values) {
          if (g.isAdult) continue;
          expect(
              AnilistExploreImages.group(c, g.name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}')),
              isNotNull,
              reason: '$c group ${g.name}');
        }
        for (final g in AnilistDiscoverService.genres) {
          expect(AnilistExploreImages.genre(c, g), isNotNull, reason: '$c genre $g');
        }
        for (final f in anilistFormats(c)) {
          expect(AnilistExploreImages.format(c, f.format), isNotNull, reason: '$c format ${f.format}');
        }
      }
      // An adult genre keeps the tonal card.
      expect(AnilistExploreImages.genre('anime', 'Hentai'), isNull);
    });

    test('every picture is bundled and declared', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('- ${AnilistExploreImages.folder}/'));
      for (final f in AnilistExploreImages.allFiles) {
        expect(File(f).existsSync(), isTrue, reason: f);
      }
      expect(File('${AnilistExploreImages.folder}/SOURCES.md').existsSync(), isTrue);
    });
  });

  group('screens', () {
    Future<void> pump(WidgetTester tester, Widget page) async {
      final prefs = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
      addTearDown(prefs.close);
      // A phone: 392 x 851 logical pixels.
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.75;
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

    Future<void> leave(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }

    Future<void> toBottom(WidgetTester tester) async {
      await tester.scrollUntilVisible(find.byKey(const ValueKey('alx-community-forum')), 400,
          scrollable: find.byType(Scrollable).first);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
    }

    Widget explore() => AnilistExplorePage(
          service: feeds,
          catalog: AnilistCatalog(client: gql),
          embedded: true,
          now: () => DateTime(2027, 1, 1),
        );

    testWidgets('explore: MyAnimeList\'s sections, one request for every strip, none when opened again',
        (tester) async {
      await pump(tester, explore());
      // Cold open: the random picks, the rankings, the genre groups and the formats are drawn
      // from the app's tables and bundled pictures; no strip is near the screen yet.
      expect(find.byKey(const ValueKey('alx-random-anywhere')), findsOneWidget);
      expect(find.text('Rankings'), findsOneWidget);
      expect(find.byKey(const ValueKey('alx-ranking-anime-upcoming')), findsOneWidget);
      expect(find.byKey(const ValueKey('alx-group-genres')), findsOneWidget);
      // Adult content is off: no sexual content group.
      expect(find.byKey(const ValueKey('alx-group-sexualContent')), findsNothing);
      expect(find.byKey(const ValueKey('alx-format-TV')), findsOneWidget);
      expect(log, isEmpty);

      // Scrolled to the bottom: every strip, in ONE request.
      await tester.scrollUntilVisible(find.byKey(const ValueKey('alx-season-open')), 400,
          scrollable: find.byType(Scrollable).first);
      await toBottom(tester);
      expect(log, hasLength(1));
      expect(find.text('Loved Staff'), findsOneWidget);
      expect(_aliasCount(log.single), AnilistExploreStrip.values.length);
      expect(find.byKey(const ValueKey('alx-community-reviews')), findsOneWidget);

      // Left and opened again: nothing is asked.
      await leave(tester);
      await pump(tester, explore());
      await toBottom(tester);
      expect(log, hasLength(1));
      expect(find.text('Loved Staff'), findsOneWidget);
    });

    testWidgets('explore: a genre group opens its genres as picture cards', (tester) async {
      await pump(tester, explore());
      await tester.tap(find.byKey(const ValueKey('alx-group-genres')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('alx-genre-Action')), findsOneWidget);
      // The genres come from the app's list: no request to draw the sheet.
      expect(log.where((q) => !q.contains('GenreCollection')), isEmpty);
    });

    Widget search(AnilistSearchHistory history) => AnilistSearchView(
          service: discover,
          catalog: AnilistCatalog(client: gql),
          history: history,
        );

    testWidgets('search home: no request, opened again still none', (tester) async {
      final history = AnilistSearchHistory();
      await pump(tester, search(history));
      expect(find.text('Search by season'), findsOneWidget);
      expect(find.text('Anime rankings'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Manga rankings'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.byKey(const ValueKey('alx-ranking-manga-top')), findsOneWidget);
      expect(log, isEmpty);
      await leave(tester);
      await pump(tester, search(history));
      expect(log, isEmpty);
    });

    testWidgets('search: autocomplete debounced, from two letters, cached per text; one search', (tester) async {
      await pump(tester, search(AnilistSearchHistory()));
      final field = find.byKey(const ValueKey('alx-search-field'));

      // One letter: nothing is asked.
      await tester.enterText(field, 't');
      await tester.pump(const Duration(seconds: 1));
      expect(log, isEmpty);

      // Typing fast: only the last text is asked, after the pause.
      await tester.enterText(field, 'ti');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(field, 'tit');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(log, hasLength(1));
      expect(find.byKey(const ValueKey('alx-suggestion-1')), findsOneWidget);

      // Erasing to "ti" (never asked: it was typed over) asks it; back to "tit", already
      // asked, reads the cache.
      await tester.enterText(field, 'ti');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.enterText(field, 'tit');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(log, hasLength(2));

      // Submitting: one search.
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(log, hasLength(3));
      expect(find.byKey(const ValueKey('alx-result-1')), findsOneWidget);
    });
  });
}
