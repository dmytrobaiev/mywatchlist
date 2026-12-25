import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/relations/anilist_relations_service.dart';
import 'package:mywatchlist/services/api/relations/relations_timeline_model.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/relations/relations_summary_card.dart';
import 'package:mywatchlist/widgets/relations/relations_timeline_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(Widget child) => MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(body: child),
    );

RelationEntry _entry({
  required int anilistId,
  int? malId,
  required String title,
  String category = 'anime',
  String format = 'TV',
  int? episodes = 12,
  int? chapters,
  String status = 'FINISHED',
  int? year,
  int? month,
  String? relationType,
  bool isMainStory = false,
}) =>
    RelationEntry(
      anilistId: anilistId,
      malId: malId,
      category: category,
      title: title,
      format: format,
      episodes: category == 'anime' ? episodes : null,
      chapters: category == 'manga' ? (chapters ?? 24) : null,
      status: status,
      startDate: RelationDate(year: year, month: month),
      coverUrl: 'https://example.com/$anilistId.jpg',
      relationType: relationType,
      isMainStory: isMainStory,
    );

RelationsTimeline _sampleTimeline() {
  final nodes = <int, RelationEntry>{
    1: _entry(anilistId: 1, malId: 101, title: 'Season 1', year: 2020, month: 4, episodes: 24),
    2: _entry(
      anilistId: 2,
      malId: 102,
      title: 'OVA Special',
      format: 'OVA',
      year: 2021,
      month: 2,
      episodes: 1,
    ),
    3: _entry(
      anilistId: 3,
      malId: 103,
      title: 'Chibi Spin-off',
      format: 'SPECIAL',
      year: 2021,
      month: 8,
      episodes: 6,
    ),
    4: _entry(anilistId: 4, malId: 104, title: 'Season 2', year: 2022, month: 10, episodes: 12),
    5: _entry(
      anilistId: 5,
      malId: 105,
      title: 'Final Movie',
      format: 'MOVIE',
      status: 'NOT_YET_RELEASED',
      year: 2027,
      episodes: 1,
    ),
    6: _entry(
      anilistId: 6,
      malId: 106,
      title: 'Mystery Spin-off',
      format: 'TV',
      status: 'NOT_YET_RELEASED',
      episodes: null,
    ),
  };
  final edges = const [
    RelationEdge(fromId: 1, toId: 4, relationType: 'SEQUEL'),
    RelationEdge(fromId: 4, toId: 5, relationType: 'SEQUEL'),
    RelationEdge(fromId: 1, toId: 2, relationType: 'SIDE_STORY'),
    RelationEdge(fromId: 1, toId: 3, relationType: 'SPIN_OFF'),
    RelationEdge(fromId: 4, toId: 6, relationType: 'SPIN_OFF'),
  ];
  return buildRelationsTimeline(
    nodes: nodes,
    edges: edges,
    rootAnilistId: 1,
    category: 'anime',
    now: DateTime(2026, 12, 25),
  );
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting();
    await S.load(const Locale('en'));
  });

  setUp(() {
    ListStatusCache.instance.resetForTest();
  });

  tearDown(() {
    ListStatusCache.instance.resetForTest();
  });

  group('buildRelationsTimeline', () {
    test('orders main story spine, groups inter-season detours, and inserts Today divider', () {
      final timeline = _sampleTimeline();
      expect(timeline.mainStory.map((e) => e.title), [
        'Season 1',
        'Season 2',
        'Final Movie',
      ]);
      expect(timeline.firstYear, 2020);
      expect(timeline.lastYear, 2027);
      expect(timeline.totalCount, 6);

      // Sequence: Season 1 -> DetourGroup(OVA, Chibi) -> Season 2 -> Today -> Final Movie -> Upcoming DetourGroup(Mystery)
      expect(timeline.items.length, 6);
      expect(timeline.items[0], isA<TimelineMainItem>());
      expect(timeline.items[1], isA<TimelineDetourItem>());
      final betweenS1AndS2 = (timeline.items[1] as TimelineDetourItem).group;
      expect(betweenS1AndS2.entries.map((e) => e.title), ['OVA Special', 'Chibi Spin-off']);
      expect(betweenS1AndS2.entries.map((e) => e.relationType), ['SIDE_STORY', 'SPIN_OFF']);

      expect(timeline.items[2], isA<TimelineMainItem>());
      expect(timeline.items[3], isA<TimelineTodayDivider>());
      expect(timeline.items[4], isA<TimelineMainItem>());
      expect((timeline.items[4] as TimelineMainItem).upcoming, isTrue);
      expect(timeline.items[5], isA<TimelineDetourItem>());
      expect((timeline.items[5] as TimelineDetourItem).group.upcoming, isTrue);
    });

    test('computes main-entry progress and up next accurately', () {
      final timeline = _sampleTimeline();
      final progress = computeRelationsProgress(
        timeline,
        statusOf: (malId) => switch (malId) {
          101 => const CachedListStatus(status: 'completed', progress: 24),
          104 => const CachedListStatus(status: 'watching', progress: 5),
          _ => null,
        },
      );
      expect(progress.completedMain, 1);
      expect(progress.totalMain, 3);
      expect(progress.watchedUnits, 29);
      expect(progress.totalUnits, 37);
      expect(progress.upNext?.malId, 104);

      // upNextMainFor skips already-completed main entries and returns the
      // earliest unwatched main-route entry in release order.
      expect(
        timeline
            .upNextMainFor(
              101,
              statusOf: (malId) => switch (malId) {
                101 => const CachedListStatus(status: 'completed', progress: 24),
                104 => const CachedListStatus(status: 'completed', progress: 12),
                _ => null,
              },
            )
            ?.malId,
        105,
      );
      // When all main entries are completed, upNextMainFor returns null.
      expect(
        timeline.upNextMainFor(
          101,
          statusOf: (_) => const CachedListStatus(status: 'completed', progress: 1),
        ),
        isNull,
      );
    });

    test('includes SPECIAL finales directly chained by SEQUEL in mainStory', () {
      final nodes = <int, RelationEntry>{
        1: _entry(anilistId: 1, malId: 101, title: 'Final Season P2', year: 2022, episodes: 12),
        2: _entry(
          anilistId: 2,
          malId: 102,
          title: 'The Final Chapters',
          format: 'SPECIAL',
          year: 2023,
          episodes: 2,
        ),
      };
      final timeline = buildRelationsTimeline(
        nodes: nodes,
        edges: const [RelationEdge(fromId: 1, toId: 2, relationType: 'SEQUEL')],
        rootAnilistId: 1,
        category: 'anime',
        now: DateTime(2026, 12, 25),
      );
      expect(timeline.mainStory.map((e) => e.title), ['Final Season P2', 'The Final Chapters']);
    });

    test('excludes MUSIC entries, keeps OVA prequels as detours, and keeps release order monotonic', () {
      final nodes = <int, RelationEntry>{
        1: _entry(anilistId: 1, malId: 101, title: 'Shingeki no Kyojin', year: 2013, month: 4, episodes: 25),
        2: _entry(
          anilistId: 2,
          malId: 102,
          title: 'Shingeki no Kyojin Gaiden: Kuinaki Sentaku',
          format: 'OVA',
          year: 2014,
          month: 12,
          episodes: 2,
        ),
        3: _entry(anilistId: 3, malId: 103, title: 'Shingeki no Kyojin Season 2', year: 2017, month: 4, episodes: 12),
        4: _entry(
          anilistId: 4,
          malId: 104,
          title: 'Theme Music Video',
          format: 'MUSIC',
          year: 2013,
          month: 7,
          episodes: 1,
        ),
      };
      final timeline = buildRelationsTimeline(
        nodes: nodes,
        edges: const [
          RelationEdge(fromId: 1, toId: 2, relationType: 'PREQUEL'),
          RelationEdge(fromId: 2, toId: 1, relationType: 'SEQUEL'),
          RelationEdge(fromId: 1, toId: 3, relationType: 'SEQUEL'),
          RelationEdge(fromId: 1, toId: 4, relationType: 'OTHER'),
        ],
        rootAnilistId: 1,
        category: 'anime',
        now: DateTime(2026, 12, 25),
      );
      expect(timeline.mainStory.map((e) => e.title), [
        'Shingeki no Kyojin',
        'Shingeki no Kyojin Season 2',
      ]);
      expect(timeline.franchiseTitle, 'Shingeki no Kyojin');
      expect(timeline.allEntries.any((e) => e.format == 'MUSIC'), isFalse);
      expect(
        timeline.allEntries.any((e) => e.title.contains('Kuinaki Sentaku') && !e.isMainStory),
        isTrue,
      );

      // In-universe TV prequel released later (Fate/Zero 2011 -> Fate/stay night 2006)
      // stays sorted in chronological release order rather than jumping backwards.
      final fateTimeline = buildRelationsTimeline(
        nodes: <int, RelationEntry>{
          10: _entry(anilistId: 10, malId: 356, title: 'Fate/stay night', year: 2006, month: 1, episodes: 24),
          11: _entry(anilistId: 11, malId: 10087, title: 'Fate/Zero', year: 2011, month: 10, episodes: 13),
        },
        edges: const [
          RelationEdge(fromId: 10, toId: 11, relationType: 'PREQUEL'),
          RelationEdge(fromId: 11, toId: 10, relationType: 'SEQUEL'),
        ],
        rootAnilistId: 10,
        category: 'anime',
        now: DateTime(2026, 12, 25),
      );
      expect(fateTimeline.mainStory.map((e) => e.title), ['Fate/stay night', 'Fate/Zero']);
    });

    test('merges AniList-split sequel parts with null malId into the parent MAL entry', () {
      final nodes = <int, RelationEntry>{
        1: _entry(anilistId: 1, malId: 48583, title: 'Shingeki no Kyojin: The Final Season Part 2', year: 2022, episodes: 12),
        146984: _entry(
          anilistId: 146984,
          malId: 51535,
          title: 'Shingeki no Kyojin: The Final Season - Kanketsu-hen',
          format: 'SPECIAL',
          year: 2023,
          month: 3,
          episodes: 1,
        ),
        162314: _entry(
          anilistId: 162314,
          malId: null,
          title: 'Shingeki no Kyojin: The Final Season - Kanketsu-hen (Kouhen)',
          format: 'SPECIAL',
          year: 2023,
          month: 11,
          episodes: 1,
        ),
      };
      final timeline = buildRelationsTimeline(
        nodes: nodes,
        edges: const [
          RelationEdge(fromId: 1, toId: 146984, relationType: 'SEQUEL'),
          RelationEdge(fromId: 146984, toId: 162314, relationType: 'SEQUEL'),
        ],
        rootAnilistId: 1,
        category: 'anime',
        now: DateTime(2026, 12, 25),
      );
      expect(timeline.mainStory, hasLength(2));
      expect(timeline.mainStory.last.malId, 51535);
      expect(timeline.mainStory.last.episodes, 2);
      expect(timeline.totalCount, 2);
    });
  });

  group('AnilistRelationsService', () {
    test('fetches root by idMal, performs batched BFS, ignores cross-media adaptations, and caches sibling ids',
        () async {
      var requests = 0;
      final gql = AnilistGraphql(
        sender: (body, {required bool auth}) async {
          expect(auth, isFalse);
          requests++;
          final decoded = jsonDecode(body) as Map<String, dynamic>;
          final vars = decoded['variables'] as Map<String, dynamic>;
          if (vars.containsKey('idMal')) {
            return http.Response(
              jsonEncode({
                'data': {
                  'Media': {
                    'id': 10,
                    'idMal': 501,
                    'type': 'ANIME',
                    'format': 'TV',
                    'episodes': 12,
                    'status': 'FINISHED',
                    'title': {'romaji': 'Root Anime'},
                    'startDate': {'year': 2020, 'month': 1, 'day': 10},
                    'coverImage': {'large': 'https://example.com/10.jpg'},
                    'relations': {
                      'edges': [
                        {
                          'relationType': 'SEQUEL',
                          'node': {
                            'id': 20,
                            'idMal': 502,
                            'type': 'ANIME',
                            'format': 'TV',
                            'episodes': 12,
                            'status': 'FINISHED',
                            'title': {'romaji': 'Sequel Anime'},
                            'startDate': {'year': 2021, 'month': 4, 'day': 1},
                            'coverImage': {'large': 'https://example.com/20.jpg'},
                          },
                        },
                        {
                          'relationType': 'ADAPTATION',
                          'node': {
                            'id': 99,
                            'idMal': 999,
                            'type': 'MANGA',
                            'format': 'MANGA',
                            'chapters': 100,
                            'status': 'FINISHED',
                            'title': {'romaji': 'Source Manga'},
                            'startDate': {'year': 2018, 'month': 5},
                            'coverImage': {'large': 'https://example.com/99.jpg'},
                          },
                        },
                        {
                          'relationType': 'CHARACTER',
                          'node': {
                            'id': 88,
                            'idMal': 888,
                            'type': 'ANIME',
                            'format': 'ONA',
                            'episodes': 1,
                            'status': 'FINISHED',
                            'title': {'romaji': 'Slime Crossover Gag'},
                            'startDate': {'year': 2020, 'month': 12},
                            'coverImage': {'large': 'https://example.com/88.jpg'},
                          },
                        },
                        {
                          'relationType': 'OTHER',
                          'node': {
                            'id': 77,
                            'idMal': 777,
                            'type': 'ANIME',
                            'format': 'TV',
                            'episodes': 12,
                            'status': 'FINISHED',
                            'title': {'romaji': 'Unrelated Collab TV'},
                            'startDate': {'year': 2021, 'month': 1},
                            'coverImage': {'large': 'https://example.com/77.jpg'},
                          },
                        },
                      ],
                    },
                  },
                },
              }),
              200,
            );
          }
          // Batch query for id 20 returning a side story id 30
          return http.Response(
            jsonEncode({
              'data': {
                'Page': {
                  'media': [
                    {
                      'id': 20,
                      'idMal': 502,
                      'type': 'ANIME',
                      'format': 'TV',
                      'episodes': 12,
                      'status': 'FINISHED',
                      'title': {'romaji': 'Sequel Anime'},
                      'startDate': {'year': 2021, 'month': 4, 'day': 1},
                      'coverImage': {'large': 'https://example.com/20.jpg'},
                      'relations': {
                        'edges': [
                          {
                            'relationType': 'SIDE_STORY',
                            'node': {
                              'id': 30,
                              'idMal': 503,
                              'type': 'ANIME',
                              'format': 'OVA',
                              'episodes': 1,
                              'status': 'FINISHED',
                              'title': {'romaji': 'Bonus OVA'},
                              'startDate': {'year': 2021, 'month': 12},
                              'coverImage': {'large': 'https://example.com/30.jpg'},
                            },
                          },
                        ],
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

      final service = AnilistRelationsService(
        graphql: gql,
        clock: () => DateTime(2026, 12, 25),
        maxDepth: 2,
      );

      final timeline = await service.load(malId: 501, category: 'anime');
      expect(timeline, isNotNull);
      expect(timeline!.allEntries.map((e) => e.title), containsAll(['Root Anime', 'Sequel Anime', 'Bonus OVA']));
      expect(timeline.allEntries.any((e) => e.title == 'Source Manga'), isFalse);
      expect(timeline.allEntries.any((e) => e.title == 'Slime Crossover Gag'), isFalse);
      expect(timeline.allEntries.any((e) => e.title == 'Unrelated Collab TV'), isFalse);

      // Sibling MAL id is already cached in memory with zero extra network calls.
      final callsBefore = requests;
      final cached = service.peek(malId: 502, category: 'anime');
      expect(cached, isNotNull);
      expect(requests, callsBefore);
    });
  });

  group('RelationsTimelineScreen & RelationsSummaryCard', () {
    testWidgets('RelationsTimelineScreen renders progress card, collapsed detours that expand on tap, and Today divider',
        (tester) async {
      final timeline = _sampleTimeline();
      ListStatusCache.instance.put(
        101,
        const CachedListStatus(status: 'completed', progress: 24),
        category: 'anime',
      );

      await tester.pumpWidget(_wrap(
        RelationsTimelineScreen(
          id: 101,
          category: 'anime',
          initialTimeline: timeline,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Watch order'), findsOneWidget);
      expect(find.text('1 of 3 main entries'), findsOneWidget);
      expect(find.text('24 / 37 eps'), findsOneWidget);
      expect(find.text('Up next'), findsOneWidget);
      expect(find.text('Season 1'), findsWidgets);
      expect(find.text('Season 2'), findsWidgets);

      // Detours are collapsed by default with minimal +N toggle & bare "N detours" label.
      expect(find.byIcon(Icons.call_split_rounded), findsNothing);
      expect(find.text('+2'), findsOneWidget);
      expect(find.text('2 detours'), findsOneWidget);
      expect(find.text('2 detours · side story · spin-off'), findsNothing);
      expect(find.text('OVA Special'), findsNothing);
      // Status metadata rows are omitted from timeline items.
      expect(find.text('Completed'), findsNothing);

      // Expanding the +2 toggle reveals detour cards with unified metadata.
      await tester.tap(find.text('+2'));
      await tester.pumpAndSettle();
      expect(find.text('−2'), findsOneWidget);
      expect(find.text('OVA Special'), findsOneWidget);
      expect(find.text('Side story · OVA · 1 ep · 2021'), findsOneWidget);
      expect(find.text('Chibi Spin-off'), findsOneWidget);
      expect(find.text('Spin-off · Special · 6 eps · 2021'), findsOneWidget);

      // Scroll down to verify the date divider (without "Today · ") and COMING UP,
      // then tap the focus button while the selected item (Season 1) is off-screen.
      await tester.drag(find.byType(ListView), const Offset(0, -750));
      await tester.pumpAndSettle();
      expect(find.text('Dec 2026'), findsOneWidget);
      expect(find.text('Today · Dec 2026'), findsNothing);
      expect(find.text('COMING UP'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.my_location_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Season 1'), findsWidgets);
      ListStatusCache.instance.resetForTest();
    });

    testWidgets('RelationsSummaryCard shows Related header, NOW/UP NEXT card, and falls back gracefully',
        (tester) async {
      final timeline = _sampleTimeline();
      ListStatusCache.instance.put(
        101,
        const CachedListStatus(status: 'completed', progress: 24),
        category: 'anime',
      );
      var openedTimeline = false;

      await tester.pumpWidget(_wrap(
        RelationsSummaryCard(
          id: 101,
          category: 'anime',
          loader: ({required malId, required category, bool forceRefresh = false}) async =>
              timeline,
          onOpenTimeline: (_, __) => openedTimeline = true,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Related'), findsOneWidget);
      expect(find.text('Franchise'), findsNothing);
      expect(find.byIcon(Icons.account_tree_outlined), findsNothing);
      expect(find.text('6 entries'), findsOneWidget);
      expect(find.text('NOW · 1 OF 3'), findsOneWidget);
      expect(find.text('UP NEXT'), findsOneWidget);
      expect(find.text('Season 2'), findsOneWidget);

      await tester.tap(find.text('6 entries'));
      await tester.pump();
      expect(openedTimeline, isTrue);

      // When all main entries are completed, UP NEXT is hidden.
      ListStatusCache.instance.put(
        104,
        const CachedListStatus(status: 'completed', progress: 12),
        category: 'anime',
      );
      ListStatusCache.instance.put(
        105,
        const CachedListStatus(status: 'completed', progress: 1),
        category: 'anime',
      );
      await tester.pumpAndSettle();
      expect(find.text('UP NEXT'), findsNothing);

      // Fallback when AniList returns null.
      await tester.pumpWidget(_wrap(
        RelationsSummaryCard(
          key: const ValueKey('fallback-card'),
          id: 101,
          category: 'anime',
          loader: ({required malId, required category, bool forceRefresh = false}) async => null,
          fallbackRelated: [
            RelatedAnime(
              animenode: Anime(
                id: 104,
                title: 'Fallback Sequel',
                imageUrl: '',
                score: 8.5,
                members: 1000,
              ),
              relationType: 'sequel',
              relationTypeFormatted: 'Sequel',
            ),
          ],
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Related'), findsOneWidget);
      expect(find.text('Fallback Sequel'), findsOneWidget);
      ListStatusCache.instance.resetForTest();
    });
  });
}
