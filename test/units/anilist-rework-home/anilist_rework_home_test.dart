import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/constants/constants.dart' show HomePageTileSize;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_home_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_home_settings_page.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/user/Anilist/anilist_home_preferences.dart';
import 'package:mywatchlist/user/Anilist/anilist_home_preferences_cubit.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_home_sections.dart';
import 'package:mywatchlist/widgets/Anilist/home/anilist_home_week.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart' show HomeSectionCache;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

// Shapes follow AniList's answers to anonymous reads; every request goes to a fake sender and
// nothing is ever written.

Map<String, dynamic> _media(int id, {String type = 'ANIME'}) => {
      'id': id,
      'type': type,
      'format': 'TV',
      'status': 'RELEASING',
      'weightedScore': 82,
      'popularity': 12000,
      'isAdult': false,
      'title': {'romaji': 'Title $id'},
    };

const _section = AnilistHomeSection(type: AnilistHomeSectionType.trending);

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  group('preferences', () {
    test('round trip keeps order, media type, format, count and title', () {
      final prefs = AnilistHomePreferences(
        tileSize: HomePageTileSize.s,
        sections: const [
          AnilistHomeSection(type: AnilistHomeSectionType.forum, itemCount: 5),
          AnilistHomeSection(
            type: AnilistHomeSectionType.topRated,
            category: 'manga',
            filter: AnilistHomeFilter.manhwa,
            itemCount: 20,
            customTitle: 'Best manhwa',
          ),
          AnilistHomeSection(type: AnilistHomeSectionType.upNext, enabled: false),
        ],
      );
      final back = AnilistHomePreferences.fromJson(jsonDecode(jsonEncode(prefs.toJson())));
      expect(back, prefs);
      expect(back.enabledSections.map((s) => s.type),
          [AnilistHomeSectionType.forum, AnilistHomeSectionType.topRated]);
      expect(back.sections[1].displayTitle(), 'Best manhwa');
      expect(prefs.toJson()['layout'], AnilistHomePreferences.layoutVersion);
    });

    test('tolerant: unknown kinds skipped, invalid media type and format fixed, broken = default', () {
      final back = AnilistHomePreferences.fromJson({
        'layout': AnilistHomePreferences.layoutVersion,
        'sections': [
          {'type': 'gone'},
          {'type': 'thisSeason', 'category': 'manga'},
          {'type': 'trending', 'category': 'anime', 'filter': 'manhwa', 'itemCount': 99},
          {'type': 'forum', 'filter': 'tv'},
          'junk',
        ],
        'tileSize': 'nope',
      });
      expect(back.sections.map((s) => s.type),
          [AnilistHomeSectionType.thisSeason, AnilistHomeSectionType.trending, AnilistHomeSectionType.forum]);
      expect(back.sections[0].category, 'anime', reason: 'seasons are anime only');
      expect(back.sections[1].filter, AnilistHomeFilter.all, reason: 'a manga filter on anime');
      expect(back.sections[1].itemCount, kAnilistHomeMaxItems);
      expect(back.sections[2].filter, AnilistHomeFilter.all, reason: 'the forum has no filter');
      expect(back.tileSize, HomePageTileSize.l);
      expect(AnilistHomePreferences.fromJson('x'), AnilistHomePreferences());
      expect(AnilistHomePreferences.fromJson({'sections': []}), AnilistHomePreferences());
    });

    test('a layout saved before a kind existed gets it once, after its default neighbour', () {
      final sections = [
        const AnilistHomeSection(type: AnilistHomeSectionType.forum),
        const AnilistHomeSection(type: AnilistHomeSectionType.trending),
      ];
      AnilistHomePreferences.migrate(sections, from: 0);
      final types = sections.map((s) => s.type).toList();
      for (final t in AnilistHomeSectionType.values) {
        expect(types.contains(t), isTrue, reason: t.name);
      }
      expect(types.first, AnilistHomeSectionType.airingToday, reason: 'nothing before it by default');
      expect(types.indexOf(AnilistHomeSectionType.thisSeason), types.indexOf(AnilistHomeSectionType.trending) + 1,
          reason: 'right after its default neighbour');
      final again = [...sections];
      AnilistHomePreferences.migrate(again, from: 0);
      expect(again.length, sections.length, reason: 'once');
      final current = [const AnilistHomeSection(type: AnilistHomeSectionType.forum)];
      AnilistHomePreferences.migrate(current, from: AnilistHomePreferences.layoutVersion);
      expect(current, hasLength(1), reason: 'a removal is kept');
    });

    test('the cubit saves each change under AniList\'s own key', () async {
      SharedPreferences.setMockInitialValues({'home_preferences': 'MAL layout'});
      final cubit = AnilistHomePreferencesCubit();
      await cubit.ensureLoaded();
      expect(cubit.state.loaded, isTrue);
      expect(cubit.state.preferences, AnilistHomePreferences(), reason: 'MAL\'s layout is never read');
      await cubit.update(AnilistHomePreferences(sections: const [_section]));
      final saved = (await SharedPreferences.getInstance()).getString(AnilistHomePreferences.storageKey)!;
      expect(AnilistHomePreferences.fromJson(jsonDecode(saved)).sections, const [_section]);
      await cubit.close();
    });

    test('default titles follow the media type, the season and the format', () {
      final now = DateTime(2027, 1, 1);
      expect(const AnilistHomeSection(type: AnilistHomeSectionType.upNext, category: 'manga').defaultTitle(),
          'Continue reading');
      expect(const AnilistHomeSection(type: AnilistHomeSectionType.thisSeason).defaultTitle(now: now), 'Winter 2027');
      expect(const AnilistHomeSection(type: AnilistHomeSectionType.nextSeason).defaultTitle(now: now), 'Spring 2027');
      expect(
          const AnilistHomeSection(type: AnilistHomeSectionType.topRated, filter: AnilistHomeFilter.movie)
              .defaultTitle(),
          'Top rated anime (Movies)');
    });
  });

  group('sections', () {
    test('queries: sort, season and format filter', () {
      final now = DateTime(2026, 10, 5);
      final top = anilistHomeQueryOf(
          const AnilistHomeSection(
              type: AnilistHomeSectionType.topRated, category: 'manga', filter: AnilistHomeFilter.novel),
          now)!;
      expect(top.category, 'manga');
      expect(top.sort, 'SCORE_DESC');
      expect(top.formats, ['NOVEL']);
      final next = anilistHomeQueryOf(const AnilistHomeSection(type: AnilistHomeSectionType.nextSeason), now)!;
      expect((next.season, next.seasonYear), ('WINTER', 2027));
      final upcoming = anilistHomeQueryOf(
          const AnilistHomeSection(type: AnilistHomeSectionType.upcoming, filter: AnilistHomeFilter.ova), now)!;
      expect(upcoming.status, 'NOT_YET_RELEASED');
      expect(upcoming.formats, ['OVA']);
      expect(AnilistHomeFilter.manhua.apply(const AnilistMediaQuery(category: 'manga')).country, 'CN');
      expect(anilistHomeQueryOf(const AnilistHomeSection(type: AnilistHomeSectionType.forum), now), isNull);
    });

    test('up next: watching and not finished, updated last first; band and countdown', () {
      final now = DateTime.utc(2027, 1, 1, 12);
      final entries = [
        ListEntryView(id: 1, category: 'anime', title: 'A', status: ListEntryStatus.current, progress: 3, total: 12,
            updatedAt: DateTime(2026, 12, 1)),
        ListEntryView(id: 2, category: 'anime', title: 'B', status: ListEntryStatus.current, progress: 12, total: 12),
        ListEntryView(id: 3, category: 'anime', title: 'C', status: ListEntryStatus.planned),
        ListEntryView(id: 4, category: 'anime', title: 'D', status: ListEntryStatus.current, progress: 5,
            nextEpisode: 6, nextAiringAt: now.add(const Duration(hours: 5, minutes: 3)), updatedAt: DateTime(2026, 12, 20)),
      ];
      final shown = anilistUpNextOf(entries, 10);
      expect(shown.map((e) => e.id), [4, 1]);
      final waiting = anilistUpNextBand(shown.first, now);
      expect(waiting.canMark, isFalse, reason: 'episode 6 has not aired');
      expect(waiting.label, 'Ep 6 · 5h 3m');
      expect(anilistUpNextBand(shown.last, now), (label: 'Ep 4', canMark: true));
      expect(
          anilistUpNextBand(const ListEntryView(id: 9, category: 'manga', title: 'M', progress: 40), now).label, 'Ch 41');
    });

    test('week: seven days from today, the user\'s titles only, one slot per title and day', () {
      final now = DateTime(2027, 1, 1, 9);
      AnilistMedia ep(int id, int n, DateTime at) =>
          AnilistMedia.fromJson(_media(id), titleLang: 'ro').withEpisode(n, at.toUtc());
      final schedule = [
        ep(1, 1, DateTime(2027, 1, 1, 8)), // earlier today: still today's slot
        ep(2, 5, DateTime(2027, 1, 1, 7)),
        ep(1, 2, DateTime(2027, 1, 1, 20)), // same title, same day
        ep(3, 4, DateTime(2027, 1, 3, 12)), // not on the list
        ep(4, 9, DateTime(2027, 1, 7, 23)),
        ep(4, 10, DateTime(2027, 1, 8, 1)), // the 8th day
      ];
      final byDay = anilistGroupWeek(schedule, {
        1: ListEntryStatus.current,
        2: ListEntryStatus.planned,
        4: ListEntryStatus.current,
      }, now: now);
      expect(byDay.keys.toList()..sort(), [0, 6]);
      expect(byDay[0]!.map((i) => i.media.id), [1, 2], reason: 'watching first');
      expect(byDay[6]!.single.media.nextEpisode, 9);
      final end = anilistWeekWindow(now).$2;
      final ids = anilistWeekIdsOf([
        ListEntryView(id: 1, category: 'anime', title: 'A', status: ListEntryStatus.current,
            nextAiringAt: DateTime(2027, 1, 2)),
        ListEntryView(id: 2, category: 'anime', title: 'B', status: ListEntryStatus.dropped,
            nextAiringAt: DateTime(2027, 1, 2)),
        ListEntryView(id: 3, category: 'anime', title: 'C', status: ListEntryStatus.planned,
            nextAiringAt: DateTime(2027, 2, 2)),
      ], end);
      expect(ids, [1]);
    });
  });

  group('home page', () {
    late List<({String query, bool auth})> log;

    AnilistFeedsService service() {
      final gql = AnilistGraphql(sender: (body, {required auth}) async {
        final query = (jsonDecode(body) as Map<String, dynamic>)['query'] as String;
        log.add((query: query, auth: auth));
        final data = <String, dynamic>{};
        for (final m in RegExp(r'(p\d+): Page\(perPage: \d+\) \{ (?:pageInfo \{ hasNextPage \} )?(\w+)')
            .allMatches(query)) {
          final field = m.group(2)!;
          data[m.group(1)!] = {
            field: field == 'media'
                ? [_media(log.length * 100 + data.length)]
                : field == 'airingSchedules'
                    ? []
                    : field == 'threads'
                        ? [
                            {'id': 8, 'title': 'Best of 2026'},
                          ]
                        : [],
          };
        }
        return http.Response(jsonEncode({'data': data}), 200);
      });
      return AnilistFeedsService(
        client: gql,
        discover: AnilistDiscoverService(client: gql, signedIn: () => false, appAdult: () => false),
        signedIn: () => false,
        titleLang: () => 'ro',
        userScope: () => 'anon',
        batchWindow: const Duration(milliseconds: 20),
      );
    }

    setUp(() {
      log = [];
      SharedPreferences.setMockInitialValues({});
      HomeSectionCache.clear();
    });

    testWidgets('signed out: the public sections, batched, no personal section', (tester) async {
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final prefs = AnilistHomePreferencesCubit();
      await prefs.update(AnilistHomePreferences(sections: const [
        AnilistHomeSection(type: AnilistHomeSectionType.upNext),
        AnilistHomeSection(type: AnilistHomeSectionType.trending),
        AnilistHomeSection(type: AnilistHomeSectionType.thisSeason),
        AnilistHomeSection(type: AnilistHomeSectionType.following),
        AnilistHomeSection(type: AnilistHomeSectionType.popular, category: 'manga'),
        AnilistHomeSection(type: AnilistHomeSectionType.forum, itemCount: 5),
      ]));
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [S.delegate],
        home: AnilistHomePage(
          embedded: true,
          service: service(),
          lists: AnilistListService(
            client: AnilistGraphql(sender: (_, {required auth}) async => fail('no list signed out')),
            owner: () => null,
          ),
          preferences: prefs,
          signedIn: () => false,
          clock: () => DateTime(2027, 1, 1, 10),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(log, hasLength(1), reason: 'the four public sections in one request');
      expect(log.single.auth, isFalse);
      expect(log.single.query, contains('season: WINTER, seasonYear: 2027'));
      expect(log.single.query, contains('type: MANGA'));
      expect(find.text('Trending anime'), findsOneWidget);
      expect(find.text('Winter 2027'), findsOneWidget);
      expect(find.text('Popular manga'), findsOneWidget);
      expect(find.text('Recent forum threads'), findsOneWidget);
      expect(find.text('Best of 2026'), findsOneWidget);
      expect(find.text('Continue watching'), findsNothing);
      expect(find.text('Activity from people you follow'), findsNothing);

      // Coming back to the home reads the kept answers.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [S.delegate],
        home: AnilistHomePage(
          embedded: true,
          service: service(),
          preferences: prefs,
          signedIn: () => false,
          clock: () => DateTime(2027, 1, 1, 10),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(log, hasLength(1), reason: 'the shared home cache answers: nothing is asked again');
      await prefs.close();
    });

    testWidgets('up next: the tick marks the next episode, the row follows', (tester) async {
      final marked = <int>[];
      final now = DateTime.utc(2027, 1, 1, 12);
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [S.delegate],
        home: Scaffold(
          body: AnilistUpNextRow(
            entries: [
              const ListEntryView(id: 1, category: 'anime', title: 'A', status: ListEntryStatus.current, progress: 3, total: 12),
              ListEntryView(id: 2, category: 'anime', title: 'B', status: ListEntryStatus.current, progress: 5,
                  nextEpisode: 6, nextAiringAt: now.add(const Duration(days: 2))),
            ],
            cardWidth: 120,
            cardHeight: 200,
            lists: AnilistListService(
              client: AnilistGraphql(sender: (_, {required auth}) async => fail('no request')),
              owner: () => 'me',
            ),
            clock: () => now,
            step: (e) async {
              marked.add(e.id);
              return e.copyWith(progress: e.progress + 1);
            },
          ),
        ),
      ));
      expect(find.text('Ep 4'), findsOneWidget);
      expect(find.byTooltip('Mark episode 6 watched'), findsNothing, reason: 'episode 6 has not aired');
      await tester.tap(find.byTooltip('Mark episode 4 watched'));
      await tester.pumpAndSettle();
      expect(marked, [1]);
      expect(find.text('Ep 5'), findsOneWidget);
    });

    testWidgets('home settings: add a manga top rated section with a format', (tester) async {
      final prefs = AnilistHomePreferencesCubit();
      await prefs.update(AnilistHomePreferences(sections: const [
        AnilistHomeSection(type: AnilistHomeSectionType.forum),
        AnilistHomeSection(type: AnilistHomeSectionType.trending),
        AnilistHomeSection(type: AnilistHomeSectionType.birthdays),
      ]));
      await tester.pumpWidget(MaterialApp(localizationsDelegates: const [S.delegate], home: AnilistHomeSettingsPage(preferences: prefs)));
      await tester.pumpAndSettle();
      expect(find.text('Recent forum threads'), findsOneWidget);
      expect(find.text('Trending anime'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('anilist-home-type')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Top rated').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manga').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('anilist-home-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manhwa').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final first = prefs.state.preferences.sections.first;
      expect(first.type, AnilistHomeSectionType.topRated);
      expect(first.category, 'manga');
      expect(first.filter, AnilistHomeFilter.manhwa);
      expect(find.text('Top rated manga (Manhwa)'), findsOneWidget);

      await tester.tap(find.byType(Switch).at(1));
      await tester.pumpAndSettle();
      expect(prefs.state.preferences.sections[1].enabled, isFalse);
      await prefs.close();
    });
  });
}
