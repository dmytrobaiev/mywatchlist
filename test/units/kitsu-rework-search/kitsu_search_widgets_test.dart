import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_explore_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_history.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import 'kitsu_search_fakes.dart';

Widget _app(Widget home, {bool signedIn = false}) => MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale('en'),
      home: KitsuCardScope(
        environment: KitsuCardEnvironment(signedIn: () => signedIn, cache: ListStatusCache()),
        child: home,
      ),
    );

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('KitsuSearchView', () {
    testWidgets('opens on the search home without a request', (tester) async {
      final fake = FakeKitsuApi((r) async => json(page([])));
      await tester.pumpWidget(_app(KitsuSearchView(
        service: fake.service,
        feed: fake.feed,
        history: KitsuSearchHistory(),
        now: () => DateTime(2027, 1, 1),
      )));
      await tester.pump();
      expect(find.text('Anime rankings'), findsOneWidget);
      expect(find.byKey(const ValueKey('kse-search-pill-people')), findsOneWidget);
      expect(fake.requests, isEmpty);
    });

    testWidgets('autocomplete waits for two letters, then one request per text', (tester) async {
      final fake = FakeKitsuApi((r) async => json(page([anime(1, 'Frieren')])));
      await tester.pumpWidget(_app(KitsuSearchView(service: fake.service, feed: fake.feed, history: KitsuSearchHistory())));
      await tester.enterText(find.byKey(const ValueKey('kse-search-field')), 'f');
      await tester.pump(const Duration(seconds: 1));
      expect(fake.requests, isEmpty);
      await tester.enterText(find.byKey(const ValueKey('kse-search-field')), 'fr');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(find.byKey(const ValueKey('kse-search-field')), 'fri');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(fake.requests, hasLength(1), reason: 'the debounce drops "fr"');
      expect(fake.requests.single.url.queryParameters['filter[text]'], 'fri');
      expect(find.byKey(const ValueKey('kse-suggestion-anime-1')), findsOneWidget);
      // Back to the same text: the cache answers.
      await tester.enterText(find.byKey(const ValueKey('kse-search-field')), 'fr');
      await tester.pump(const Duration(seconds: 1));
      await tester.enterText(find.byKey(const ValueKey('kse-search-field')), 'fri');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(fake.requests, hasLength(2), reason: 'only "fr" was new');
    });

    testWidgets('an older suggestion answer never replaces the newer one', (tester) async {
      final slow = Completer<http.Response>();
      final fake = FakeKitsuApi((r) {
        final text = r.url.queryParameters['filter[text]'];
        return text == 'nar' ? slow.future : Future.value(json(page([anime(2, 'Naruto Shippuuden')])));
      });
      await tester.pumpWidget(_app(KitsuSearchView(service: fake.service, feed: fake.feed, history: KitsuSearchHistory())));
      await tester.enterText(find.byKey(const ValueKey('kse-search-field')), 'nar');
      await tester.pump(const Duration(seconds: 1));
      await tester.enterText(find.byKey(const ValueKey('kse-search-field')), 'naruto');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      slow.complete(json(page([anime(9, 'Old answer')])));
      await tester.pump();
      await tester.pump();
      expect(find.text('Naruto Shippuuden'), findsOneWidget);
      expect(find.text('Old answer'), findsNothing);
    });

    testWidgets('a search shows title cards and loads the next page near the end', (tester) async {
      final fake = FakeKitsuApi((r) async {
        final offset = int.parse(r.url.queryParameters['page[offset]'] ?? '0');
        return json(page([for (var i = 0; i < 20; i++) anime(offset + i + 1, 'Title ${offset + i + 1}')],
            next: offset == 0));
      });
      await tester.pumpWidget(_app(KitsuSearchView(service: fake.service, feed: fake.feed, history: KitsuSearchHistory())));
      await tester.enterText(find.byKey(const ValueKey('kse-search-field')), 'title');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump();
      expect(find.byType(KitsuTitleCard), findsWidgets);
      expect(fake.requests, hasLength(1));
      expect(fake.requests.single.url.queryParameters['sort'], '-userCount', reason: 'members first');
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -4000));
      await tester.pump();
      await tester.pump();
      expect(fake.requests, hasLength(2));
      expect(fake.requests.last.url.queryParameters['page[offset]'], '20');
    });

    testWidgets('a browse page shows its titles by its order', (tester) async {
      final fake = FakeKitsuApi((r) async => json(page([anime(1, 'Top one')])));
      await tester.pumpWidget(_app(KitsuSearchView(
        service: fake.service,
        feed: fake.feed,
        history: KitsuSearchHistory(),
        title: 'Top Anime by Score',
        browse: true,
        query: const KitsuMediaQuery(isAnime: true, sort: 'ratingRank'),
      )));
      await tester.pump();
      await tester.pump();
      expect(find.text('Top Anime by Score'), findsOneWidget);
      expect(find.text('Top one'), findsWidgets);
      expect(fake.requests.single.url.queryParameters['sort'], 'ratingRank');
    });
  });

  group('KitsuExplorePage', () {
    Map<String, dynamic> strips() => {
          'data': {
            'reactions': {
              'nodes': [
                {
                  '__typename': 'Anime',
                  'id': '1',
                  'titles': {'canonical': 'Attack on Titan'},
                  'reactions': {
                    'nodes': [
                      {
                        'id': 'r1',
                        'reaction': 'Great use of cinematography',
                        'author': {'id': '9', 'name': 'Ann'},
                        'likes': {'totalCount': 10},
                      },
                    ],
                  },
                },
              ],
            },
          },
        };

    testWidgets('cold: nothing above the strips asks; the strips cost one request; reopen costs none',
        (tester) async {
      // A phone-sized screen: the strips sit well below the first screen.
      tester.view.physicalSize = const Size(400, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fake = FakeKitsuApi((r) async => json(strips()));
      Widget page() => KitsuExplorePage(
          feed: fake.feed, catalog: fake.catalog, now: () => DateTime(2027, 1, 1), barActions: const SizedBox());
      await tester.pumpWidget(_app(page()));
      await tester.pump();
      expect(find.text('Rankings'), findsOneWidget);
      expect(fake.requests, isEmpty, reason: 'rankings, categories, formats and seasons are bundled');
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -3000));
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(fake.requests, hasLength(1));
      expect(fake.graphqlRequests, hasLength(1));
      expect(find.text('Trending reactions'), findsOneWidget);

      // The tab left and opened again: the shared cache answers.
      await tester.pumpWidget(_app(const SizedBox()));
      await tester.pumpWidget(_app(page()));
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(fake.requests, hasLength(1));
      expect(find.text('Trending reactions'), findsOneWidget);
    });
  });
}
