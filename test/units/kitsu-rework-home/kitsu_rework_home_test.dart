// ignore_for_file: avoid_print
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/constants/constants.dart' show HomePageTileSize;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_home_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_home_settings_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_home_service.dart';
import 'package:mywatchlist/user/Kitsu/kitsu_home_preferences.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/widgets/Kitsu/home/kitsu_home_sections.dart';
import 'package:mywatchlist/widgets/Kitsu/home/kitsu_home_week.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/no_network.dart';
import 'fake_kitsu_home.dart';

Widget _app(Widget home) => BlocProvider(
      create: (_) => AccountBloc(),
      child: MaterialApp(localizationsDelegates: const [S.delegate], home: home),
    );

/// Lets the batch timers and the answers run (no pumpAndSettle: the skeletons shimmer).
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  setUpAll(() async {
    forbidNetwork();
    sqfliteFfiInit();
    await initializeDateFormatting();
    await S.load(const Locale('en'));
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('preferences', () {
    test('round trip keeps order, media type, subtype, count, title and card size', () {
      final prefs = KitsuHomePreferences(tileSize: HomePageTileSize.s, sections: const [
        KitsuHomeSection(type: KitsuHomeSectionType.topRated, category: 'manga', filter: KitsuHomeFilter.manhwa),
        KitsuHomeSection(type: KitsuHomeSectionType.upNext, itemCount: 10, customTitle: 'Mine'),
        KitsuHomeSection(type: KitsuHomeSectionType.news, enabled: false),
      ]);
      final back = KitsuHomePreferences.fromJson(jsonDecode(jsonEncode(prefs.toJson())));
      expect(back, prefs);
      expect(prefs.toJson()['layout'], KitsuHomePreferences.layoutVersion);
    });

    test('unknown kinds are skipped, wrong media types and subtypes fixed, counts clamped', () {
      final back = KitsuHomePreferences.fromJson({
        'sections': [
          {'type': 'gone'},
          {'type': 'thisSeason', 'category': 'manga', 'filter': 'manga'},
          {'type': 'popular', 'category': 'anime', 'filter': 'manhwa', 'itemCount': 99},
        ],
      });
      expect(back.sections, const [
        KitsuHomeSection(type: KitsuHomeSectionType.thisSeason),
        KitsuHomeSection(type: KitsuHomeSectionType.popular, itemCount: kKitsuHomeMaxItems),
      ]);
      expect(KitsuHomePreferences.fromJson('broken').sections, KitsuHomePreferences.defaultSections);
    });

    test('a kind brought by a later layout version is placed once after its neighbour', () {
      final sections = [
        const KitsuHomeSection(type: KitsuHomeSectionType.trending),
        const KitsuHomeSection(type: KitsuHomeSectionType.news),
      ];
      KitsuHomePreferences.migrate(
        sections,
        from: 1,
        added: const {KitsuHomeSectionType.reactions: 2},
        defaults: const [
          KitsuHomeSection(type: KitsuHomeSectionType.trending),
          KitsuHomeSection(type: KitsuHomeSectionType.reactions, itemCount: 10),
          KitsuHomeSection(type: KitsuHomeSectionType.news),
        ],
      );
      expect(sections.map((s) => s.type), [
        KitsuHomeSectionType.trending,
        KitsuHomeSectionType.reactions,
        KitsuHomeSectionType.news,
      ]);
      // Already migrated (or removed by the user later): nothing added again.
      final again = [const KitsuHomeSection(type: KitsuHomeSectionType.news)];
      KitsuHomePreferences.migrate(again, from: 2, added: const {KitsuHomeSectionType.reactions: 2});
      expect(again, hasLength(1));
    });

    test('catalogue sections search Kitsu with the season, sort and subtype', () {
      final now = DateTime(2027, 1, 1);
      expect(const KitsuHomeSection(type: KitsuHomeSectionType.thisSeason).query(now)!.filters,
          {'season': 'winter', 'seasonYear': '2027'});
      expect(const KitsuHomeSection(type: KitsuHomeSectionType.nextSeason).query(now)!.filters,
          {'season': 'spring', 'seasonYear': '2027'});
      expect(const KitsuHomeSection(type: KitsuHomeSectionType.nextSeason).query(DateTime(2027, 11))!.filters,
          {'season': 'winter', 'seasonYear': '2028'});
      final manhwa = const KitsuHomeSection(
              type: KitsuHomeSectionType.topRated, category: 'manga', filter: KitsuHomeFilter.manhwa)
          .query(now)!;
      expect(manhwa.isAnime, isFalse);
      expect(manhwa.sort, 'ratingRank');
      expect(manhwa.filters, {'subtype': 'manhwa'});
      expect(const KitsuHomeSection(type: KitsuHomeSectionType.trending).query(now), isNull);
      expect(const KitsuHomeSection(type: KitsuHomeSectionType.thisSeason).displayTitle(now: now), 'Winter 2027');
    });
  });

  group('week', () {
    KitsuHomeEntry entry(String id, Map<String, dynamic> media, {String status = 'CURRENT'}) =>
        KitsuHomeEntry.fromGraphql(kitsuEntryNode(id, media, status: status), titleLang: 'ro')!;

    test('next release, dated episodes and a weekly guess for an airing title, rolling from today', () {
      final now = DateTime(2027, 1, 1, 10);
      final week = kitsuGroupWeek(
        KitsuHomeLibrary([
          // Episode 5 aired six days ago, no date for the next: a week later, tomorrow.
          entry('1', kitsuAnimeNode('10', 'Weekly', episodes: [(5, now.subtract(const Duration(days: 6)))])),
          // Kitsu dates the next one in three days.
          entry('2', kitsuAnimeNode('20', 'Dated', nextRelease: now.add(const Duration(days: 3)))),
          // Finished: no guess.
          entry('3',
              kitsuAnimeNode('30', 'Done', status: 'FINISHED', episodes: [(12, now.subtract(const Duration(days: 6)))])),
        ], [
          entry('4', kitsuAnimeNode('40', 'Later', nextRelease: now.add(const Duration(days: 9))), status: 'PLANNED'),
        ]),
        now: now,
      );
      expect(week.keys.toList()..sort(), [1, 3]);
      expect(week[1]!.single.entry.media.title, 'Weekly');
      expect(week[1]!.single.episode, 6);
      expect(week[3]!.single.entry.media.title, 'Dated');
    });

    test('nothing this week: an empty map (the section hides)', () {
      expect(kitsuGroupWeek(const KitsuHomeLibrary([], []), now: DateTime(2027)), isEmpty);
    });

    test('continue watching waits for an episode Kitsu dates in the future', () {
      final now = DateTime.utc(2027, 1, 1, 10);
      final waiting = entry(
        '1',
        kitsuAnimeNode('10', 'Airing',
            nextRelease: now.add(const Duration(days: 2)), episodes: [(5, now.subtract(const Duration(days: 5)))]),
      );
      final e = KitsuHomeEntry(waiting.entry.copyWith(progress: 5), waiting.media);
      expect(kitsuUpNextBand(e, now).canMark, isFalse);
      expect(kitsuUpNextBand(e, now).label, startsWith('Ep 6 · '));
      final behind = KitsuHomeEntry(waiting.entry.copyWith(progress: 3), waiting.media);
      expect(kitsuUpNextBand(behind, now), (label: 'Ep 4', canMark: true));
    });
  });

  group('service', () {
    test('GraphQL reads asked together go out in one request, each under its own name', () async {
      final api = FakeKitsuHome(now: DateTime(2027, 1, 1, 10));
      final service = fakeKitsuHomeService(api);
      await service.ready();
      final results = await Future.wait<Object>([
        service.library(KitsuMediaKind.anime).load(false),
        service.trending(KitsuMediaKind.anime, 15).load(false),
        service.trending(KitsuMediaKind.manga, 15).load(false),
        service.followingTrending(KitsuMediaKind.anime, 15).load(false),
      ]);
      expect(api.log, hasLength(1));
      expect(api.log.single.auth, isTrue);
      expect(api.log.single.document, contains('p3: localTrending'));
      final library = results[0] as KitsuHomeLibrary;
      expect(library.current.single.media.title, 'Sousou no Frieren');
      expect(library.planned.single.status, ListEntryStatus.planned);
      expect((results[2] as List<KitsuHomeTitle>).single.kind, KitsuMediaKind.manga);
      // The same reads again: memory.
      await service.library(KitsuMediaKind.anime).load(false);
      expect(service.library(KitsuMediaKind.anime).peek(), isNotNull);
      expect(api.log, hasLength(1));
      service.dispose();
    });

    test('keys carry the account, the title language and the adult filter', () async {
      final api = FakeKitsuHome(now: DateTime(2027));
      final signedIn = fakeKitsuHomeService(api);
      expect(signedIn.isReady, isFalse);
      await signedIn.ready();
      expect(signedIn.scope(), 'u:me|ro|sfw');
      expect(fakeKitsuHomeService(api, signedIn: false).scope(), 'anon|ro|sfw');
      expect(signedIn.trending(KitsuMediaKind.anime, 15).key, 'home:u:me|ro|sfw:trending:anime:15');
    });

    test('catalogue rows ask only the card fields, no mappings', () {
      final params = KitsuHomeService.catalogueParams(
          const KitsuHomeSection(type: KitsuHomeSectionType.popular).query(DateTime(2027))!, 15);
      expect(params['fields[anime]'], isNot(contains('mappings')));
      expect(params.containsKey('include'), isFalse);
      expect(params['sort'], 'popularityRank');
    });
  });

  group('home requests', () {
    Future<KitsuHomePreferencesCubit> defaults() async {
      final prefs = KitsuHomePreferencesCubit();
      await prefs.update(KitsuHomePreferences());
      return prefs;
    }

    testWidgets('signed in, default layout: cold open, scroll to the bottom, come back', (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final now = DateTime(2027, 1, 1, 10);
      final api = FakeKitsuHome(now: now);
      final viewer = fakeKitsuViewer();
      final service = fakeKitsuHomeService(api, viewer: viewer);
      addTearDown(service.dispose);
      final prefs = await defaults();
      addTearDown(prefs.close);
      Widget page() => KitsuHomePage(embedded: true, service: service, preferences: prefs, clock: () => now);

      await tester.pumpWidget(_app(page()));
      await _settle(tester);
      final cold = api.log.length;
      expect(viewer.requests, 1, reason: 'the account read the keys depend on');
      expect(api.graphqlCalls, 1, reason: 'the GraphQL sections near the screen in one request');
      expect(find.text('Continue watching'), findsOneWidget);
      expect(find.text('Sousou no Frieren'), findsOneWidget);
      expect(find.text('Airing this week'), findsOneWidget);
      expect(find.text('Trending on Kitsu'), findsOneWidget);
      // Trending with people you follow is empty: hidden.
      expect(find.text('Popular with people you follow'), findsNothing);

      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await tester.pump(const Duration(milliseconds: 30));
      }
      await _settle(tester);
      final scrolled = api.log.length - cold;
      expect(find.text('Kitsu news of the week'), findsOneWidget, reason: 'the last section is reached');
      expect(api.log.where((c) => c.graphql && c.document!.contains('globalTrending(mediaType: MANGA')), hasLength(1));

      await tester.pumpWidget(_app(const SizedBox()));
      await tester.pumpWidget(_app(page()));
      await _settle(tester);
      final back = api.log.length - cold - scrolled;
      expect(back, 0, reason: 'coming back reads the kept answers');
      print('Kitsu home requests (signed in, default layout): cold open $cold '
          '(${api.log.take(cold).join(', ')}) + 1 account read, scrolling to the bottom $scrolled '
          '(${api.log.skip(cold).join(', ')}), coming back $back');
    });

    testWidgets('signed out: no personal section, nothing signed in is asked', (tester) async {
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = FakeKitsuHome(now: DateTime(2027, 1, 1, 10));
      final viewer = fakeKitsuViewer();
      final service = fakeKitsuHomeService(api, signedIn: false, viewer: viewer);
      addTearDown(service.dispose);
      final prefs = await defaults();
      addTearDown(prefs.close);
      await tester.pumpWidget(_app(KitsuHomePage(service: service, preferences: prefs, clock: () => DateTime(2027, 1, 1, 10))));
      await _settle(tester);
      expect(viewer.requests, 0);
      expect(find.text('Continue watching'), findsNothing);
      expect(find.text('Trending on Kitsu'), findsOneWidget);
      expect(api.log.where((c) => c.auth), isEmpty);
      expect(api.log.where((c) => c.graphql && c.document!.contains('currentProfile')), isEmpty);
    });

    test('a restart within the max age sends nothing (device copies)', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final now = DateTime(2027, 1, 1, 10);
      KitsuDiskCache disk() => KitsuDiskCache(cache: QueryCache(database: db, clock: () => now), clock: () => now);
      final api = FakeKitsuHome(now: now);
      Future<void> openHome(KitsuHomeService service) async {
        await service.ready();
        await Future.wait([
          for (final s in KitsuHomePreferences().enabledSections) kitsuHomeReadOf(s, service, now).load(false),
        ]);
        await KitsuDiskCache.flush();
      }

      final first = fakeKitsuHomeService(api,
          viewer: fakeKitsuViewer(disk: disk()), cache: KitsuMemoryCache(disk: disk(), clock: () => now));
      await openHome(first);
      final sent = api.log.length;
      expect(sent, greaterThan(0));
      first.dispose();

      final viewer = fakeKitsuViewer(disk: disk());
      final restarted =
          fakeKitsuHomeService(api, viewer: viewer, cache: KitsuMemoryCache(disk: disk(), clock: () => now));
      await openHome(restarted);
      expect(api.log.length - sent, 0);
      expect(viewer.requests, 0);
      restarted.dispose();
      print('Kitsu home requests: whole default layout $sent, restart within max age 0');
    });
  });

  group('continue watching', () {
    testWidgets('the tick marks the next episode; the last one completes and asks the rating', (tester) async {
      final mutations = <Map<String, dynamic>>[];
      final client = MockClient((r) async {
        final body = jsonDecode(r.body) as Map<String, dynamic>;
        final input = (body['variables'] as Map)['input'] as Map<String, dynamic>;
        mutations.add(input);
        return http.Response(
          jsonEncode({
            'data': {
              'libraryEntry': {
                'update': {
                  'errors': [],
                  'libraryEntry': {
                    'id': '900',
                    'status': input['status'] ?? 'CURRENT',
                    'progress': input['progress'] ?? 27,
                  },
                },
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final library = KitsuMyLibrary(graphql: KitsuGraphql(client: client, auth: (send, {idempotent}) async => send(client, 't')));
      final now = DateTime(2027, 1, 1, 10);
      final api = FakeKitsuHome(now: now);
      final service = fakeKitsuHomeService(api);
      addTearDown(service.dispose);
      KitsuHomeEntry at(int progress) => KitsuHomeEntry.fromGraphql(
          kitsuEntryNode('900', kitsuAnimeNode('46474', 'Sousou no Frieren', total: 28), progress: progress),
          titleLang: 'ro')!;

      await tester.pumpWidget(_app(Scaffold(
        body: KitsuUpNextRow(
          entries: [at(5)],
          cardWidth: 120,
          cardHeight: 200,
          service: service,
          library: library,
          clock: () => now,
        ),
      )));
      expect(find.text('Ep 6'), findsOneWidget);
      expect(mutations, isEmpty, reason: 'nothing is written before a tap');
      await tester.tap(find.byTooltip('Mark episode 6 watched'));
      await tester.pumpAndSettle();
      expect(mutations.single, {'id': '900', 'progress': 6});
      expect(find.text('Ep 7'), findsOneWidget);

      mutations.clear();
      await tester.pumpWidget(_app(Scaffold(
        body: KitsuUpNextRow(
          key: const ValueKey('last'),
          entries: [at(27)],
          cardWidth: 120,
          cardHeight: 200,
          service: service,
          library: library,
          clock: () => now,
        ),
      )));
      await tester.tap(find.byTooltip('Mark episode 28 watched'));
      await tester.pumpAndSettle();
      expect(mutations.single, {'id': '900', 'progress': 28, 'status': 'COMPLETED'});
      expect(find.text('Completed! Rate it'), findsOneWidget);
      // The list status cache saves its change after a short delay.
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('settings', () {
    testWidgets('lists the sections and adds one at the top', (tester) async {
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final prefs = KitsuHomePreferencesCubit();
      addTearDown(prefs.close);
      await prefs.update(KitsuHomePreferences(sections: const [
        KitsuHomeSection(type: KitsuHomeSectionType.news),
        KitsuHomeSection(type: KitsuHomeSectionType.reactions),
        KitsuHomeSection(type: KitsuHomeSectionType.following),
      ]));
      await tester.pumpWidget(_app(KitsuHomeSettingsPage(preferences: prefs)));
      await tester.pumpAndSettle();
      expect(find.text('News'), findsOneWidget);
      await tester.tap(find.text(S.current.Hw_Set_Add));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.current.Hw_Set_Save));
      await tester.pumpAndSettle();
      expect(prefs.state.preferences.sections.first.type, KitsuHomeSectionType.trending);
      expect(prefs.state.preferences.sections, hasLength(4));
    });

    test('openKitsuHomeSettings is the public entry point', () {
      const Future<void> Function(BuildContext) open = openKitsuHomeSettings;
      expect(open, isNotNull);
    });
  });
}
