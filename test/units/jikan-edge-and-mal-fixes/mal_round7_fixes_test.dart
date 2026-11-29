import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/featured_section.dart';
import 'package:mywatchlist/screens/search/search_queries.dart';
import 'package:mywatchlist/screens/settings/data_source_settings.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_forum.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_animeuserupdate.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_detail_supplement.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_fallbacks.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_client.dart';
import 'package:mywatchlist/services/api/jikan_source.dart';
import 'package:mywatchlist/widgets/MAL/content/animepictures.dart';
import 'package:mywatchlist/widgets/MAL/content/show_forum.dart';
import 'package:mywatchlist/widgets/MAL/content/userupdate_widget.dart';
import 'package:mywatchlist/widgets/MAL/content/videowidget.dart';
import 'package:mywatchlist/widgets/MAL/review/reviews_feed.dart';
import 'package:mywatchlist/widgets/user/edit/edit_swipe.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget child) => MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(body: child),
    );

void main() {
  setUpAll(() async {
    await S.load(const Locale('en'));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    JikanFallbacks.reset();
  });

  group('Debug API override selector', () {
    test('defaults to auto and persists debug override choices', () async {
      final prefs = await SharedPreferences.getInstance();
      final source = JikanSource(probe: () async => true);
      await source.start(prefs);

      expect(source.debugOverride, DebugApiOverride.auto);
      expect(source.isDebugOverridden, isFalse);

      await source.setDebugOverride(DebugApiOverride.tenrai);
      expect(source.debugOverride, DebugApiOverride.tenrai);
      expect(source.active, DataSource.tenrai);
      expect(prefs.getString(JikanSource.debugOverrideKey), 'tenrai');

      await source.setDebugOverride(DebugApiOverride.jikanEdge);
      expect(source.active, DataSource.jikan);
      expect(prefs.getString(JikanSource.debugOverrideKey), 'jikanEdge');

      await source.setDebugOverride(DebugApiOverride.malHtml);
      expect(source.preferMalHtml, isTrue);

      await source.setDebugOverride(DebugApiOverride.auto);
      expect(prefs.getString(JikanSource.debugOverrideKey), isNull);
    });

    test('JikanClient respects malHtml / jikanEdge / tenrai overrides', () async {
      final prefs = await SharedPreferences.getInstance();
      final jikanHits = <Uri>[];
      final tenraiHits = <Uri>[];
      final tenrai = TenraiClient(
        client: MockClient((req) async {
          tenraiHits.add(req.url);
          return http.Response(jsonEncode({'data': []}), 200);
        }),
        minInterval: Duration.zero,
      );
      final source = JikanSource(tenrai: tenrai, probe: () async => true);
      await source.start(prefs);
      final client = JikanClient(
        client: MockClient((req) async {
          jikanHits.add(req.url);
          return http.Response(jsonEncode({'data': []}), 200);
        }),
        source: source,
        minInterval: Duration.zero,
      );
      final url = Uri.parse('${JikanSource.jikanBase}/anime/52991/characters');

      await source.setDebugOverride(DebugApiOverride.malHtml);
      await expectLater(client.get(url, useCache: false), throwsA(isA<JikanUnavailable>()));
      expect(jikanHits, isEmpty);
      expect(tenraiHits, isEmpty);

      await source.setDebugOverride(DebugApiOverride.tenrai);
      final tRes = await client.get(url, useCache: false);
      expect(tRes.statusCode, 200);
      expect(tenraiHits, hasLength(1));
      expect(jikanHits, isEmpty);

      await source.setDebugOverride(DebugApiOverride.jikanEdge);
      final jRes = await client.get(url, useCache: false);
      expect(jRes.statusCode, 200);
      expect(jikanHits, hasLength(1));
    });

    testWidgets('DataSourceSettingsPage exposes Debug selector in debug mode',
        (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final source = JikanSource(probe: () async => true);
      await source.start(prefs);

      await tester.pumpWidget(_app(DataSourceSettingsPage(source: source)));
      await tester.pumpAndSettle();

      expect(find.text('Content API source'), findsOneWidget);
      expect(find.text('Auto (Default)'), findsOneWidget);
    });
  });

  group('VideoPlayerOverlayMath (reduced swipe sensitivity & formatting)', () {
    test('swipe-to-seek spans 60 s per full width', () {
      expect(VideoPlayerOverlayMath.seekWidthSeconds, 60.0);
      expect(VideoPlayerOverlayMath.computeDragDelta(dx: 200, width: 400), 30.0);
      expect(VideoPlayerOverlayMath.computeDragDelta(dx: -100, width: 400), -15.0);
    });

    test('formats timestamps and seek deltas cleanly', () {
      expect(
        VideoPlayerOverlayMath.formatTimestamp(const Duration(seconds: 46)),
        '00:46',
      );
      expect(
        VideoPlayerOverlayMath.formatTimestamp(const Duration(minutes: 2, seconds: 20)),
        '02:20',
      );
      expect(
        VideoPlayerOverlayMath.formatTimestamp(const Duration(hours: 1, minutes: 5, seconds: 3)),
        '1:05:03',
      );
      expect(VideoPlayerOverlayMath.formatSeekDelta(10), '+10s');
      expect(VideoPlayerOverlayMath.formatSeekDelta(-10), '-10s');
      expect(VideoPlayerOverlayMath.formatSeekDelta(75), '+1:15');
    });
  });

  group('Search special tags backspace & clear', () {
    test('stepBackspace returns null on full clear so @ tags clear cleanly', () {
      expect(
        SpecialQuery.stepBackspace('#suggested@anime', '', wasSpecialTag: true),
        isNull,
      );
      expect(
        SpecialQuery.stepBackspace('#suggested@anime', '#suggested@anim', wasSpecialTag: true),
        '#suggested',
      );
      expect(
        SpecialQuery.stepBackspace('#suggested', '#suggeste', wasSpecialTag: true),
        '',
      );
    });
  });

  group('Forums reply icon alignment', () {
    testWidgets('Icons.forum_outlined aligns vertically across 1-digit and 4-digit counts',
        (tester) async {
      final originalClient = JikanClient.instance;
      addTearDown(() => JikanClient.instance = originalClient);
      JikanClient.instance = JikanClient(
        client: MockClient((_) async => http.Response('err', 500)),
        minInterval: Duration.zero,
      );
      JikanFallbacks.forum = (_, __) async => [
            AnimeForum(
              malId: 1,
              title: 'Zero replies',
              authorUsername: 'alice',
              date: '2026-11-28T00:00:00+00:00',
              comments: 0,
            ),
            AnimeForum(
              malId: 2,
              title: 'Many replies',
              authorUsername: 'bob',
              date: '2026-11-28T00:00:00+00:00',
              comments: 1234,
            ),
          ];

      await tester.pumpWidget(_app(const SizedBox(
        width: 390,
        child: ShowAnimeForum(animeId: 52991),
      )));
      await tester.pumpAndSettle();

      final icons = find.byIcon(Icons.forum_outlined);
      expect(icons, findsNWidgets(2));
      final dx0 = tester.getTopLeft(icons.at(0)).dx;
      final dx1 = tester.getTopLeft(icons.at(1)).dx;
      expect(dx0, closeTo(dx1, 0.01));
    });
  });

  group('16:9 Details pictures responsive height', () {
    test('stripHeightFor fits 16:9 image inside 15 dp margins on phones', () {
      final phoneH = AnimePictures.stripHeightFor(360);
      expect(phoneH, closeTo(185.625, 0.01));
      expect(phoneH * 16 / 9, lessThanOrEqualTo(360 - 30 + 0.01));
      expect(AnimePictures.stripHeightFor(800), 220.0);
      expect(AnimePictures.stripHeightFor(280), 160.0);
    });
  });

  group('UserUpdates empty-list fallback', () {
    testWidgets('falls back to Jikan when MAL stats returns empty list',
        (tester) async {
      final originalClient = JikanClient.instance;
      addTearDown(() => JikanClient.instance = originalClient);
      JikanFallbacks.userUpdates = (_, __, ___) async =>
          AnimeUserUpdatesResponse(
            data: const [],
            pagination: Pagination(hasNextPage: false),
          );
      JikanClient.instance = JikanClient(
        client: MockClient((_) async => http.Response(
              jsonEncode({
                'data': [
                  {
                    'user': {
                      'username': 'frieren_fan',
                      'url': 'https://myanimelist.net/profile/frieren_fan',
                      'images': {'jpg': {'image_url': ''}},
                    },
                    'score': 10,
                    'status': 'Completed',
                    'episodes_seen': 28,
                    'episodes_total': 28,
                    'date': '2026-11-28T10:00:00+00:00',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            )),
        minInterval: Duration.zero,
      );

      await tester.pumpWidget(_app(const UserUpdatesPage(
        id: 52991,
        category: 'anime',
        horizPadding: 15,
      )));
      await tester.pumpAndSettle();

      expect(find.text('frieren_fan'), findsOneWidget);
    });
  });

  group('List airing info toggle & Quick Edit dismiss speed', () {
    testWidgets('Spacious List gates airing text on showAiringInfo', (tester) async {
      final now = DateTime.utc(2026, 11, 27, 12, 0);
      final entry = ListEntryView(
        id: 52991,
        category: 'anime',
        title: 'Frieren',
        total: 28,
        progress: 10,
        status: ListEntryStatus.current,
        releaseState: ReleaseState.releasing,
        nextEpisode: 11,
        nextAiringAt: now.add(const Duration(days: 2, hours: 4)),
      );
      final busy = ValueNotifier<Set<int>>(const {});
      addTearDown(busy.dispose);
      final actions = EntryActions(
        onOpen: (_) {},
        onEdit: null,
        onStep: null,
        canStep: (_) => false,
        busy: busy,
      );

      final expectedAiring = airingText(entry, now, 'en')!;
      expect(expectedAiring, contains('in 2 d 4 h'));

      await tester.pumpWidget(_app(SizedBox(
        width: 360,
        height: listRowExtent(DisplaySubType.spacious),
        child: EntryListTile(
          entry: entry,
          subType: DisplaySubType.spacious,
          actions: actions,
          style: const EntryCardStyle(showAiringInfo: false),
          now: now,
          locale: 'en',
        ),
      )));
      expect(find.text(expectedAiring), findsNothing);

      await tester.pumpWidget(_app(SizedBox(
        width: 360,
        height: listRowExtent(DisplaySubType.spacious),
        child: EntryListTile(
          entry: entry,
          subType: DisplaySubType.spacious,
          actions: actions,
          style: const EntryCardStyle(showAiringInfo: true),
          now: now,
          locale: 'en',
        ),
      )));
      expect(find.text(expectedAiring), findsOneWidget);
    });

    test('editSwipeDismissSpeed raised to 1400 px/s', () {
      expect(editSwipeDismissSpeed, 1400);
      expect(editSwipeFor(dy: 50, velocity: 1000, expanded: true), EditSwipe.collapse);
      expect(editSwipeFor(dy: 50, velocity: 1450, expanded: true), EditSwipe.dismiss);
    });
  });

  group('Debug API override wiring for Reviews, Recommendations, Forums & Featured', () {
    test('ReviewsFeed, JikanApi.getAnimeForum, and JikanDetailSupplement obey debug override',
        () async {
      final originalClient = JikanClient.instance;
      final originalSource = JikanSource.instance;
      addTearDown(() async {
        JikanClient.instance = originalClient;
        JikanSource.instance = originalSource;
        FeaturedArticles.reset();
        JikanFallbacks.reset();
      });

      final prefs = await SharedPreferences.getInstance();
      final jikanUrls = <Uri>[];
      final tenraiUrls = <Uri>[];
      final tenrai = TenraiClient(
        client: MockClient((req) async {
          tenraiUrls.add(req.url);
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'mal_id': 99,
                  'title': 'Tenrai Ep 1 Discussion',
                  'author_username': 'tenrai_user',
                  'comments': 5,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
        minInterval: Duration.zero,
      );
      final source = JikanSource(tenrai: tenrai, probe: () async => true);
      await source.start(prefs);
      JikanSource.instance = source;
      JikanClient.instance = JikanClient(
        client: MockClient((req) async {
          jikanUrls.add(req.url);
          if (req.url.path.endsWith('/reviews')) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'reviewId': 1,
                    'username': 'edge_reviewer',
                    'reviewText': 'Great show from jikan-edge',
                    'score': 9,
                  },
                ],
                'pagination': {'hasNextPage': false},
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.url.path.endsWith('/recommendations')) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'entry': {
                      'malId': 40882,
                      'title': 'Dungeon Meshi',
                      'imageUrl': 'https://cdn.myanimelist.net/images/anime/1/1.jpg',
                    },
                    'votes': 42,
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.url.path.endsWith('/pictures')) {
            return http.Response(
              jsonEncode({'data': []}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.url.path.endsWith('/forum')) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'malId': 77,
                    'title': 'jikan-edge Forum Topic',
                    'authorUsername': 'edge_user',
                    'comments': 12,
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(
            jsonEncode({
              'data': {
                'malId': 52991,
                'title': 'Frieren (jikan-edge)',
                'synopsis': 'Loaded from jikan-edge full',
                'score': 9.29,
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
        source: source,
        minInterval: Duration.zero,
      );

      // Fail if MAL HTML fallbacks are accidentally invoked while overridden.
      JikanFallbacks.reviewsQuery = (_, __, ___,
          {sort, filterCheck, preliminary, spoiler}) async {
        throw StateError('MAL reviews should not run under jikan-edge override');
      };
      JikanFallbacks.forum = (_, __) async {
        throw StateError('MAL forum should not run under jikan-edge override');
      };

      await source.setDebugOverride(DebugApiOverride.jikanEdge);

      // Reviews
      final feed = ReviewsFeed(id: 52991, category: 'anime');
      addTearDown(feed.dispose);
      await feed.start();
      expect(feed.reviews, hasLength(1));
      expect(feed.reviews.first.user?.username, 'edge_reviewer');

      // Forums (jikan-edge)
      final edgeForum =
          await JikanApi().getAnimeForum(52991, AnimeForumFilter.all);
      expect(edgeForum.data.single.title, 'jikan-edge Forum Topic');

      // Details MalAnime + Recommendations
      final detail = await JikanDetailSupplement.loadMalAnime('anime', 52991);
      expect(detail.title, 'Frieren (jikan-edge)');
      expect(detail.recommendations, hasLength(1));
      expect(detail.recommendations!.first.animenode.title, 'Dungeon Meshi');

      final fullRecs =
          await JikanDetailSupplement.loadRecommendationsForFullPage('anime', 52991);
      expect(fullRecs, hasLength(1));
      expect((fullRecs.first['relatedNode'] as Map)['title'], 'Dungeon Meshi');

      // Featured articles explicitly report unsupported under jikan-edge
      await expectLater(
        FeaturedArticles.load(52991, 'anime', 'Frieren'),
        throwsStateError,
      );

      // Forums (Tenrai uses ?filter=episode)
      await source.setDebugOverride(DebugApiOverride.tenrai);
      final tenraiForum =
          await JikanApi().getAnimeForum(52991, AnimeForumFilter.all);
      expect(tenraiForum.data.single.title, 'Tenrai Ep 1 Discussion');
      expect(tenraiUrls.single.queryParameters['filter'], 'episode');
    });
  });
}
