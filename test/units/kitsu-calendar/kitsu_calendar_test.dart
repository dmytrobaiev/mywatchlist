import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mwl_commons/mwl_commons.dart' show LiveChartEpisode;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_media_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media_detail.dart';
import 'package:mywatchlist/user/preferences/content_preferences.dart';
import 'package:mywatchlist/widgets/Kitsu/calendar/kitsu_calendar_logic.dart';
import 'package:mywatchlist/widgets/Kitsu/calendar/kitsu_calendar_page.dart';
import 'package:mywatchlist/widgets/calendar/airing_schedule.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

Map<String, dynamic> _savedLibraryFixture() =>
    jsonDecode(File('test/units/kitsu-calendar/fixtures/kitsu_calendar_library.json')
        .readAsStringSync()) as Map<String, dynamic>;

LiveChartEpisode _liveChartEpisode({
  required int malId,
  required int episode,
  required DateTime airingAt,
  String title = 'Show',
}) =>
    LiveChartEpisode(
      title: title,
      episode: episode,
      timestamp: airingAt.toUtc().millisecondsSinceEpoch ~/ 1000,
      malId: malId,
    );

/// Builds a fake [KitsuLibrary] backed solely by an in-memory GraphQL handler.
KitsuLibrary _fakeLibrary(
  Future<http.Response> Function(http.Request request) handler, {
  bool signedIn = true,
}) {
  final client = MockClient(handler);
  Future<http.Response?> send(
    Future<http.Response> Function(http.Client client, String token) fn, {
    bool? idempotent,
  }) async =>
      signedIn ? fn(client, 'fake-token') : null;
  final rest = KitsuHttp(publicClient: client, auth: send);
  final gql = KitsuGraphql(client: client, rest: rest, auth: send);
  return KitsuLibrary(http: rest, graphql: gql, owner: () => 'tester');
}

http.Response _jsonOk(Map<String, dynamic> body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Widget _wrapApp(
  Widget child, {
  Locale locale = const Locale('en'),
  NavigatorObserver? observer,
}) =>
    MaterialApp(
      locale: locale,
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      navigatorObservers: [if (observer != null) observer],
      home: child,
    );

class _RecordingObserver extends NavigatorObserver {
  final List<Route<dynamic>> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route);
  }
}

void main() {
  final fixedNow = DateTime.utc(2026, 12, 3, 9, 0);

  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('fr_FR');
    await S.load(const Locale('en'));
  });

  group('KitsuLibrary calendarEntries & LiveChart enrichment', () {
    test('parses Anime.nextRelease, MAL mappings, and title languages from saved GraphQL fixture',
        () async {
      final fixture = _savedLibraryFixture();
      final lib = _fakeLibrary((_) async => _jsonOk(fixture));

      final roEntries = await lib.calendarEntries(
        enrichWithLiveChart: false,
        titleLang: 'ro',
        now: fixedNow,
      );
      expect(roEntries, hasLength(4));

      final frieren = roEntries.firstWhere((e) => e.mediaId == '46474');
      expect(frieren.slug, 'sousou-no-frieren');
      expect(frieren.title, 'Sousou no Frieren');
      expect(frieren.status, ListEntryStatus.current);
      expect(frieren.progress, 5);
      expect(frieren.episodeCount, 28);
      expect(frieren.nextRelease, DateTime.utc(2026, 12, 5, 14, 0));
      expect(frieren.averageRating, closeTo(88.85, 0.01));
      expect(frieren.malId, 52991);
      expect(frieren.fromLiveChart, isFalse);

      final planned = roEntries.firstWhere((e) => e.mediaId == '49201');
      expect(planned.status, ListEntryStatus.planned);
      expect(planned.malId, isNull);
      expect(planned.nextRelease, DateTime.utc(2026, 12, 6, 20, 0));

      final enEntries = await lib.calendarEntries(
        enrichWithLiveChart: false,
        titleLang: 'en',
        now: fixedNow,
      );
      expect(
        enEntries.firstWhere((e) => e.mediaId == '46474').title,
        "Frieren: Beyond Journey's End",
      );
      expect(
        enEntries.firstWhere((e) => e.mediaId == '49201').title,
        'Witch Hat Atelier',
      );
    });

    test('paginates through multiple GraphQL pages using endCursor', () async {
      var calls = 0;
      final lib = _fakeLibrary((request) async {
        calls++;
        final vars = (jsonDecode(request.body) as Map)['variables'] as Map;
        if (vars['after'] == null) {
          return _jsonOk({
            'data': {
              'currentProfile': {
                'library': {
                  'all': {
                    'pageInfo': {'hasNextPage': true, 'endCursor': 'cursor-1'},
                    'nodes': [
                      {
                        'id': '1',
                        'status': 'CURRENT',
                        'progress': 1,
                        'media': {
                          '__typename': 'Anime',
                          'id': '101',
                          'slug': 'first-show',
                          'titles': {'canonical': 'First Show'},
                          'status': 'CURRENT',
                          'nextRelease': '2026-12-03T18:00:00Z',
                        },
                      },
                    ],
                  },
                },
              },
            },
          });
        }
        expect(vars['after'], 'cursor-1');
        return _jsonOk({
          'data': {
            'currentProfile': {
              'library': {
                'all': {
                  'pageInfo': {'hasNextPage': false, 'endCursor': null},
                  'nodes': [
                    {
                      'id': '2',
                      'status': 'PLANNED',
                      'progress': 0,
                      'media': {
                        '__typename': 'Anime',
                        'id': '102',
                        'slug': 'second-show',
                        'titles': {'canonical': 'Second Show'},
                        'status': 'UPCOMING',
                        'nextRelease': '2026-12-04T12:00:00Z',
                      },
                    },
                  ],
                },
              },
            },
          },
        });
      });

      final entries = await lib.calendarEntries(enrichWithLiveChart: false, now: fixedNow);
      expect(calls, 2);
      expect(entries.map((e) => e.mediaId), ['101', '102']);
    });

    test('enriches entries missing nextRelease from LiveChart via MAL id and ignores finished anime',
        () async {
      final fixture = _savedLibraryFixture();
      final lib = _fakeLibrary((_) async => _jsonOk(fixture));
      final schedule = AiringSchedule(
        fetcher: ({required bool fromCache}) async => [
          // Matching Dandadan (MAL 57334) which has nextRelease: null on Kitsu
          _liveChartEpisode(
            malId: 57334,
            episode: 4,
            airingAt: DateTime.utc(2026, 12, 4, 15, 30),
            title: 'DAN DA DAN',
          ),
          // Matching Frieren (MAL 52991) within 24h of Kitsu's nextRelease -> adopts ep number only
          _liveChartEpisode(
            malId: 52991,
            episode: 6,
            airingAt: DateTime.utc(2026, 12, 5, 14, 30),
            title: 'Frieren',
          ),
          // Cowboy Bebop (MAL 1) is FINISHED -> must not be enriched
          _liveChartEpisode(
            malId: 1,
            episode: 26,
            airingAt: DateTime.utc(2026, 12, 5, 10, 0),
            title: 'Cowboy Bebop',
          ),
        ],
      );

      final entries = await lib.calendarEntries(
        enrichWithLiveChart: true,
        schedule: schedule,
        now: fixedNow,
      );

      final dandadan = entries.firstWhere((e) => e.mediaId == '48100');
      expect(dandadan.nextRelease, DateTime.utc(2026, 12, 4, 15, 30));
      expect(dandadan.nextEpisodeNumber, 4);
      expect(dandadan.fromLiveChart, isTrue);

      final frieren = entries.firstWhere((e) => e.mediaId == '46474');
      // Keeps Kitsu's exact timestamp (14:00) while adopting episode number 6.
      expect(frieren.nextRelease, DateTime.utc(2026, 12, 5, 14, 0));
      expect(frieren.nextEpisodeNumber, 6);
      expect(frieren.fromLiveChart, isFalse);

      final bebop = entries.firstWhere((e) => e.mediaId == '12');
      expect(bebop.nextRelease, isNull);
    });

    test('gracefully ignores LiveChart errors so Kitsu calendar still succeeds', () async {
      final fixture = _savedLibraryFixture();
      final lib = _fakeLibrary((_) async => _jsonOk(fixture));
      final failingSchedule = AiringSchedule(
        fetcher: ({required bool fromCache}) async => throw Exception('LiveChart offline'),
      );

      final entries = await lib.calendarEntries(
        enrichWithLiveChart: true,
        schedule: failingSchedule,
        now: fixedNow,
      );
      expect(entries, hasLength(4));
      expect(
        entries.firstWhere((e) => e.mediaId == '46474').nextRelease,
        DateTime.utc(2026, 12, 5, 14, 0),
      );
      expect(entries.firstWhere((e) => e.mediaId == '48100').nextRelease, isNull);
    });

    test('throws KitsuSessionExpired when signed out or currentProfile is null', () async {
      final signedOutLib = _fakeLibrary((_) async => _jsonOk({}), signedIn: false);
      expect(
        () => signedOutLib.calendarEntries(enrichWithLiveChart: false),
        throwsA(isA<KitsuSessionExpired>()),
      );

      final nullProfileLib = _fakeLibrary(
        (_) async => _jsonOk({'data': {'currentProfile': null}}),
      );
      expect(
        () => nullProfileLib.calendarEntries(enrichWithLiveChart: false),
        throwsA(isA<KitsuSessionExpired>()),
      );
    });
  });

  group('Day grouping, timezone conversion, and initial day selection', () {
    test('groups episodes into 7 days and shifts days across UTC vs JST timezones', () {
      final lateNightUtc = KitsuCalendarEntry(
        mediaId: '1',
        title: 'Late Night Show',
        status: ListEntryStatus.current,
        nextRelease: DateTime.utc(2026, 12, 3, 20, 0), // Dec 3 20:00 UTC == Dec 4 05:00 JST
      );
      final outOfRangePast = KitsuCalendarEntry(
        mediaId: '2',
        title: 'Yesterday Show',
        status: ListEntryStatus.current,
        nextRelease: DateTime.utc(2026, 12, 2, 12, 0),
      );
      final outOfRangeFuture = KitsuCalendarEntry(
        mediaId: '3',
        title: 'Next Month Show',
        status: ListEntryStatus.planned,
        nextRelease: DateTime.utc(2026, 12, 20, 12, 0),
      );

      final utcWeek = buildKitsuWeek(
        [lateNightUtc, outOfRangePast, outOfRangeFuture],
        now: fixedNow,
        timezone: TimezonePref.utc,
      );
      expect(utcWeek, hasLength(7));
      expect(utcWeek[0].entries.map((e) => e.mediaId), ['1']);
      expect(utcWeek[1].entries, isEmpty);
      expect(kitsuCalendarClock(lateNightUtc.nextRelease!, TimezonePref.utc, locale: 'en'), '20:00');

      final jstWeek = buildKitsuWeek(
        [lateNightUtc, outOfRangePast, outOfRangeFuture],
        now: fixedNow,
        timezone: TimezonePref.jst,
      );
      expect(jstWeek[0].entries, isEmpty);
      expect(jstWeek[1].entries.map((e) => e.mediaId), ['1']);
      expect(kitsuCalendarClock(lateNightUtc.nextRelease!, TimezonePref.jst, locale: 'en'), '05:00');
    });

    test('pickKitsuInitialDay never picks an empty day when another day has items', () {
      final entry = KitsuCalendarEntry(
        mediaId: '1',
        title: 'Friday Show',
        status: ListEntryStatus.current,
        nextRelease: DateTime.utc(2026, 12, 5, 14, 0), // day index 2 from Dec 3
      );
      final days = buildKitsuWeek([entry], now: fixedNow, timezone: TimezonePref.utc);
      expect(days[0].isEmpty, isTrue);
      expect(days[2].isNotEmpty, isTrue);
      expect(pickKitsuInitialDay(days, preferred: 0), 2);
      expect(pickKitsuInitialDay(days, preferred: 2), 2);

      final emptyDays = buildKitsuWeek(const [], now: fixedNow, timezone: TimezonePref.utc);
      expect(pickKitsuInitialDay(emptyDays, preferred: 0), 0);
    });
  });

  group('KitsuCalendarPage widget', () {
    testWidgets('opens on first non-empty day, supports Watching/Want to watch/All filters, and survives LiveChart failure',
        (tester) async {
      final fixture = _savedLibraryFixture();
      final lib = _fakeLibrary((_) async => _jsonOk(fixture));
      final failingSchedule = AiringSchedule(
        fetcher: ({required bool fromCache}) async => throw Exception('offline'),
      );

      await tester.pumpWidget(_wrapApp(
        KitsuCalendarPage(
          library: lib,
          schedule: failingSchedule,
          now: () => fixedNow,
          signedIn: true,
          timezone: TimezonePref.utc,
        ),
      ));
      await tester.pumpAndSettle();

      // Today (Dec 3) and Dec 4 are empty (LiveChart failed), so it must automatically open on
      // Dec 5 where Frieren airs instead of an empty day!
      expect(find.text('Sousou no Frieren'), findsOneWidget);
      expect(find.text('14:00'), findsOneWidget);
      expect(find.text('89%'), findsOneWidget);

      // Filter to Want to watch -> automatically jumps to Dec 6 where Tongari Boushi no Atelier airs.
      await tester.tap(find.text('Want to watch (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Tongari Boushi no Atelier'), findsOneWidget);
      expect(find.text('Sousou no Frieren'), findsNothing);

      // Filter back to Watching -> jumps back to Dec 5 (Frieren).
      await tester.tap(find.text('Watching (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Sousou no Frieren'), findsOneWidget);
      expect(find.text('Tongari Boushi no Atelier'), findsNothing);

      // Tap Today (empty day) explicitly -> shows day empty state.
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      expect(find.text('No episodes airing on this day.'), findsOneWidget);
    });

    testWidgets('timezone menu shifts late-night UTC episode to the next day in JST', (tester) async {
      final lib = _fakeLibrary((_) async => _jsonOk({
            'data': {
              'currentProfile': {
                'library': {
                  'all': {
                    'pageInfo': {'hasNextPage': false, 'endCursor': null},
                    'nodes': [
                      {
                        'id': '1',
                        'status': 'CURRENT',
                        'progress': 1,
                        'media': {
                          '__typename': 'Anime',
                          'id': '999',
                          'slug': 'midnight-anime',
                          'titles': {'canonical': 'Midnight Anime'},
                          'status': 'CURRENT',
                          'nextRelease': '2026-12-03T20:00:00Z',
                        },
                      },
                    ],
                  },
                },
              },
            },
          }));

      await tester.pumpWidget(_wrapApp(
        KitsuCalendarPage(
          library: lib,
          now: () => fixedNow,
          signedIn: true,
          timezone: TimezonePref.utc,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Midnight Anime'), findsOneWidget);
      expect(find.text('20:00'), findsOneWidget);

      // Open timezone popup menu and pick JST.
      await tester.tap(find.byTooltip('Time zone'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('JST (Japan)'));
      await tester.pumpAndSettle();

      expect(find.text('Midnight Anime'), findsOneWidget);
      expect(find.text('05:00'), findsOneWidget);
    });

    testWidgets('shows signed-out state when not signed in without making network calls',
        (tester) async {
      var requests = 0;
      final lib = _fakeLibrary((_) async {
        requests++;
        return _jsonOk({});
      });

      await tester.pumpWidget(_wrapApp(
        KitsuCalendarPage(
          library: lib,
          now: () => fixedNow,
          signedIn: false,
          timezone: TimezonePref.utc,
        ),
      ));
      await tester.pumpAndSettle();

      expect(requests, 0);
      expect(find.text('Sign in to Kitsu'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
    });

    testWidgets('shows empty state when no upcoming episodes exist in the next 7 days',
        (tester) async {
      final lib = _fakeLibrary((_) async => _jsonOk({
            'data': {
              'currentProfile': {
                'library': {
                  'all': {
                    'pageInfo': {'hasNextPage': false, 'endCursor': null},
                    'nodes': const [],
                  },
                },
              },
            },
          }));

      await tester.pumpWidget(_wrapApp(
        KitsuCalendarPage(
          library: lib,
          now: () => fixedNow,
          signedIn: true,
          timezone: TimezonePref.utc,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('No upcoming episodes'), findsOneWidget);
    });

    testWidgets('tapping a row opens KitsuMediaPage via openKitsuTitle', (tester) async {
      final previousDetail = KitsuMediaDetailService.instance;
      addTearDown(() => KitsuMediaDetailService.instance = previousDetail);

      // Stub KitsuMediaDetailService so pushing KitsuMediaPage never touches the live network.
      final stubClient = MockClient((_) async => _jsonOk({'data': {'findAnimeById': null}}));
      final stubRest = KitsuHttp(publicClient: stubClient);
      final stubGql = KitsuGraphql(client: stubClient, rest: stubRest);
      KitsuMediaDetailService.instance = KitsuMediaDetailService(graphql: stubGql);

      final observer = _RecordingObserver();
      final fixture = _savedLibraryFixture();
      final lib = _fakeLibrary((_) async => _jsonOk(fixture));
      final emptySchedule = AiringSchedule(fetcher: ({required bool fromCache}) async => const []);

      await tester.pumpWidget(_wrapApp(
        KitsuCalendarPage(
          library: lib,
          schedule: emptySchedule,
          now: () => fixedNow,
          signedIn: true,
          timezone: TimezonePref.utc,
        ),
        observer: observer,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sousou no Frieren'));
      await tester.pumpAndSettle();

      expect(find.byType(KitsuMediaPage), findsOneWidget);
      final mediaPage = tester.widget<KitsuMediaPage>(find.byType(KitsuMediaPage));
      expect(mediaPage.kind, KitsuMediaKind.anime);
      expect(mediaPage.id, '46474');
      expect(mediaPage.slug, 'sousou-no-frieren');
      expect(mediaPage.title, 'Sousou no Frieren');
    });

    testWidgets('renders localized French strings cleanly', (tester) async {
      await S.load(const Locale('fr', 'FR'));
      addTearDown(() => S.load(const Locale('en')));

      final fixture = _savedLibraryFixture();
      final lib = _fakeLibrary((_) async => _jsonOk(fixture));
      final emptySchedule = AiringSchedule(fetcher: ({required bool fromCache}) async => const []);

      await tester.pumpWidget(_wrapApp(
        KitsuCalendarPage(
          library: lib,
          schedule: emptySchedule,
          now: () => fixedNow,
          signedIn: true,
          timezone: TimezonePref.utc,
        ),
        locale: const Locale('fr', 'FR'),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Calendrier'), findsOneWidget);
      expect(find.text('Tous (2)'), findsOneWidget);
      expect(find.text('En cours (1)'), findsOneWidget);
      expect(find.text('À voir (1)'), findsOneWidget);
      expect(find.text('Aujourd’hui'), findsOneWidget);
    });
  });
}
