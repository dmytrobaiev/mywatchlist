import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType, TitleLang;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_relations_service.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_response.dart';
import 'package:mywatchlist/services/api/relations/anilist_relations_service.dart';
import 'package:mywatchlist/services/api/relations/mal_relations_service.dart';
import 'package:mywatchlist/services/api/relations/relations_timeline_model.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/theme/app_themes.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/smooth_collapse.dart';
import 'package:mywatchlist/widgets/relations/relations_helpers.dart';
import 'package:mywatchlist/widgets/relations/relations_painters.dart';
import 'package:mywatchlist/widgets/relations/relations_progress_card.dart';
import 'package:mywatchlist/widgets/relations/relations_summary_card.dart';
import 'package:mywatchlist/widgets/relations/relations_timeline_screen.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart' show EntryGridCard;
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(Widget child, {ThemeData? theme}) => MaterialApp(
      theme: theme ??
          AppThemes.generateThemeData(
            seedColor: AppThemes.defaultSeedColor,
            fontFamily: AppThemes.defaultFontFamily,
            brightness: Brightness.dark,
          ),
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
  String? titleEnglish,
  String? titleNative,
  String category = 'anime',
  String format = 'TV',
  int? episodes = 12,
  int? chapters,
  int? volumes,
  int? duration,
  String? season,
  int? averageScore,
  int? nextAiringEpisode,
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
      titleEnglish: titleEnglish,
      titleNative: titleNative,
      format: format,
      episodes: category == 'anime' ? episodes : null,
      chapters: category == 'manga' ? (chapters ?? 24) : null,
      volumes: category == 'manga' ? volumes : null,
      duration: duration,
      season: season,
      averageScore: averageScore,
      nextAiringEpisode: nextAiringEpisode,
      status: status,
      startDate: RelationDate(year: year, month: month),
      coverUrl: 'https://example.com/$anilistId.jpg',
      relationType: relationType,
      isMainStory: isMainStory,
    );

RelationsTimeline _sampleTimeline({bool withCrossMedia = false}) {
  final nodes = <int, RelationEntry>{
    1: _entry(
      anilistId: 1,
      malId: 101,
      title: 'Season 1',
      titleEnglish: 'Season One English',
      year: 2020,
      month: 4,
      season: 'SPRING',
      episodes: 24,
    ),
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
    4: _entry(
      anilistId: 4,
      malId: 104,
      title: 'Season 2',
      year: 2022,
      month: 10,
      season: 'FALL',
      episodes: 12,
    ),
    5: _entry(
      anilistId: 5,
      malId: 105,
      title: 'Final Movie',
      format: 'MOVIE',
      status: 'NOT_YET_RELEASED',
      year: 2027,
      episodes: 1,
      duration: 112,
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
  final crossMedia = withCrossMedia
      ? [
          _entry(
            anilistId: 901,
            malId: 9001,
            title: 'Original Source Manga',
            category: 'manga',
            format: 'MANGA',
            chapters: 140,
            volumes: 14,
            year: 2018,
            relationType: 'SOURCE',
          ),
        ]
      : const <RelationEntry>[];

  return buildRelationsTimeline(
    nodes: nodes,
    edges: edges,
    rootAnilistId: 1,
    category: 'anime',
    crossMedia: crossMedia,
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
    SharedPreferences.setMockInitialValues({});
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
      expect(timeline.detourCount, 3);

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

    test('computes main-entry progress, caught-up state, detour counts, and up next accurately', () {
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
      expect(progress.releasedMain, 2);
      expect(progress.totalMain, 3);
      expect(progress.watchedUnits, 29);
      expect(progress.totalUnits, 37);
      expect(progress.upNext?.malId, 104);
      expect(progress.upNextIsWatching, isTrue);
      expect(progress.upNextProgress, 5);
      expect(progress.isCaughtUp, isFalse);
      expect(progress.totalDetours, 3);
      expect(progress.remainingDetours, 3);

      // Caught up when all released main entries are done and only upcoming remains.
      final caughtUp = computeRelationsProgress(
        timeline,
        statusOf: (malId) => switch (malId) {
          101 => const CachedListStatus(status: 'completed', progress: 24),
          104 => const CachedListStatus(status: 'completed', progress: 12),
          105 => const CachedListStatus(status: 'plan_to_watch', progress: 0),
          _ => null,
        },
      );
      expect(caughtUp.isCaughtUp, isTrue);
      expect(caughtUp.isFullyCompleted, isFalse);
      expect(caughtUp.upNext?.malId, 105);
      expect(caughtUp.upNextIsUpcoming, isTrue);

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

    test('resolves preferredTitle across TitleLang options with fallback', () {
      final entry = _entry(
        anilistId: 1,
        malId: 101,
        title: 'Sousou no Frieren',
        titleEnglish: "Frieren: Beyond Journey's End",
        titleNative: '葬送のフリーレン',
      );
      expect(entry.preferredTitle(TitleLang.ro), 'Sousou no Frieren');
      expect(entry.preferredTitle(TitleLang.en), "Frieren: Beyond Journey's End");
      expect(entry.preferredTitle(TitleLang.ja), '葬送のフリーレン');

      final fallback = _entry(anilistId: 2, title: 'Only Romaji');
      expect(fallback.preferredTitle(TitleLang.en), 'Only Romaji');
      expect(fallback.preferredTitle(TitleLang.ja), 'Only Romaji');
    });

    test('formats rewatching/rereading status summaries and movie runtime metadata', () {
      final anime = _entry(
        anilistId: 10,
        malId: 1010,
        title: 'Frieren',
        episodes: 28,
        season: 'FALL',
        year: 2023,
      );
      expect(
        relationStatusSummary(
          const CachedListStatus(
            status: 'completed',
            progress: 5,
            repeating: true,
          ),
          anime,
        ),
        'Rewatching · 5/28',
      );
      expect(
        relationStatusSummary(
          const CachedListStatus(status: 'completed', progress: 28),
          anime,
        ),
        'Completed',
      );

      final manga = _entry(
        anilistId: 11,
        malId: 1011,
        title: 'Frieren Manga',
        category: 'manga',
        format: 'MANGA',
        chapters: 140,
        volumes: 14,
      );
      expect(
        relationStatusSummary(
          const CachedListStatus(
            status: 'completed',
            progress: 42,
            repeating: true,
          ),
          manga,
        ),
        'Rereading · 42/140',
      );

      final movie = _entry(
        anilistId: 12,
        malId: 1012,
        title: 'Movie',
        format: 'MOVIE',
        episodes: 1,
        duration: 112,
        year: 2027,
      );
      expect(
        relationMetaSubtitle(movie, includeYear: true, includeDuration: true),
        'Movie · 2027 · 1h 52m',
      );

      final detourOva = _entry(
        anilistId: 13,
        malId: 1013,
        title: 'Detour OVA',
        format: 'OVA',
        episodes: 3,
        year: 2017,
        relationType: 'SIDE_STORY',
      );
      expect(
        relationMetaSubtitle(
          detourOva,
          includeRelationType: true,
          includeYear: true,
          includeDuration: true,
        ),
        'Side story · OVA · 2017 · 3 eps',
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

    test('includes MUSIC entries as detours, excludes CM/PV, keeps OVA prequels as detours, and keeps release order monotonic', () {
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
        5: _entry(
          anilistId: 5,
          malId: 105,
          title: 'Snickers CM',
          format: 'CM',
          year: 2013,
          month: 8,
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
          RelationEdge(fromId: 1, toId: 5, relationType: 'OTHER'),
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
      expect(
        timeline.allEntries.any((e) => e.format == 'MUSIC' && !e.isMainStory),
        isTrue,
      );
      expect(timeline.allEntries.any((e) => e.format == 'CM'), isFalse);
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

    test('preserves newly announced sequels with null malId (e.g. Ao no Hako Season 3)', () {
      final nodes = <int, RelationEntry>{
        170942: _entry(
          anilistId: 170942,
          malId: 57181,
          title: 'Ao no Hako',
          format: 'ONA',
          year: 2024,
          month: 10,
          episodes: 25,
        ),
        189123: _entry(
          anilistId: 189123,
          malId: 61323,
          title: 'Ao no Hako Season 2',
          format: 'TV',
          year: 2026,
          month: 10,
          episodes: 12,
        ),
        221678: _entry(
          anilistId: 221678,
          malId: null,
          title: 'Ao no Hako Season 3',
          format: 'TV',
          status: 'NOT_YET_RELEASED',
          year: null,
          episodes: null,
        ),
      };
      final timeline = buildRelationsTimeline(
        nodes: nodes,
        edges: const [
          RelationEdge(fromId: 170942, toId: 189123, relationType: 'SEQUEL'),
          RelationEdge(fromId: 189123, toId: 221678, relationType: 'SEQUEL'),
        ],
        rootAnilistId: 170942,
        category: 'anime',
        now: DateTime(2026, 12, 27),
      );
      expect(
        timeline.mainStory.map((e) => e.title),
        ['Ao no Hako', 'Ao no Hako Season 2', 'Ao no Hako Season 3'],
      );
      expect(timeline.hasUpcoming, isTrue);
    });
  });

  group('AnilistRelationsService', () {
    test('fetches root by idMal, performs batched BFS, keeps cross-media separate, and caches sibling ids',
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
                    'duration': 24,
                    'season': 'WINTER',
                    'averageScore': 88,
                    'status': 'FINISHED',
                    'title': {
                      'romaji': 'Root Anime',
                      'english': 'Root Anime EN',
                    },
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
                          'relationType': 'SOURCE',
                          'node': {
                            'id': 99,
                            'idMal': 999,
                            'type': 'MANGA',
                            'format': 'MANGA',
                            'chapters': 100,
                            'volumes': 12,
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

      // Cross-media SOURCE link is captured cleanly in crossMedia with enriched fields.
      expect(timeline.crossMedia, hasLength(1));
      expect(timeline.crossMedia.first.title, 'Source Manga');
      expect(timeline.crossMedia.first.category, 'manga');
      expect(timeline.crossMedia.first.relationType, 'SOURCE');

      // Enriched root fields parsed properly.
      final root = timeline.entryForMalId(501);
      expect(root?.titleEnglish, 'Root Anime EN');
      expect(root?.season, 'WINTER');
      expect(root?.duration, 24);
      expect(root?.averageScore, 88);

      // Sibling MAL id is already cached in memory with zero extra network calls.
      final callsBefore = requests;
      final cached = service.peek(malId: 502, category: 'anime');
      expect(cached, isNotNull);
      expect(cached!.crossMedia, hasLength(1));
      expect(requests, callsBefore);
    });
  });

  group('RelationsTimelineScreen & RelationsSummaryCard', () {
    testWidgets(
      'RelationsTimelineScreen renders un-sandwiched SliverAppBar header, Anime/Manga tab pills, borderless rows, detour metadata order, quick-track, and Today divider',
      (tester) async {
        final timeline = _sampleTimeline(withCrossMedia: true);
        ListStatusCache.instance.put(
          101,
          const CachedListStatus(status: 'completed', progress: 24, score: 9),
          category: 'anime',
        );
        RelationEntry? editedEntry;

        await tester.pumpWidget(_wrap(
          RelationsTimelineScreen(
            id: 101,
            category: 'anime',
            initialTimeline: timeline,
            loader: ({required malId, required category, bool forceRefresh = false}) async =>
                null,
            onEditEntry: (_, entry) => editedEntry = entry,
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Watch order'), findsOneWidget);
        expect(find.text('\u20662020 – 2027\u2069 · 6 entries'), findsOneWidget);
        expect(find.text('1 of 3 main entries'), findsOneWidget);
        expect(find.text('24 / 37 eps'), findsOneWidget);
        expect(find.text('Up next'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(RelationsProgressCard),
            matching: find.byType(Icon),
          ),
          findsNothing,
        );

        // Flashy inline card clutter, filter pills, pull-to-refresh, and jump button are gone.
        expect(find.text('Viewing'), findsNothing);
        expect(find.text('Completed'), findsNothing);
        expect(find.text('Caught up'), findsNothing);
        expect(find.text('9'), findsNothing);
        expect(find.text('Timeline'), findsNothing);
        expect(find.text('Main story'), findsNothing);
        expect(find.text('Detours'), findsNothing);
        expect(find.text('Unwatched'), findsNothing);
        expect(find.text('Source & adaptations'), findsNothing);
        expect(find.byType(RefreshIndicator), findsNothing);
        expect(find.byIcon(Icons.my_location_rounded), findsNothing);

        // Cross-media Anime and Manga tab pills live at the top.
        expect(find.text('Anime'), findsOneWidget);
        expect(find.text('Manga'), findsOneWidget);

        // SliverAppBar title is centered.
        final sliverAppBar = tester.widget<SliverAppBar>(find.byType(SliverAppBar));
        expect(sliverAppBar.centerTitle, isTrue);

        // Main entry includes release year in metadata (no left year gutter).
        expect(find.text('TV · 2020 · 24 eps'), findsOneWidget);

        // Detours are collapsed by default with stacked poster previews, 2-line label, and no chevron.
        expect(find.text('2 detours'), findsOneWidget);
        expect(find.text('Side story · Spin-off'), findsOneWidget);
        expect(find.byIcon(Icons.expand_more_rounded), findsNothing);
        expect(find.text('OVA Special'), findsNothing);

        // Expanding the detour branch hides the detour pill and reveals entries with detour type in metadata.
        await tester.tap(find.text('2 detours'));
        await tester.pumpAndSettle();
        expect(find.text('2 detours'), findsNothing);
        expect(find.text('OVA Special'), findsOneWidget);
        expect(find.text('SIDE STORY'), findsNothing);
        expect(find.text('Side story · OVA · 2021 · 1 ep'), findsOneWidget);
        expect(find.text('Chibi Spin-off'), findsOneWidget);
        expect(find.text('SPIN-OFF'), findsNothing);
        expect(find.text('Spin-off · Special · 2021 · 6 eps'), findsOneWidget);

        // Tapping the minimal "Hide detours" footer collapses that detour group
        // back to previews (no spine tap overlay).
        final firstGroupId = timeline.detourGroups.first.id;
        expect(find.byKey(ValueKey('detour-spine-collapse-$firstGroupId')), findsNothing);
        // Scroll slightly so both expanded detour rows and "Hide detours" sit
        // cleanly inside the viewport, clear of the pinned SliverAppBar.
        Scrollable.of(tester.element(find.text('Hide detours')))
            .position
            .jumpTo(145);
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey('detour-collapse-$firstGroupId')), findsOneWidget);
        await tester.tap(find.text('Hide detours'));
        await tester.pumpAndSettle();
        expect(find.text('2 detours'), findsOneWidget);
        expect(find.text('OVA Special'), findsNothing);
        expect(find.text('Hide detours'), findsNothing);

        // Expand again to verify quick-track on Season 2 below expanded detours.
        await tester.tap(find.text('2 detours'));
        await tester.pumpAndSettle();
        expect(find.text('OVA Special'), findsOneWidget);

        // Scroll slightly so Season 2 is in view below expanded detours, then tap status button.
        await tester.scrollUntilVisible(
          find.byTooltip('Add to List: Season 2'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Add to List: Season 2'));
        await tester.pump();
        expect(editedEntry?.malId, 104);

        // Switch to the pinned Manga tab pill to inspect cross-media entries.
        await tester.tap(find.text('Manga'));
        await tester.pumpAndSettle();
        expect(find.text('Original Source Manga'), findsOneWidget);
        expect(find.text('SOURCE'), findsNothing);
        expect(find.text('Source · Manga · 2018 · 140 ch'), findsOneWidget);

        // Switch back to Anime tab pill and scroll down to verify Coming up divider & movie runtime.
        await tester.tap(find.text('Anime'));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -650));
        await tester.pumpAndSettle();
        expect(find.text('Dec 2026'), findsNothing);
        expect(find.text('COMING UP'), findsOneWidget);
        expect(find.text('Final Movie'), findsOneWidget);
        expect(find.text('Movie · 2027 · 1h 52m'), findsOneWidget);

        ListStatusCache.instance.resetForTest();
      },
    );

    testWidgets(
      'inter-connected Anime & Manga tabs lazy-load opposite timeline, clear scroll-to-top FAB on tab switch, and animate detour transitions cleanly',
      (tester) async {
        final animeTimeline = _sampleTimeline(withCrossMedia: true);
        final mangaTimeline = buildRelationsTimeline(
          nodes: <int, RelationEntry>{
            901: _entry(
              anilistId: 901,
              malId: 9001,
              title: 'Original Source Manga',
              category: 'manga',
              format: 'MANGA',
              chapters: 140,
              year: 2018,
            ),
            902: _entry(
              anilistId: 902,
              malId: 9002,
              title: 'Manga Side Story Novel',
              category: 'manga',
              format: 'NOVEL',
              chapters: 8,
              year: 2021,
            ),
          },
          edges: const [
            RelationEdge(fromId: 901, toId: 902, relationType: 'SIDE_STORY'),
          ],
          rootAnilistId: 901,
          category: 'manga',
          now: DateTime(2026, 12, 27),
        );

        var mangaLoadCalls = 0;
        await tester.pumpWidget(_wrap(
          RelationsTimelineScreen(
            id: 101,
            category: 'anime',
            initialTimeline: animeTimeline,
            loader: ({required malId, required category, bool forceRefresh = false}) async {
              if (category == 'manga' && malId == 9001) {
                mangaLoadCalls++;
                return mangaTimeline;
              }
              return animeTimeline;
            },
          ),
        ));
        await tester.pumpAndSettle();

        // Trigger detour expand transition and pump mid-flight to verify
        // cascading ticks + shared poster providers render without errors.
        await tester.tap(find.text('2 detours'));
        await tester.pump(const Duration(milliseconds: 160));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect(find.text('OVA Special'), findsOneWidget);

        // Scroll Anime past 260px so the scroll-to-top FAB appears.
        Scrollable.of(tester.element(find.text('OVA Special')))
            .position
            .jumpTo(320);
        await tester.pumpAndSettle();
        expect(find.byTooltip(S.current.Rel_Scroll_Top), findsOneWidget);

        // Switch to Manga tab: FAB must immediately disappear (never stuck at top)
        // and the full Manga Reading Order timeline loads lazily once.
        await tester.tap(find.text('Manga'));
        await tester.pumpAndSettle();
        expect(find.byTooltip(S.current.Rel_Scroll_Top), findsNothing);
        expect(mangaLoadCalls, 1);
        expect(find.text('Reading order'), findsOneWidget);
        expect(find.text('0 of 1 main entries'), findsOneWidget);
        expect(find.text('Original Source Manga'), findsWidgets);
        expect(find.text('1 detour'), findsOneWidget);

        // Expand manga detour via toolbar toggle without affecting Anime state.
        await tester.tap(find.byTooltip(S.current.Rel_Expand_Detours));
        await tester.pumpAndSettle();
        expect(find.text('Manga Side Story Novel'), findsOneWidget);

        // Switching back to Anime and returning to Manga reuses the loaded timeline.
        await tester.tap(find.text('Anime'));
        await tester.pumpAndSettle();
        expect(find.text('OVA Special'), findsOneWidget);
        await tester.tap(find.text('Manga'));
        await tester.pumpAndSettle();
        expect(mangaLoadCalls, 1);
        expect(find.text('Manga Side Story Novel'), findsOneWidget);

        ListStatusCache.instance.resetForTest();
      },
    );

    testWidgets(
      'RelationsTimelineScreen omits Caught up badge, strips progress footer icons/metadata, and expands all detours via toolbar toggle',
      (tester) async {
        // Mirrors Frieren scenario: 2 released seasons completed, 3rd season upcoming TBA & planned.
        final nodes = <int, RelationEntry>{
          1: _entry(anilistId: 1, malId: 52991, title: 'Sousou no Frieren', year: 2023, month: 9, season: 'FALL', episodes: 28),
          2: _entry(anilistId: 2, malId: 56885, title: 'Sousou no Frieren: Mahou', format: 'ONA', year: 2023, month: 10, episodes: 24),
          3: _entry(anilistId: 3, malId: 59978, title: 'Sousou no Frieren 2nd Season', year: 2026, month: 1, season: 'WINTER', episodes: 10),
          4: _entry(anilistId: 4, malId: 62000, title: 'Sousou no Frieren 3rd Season', status: 'NOT_YET_RELEASED', year: 2027, episodes: null),
        };
        final timeline = buildRelationsTimeline(
          nodes: nodes,
          edges: const [
            RelationEdge(fromId: 1, toId: 3, relationType: 'SEQUEL'),
            RelationEdge(fromId: 3, toId: 4, relationType: 'SEQUEL'),
            RelationEdge(fromId: 1, toId: 2, relationType: 'SIDE_STORY'),
          ],
          rootAnilistId: 1,
          category: 'anime',
          now: DateTime(2026, 12, 27),
        );

        ListStatusCache.instance.putAll({
          52991: const CachedListStatus(status: 'completed', progress: 28, score: 10),
          59978: const CachedListStatus(status: 'completed', progress: 10, score: 9),
          62000: const CachedListStatus(status: 'plan_to_watch', progress: 0),
        });

        await tester.pumpWidget(_wrap(
          RelationsTimelineScreen(
            id: 52991,
            category: 'anime',
            initialTimeline: timeline,
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('2 of 3 main entries'), findsOneWidget);
        expect(find.text('Caught up'), findsNothing);
        expect(find.text('Completed'), findsNothing);
        // Should NOT show contradictory `38 / 38 eps` when S3 has unknown episodes.
        expect(find.text('38 / 38 eps'), findsNothing);
        expect(find.text('38 eps watched'), findsOneWidget);
        expect(find.text('Coming next'), findsOneWidget);
        expect(find.text('Coming next · 2027'), findsNothing);
        expect(find.byIcon(Icons.schedule_rounded), findsNothing);

        // Expand all detours via toolbar button.
        expect(find.text('Sousou no Frieren: Mahou'), findsNothing);
        await tester.tap(find.byIcon(Icons.unfold_more_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Sousou no Frieren: Mahou'), findsOneWidget);
        expect(find.byIcon(Icons.unfold_less_rounded), findsOneWidget);

        ListStatusCache.instance.resetForTest();
      },
    );

    testWidgets(
      'RelationsTimelineScreen auto-expands detour group when opened from a detour entry',
      (tester) async {
        final timeline = _sampleTimeline();

        await tester.pumpWidget(_wrap(
          RelationsTimelineScreen(
            id: 102, // OVA Special detour
            category: 'anime',
            initialTimeline: timeline,
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('OVA Special'), findsOneWidget);
        expect(find.text('Viewing'), findsNothing);
      },
    );

    testWidgets(
      'RelationsTimelineScreen shows clean single-line completion footer without subline or icons',
      (tester) async {
        final timeline = _sampleTimeline();
        ListStatusCache.instance.putAll({
          101: const CachedListStatus(status: 'completed', progress: 24),
          104: const CachedListStatus(status: 'completed', progress: 12),
          105: const CachedListStatus(status: 'completed', progress: 1),
        });

        await tester.pumpWidget(_wrap(
          RelationsTimelineScreen(
            id: 101,
            category: 'anime',
            initialTimeline: timeline,
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('All main entries completed'), findsOneWidget);
        expect(find.text('3 detours left to explore'), findsNothing);
        expect(find.byIcon(Icons.verified_rounded), findsNothing);
        expect(
          find.descendant(
            of: find.byType(RelationsProgressCard),
            matching: find.byType(Icon),
          ),
          findsNothing,
        );

        ListStatusCache.instance.resetForTest();
      },
    );

    testWidgets('RelationsSummaryCard renders immediate relative items in Comfortable Grid with Prequel/Sequel labels and falls back gracefully',
        (tester) async {
      final timeline = _sampleTimeline(withCrossMedia: true);
      ListStatusCache.instance.put(
        104,
        const CachedListStatus(status: 'watching', progress: 5, score: 8),
        category: 'anime',
      );
      var openedTimeline = false;
      int? openedMalId;

      await tester.pumpWidget(_wrap(
        RelationsSummaryCard(
          id: 101,
          category: 'anime',
          loader: ({required malId, required category, bool forceRefresh = false}) async =>
              timeline,
          onOpenEntry: (_, malId, __) => openedMalId = malId,
          onOpenTimeline: (_, __) => openedTimeline = true,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Related'), findsOneWidget);
      expect(find.text('Franchise'), findsNothing);
      expect(find.byIcon(Icons.account_tree_outlined), findsNothing);
      expect(find.text('6 entries'), findsOneWidget);
      expect(find.text('NOW · 1 OF 3'), findsNothing);
      expect(find.text('UP NEXT'), findsNothing);

      // Uses Comfortable Grid (EntryGridCard with DisplaySubType.comfortable).
      final s1Cards =
          tester.widgetList<EntryGridCard>(find.byType(EntryGridCard)).toList();
      expect(s1Cards, isNotEmpty);
      expect(
        s1Cards.every((c) => c.subType == DisplaySubType.comfortable),
        isTrue,
      );
      // Opening Season 1 (101) shows only its immediate relatives (adjacent
      // detours + immediate sequel Season 2), excluding itself, far-away
      // entries (Final Movie, Upcoming Special), and cross-media links.
      expect(find.text('Season 1'), findsNothing);
      expect(find.text('OVA Special'), findsOneWidget);
      expect(find.text('Chibi Spin-off'), findsOneWidget);
      expect(find.text('Season 2'), findsOneWidget);
      expect(find.text('Final Movie'), findsNothing);
      expect(find.text('Original Source Manga'), findsNothing);
      final s2Card = s1Cards.firstWhere((c) => c.entry.malId == 104);
      expect(s2Card.entry.genres.first, 'Sequel');

      await tester.tap(find.text('6 entries'));
      await tester.pump();
      expect(openedTimeline, isTrue);

      await tester.tap(find.text('Season 2'));
      await tester.pump();
      expect(openedMalId, 104);

      // Opening middle entry Season 2 (104) shows preceding main entry as
      // Prequel, surrounding detours before it, and following main entry as
      // Sequel — excluding Season 2 itself and detours past Final Movie.
      await tester.pumpWidget(_wrap(
        RelationsSummaryCard(
          key: const ValueKey('middle-season-card'),
          id: 104,
          category: 'anime',
          loader: ({required malId, required category, bool forceRefresh = false}) async =>
              timeline,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Season 2'), findsNothing);
      expect(find.text('Season 1'), findsOneWidget);
      expect(find.text('OVA Special'), findsOneWidget);
      expect(find.text('Chibi Spin-off'), findsOneWidget);
      expect(find.text('Final Movie'), findsOneWidget);
      expect(find.text('Mystery Spin-off'), findsNothing);
      final s2RelativeCards =
          tester.widgetList<EntryGridCard>(find.byType(EntryGridCard)).toList();
      expect(s2RelativeCards.map((c) => c.entry.malId), [101, 102, 103, 105]);
      expect(s2RelativeCards.first.entry.genres.first, 'Prequel');
      expect(s2RelativeCards.last.entry.genres.first, 'Sequel');

      // Fallback when timeline loader returns null also uses Comfortable Grid.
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
      final fallbackCard = tester.widget<EntryGridCard>(find.byType(EntryGridCard));
      expect(fallbackCard.subType, DisplaySubType.comfortable);
      ListStatusCache.instance.resetForTest();
    });

    testWidgets(
      'RelationsTimelineScreen highlights neutral rail only for completed items while keeping watching items hollow',
      (tester) async {
        final timeline = _sampleTimeline();
        // Season 1 (101) & OVA Special (102) are completed -> filled neutral bullet
        // and bright neutral tick. Season 2 (104) & Chibi Spin-off (103) are
        // watching -> hollow neutral bullet, muted spine, and muted neutral tick.
        ListStatusCache.instance.putAll({
          101: const CachedListStatus(status: 'completed', progress: 24),
          102: const CachedListStatus(status: 'completed', progress: 1),
          103: const CachedListStatus(status: 'watching', progress: 2),
          104: const CachedListStatus(status: 'watching', progress: 4),
        });

        final theme = AppThemes.generateThemeData(
          seedColor: AppThemes.defaultSeedColor,
          fontFamily: AppThemes.defaultFontFamily,
          brightness: Brightness.dark,
        );
        final cs = theme.colorScheme;
        final appColors = theme.extension<AppColors>()!;
        final completedStatusColor =
            appColors.status(ListStatusTone.completed).color;
        final watchingStatusColor =
            appColors.status(ListStatusTone.watching).color;
        final completedNeutralTick = cs.onSurface.withValues(alpha: 0.85);
        final mutedNeutralTick = cs.outlineVariant.withValues(alpha: 0.72);
        final mutedNeutralLine = cs.outlineVariant.withValues(alpha: 0.5);
        final hollowBulletColor = cs.onSurfaceVariant.withValues(alpha: 0.72);

        await tester.pumpWidget(_wrap(
          RelationsTimelineScreen(
            id: 101,
            category: 'anime',
            initialTimeline: timeline,
          ),
          theme: theme,
        ));
        await tester.pumpAndSettle();

        // Main bullet painters: #1 completed is filled neutral; #2 watching is hollow neutral.
        final mainPainters = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<TimelineMainNodePainter>()
            .toList();
        expect(mainPainters.length, greaterThanOrEqualTo(2));
        expect(
          mainPainters.map((p) => p.orderNumber).toList(),
          List<int>.generate(mainPainters.length, (i) => i + 1),
        );
        expect(mainPainters[0].isCompleted, isTrue);
        expect(mainPainters[0].nodeColor, cs.onSurface);
        expect(mainPainters[0].nodeColor, isNot(completedStatusColor));
        expect(mainPainters[0].bottomLineColor, mutedNeutralLine);

        expect(mainPainters[1].isCompleted, isFalse);
        expect(mainPainters[1].isWatching, isTrue);
        expect(mainPainters[1].nodeColor, hollowBulletColor);
        expect(mainPainters[1].nodeColor, isNot(watchingStatusColor));

        // Collapsed detour branch tick is highlighted because OVA Special (102) is completed.
        final collapsedTicks = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<TimelineDetourTickPainter>()
            .where((p) => p.tickOpacity > 0)
            .toList();
        expect(collapsedTicks.first.tickColor, completedNeutralTick);

        // Expand detours: OVA Special (completed) tick is bright neutral,
        // Chibi Spin-off (watching) tick is muted neutral.
        await tester.tap(find.text('2 detours'));
        await tester.pumpAndSettle();

        final expandedTicks = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<TimelineDetourTickPainter>()
            .where((p) => p.tickOpacity > 0)
            .toList();
        expect(expandedTicks.length, greaterThanOrEqualTo(2));
        expect(expandedTicks[0].tickColor, completedNeutralTick);
        expect(expandedTicks[1].tickColor, mutedNeutralTick);

        ListStatusCache.instance.resetForTest();
      },
    );

    testWidgets(
      'TenraiRelationsService parses /relations payloads and powers RelationsSummaryCard',
      (tester) async {
        var fetchCalls = 0;
        final service = TenraiRelationsService(
          fetcher: (id, {required category}) async {
            fetchCalls++;
            return const TenraiResponse({
              'data': [
                {
                  'relation': 'Sequel',
                  'entry': [
                    {
                      'mal_id': 25777,
                      'type': 'anime',
                      'name': 'Shingeki no Kyojin Season 2',
                      'media_type': 'TV',
                      'images': {
                        'jpg': {
                          'image_url': 'https://cdn.example/s2.jpg',
                          'large_image_url': 'https://cdn.example/s2l.jpg',
                        },
                      },
                    },
                  ],
                },
                {
                  'relation': 'Adaptation',
                  'entry': [
                    {
                      'mal_id': 23390,
                      'type': 'manga',
                      'name': 'Shingeki no Kyojin',
                      'media_type': 'Manga',
                      'images': {
                        'webp': {
                          'large_image_url': 'https://cdn.example/manga.webp',
                        },
                      },
                    },
                  ],
                },
              ],
            });
          },
        );

        final loaded = await service.load(malId: 16498, category: 'anime');
        expect(loaded, hasLength(2));
        expect(loaded![0].malId, 25777);
        expect(loaded[0].relation, 'Sequel');
        expect(loaded[0].mediaType, 'TV');
        expect(loaded[0].largeImageUrl, 'https://cdn.example/s2l.jpg');
        expect(loaded[1].category, 'manga');
        expect(loaded[1].largeImageUrl, 'https://cdn.example/manga.webp');
        expect(service.peek(malId: 16498, category: 'anime'), loaded);
        await service.load(malId: 16498, category: 'anime');
        expect(fetchCalls, 1);

        int? openedMalId;
        String? openedCat;
        await tester.pumpWidget(_wrap(
          RelationsSummaryCard(
            id: 16498,
            category: 'anime',
            tenraiLoader: service.load,
            onOpenEntry: (_, id, cat) {
              openedMalId = id;
              openedCat = cat;
            },
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Related'), findsOneWidget);
        expect(find.text('Watch order'), findsOneWidget);
        expect(find.text('Shingeki no Kyojin Season 2'), findsOneWidget);
        expect(find.text('Shingeki no Kyojin'), findsOneWidget);
        final cards = tester
            .widgetList<EntryGridCard>(find.byType(EntryGridCard))
            .toList();
        expect(cards, hasLength(2));
        expect(cards[0].entry.genres, ['Sequel', 'TV']);
        expect(cards[1].entry.genres, ['Adaptation', 'Manga']);

        await tester.tap(find.text('Shingeki no Kyojin Season 2'));
        await tester.pump();
        expect(openedMalId, 25777);
        expect(openedCat, 'anime');

        ListStatusCache.instance.resetForTest();
      },
    );

    testWidgets(
      'RelationsTimelineScreen supports Reading order (manga), grey Continue reading status, large stacked bar, RTL, and error retry',
      (tester) async {
        // 1. Manga Reading order + Continue reading progress footer
        final mangaNodes = <int, RelationEntry>{
          1: _entry(
            anilistId: 1,
            malId: 201,
            title: 'Manga Part 1',
            category: 'manga',
            format: 'MANGA',
            chapters: 50,
            year: 2018,
          ),
          2: _entry(
            anilistId: 2,
            malId: 202,
            title: 'Manga Part 2',
            category: 'manga',
            format: 'MANGA',
            chapters: 40,
            year: 2021,
          ),
          3: _entry(
            anilistId: 3,
            malId: 203,
            title: 'Manga Gaiden',
            category: 'manga',
            format: 'ONE_SHOT',
            chapters: 1,
            year: 2020,
          ),
        };
        final mangaTimeline = buildRelationsTimeline(
          nodes: mangaNodes,
          edges: const [
            RelationEdge(fromId: 1, toId: 2, relationType: 'SEQUEL'),
            RelationEdge(fromId: 1, toId: 3, relationType: 'SIDE_STORY'),
          ],
          rootAnilistId: 1,
          category: 'manga',
          now: DateTime(2026, 12, 27),
        );
        ListStatusCache.instance.put(
          201,
          const CachedListStatus(status: 'completed', progress: 50),
          category: 'manga',
        );
        ListStatusCache.instance.put(
          202,
          const CachedListStatus(status: 'reading', progress: 10),
          category: 'manga',
        );

        await tester.pumpWidget(_wrap(
          RelationsTimelineScreen(
            id: 201,
            category: 'manga',
            initialTimeline: mangaTimeline,
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Reading order'), findsOneWidget);
        expect(find.text('60 / 90 ch'), findsOneWidget);
        expect(find.text('Main story'), findsNothing);
        expect(find.text('Unread'), findsNothing);
        expect(find.text('Continue reading'), findsOneWidget);
        expect(find.text('Continue reading · 10/40'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(RelationsProgressCard),
            matching: find.byType(Icon),
          ),
          findsNothing,
        );

        // 2. Large franchise (16 main entries -> stacked proportional bar) in RTL
        final largeNodes = <int, RelationEntry>{
          for (var i = 1; i <= 16; i++)
            i: _entry(
              anilistId: i,
              malId: 300 + i,
              title: 'Arc $i',
              year: 2010 + i ~/ 2,
              episodes: 12,
            ),
        };
        final largeEdges = [
          for (var i = 1; i < 16; i++)
            RelationEdge(fromId: i, toId: i + 1, relationType: 'SEQUEL'),
        ];
        final largeTimeline = buildRelationsTimeline(
          nodes: largeNodes,
          edges: largeEdges,
          rootAnilistId: 1,
          category: 'anime',
          now: DateTime(2026, 12, 27),
        );
        await tester.pumpWidget(_wrap(
          Directionality(
            textDirection: TextDirection.rtl,
            child: RelationsTimelineScreen(
              key: const ValueKey('large-rtl'),
              id: 301,
              category: 'anime',
              initialTimeline: largeTimeline,
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.text('0 of 16 main entries'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 3. Error + Retry flow
        var attempts = 0;
        await tester.pumpWidget(_wrap(
          RelationsTimelineScreen(
            key: const ValueKey('retry-screen'),
            id: 201,
            category: 'manga',
            title: 'Manga Part 1',
            loader: ({required malId, required category, bool forceRefresh = false}) async {
              attempts++;
              if (attempts == 1) throw Exception('offline');
              return mangaTimeline;
            },
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.text(S.current.Detail_Retry), findsOneWidget);
        await tester.tap(find.text(S.current.Detail_Retry));
        await tester.pumpAndSettle();
        expect(attempts, 2);
        expect(find.text('Reading order'), findsOneWidget);

        ListStatusCache.instance.resetForTest();
      },
    );

    testWidgets(
      'RelationsTimelineScreen and RelationsSummaryCard meet accessibility guidelines in light and dark modes and scale to 200% without overflow',
      (tester) async {
        final timeline = _sampleTimeline(withCrossMedia: true);
        ListStatusCache.instance.putAll({
          101: const CachedListStatus(status: 'completed', progress: 24, score: 9),
          104: const CachedListStatus(status: 'watching', progress: 5, score: 8),
        });

        for (final brightness in const [Brightness.light, Brightness.dark]) {
          final theme = AppThemes.generateThemeData(
            seedColor: AppThemes.defaultSeedColor,
            fontFamily: AppThemes.defaultFontFamily,
            brightness: brightness,
          );

          final handle = tester.ensureSemantics();
          try {
            await tester.pumpWidget(_wrap(
              RelationsTimelineScreen(
                key: ValueKey('a11y-timeline-${brightness.name}'),
                id: 101,
                category: 'anime',
                initialTimeline: timeline,
              ),
              theme: theme,
            ));
            await tester.pumpAndSettle();

            await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
            await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            await expectLater(tester, meetsGuideline(textContrastGuideline));

            // Also verify accessibility guidelines with a detour group expanded
            // (including the minimal "Hide detours" footer tap target).
            await tester.tap(find.text('2 detours'));
            await tester.pumpAndSettle();
            // Scroll slightly so both expanded detour rows and "Hide detours"
            // sit cleanly inside the 600px viewport (clear of the pinned
            // SliverAppBar overlap).
            Scrollable.of(tester.element(find.text('Hide detours')))
                .position
                .jumpTo(145);
            await tester.pumpAndSettle();
            await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
            await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            await expectLater(tester, meetsGuideline(textContrastGuideline));

            await tester.pumpWidget(_wrap(
              RelationsSummaryCard(
                key: ValueKey('a11y-summary-${brightness.name}'),
                id: 101,
                category: 'anime',
                loader: ({required malId, required category, bool forceRefresh = false}) async =>
                    timeline,
              ),
              theme: theme,
            ));
            await tester.pumpAndSettle();

            await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
            await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          } finally {
            handle.dispose();
          }
        }

        // 200% system font scale on a compact 360px viewport: zero overflows,
        // including when scrolled down to pinned AppBar and Today divider.
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(_wrap(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 800),
              textScaler: TextScaler.linear(2.0),
            ),
            child: RelationsTimelineScreen(
              key: const ValueKey('a11y-scale-2x'),
              id: 101,
              category: 'anime',
              initialTimeline: timeline,
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        ListStatusCache.instance.resetForTest();
      },
    );
  });

  group('Relations collection & UI performance optimizations', () {
    Map<String, dynamic> rawMedia(
      int id, {
      int? malId,
      String title = 'Entry',
      int year = 2020,
      List<Map<String, dynamic>> edges = const [],
    }) =>
        {
          'id': id,
          'idMal': malId ?? (1000 + id),
          'type': 'ANIME',
          'format': 'TV',
          'episodes': 12,
          'status': 'FINISHED',
          'title': {'romaji': '$title $id'},
          'startDate': {'year': year, 'month': 1},
          'coverImage': {'large': 'https://example.com/$id.jpg'},
          if (edges.isNotEmpty) 'relations': {'edges': edges},
        };

    test('chunks >50 frontiers, uses dynamic perPage, reuses parsed outer nodes, and skips missing IDs', () async {
      final batchSizes = <int>[];
      final perPages = <int>[];
      final seenBatchIds = <int>{};
      final gql = AnilistGraphql(
        sender: (body, {required bool auth}) async {
          final decoded = jsonDecode(body) as Map<String, dynamic>;
          final query = decoded['query'] as String;
          final vars = decoded['variables'] as Map<String, dynamic>;
          if (vars.containsKey('idMal')) {
            // Root with 54 direct SEQUEL children -> 2 chunks (50 + 4)
            final edges = [
              for (var i = 2; i <= 55; i++)
                {'relationType': 'SEQUEL', 'node': rawMedia(i, year: 2020)},
            ];
            return http.Response(
              jsonEncode({
                'data': {'Media': rawMedia(1, malId: 5001, edges: edges)},
              }),
              200,
            );
          }
          // Verify slim batch query selects only id + relations on outer media.
          expect(query, contains('fragment MediaNode on Media'));
          expect(query, contains('perPage: \$perPage'));
          final ids = (vars['ids'] as List).cast<int>();
          batchSizes.add(ids.length);
          perPages.add(vars['perPage'] as int);
          for (final id in ids) {
            expect(seenBatchIds.add(id), isTrue, reason: 'ID $id queried twice');
          }
          // Intentionally omit ID 55 (deleted/filtered) and return only {id, relations}
          // without outer metadata fields to verify reuse of already-parsed nodes.
          final media = [
            for (final id in ids)
              if (id != 55)
                {
                  'id': id,
                  'relations': {
                    'edges': id == 54
                        ? [
                            {
                              'relationType': 'SEQUEL',
                              'node': rawMedia(56, year: 2021),
                            },
                          ]
                        : const [],
                  },
                },
          ];
          return http.Response(
            jsonEncode({
              'data': {
                'Page': {'media': media},
              },
            }),
            200,
          );
        },
      );

      final service = AnilistRelationsService(
        graphql: gql,
        clock: () => DateTime(2026, 12, 27),
      );
      final timeline = await service.load(malId: 5001, category: 'anime');
      expect(timeline, isNotNull);
      expect(timeline!.totalCount, 56);
      expect(batchSizes, [50, 4, 1]);
      expect(perPages, [50, 4, 1]);
      // ID 55 was omitted by AniList but marked expanded and never re-queried.
      expect(seenBatchIds, containsAll([54, 55, 56]));
    });

    test('does not poison cache on partial BFS failure, memoizes peek per day, evicts LRU, and coalesces sibling loads', () async {
      var now = DateTime(2026, 12, 27, 10, 0);
      var failBatchOnce = true;
      var rootRequests = 0;
      final batchGate = Completer<void>();

      final gql = AnilistGraphql(
        sender: (body, {required bool auth}) async {
          final decoded = jsonDecode(body) as Map<String, dynamic>;
          final vars = decoded['variables'] as Map<String, dynamic>;
          if (vars.containsKey('idMal')) {
            rootRequests++;
            final mal = vars['idMal'] as int;
            if (mal == 7001 || mal == 7002) {
              return http.Response(
                jsonEncode({
                  'data': {
                    'Media': rawMedia(
                      1,
                      malId: 7001,
                      edges: [
                        {
                          'relationType': 'SEQUEL',
                          'node': rawMedia(2, malId: 7002, year: 2021),
                        },
                      ],
                    ),
                  },
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'data': {'Media': rawMedia(mal, malId: mal)},
              }),
              200,
            );
          }
          if (failBatchOnce) {
            failBatchOnce = false;
            return http.Response('Internal Error', 500);
          }
          if (!batchGate.isCompleted) {
            await batchGate.future;
          }
          return http.Response(
            jsonEncode({
              'data': {
                'Page': {
                  'media': [
                    {
                      'id': 2,
                      'relations': {
                        'edges': [
                          {
                            'relationType': 'SEQUEL',
                            'node': rawMedia(3, malId: 7003, year: 2022),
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
        clock: () => now,
        maxCachedGraphs: 2,
      );

      // 1. Transient BFS failure returns partial timeline WITHOUT poisoning cache.
      final partial = await service.load(malId: 7001, category: 'anime');
      expect(partial, isNotNull);
      expect(partial!.totalCount, 2);
      expect(service.peek(malId: 7001, category: 'anime'), isNull);

      // 2. Sibling in-flight coalescing: start 7001, wait a microtask so root
      //    registers sibling 7002, then load 7002 concurrently -> single root query.
      final f1 = service.load(malId: 7001, category: 'anime');
      await Future<void>.delayed(Duration.zero);
      final f2 = service.load(malId: 7002, category: 'anime');
      batchGate.complete();
      final results = await Future.wait([f1, f2]);
      expect(rootRequests, 2); // 1 from failed partial + 1 shared crawl
      expect(results[0]!.rootMalId, 7001);
      expect(results[1]!.rootMalId, 7002);
      expect(results[0]!.totalCount, 3);
      expect(results[1]!.totalCount, 3);

      // 3. Same-day peek memoizes identical timeline; midnight rollover rebuilds.
      final p1 = service.peek(malId: 7001, category: 'anime');
      final p2 = service.peek(malId: 7001, category: 'anime');
      expect(identical(p1, p2), isTrue);
      now = DateTime(2026, 12, 28, 0, 1);
      final pNextDay = service.peek(malId: 7001, category: 'anime');
      expect(identical(p1, pNextDay), isFalse);

      // 4. Bounded franchise LRU (maxCachedGraphs = 2) evicts oldest franchise & siblings.
      await service.load(malId: 8001, category: 'anime');
      await service.load(malId: 8002, category: 'anime');
      expect(service.peek(malId: 7001, category: 'anime'), isNull);
      expect(service.peek(malId: 7002, category: 'anime'), isNull);
      expect(service.peek(malId: 8001, category: 'anime'), isNotNull);
      expect(service.peek(malId: 8002, category: 'anime'), isNotNull);
    });

    test('heap sort handles cycles/ties deterministically and binary-search slots detours before TBA', () {
      final nodes = <int, RelationEntry>{
        1: _entry(anilistId: 1, malId: 101, title: 'Arc A', year: 2020, month: 4),
        2: _entry(anilistId: 2, malId: 102, title: 'Arc B', year: 2020, month: 4),
        3: _entry(anilistId: 3, malId: 103, title: 'Arc C', year: 2022, month: 1),
        4: _entry(anilistId: 4, malId: 104, title: 'Arc TBA', status: 'NOT_YET_RELEASED'),
        5: _entry(anilistId: 5, malId: 105, title: 'Detour 2021', format: 'OVA', year: 2021, month: 6),
        6: _entry(anilistId: 6, malId: 106, title: 'Detour 2023', format: 'OVA', year: 2023, month: 6),
      };
      // Mutual equal-date cycle between 1 and 2 + chain to 3 and TBA 4.
      final timeline = buildRelationsTimeline(
        nodes: nodes,
        edges: const [
          RelationEdge(fromId: 1, toId: 2, relationType: 'SEQUEL'),
          RelationEdge(fromId: 2, toId: 1, relationType: 'SEQUEL'),
          RelationEdge(fromId: 2, toId: 3, relationType: 'SEQUEL'),
          RelationEdge(fromId: 3, toId: 4, relationType: 'SEQUEL'),
          RelationEdge(fromId: 1, toId: 5, relationType: 'SIDE_STORY'),
          RelationEdge(fromId: 3, toId: 6, relationType: 'SIDE_STORY'),
        ],
        rootAnilistId: 1,
        category: 'anime',
        now: DateTime(2026, 12, 27),
      );
      expect(timeline.mainStory.map((e) => e.anilistId), [1, 2, 3, 4]);
      // Detour 2021 slots between Arc B (2020) and Arc C (2022);
      // Detour 2023 slots between Arc C (2022) and Arc TBA (no year).
      expect(timeline.allEntries.map((e) => e.anilistId), [1, 2, 5, 3, 6, 4]);
      expect(timeline.entryForMalId(105)?.title, 'Detour 2021');
      expect(timeline.mainIndexOfMalId(103), 2);
      expect(timeline.mainIndexOfMalId(105), -1);
    });

    testWidgets('SmoothCollapse childBuilder skips collapsed children and screens ignore unrelated ListStatusCache writes', (tester) async {
      var childBuilds = 0;
      await tester.pumpWidget(_wrap(
        SmoothCollapse(
          expanded: false,
          childBuilder: (_) {
            childBuilds++;
            return const Text('Lazy Detour Child');
          },
        ),
      ));
      expect(childBuilds, 0);
      expect(find.text('Lazy Detour Child'), findsNothing);

      await tester.pumpWidget(_wrap(
        SmoothCollapse(
          expanded: true,
          childBuilder: (_) {
            childBuilds++;
            return const Text('Lazy Detour Child');
          },
        ),
      ));
      await tester.pumpAndSettle();
      expect(childBuilds, greaterThan(0));
      expect(find.text('Lazy Detour Child'), findsOneWidget);

      // Verify RelationsTimelineScreen updates immediately for franchise MAL IDs
      // and stays intact across unrelated MAL ID writes.
      final timeline = _sampleTimeline(withCrossMedia: true);
      await tester.pumpWidget(_wrap(
        RelationsTimelineScreen(
          id: 101,
          category: 'anime',
          initialTimeline: timeline,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('0 of 3 main entries'), findsOneWidget);

      // Unrelated MAL ID write should not alter anything.
      ListStatusCache.instance.put(
        999999,
        const CachedListStatus(status: 'completed'),
        category: 'anime',
      );
      await tester.pump();
      expect(find.text('0 of 3 main entries'), findsOneWidget);

      // Franchise MAL ID write updates progress immediately.
      ListStatusCache.instance.put(
        101,
        const CachedListStatus(status: 'completed', progress: 24),
        category: 'anime',
      );
      await tester.pump();
      expect(find.text('1 of 3 main entries'), findsOneWidget);

      ListStatusCache.instance.resetForTest();
    });

    testWidgets('RelationsSummaryCard caps items at 8 and hides score/progress overlays',
        (tester) async {
      final many = [
        for (var i = 1; i <= 12; i++)
          TenraiRelatedItem(
            malId: 1000 + i,
            category: 'anime',
            title: 'Related Title $i',
            relation: 'Side Story',
            mediaType: 'OVA',
          ),
      ];
      ListStatusCache.instance.put(
        1001,
        const CachedListStatus(status: 'watching', progress: 3, score: 9),
        category: 'anime',
      );
      addTearDown(ListStatusCache.instance.resetForTest);

      await tester.pumpWidget(_wrap(
        RelationsSummaryCard(
          id: 999,
          category: 'anime',
          tenraiLoader: ({required malId, required category, bool forceRefresh = false}) async =>
              many,
        ),
      ));
      await tester.pumpAndSettle();

      final listView = tester.widget<ListView>(find.byType(ListView));
      expect((listView.childrenDelegate as SliverChildBuilderDelegate).childCount, 15);
      // 8 items + 7 separators = 15 children in ListView.separated.
      final firstCard = tester.widget<EntryGridCard>(find.byType(EntryGridCard).first);
      expect(firstCard.style.hideUserScoreAndProgress, isTrue);
    });

    test('MalRelationsService.load reports live found-title progress', () async {
      final counts = <int>[];
      final service = MalRelationsService(
        store: const _NoopStore(),
        fetch: (id, category) async {
          if (id == 1) {
            return const MalGraphFetch.ok({
              'id': 1,
              'title': 'Root',
              'media_type': 'tv',
              'status': 'finished_airing',
              'related_anime': [
                {
                  'relation_type': 'sequel',
                  'node': {'id': 2, 'title': 'Sequel'},
                },
              ],
            });
          }
          return const MalGraphFetch.ok({
            'id': 2,
            'title': 'Sequel',
            'media_type': 'tv',
            'status': 'finished_airing',
            'related_anime': [],
          });
        },
      );

      final result = await service.load(
        malId: 1,
        category: 'anime',
        onProgress: counts.add,
      );
      expect(result, isNotNull);
      expect(counts, [1, 2]);
    });
  });
}

class _NoopStore implements MalRelationsGraphStore {
  const _NoopStore();

  @override
  Future<Map<String, dynamic>?> read(String category, int malId, Duration maxAge) async => null;

  @override
  Future<void> write(String category, int malId, Map<String, dynamic> json) async {}
}
