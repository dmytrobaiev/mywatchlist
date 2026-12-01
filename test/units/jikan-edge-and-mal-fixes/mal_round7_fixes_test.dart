import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/detail/pages/interest_stacks_page.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/featured_section.dart';
import 'package:mywatchlist/screens/MAL/featured_screen.dart';
import 'package:mywatchlist/screens/MAL/interest_stack_detail_screen.dart';
import 'package:mywatchlist/screens/search/search_queries.dart';
import 'package:mywatchlist/screens/settings/data_source_settings.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_forum.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_animeuserupdate.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_fallbacks.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_client.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_response.dart';
import 'package:mywatchlist/services/api/jikan_source.dart';
import 'package:mywatchlist/widgets/MAL/content/animepictures.dart';
import 'package:mywatchlist/widgets/MAL/content/show_forum.dart';
import 'package:mywatchlist/widgets/MAL/content/userupdate_widget.dart';
import 'package:mywatchlist/widgets/MAL/content/videowidget.dart';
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

  group('Tenrai-primary data source & parsers (API debug removed)', () {
    test('defaults to Tenrai primary and routes Tenrai-unsupported paths to jikan-edge', () async {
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
      expect(source.active, DataSource.tenrai);

      final client = JikanClient(
        client: MockClient((req) async {
          jikanHits.add(req.url);
          return http.Response(jsonEncode({'data': []}), 200);
        }),
        source: source,
        minInterval: Duration.zero,
      );

      final catRes = await client.get(
        Uri.parse('${JikanSource.jikanBase}/anime/52991/characters'),
        useCache: false,
      );
      expect(catRes.statusCode, 200);
      expect(tenraiHits, hasLength(1));
      expect(jikanHits, isEmpty);

      final updRes = await client.get(
        Uri.parse('${JikanSource.jikanBase}/anime/52991/userupdates'),
        useCache: false,
      );
      expect(updRes.statusCode, 200);
      expect(jikanHits, hasLength(1));
      expect(source.active, DataSource.tenrai);
    });

    test('Tenrai articles, stacks list, and stack detail adapters map payloads accurately', () {
      final articlesMap = tenraiArticlesToFeaturedJson(const TenraiResponse({
        'data': [
          {
            'mal_id': 2271,
            'url': 'https://myanimelist.net/featured/2271/Soundscape',
            'title': 'Good Vibrations',
            'summary': 'Sound matters.',
            'author_username': 'MAL_Articles',
            'author_url': 'https://myanimelist.net/profile/MAL_Articles',
            'views': 72553,
            'tags': ['Spoiler'],
            'images': {
              'jpg': {'image_url': 'https://cdn.myanimelist.net/img.jpg'},
            },
          },
        ],
      }));
      final articles = articlesMap['featuredArticles'] as List;
      expect(articles, hasLength(1));
      expect((articles.first as Map)['imageUrl'], 'https://cdn.myanimelist.net/img.jpg');
      expect((articles.first as Map)['views'], 72553);

      final article = featuredArticleFromTenrai(2271, {
        'mal_id': 2271,
        'title': 'Good Vibrations',
        'summary': 'Sound matters.',
        'author_username': 'MAL_Articles',
        'published_at': '2019-01-15T13:33:00+02:00',
        'views': 72553,
        'tags': ['Spoiler'],
        'content': {'html': '<p>Body</p>'},
        'relations': {
          'anime': [
            {'mal_id': 1, 'name': 'Cowboy Bebop'},
          ],
        },
      });
      expect(article, isNotNull);
      expect(article!.content, '<p>Body</p>');
      expect(article.relatedDatabaseEntries['anime']!.single.id, 1);

      final stacks = interestStacksFromTenrai(const TenraiResponse({
        'data': [
          {
            'mal_id': 94408,
            'url': 'https://myanimelist.net/stacks/94408',
            'title': 'Chill Vibes',
            'author_username': 'alice',
            'entry_count': 33,
            'restack_count': 9,
          },
        ],
      }));
      expect(stacks.single.title, 'Chill Vibes');
      expect(stacks.single.entries, 33);

      final stackDetail = stackDetailFromTenrai({
        'mal_id': 94408,
        'stack_type': 'anime',
        'title': 'Chill Vibes',
        'description': 'Relaxing shows.',
        'created_at': '2026-11-28T11:00:00+02:00',
        'entries': [
          {
            'mal_id': 52991,
            'title': 'Sousou no Frieren',
            'type': 'TV',
            'episodes': 28,
            'aired_from_year': 2023,
            'images': {
              'jpg': {'large_image_url': 'https://cdn.myanimelist.net/frieren.jpg'},
            },
          },
        ],
      });
      expect(stackDetail, isNotNull);
      final items = stackDetail!['items'] as List;
      expect(items, hasLength(1));
      expect((items.first as Map)['imageUrl'], 'https://cdn.myanimelist.net/frieren.jpg');
    });

    testWidgets('DataSourceSettingsPage has no Debug API override section', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final source = JikanSource(probe: () async => true);
      await source.start(prefs);

      await tester.pumpWidget(_app(DataSourceSettingsPage(source: source)));
      await tester.pumpAndSettle();

      expect(find.text('Tenrai'), findsOneWidget);
      expect(find.text('Content API source'), findsNothing);
      expect(find.text('Auto (Default)'), findsNothing);
    });
  });

  group('VideoPlayerOverlayMath (adaptive swipe sensitivity & formatting)', () {
    test('swipe-to-seek spans adaptive 90 s - 180 s per full width', () {
      expect(VideoPlayerOverlayMath.seekWidthSeconds, 90.0);
      expect(VideoPlayerOverlayMath.computeDragDelta(dx: 200, width: 400), 45.0);
      expect(VideoPlayerOverlayMath.computeDragDelta(dx: -100, width: 400), -22.5);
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
      addTearDown(() {
        JikanClient.instance = originalClient;
        JikanFallbacks.reset();
      });
      JikanFallbacks.userUpdates = (_, __, ___) async =>
          AnimeUserUpdatesResponse(
            data: const [],
            pagination: Pagination(hasNextPage: false),
          );
      JikanFallbacks.mwlUserUpdates = (_, __, ___) async =>
          throw StateError('offline');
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
}
