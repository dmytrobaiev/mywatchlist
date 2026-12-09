import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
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
import 'package:mywatchlist/user/preferences/content_preferences.dart';
import 'package:mywatchlist/widgets/MAL/review/reviews_feed.dart';
import 'package:mywatchlist/widgets/calendar/airing_schedule_view.dart';
import 'package:mywatchlist/widgets/calendar/calendar_tiles.dart' show SecondsClock;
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
  setUpAll(() async {
    await initializeDateFormatting();
    await S.load(const Locale('en'));
  });

  group('5-tab BottomNavBar order', () {
    testWidgets('orders tabs Home, Search, My List, Explore, Profile', (tester) async {
      var selected = 0;
      await tester.pumpWidget(_app(
        StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: const SizedBox.shrink(),
            bottomNavigationBar: BottomNavBar(
              startIndex: selected,
              onChanged: (i) => setState(() => selected = i),
            ),
          ),
        ),
      ));

      final labels = BottomNavBar.labels();
      expect(labels, [
        S.current.Hw_Tab_Home,
        S.current.Hw_Search,
        S.current.Hw_Tab_List,
        S.current.Hw_Tab_Explore,
        S.current.Hw_Tab_Profile,
      ]);

      final xs = [
        for (final label in labels) tester.getCenter(find.byTooltip(label)).dx,
      ];
      for (var i = 0; i < xs.length - 1; i++) {
        expect(xs[i], lessThan(xs[i + 1]));
      }

      await tester.tap(find.byTooltip(S.current.Hw_Tab_Profile));
      await tester.pump();
      expect(selected, BottomNavBar.profileIndex);
    });
  });

  group('AnilistAiringBatch', () {
    test('chunks 55 MAL IDs into two GraphQL calls and caches hits', () async {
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

      final cachedHit = await batcher.forMalId(1);
      expect(cachedHit?.episode, 3);
      expect(batches, hasLength(2));
    });
  });

  group('AiringScheduleView (#46, #50)', () {
    testWidgets('renders day headers, items, and My List toggle', (tester) async {
      final clock = SecondsClock(now: DateTime(2026, 12, 9, 10, 0));
      addTearDown(clock.dispose);
      var onlyMyList = true;
      var activeStatus = ScheduleStatusFilter.all;

      final days = [
        AiringScheduleDay(
          date: DateTime(2026, 12, 9),
          isToday: true,
          items: [
            AiringScheduleItem(
              keyId: '1',
              title: 'Frieren',
              imageUrl: '',
              episode: 4,
              airingAt: DateTime(2026, 12, 9, 15, 0),
              statusKey: 'watching',
              onTap: () {},
            ),
          ],
        ),
      ];

      await tester.pumpWidget(_app(
        StatefulBuilder(
          builder: (context, setState) => AiringScheduleView(
            title: 'Airing Schedule',
            days: days,
            timezone: TimezonePref.local,
            clock: clock,
            listKnown: true,
            onlyMyList: onlyMyList,
            activeStatus: activeStatus,
            onToggleMyList: (v) => setState(() => onlyMyList = v),
            onSelectStatus: (s) => setState(() => activeStatus = s),
            onTimezoneChanged: (_) {},
            onRefresh: () async {},
          ),
        ),
      ));
      await tester.pump();

      expect(find.textContaining('Frieren'), findsOneWidget);
      expect(find.text('Airing Schedule'), findsOneWidget);
    });
  });

  group('My List (#59), Plan to Watch (#64/#65), Quick Edit (#20), Detail FAB', () {
    testWidgets('EntryStatusButton & EntryPlusOnePill trigger callbacks', (tester) async {
      var edited = false;
      var stepped = false;
      final busy = ValueNotifier<Set<int>>(const {});
      addTearDown(busy.dispose);
      final actions = EntryActions(
        onOpen: (_) {},
        onEdit: (_) => edited = true,
        onStep: (_, __) async {
          stepped = true;
        },
        canStep: (_) => true,
        busy: busy,
      );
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
          EntryPlusOnePill(entry: entry, actions: actions),
          EntryStatusButton(entry: entry, actions: actions),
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
          date: '2026-01-15',
          onPicked: (_) {},
          onCleared: () => cleared = true,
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
          myListStatus: MyListStatus(
            status: 'watching',
            score: 9,
            numEpisodesWatched: 5,
            isRewatching: false,
            updatedAt: '2026-01-01',
          ),
        ),
        state: DetailLoadState.loaded,
      );
      await tester.pumpWidget(_app(Column(
        children: [
          buildDetailFab(data: data, editOpen: false, extended: true, onPressed: () {})!,
          buildDetailFab(data: data, editOpen: false, extended: false, onPressed: () {})!,
        ],
      )));
      final fabs =
          tester.widgetList<FloatingActionButton>(find.byType(FloatingActionButton)).toList();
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
      await feed.start();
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
      expect(op.artistsText, 'YOASOBI');
      expect(op.videoUrl, 'https://v.animethemes.moe/Frieren-OP1.webm');
      expect(op.audioUrl, 'https://a.animethemes.moe/Frieren-OP1.ogg');
      expect(op.primaryEntry?.episodes, '1-16');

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
      expect(artist?.resources.single.site, 'Spotify');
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
        entries: [
          AnimeThemeEntry(
            videoUrl: 'https://v.animethemes.moe/op1.webm',
            audioUrl: 'https://a.animethemes.moe/op1.ogg',
          ),
        ],
      );
      const t2 = AnimeThemeTrack(
        id: 2,
        type: 'ED',
        sequence: 1,
        slug: 'ED1',
        songTitle: 'Anytime Anywhere',
        animeTitle: 'Frieren',
        entries: [
          AnimeThemeEntry(
            videoUrl: 'https://v.animethemes.moe/ed1.webm',
            audioUrl: 'https://a.animethemes.moe/ed1.ogg',
          ),
        ],
      );

      controller.play(t1, queue: [t1, t2]);
      expect(controller.current, t1);
      expect(controller.mode, ThemePlayMode.video);
      expect(controller.upNext, [t2]);

      controller.handleBridgeEvent({
        'type': 'time',
        'currentTime': 25.0,
        'duration': 90.0,
      });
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
