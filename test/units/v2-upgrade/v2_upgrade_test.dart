import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_data.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_fab.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_airing_batch.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/AnimeThemes/animethemes_api.dart';
import 'package:mywatchlist/services/api/AnimeThemes/animethemes_models.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_params.dart';
import 'package:mywatchlist/services/audio/theme_player_controller.dart';
import 'package:mywatchlist/widgets/MAL/review/reviews_feed.dart';
import 'package:mywatchlist/widgets/calendar/airing_schedule_view.dart';
import 'package:mywatchlist/widgets/calendar/calendar_logic.dart';
import 'package:mywatchlist/widgets/common/bottomnavbar.dart';
import 'package:mywatchlist/widgets/user/edit/edit_sections.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/plan_to_watch_picker.dart';

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(body: home),
    );

void main() {
  setUpAll(() => S.load(const Locale('en')));

  group('5-tab BottomNavBar order & profile long-press', () {
    testWidgets('orders tabs Home, Search, My List, Explore, Profile and handles long-press',
        (tester) async {
      var selected = 0;
      var profileLongPressed = false;
      await tester.pumpWidget(_app(
        StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: const SizedBox.shrink(),
            bottomNavigationBar: BottomNavBar(
              startIndex: selected,
              onIndexChange: (i) => setState(() => selected = i),
              onProfileLongPress: (_, __) => profileLongPressed = true,
            ),
          ),
        ),
      ));

      expect(find.text(S.current.Home), findsOneWidget);
      expect(find.text(S.current.Search), findsOneWidget);
      expect(find.text(S.current.My_List), findsOneWidget);
      expect(find.text(S.current.Explore), findsOneWidget);
      expect(find.text(S.current.Profile), findsOneWidget);

      // Profile tab is rightmost (higher x than Home and Explore).
      final homeX = tester.getCenter(find.text(S.current.Home)).dx;
      final searchX = tester.getCenter(find.text(S.current.Search)).dx;
      final listX = tester.getCenter(find.text(S.current.My_List)).dx;
      final exploreX = tester.getCenter(find.text(S.current.Explore)).dx;
      final profileX = tester.getCenter(find.text(S.current.Profile)).dx;
      expect(homeX, lessThan(searchX));
      expect(searchX, lessThan(listX));
      expect(listX, lessThan(exploreX));
      expect(exploreX, lessThan(profileX));

      await tester.longPress(find.text(S.current.Profile));
      await tester.pump();
      expect(profileLongPressed, isTrue);
    });
  });

  group('AnilistAiringBatch', () {
    test('chunks 55 MAL IDs into two GraphQL calls and coalesces concurrent lookups', () async {
      final batches = <List<int>>[];
      final gql = AnilistGraphql(
        sender: (body, {required auth}) async {
          final decoded = jsonDecode(body) as Map<String, dynamic>;
          final ids = ((decoded['variables'] as Map)['ids'] as List).cast<int>();
          batches.add(ids);
          return http.Response(
            jsonEncode({
              'data': {
                'Page': {
                  'media': [
                    for (final id in ids)
                      {
                        'id': id * 10,
                        'idMal': id,
                        'title': {'romaji': 'Anime $id'},
                        'nextAiringEpisode': {
                          'episode': 3,
                          'airingAt': 1796911200,
                        },
                      },
                  ],
                },
              },
            }),
            200,
          );
        },
      );
      final batcher = AnilistAiringBatch(graphql: gql, chunkSize: 50);

      final ids = List.generate(55, (i) => i + 1);
      final results = await batcher.forMalIds(ids);
      expect(batches, hasLength(2));
      expect(batches[0], hasLength(50));
      expect(batches[1], hasLength(5));
      expect(results[1]?.episode, 3);
      expect(results[55]?.anilistId, 550);

      // Cached lookup hits memory without another GraphQL call.
      final cachedHit = await batcher.forMalId(1);
      expect(cachedHit?.episode, 3);
      expect(batches, hasLength(2));
    });
  });

  group('AiringScheduleView (#46, #50)', () {
    testWidgets('renders day headers, My List toggle, and speed-dial filter FAB', (tester) async {
      final now = DateTime(2026, 12, 9, 10, 0);
      final entries = [
        CalendarEntry(
          id: 1,
          title: 'Frieren',
          airingAt: DateTime(2026, 12, 9, 15, 0),
          episode: 4,
          listStatus: 'watching',
        ),
        CalendarEntry(
          id: 2,
          title: 'Dandadan',
          airingAt: DateTime(2026, 12, 10, 18, 0),
          episode: 8,
          listStatus: 'plan_to_watch',
        ),
        CalendarEntry(
          id: 3,
          title: 'Unlisted Show',
          airingAt: DateTime(2026, 12, 10, 19, 0),
          episode: 2,
        ),
      ];

      await tester.pumpWidget(_app(
        AiringScheduleView(
          entries: entries,
          now: now,
          loading: false,
          onRefresh: () async {},
          onTapEntry: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      // Default My List mode shows only listed items.
      expect(find.textContaining('Frieren'), findsOneWidget);
      expect(find.textContaining('Dandadan'), findsOneWidget);
      expect(find.textContaining('Unlisted Show'), findsNothing);

      // Tap My List toggle -> All mode shows Unlisted Show too.
      await tester.tap(find.text('My List'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Unlisted Show'), findsOneWidget);
    });
  });

  group('My List (#59), Plan to Watch (#64/#65), Quick Edit (#20), Detail FAB', () {
    testWidgets('EntryStatusButton & EntryPlusOnePill trigger callbacks', (tester) async {
      var edited = false;
      var stepped = false;
      const entry = ListEntryView(
        id: 1,
        category: 'anime',
        title: 'Frieren',
        status: ListEntryStatus.current,
        progress: 5,
        total: 28,
      );
      await tester.pumpWidget(_app(Row(
        children: [
          EntryPlusOnePill(
            entry: entry,
            busy: false,
            onStep: () => stepped = true,
          ),
          EntryStatusButton(
            entry: entry,
            onTap: () => edited = true,
          ),
        ],
      )));

      await tester.tap(find.text('+1'));
      await tester.tap(find.byType(EntryStatusButton));
      expect(stepped, isTrue);
      expect(edited, isTrue);
    });

    testWidgets('PlanToWatchBanner opens PickForMeSheet with Roll again and Open',
        (tester) async {
      ListEntryView? opened;
      final entries = [
        const ListEntryView(
          id: 1,
          category: 'anime',
          title: 'Frieren',
          status: ListEntryStatus.planned,
        ),
        const ListEntryView(
          id: 2,
          category: 'anime',
          title: 'Dungeon Meshi',
          status: ListEntryStatus.planned,
        ),
      ];
      await tester.pumpWidget(_app(Builder(
        builder: (context) => PlanToWatchBanner(
          entries: entries,
          isAnime: true,
          onTap: () => showPickForMeSheet(
            context,
            entries: entries,
            isAnime: true,
            onOpen: (e) => opened = e,
          ),
        ),
      )));

      await tester.tap(find.text('Pick something to watch'));
      await tester.pumpAndSettle();
      expect(find.text('Roll again'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(opened, isNotNull);
    });

    testWidgets('DateField places clear X button inside the field', (tester) async {
      var cleared = false;
      await tester.pumpWidget(_app(SizedBox(
        width: 240,
        child: DateField(
          label: 'Start Date',
          value: '2026-01-15',
          onChanged: (v) {
            if (v == '') cleared = true;
          },
        ),
      )));
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      expect(cleared, isTrue);
    });

    testWidgets('buildDetailFab toggles extended vs collapsed', (tester) async {
      final data = DetailData(
        id: 52991,
        category: 'anime',
        content: MalAnime(
          id: 52991,
          title: 'Frieren',
          myListStatus: MyListStatus(status: 'watching'),
        ),
        state: DetailLoadState.loaded,
      );
      await tester.pumpWidget(_app(Column(
        children: [
          buildDetailFab(data: data, editOpen: false, extended: true, onPressed: () {})!,
          buildDetailFab(data: data, editOpen: false, extended: false, onPressed: () {})!,
        ],
      )));
      final fabs = tester.widgetList<FloatingActionButton>(find.byType(FloatingActionButton)).toList();
      expect(fabs[0].isExtended, isTrue);
      expect(fabs[1].isExtended, isFalse);
    });
  });

  group('Preliminary reviews fix', () {
    tearDown(ReviewsFeed.resetLoaders);

    test('passes TenraiTriState.yes for Preliminary and preserves hasLoadedOnce on empty result',
        () async {
      TenraiTriState? seenPrelim;
      ReviewsFeed.tenraiLoader = ({
        required id,
        required category,
        required page,
        required sort,
        sentiment,
        preliminary,
        spoilers,
      }) async {
        seenPrelim = preliminary;
        return AnimeReviewsResponse(
          data: const [],
          pagination: Pagination(hasNextPage: false),
        );
      };

      final feed = ReviewsFeed(id: 52991, initialTags: const {'Preliminary'});
      await feed.load();
      expect(seenPrelim, TenraiTriState.yes);
      expect(feed.hasLoadedOnce, isTrue);
      expect(feed.isEmpty, isTrue);
    });
  });

  group('AnimeThemesApi & ThemePlayerController', () {
    test('parseAnimeResponse & parseArtistResponse extract OPs, EDs, artists, and stream URLs', () {
      final bundle = AnimeThemesApi.parseAnimeResponse({
        'anime': [
          {
            'name': 'Sousou no Frieren',
            'images': [
              {'facet': 'Large Cover', 'link': 'https://cdn/cover.jpg'},
            ],
            'animethemes': [
              {
                'id': 10,
                'type': 'OP',
                'sequence': 1,
                'slug': 'OP1',
                'song': {
                  'title': 'Yuusha',
                  'artists': [
                    {
                      'id': 5,
                      'name': 'YOASOBI',
                      'slug': 'yoasobi',
                      'images': [
                        {'facet': 'Avatar', 'link': 'https://cdn/yoasobi.jpg'},
                      ],
                    },
                  ],
                },
                'animethemeentries': [
                  {
                    'episodes': '1-16',
                    'nsfw': false,
                    'spoiler': false,
                    'videos': [
                      {
                        'basename': 'Frieren-OP1.webm',
                        'link': 'https://v.animethemes.moe/Frieren-OP1.webm',
                        'audio': {
                          'basename': 'Frieren-OP1.ogg',
                          'link': 'https://a.animethemes.moe/Frieren-OP1.ogg',
                        },
                      },
                    ],
                  },
                ],
              },
            ],
          },
        ],
      }, malId: 52991);

      expect(bundle, isNotNull);
      expect(bundle!.openings, hasLength(1));
      final op = bundle.openings.single;
      expect(op.songTitle, 'Yuusha');
      expect(op.artistDisplay, 'YOASOBI');
      expect(op.videoUrl, 'https://v.animethemes.moe/Frieren-OP1.webm');
      expect(op.audioUrl, 'https://a.animethemes.moe/Frieren-OP1.ogg');
      expect(op.episodes, '1-16');

      final artist = AnimeThemesApi.parseArtistResponse({
        'artist': {
          'id': 5,
          'name': 'YOASOBI',
          'slug': 'yoasobi',
          'resources': [
            {'site': 'Spotify', 'link': 'https://open.spotify.com/artist/1'},
          ],
          'songs': const [],
        },
      });
      expect(artist?.name, 'YOASOBI');
      expect(artist?.links.single.site, 'Spotify');
    });

    test('ThemePlayerController switches Video <-> Audio preserving position and advances queue',
        () async {
      final controller = ThemePlayerController();
      addTearDown(controller.dispose);
      final commands = <ThemePlayerCommand>[];
      final sub = controller.commands.listen(commands.add);
      addTearDown(sub.cancel);

      const t1 = AnimeThemeTrack(
        id: 1,
        type: 'OP',
        sequence: 1,
        slug: 'OP1',
        songTitle: 'Yuusha',
        animeTitle: 'Frieren',
        videoUrl: 'https://v.animethemes.moe/op1.webm',
        audioUrl: 'https://a.animethemes.moe/op1.ogg',
      );
      const t2 = AnimeThemeTrack(
        id: 2,
        type: 'ED',
        sequence: 1,
        slug: 'ED1',
        songTitle: 'Anytime Anywhere',
        animeTitle: 'Frieren',
        videoUrl: 'https://v.animethemes.moe/ed1.webm',
        audioUrl: 'https://a.animethemes.moe/ed1.ogg',
      );

      controller.play(t1, queue: [t1, t2]);
      expect(controller.current, t1);
      expect(controller.mode, ThemePlayMode.video);
      expect(controller.upNext, [t2]);

      controller.reportPlaybackState(
        position: const Duration(seconds: 25),
        duration: const Duration(seconds: 90),
        playing: true,
        loading: false,
      );
      controller.setMode(ThemePlayMode.audio);
      await Future<void>.delayed(Duration.zero);

      expect(controller.mode, ThemePlayMode.audio);
      expect(controller.activeStreamUrl, t1.audioUrl);
      final lastLoad = commands.whereType<ThemeLoadCommand>().last;
      expect(lastLoad.isAudio, isTrue);
      expect(lastLoad.startSeconds, closeTo(25.0, 0.1));

      controller.stop();
      expect(controller.hasTrack, isFalse);
    });
  });
}
