import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_media_page.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/user/preferences/content_preferences.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_page.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

import '../../helpers/no_network.dart';

Map<String, dynamic> _mediaJson({
  required int id,
  required String romaji,
  String? english,
  String? nativeTitle,
  String format = 'TV',
  int? episodes = 12,
  int? weightedScore = 82,
  bool isAdult = false,
  String? coverUrl,
}) =>
    {
      'id': id,
      'idMal': id + 10000,
      'type': 'ANIME',
      'format': format,
      'status': 'RELEASING',
      'episodes': episodes,
      'chapters': null,
      'genres': const ['Action', 'Fantasy'],
      'seasonYear': 2026,
      'popularity': 42000,
      'weightedScore': weightedScore,
      'isAdult': isAdult,
      'title': {
        'romaji': romaji,
        'english': english,
        'native': nativeTitle,
      },
      'coverImage': {
        'large': coverUrl,
        'extraLarge': coverUrl,
      },
      'bannerImage': null,
      'nextAiringEpisode': null,
    };

Map<String, dynamic> _airingRowJson({
  required int id,
  required String romaji,
  String? english,
  String? nativeTitle,
  required int episode,
  required DateTime atUtc,
  String format = 'TV',
  int? episodes = 12,
  int? weightedScore = 82,
  bool isAdult = false,
}) =>
    {
      'episode': episode,
      'airingAt': atUtc.toUtc().millisecondsSinceEpoch ~/ 1000,
      'media': _mediaJson(
        id: id,
        romaji: romaji,
        english: english,
        nativeTitle: nativeTitle,
        format: format,
        episodes: episodes,
        weightedScore: weightedScore,
        isAdult: isAdult,
      ),
    };

Map<String, dynamic> _airingPageResponse({
  required List<Map<String, dynamic>> schedules,
  required bool hasNextPage,
}) =>
    {
      'data': {
        'Page': {
          'pageInfo': {'hasNextPage': hasNextPage},
          'airingSchedules': schedules,
        },
      },
    };

Map<String, dynamic> _listCollectionResponse(List<Map<String, dynamic>> entries) => {
      'data': {
        'MediaListCollection': {
          'hasNextChunk': false,
          'lists': [
            {'entries': entries},
          ],
        },
      },
    };

Map<String, dynamic> _listEntryJson({
  required int mediaId,
  required String title,
  required String status,
  int progress = 3,
}) =>
    {
      'id': mediaId * 10,
      'status': status,
      'progress': progress,
      'progressVolumes': 0,
      'repeat': status == 'REPEATING' ? 1 : 0,
      'priority': 0,
      'private': false,
      'hiddenFromStatusLists': false,
      'notes': '',
      'scoreRaw': 80,
      'score': 8.0,
      'customLists': const <Object>[],
      'advancedScores': const <String, Object>{},
      'media': _mediaJson(id: mediaId, romaji: title),
    };

AnilistGraphql _fakeGraphql(
  Future<http.Response> Function(Map<String, dynamic> payload, bool auth) handler,
) {
  return AnilistGraphql(
    sender: (body, {required bool auth}) async {
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      return handler(decoded, auth);
    },
  );
}

http.Response _jsonResponse(Map<String, dynamic> body, {int statusCode = 200}) =>
    http.Response(
      jsonEncode(body),
      statusCode,
      headers: const {'content-type': 'application/json'},
    );

Future<void> _pumpCalendar(
  WidgetTester tester,
  Widget page, {
  Locale locale = const Locale('en'),
  NavigatorObserver? observer,
}) async {
  await S.load(locale);
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF02A9FF));
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        extensions: [AppColors.fromScheme(scheme)],
      ),
      navigatorObservers: [if (observer != null) observer],
      home: page,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  forbidNetwork();

  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('fr_FR');
    await S.load(const Locale('en'));
  });

  group('AnilistDiscoverService airing paging & filtering', () {
    test('airingRange pages across multiple pages, deduplicates, and filters adult/titleLang', () async {
      final seenPages = <int>[];
      final day0 = DateTime.utc(2026, 10, 29, 10, 0);
      final day2 = DateTime.utc(2026, 10, 31, 14, 30);
      final day6 = DateTime.utc(2026, 11, 4, 21, 0);

      final gql = _fakeGraphql((payload, auth) async {
        final vars = payload['variables'] as Map<String, dynamic>;
        final page = vars['page'] as int;
        seenPages.add(page);
        if (page == 1) {
          return _jsonResponse(_airingPageResponse(
            hasNextPage: true,
            schedules: [
              _airingRowJson(
                id: 101,
                romaji: 'Sousou no Frieren',
                english: 'Frieren: Beyond Journey\'s End',
                episode: 1,
                atUtc: day0,
              ),
              _airingRowJson(
                id: 999,
                romaji: 'Adult Show',
                episode: 3,
                atUtc: day0.add(const Duration(hours: 1)),
                isAdult: true,
              ),
            ],
          ));
        }
        if (page == 2) {
          return _jsonResponse(_airingPageResponse(
            hasNextPage: true,
            schedules: [
              // Boundary duplicate of page 1 item (should be deduplicated).
              _airingRowJson(
                id: 101,
                romaji: 'Sousou no Frieren',
                english: 'Frieren: Beyond Journey\'s End',
                episode: 1,
                atUtc: day0,
              ),
              _airingRowJson(
                id: 202,
                romaji: 'Dandadan',
                english: 'DAN DA DAN',
                episode: 5,
                atUtc: day2,
              ),
            ],
          ));
        }
        return _jsonResponse(_airingPageResponse(
          hasNextPage: false,
          schedules: [
            // Same anime airing a second episode later in the week (distinct episode kept!).
            _airingRowJson(
              id: 101,
              romaji: 'Sousou no Frieren',
              english: 'Frieren: Beyond Journey\'s End',
              episode: 2,
              atUtc: day6,
            ),
          ],
        ));
      });

      final service = AnilistDiscoverService(
        client: gql,
        titleLang: () => 'en',
        signedIn: () => false,
        appAdult: () => false,
      );

      final items = await service.airingRange(
        DateTime.utc(2026, 10, 28, 23, 59, 59),
        DateTime.utc(2026, 11, 5, 0, 0, 0),
      );

      expect(seenPages, [1, 2, 3]);
      expect(items.length, 3);
      expect(items.map((e) => (e.media.id, e.episode, e.media.title)), [
        (101, 1, 'Frieren: Beyond Journey\'s End'),
        (202, 5, 'DAN DA DAN'),
        (101, 2, 'Frieren: Beyond Journey\'s End'),
      ]);
    });

    test('airingRange includes adult titles when allowed and honours maxPages cap', () async {
      var calls = 0;
      final gql = _fakeGraphql((payload, auth) async {
        calls++;
        return _jsonResponse(_airingPageResponse(
          hasNextPage: true,
          schedules: [
            _airingRowJson(
              id: calls,
              romaji: 'Adult $calls',
              episode: 1,
              atUtc: DateTime.utc(2026, 10, 29, calls),
              isAdult: true,
            ),
          ],
        ));
      });

      final service = AnilistDiscoverService(
        client: gql,
        titleLang: () => 'ro',
        signedIn: () => false,
        appAdult: () => true,
      );

      final items = await service.airingRange(
        DateTime.utc(2026, 10, 29),
        DateTime.utc(2026, 11, 5),
        maxPages: 2,
      );

      expect(calls, 2);
      expect(items.length, 2);
      expect(items.first.media.title, 'Adult 1');
    });
  });

  group('7-day grouping, timezone conversion, and My list filtering', () {
    test('groups episodes into 7 days accurately in UTC vs JST across midnight boundary', () {
      // Now = 2026-10-29 12:00 UTC (2026-10-29 21:00 JST)
      // Episode = 2026-10-29 16:00 UTC -> 2026-10-29 16:00 in UTC (day 0),
      //                                -> 2026-10-30 01:00 in JST (day 1!)
      final now = DateTime.utc(2026, 10, 29, 12, 0);
      final epAt = DateTime.utc(2026, 10, 29, 16, 0);
      final parsed = AnilistDiscoverService.parseAiringPage(
        _airingPageResponse(
          hasNextPage: false,
          schedules: [
            _airingRowJson(id: 1, romaji: 'Midnight Shift', episode: 4, atUtc: epAt),
            // Outside 7-day window (day 8): excluded
            _airingRowJson(
              id: 2,
              romaji: 'Next Week',
              episode: 1,
              atUtc: DateTime.utc(2026, 11, 6, 10, 0),
            ),
          ],
        )['data'] as Map<String, dynamic>,
      );

      final utcDays = buildAnilistCalendarDays(
        parsed.items,
        now: now,
        timezone: TimezonePref.utc,
      );
      expect(utcDays.length, 7);
      expect(utcDays[0].isToday, isTrue);
      expect(utcDays[0].items.map((e) => e.media.id), [1]);
      expect(utcDays[1].items, isEmpty);
      expect(formatAnilistAirTime(epAt, TimezonePref.utc), '16:00');

      final jstDays = buildAnilistCalendarDays(
        parsed.items,
        now: now,
        timezone: TimezonePref.jst,
      );
      expect(jstDays.length, 7);
      expect(jstDays[0].items, isEmpty);
      expect(jstDays[1].items.map((e) => e.media.id), [1]);
      expect(formatAnilistAirTime(epAt, TimezonePref.jst), '01:00');
      expect(pickInitialAnilistCalendarDay(jstDays), 1);

      // Verify window bounds include exact midnight airings on day 0.
      final jstWindow = anilistCalendarWindow(now, TimezonePref.jst);
      final exactJstMidnight = DateTime.utc(2026, 10, 28, 15, 0, 0); // 2026-10-29 00:00 JST
      expect(exactJstMidnight.isAfter(jstWindow.fromUtc), isTrue);
      expect(exactJstMidnight.isBefore(jstWindow.toUtc), isTrue);
    });

    test('onlyMyList keeps Watching, Rewatching, and Planning while excluding Dropped/Paused/Completed', () {
      final now = DateTime.utc(2026, 10, 29, 9, 0);
      final parsed = AnilistDiscoverService.parseAiringPage(
        _airingPageResponse(
          hasNextPage: false,
          schedules: [
            _airingRowJson(id: 1, romaji: 'Watching Anime', episode: 4, atUtc: DateTime.utc(2026, 10, 29, 10)),
            _airingRowJson(id: 2, romaji: 'Planning Anime', episode: 1, atUtc: DateTime.utc(2026, 10, 29, 11)),
            _airingRowJson(id: 3, romaji: 'Rewatching Anime', episode: 6, atUtc: DateTime.utc(2026, 10, 29, 12)),
            _airingRowJson(id: 4, romaji: 'Dropped Anime', episode: 2, atUtc: DateTime.utc(2026, 10, 29, 13)),
            _airingRowJson(id: 5, romaji: 'Paused Anime', episode: 7, atUtc: DateTime.utc(2026, 10, 29, 14)),
            _airingRowJson(id: 6, romaji: 'Unlisted Anime', episode: 8, atUtc: DateTime.utc(2026, 10, 29, 15)),
          ],
        )['data'] as Map<String, dynamic>,
      );

      final listMap = {
        1: const ListEntryView(id: 1, category: 'anime', title: 'Watching Anime', status: ListEntryStatus.current),
        2: const ListEntryView(id: 2, category: 'anime', title: 'Planning Anime', status: ListEntryStatus.planned),
        3: const ListEntryView(
            id: 3, category: 'anime', title: 'Rewatching Anime', status: ListEntryStatus.current, repeating: true),
        4: const ListEntryView(id: 4, category: 'anime', title: 'Dropped Anime', status: ListEntryStatus.dropped),
        5: const ListEntryView(id: 5, category: 'anime', title: 'Paused Anime', status: ListEntryStatus.onHold),
      };

      final mineDays = buildAnilistCalendarDays(
        parsed.items,
        now: now,
        timezone: TimezonePref.utc,
        listByMediaId: listMap,
        onlyMyList: true,
      );
      expect(mineDays[0].items.map((e) => e.media.id), [1, 2, 3]);
      expect(mineDays[0].items[2].anilistStatusCode, 'REPEATING');

      final allDays = buildAnilistCalendarDays(
        parsed.items,
        now: now,
        timezone: TimezonePref.utc,
        listByMediaId: listMap,
        onlyMyList: false,
      );
      expect(allDays[0].items.map((e) => e.media.id), [1, 2, 3, 4, 5, 6]);
    });
  });

  group('AnilistCalendarPage widget tests', () {
    testWidgets('shows day-grouped vertical timeline and folds/unfolds days smoothly',
        (tester) async {
      final now = DateTime.utc(2026, 10, 29, 10, 0);
      final day2At = DateTime.utc(2026, 10, 31, 15, 30);
      final day4At = DateTime.utc(2026, 11, 2, 18, 0);

      final gql = _fakeGraphql((payload, auth) async {
        return _jsonResponse(_airingPageResponse(
          hasNextPage: false,
          schedules: [
            _airingRowJson(
              id: 501,
              romaji: 'Saturday Premiere',
              episode: 1,
              episodes: 12,
              atUtc: day2At,
              weightedScore: 88,
            ),
            _airingRowJson(
              id: 502,
              romaji: 'Monday Finale',
              episode: 12,
              episodes: 12,
              atUtc: day4At,
              weightedScore: 76,
            ),
          ],
        ));
      });

      final discover = AnilistDiscoverService(
        client: gql,
        titleLang: () => 'ro',
        signedIn: () => false,
        appAdult: () => false,
        clock: () => now,
      );

      await _pumpCalendar(
        tester,
        AnilistCalendarPage(
          discoverService: discover,
          signedIn: false,
          timezone: TimezonePref.utc,
          clock: () => now,
        ),
      );

      // Vertical timeline displays all non-empty days with Ep X : Title rows.
      expect(find.text('Ep 1 : Saturday Premiere'), findsOneWidget);
      expect(find.text('15:30'), findsOneWidget);
      expect(find.text('Ep 12 : Monday Finale'), findsOneWidget);
      expect(find.text('18:00'), findsOneWidget);

      // Signed out: My list toggle & status filter FAB are hidden.
      expect(find.byIcon(Icons.format_list_bulleted_rounded), findsNothing);
      expect(find.byIcon(Icons.filter_list_rounded), findsNothing);

      // Tapping a day header folds that day's rows; tapping again expands them.
      await tester.tap(find.text('Saturday'));
      await tester.pumpAndSettle();
      expect(find.text('Ep 1 : Saturday Premiere'), findsNothing);
      expect(find.text('Ep 12 : Monday Finale'), findsOneWidget);

      await tester.tap(find.text('Saturday'));
      await tester.pumpAndSettle();
      expect(find.text('Ep 1 : Saturday Premiere'), findsOneWidget);
    });

    testWidgets('My list vs All toggle filters Watching/Planning and shows status badges',
        (tester) async {
      final now = DateTime.utc(2026, 10, 29, 10, 0);
      final discoverGql = _fakeGraphql((payload, auth) async {
        return _jsonResponse(_airingPageResponse(
          hasNextPage: false,
          schedules: [
            _airingRowJson(
              id: 10,
              romaji: 'My Watching Show',
              episode: 5,
              atUtc: DateTime.utc(2026, 10, 29, 12, 0),
            ),
            _airingRowJson(
              id: 20,
              romaji: 'My Planning Show',
              episode: 1,
              atUtc: DateTime.utc(2026, 10, 29, 13, 0),
            ),
            _airingRowJson(
              id: 30,
              romaji: 'Other Airing Show',
              episode: 8,
              atUtc: DateTime.utc(2026, 10, 29, 14, 0),
            ),
          ],
        ));
      });
      final listGql = _fakeGraphql((payload, auth) async {
        return _jsonResponse(_listCollectionResponse([
          _listEntryJson(mediaId: 10, title: 'My Watching Show', status: 'CURRENT'),
          _listEntryJson(mediaId: 20, title: 'My Planning Show', status: 'PLANNING'),
        ]));
      });

      final discover = AnilistDiscoverService(
        client: discoverGql,
        titleLang: () => 'ro',
        signedIn: () => true,
        appAdult: () => false,
        clock: () => now,
      );
      final listService = AnilistListService(
        client: listGql,
        owner: () => 'alice',
        titleLang: () => 'ro',
        clock: () => now,
      );

      await _pumpCalendar(
        tester,
        AnilistCalendarPage(
          discoverService: discover,
          listService: listService,
          signedIn: true,
          timezone: TimezonePref.utc,
          clock: () => now,
        ),
      );

      // Defaults to "My list" because signed-in user has Watching/Planning matches.
      expect(find.text('My list'), findsOneWidget);
      expect(find.text('Ep 5 : My Watching Show'), findsOneWidget);
      expect(find.text('Ep 1 : My Planning Show'), findsOneWidget);
      expect(find.text('WATCHING'), findsOneWidget);
      expect(find.text('PLAN TO WATCH'), findsOneWidget);
      expect(find.text('Ep 8 : Other Airing Show'), findsNothing);

      // Toggle to "All" via top-bar button -> shows all 3 entries (and keeps status badges).
      await tester.tap(find.byIcon(Icons.format_list_bulleted_rounded));
      await tester.pumpAndSettle();
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Ep 5 : My Watching Show'), findsOneWidget);
      expect(find.text('Ep 1 : My Planning Show'), findsOneWidget);
      expect(find.text('Ep 8 : Other Airing Show'), findsOneWidget);
      expect(find.text('WATCHING'), findsOneWidget);

      // Toggle back to "My list".
      await tester.tap(find.byIcon(Icons.format_list_bulleted_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Ep 8 : Other Airing Show'), findsNothing);
    });

    testWidgets('gracefully defaults to All when signed-in user has no Watching/Planning matches',
        (tester) async {
      final now = DateTime.utc(2026, 10, 29, 10, 0);
      final discoverGql = _fakeGraphql((payload, auth) async {
        return _jsonResponse(_airingPageResponse(
          hasNextPage: false,
          schedules: [
            _airingRowJson(
              id: 77,
              romaji: 'Public Seasonal Anime',
              episode: 3,
              atUtc: DateTime.utc(2026, 10, 29, 12, 0),
            ),
          ],
        ));
      });
      final listGql = _fakeGraphql((payload, auth) async {
        return _jsonResponse(_listCollectionResponse(const []));
      });

      final discover = AnilistDiscoverService(
        client: discoverGql,
        titleLang: () => 'ro',
        signedIn: () => true,
        appAdult: () => false,
        clock: () => now,
      );
      final listService = AnilistListService(
        client: listGql,
        owner: () => 'bob',
        titleLang: () => 'ro',
        clock: () => now,
      );

      await _pumpCalendar(
        tester,
        AnilistCalendarPage(
          discoverService: discover,
          listService: listService,
          signedIn: true,
          timezone: TimezonePref.utc,
          clock: () => now,
        ),
      );

      // Automatically shows All rather than an empty screen.
      expect(find.text('Ep 3 : Public Seasonal Anime'), findsOneWidget);

      // Explicitly toggling "My list" shows the filtered-empty state with a "Show all" button.
      await tester.tap(find.byIcon(Icons.format_list_bulleted_rounded));
      await tester.pumpAndSettle();
      expect(find.text('No episode matches this filter'), findsOneWidget);
      expect(find.text('Show all'), findsOneWidget);

      await tester.tap(find.text('Show all'));
      await tester.pumpAndSettle();
      expect(find.text('Ep 3 : Public Seasonal Anime'), findsOneWidget);
    });

    testWidgets('tapping a row opens AniList media page via opener callback and default route',
        (tester) async {
      final now = DateTime.utc(2026, 10, 29, 10, 0);
      final discoverGql = _fakeGraphql((payload, auth) async {
        return _jsonResponse(_airingPageResponse(
          hasNextPage: false,
          schedules: [
            _airingRowJson(
              id: 4242,
              romaji: 'Clickable Show',
              episode: 4,
              atUtc: DateTime.utc(2026, 10, 29, 15, 0),
            ),
          ],
        ));
      });

      final discover = AnilistDiscoverService(
        client: discoverGql,
        titleLang: () => 'ro',
        signedIn: () => false,
        appAdult: () => false,
        clock: () => now,
      );

      ({String category, int id, String? title})? opened;
      await _pumpCalendar(
        tester,
        AnilistCalendarPage(
          discoverService: discover,
          signedIn: false,
          timezone: TimezonePref.utc,
          clock: () => now,
          onOpenTitle: (context, {required category, required id, title, coverUrl}) async {
            opened = (category: category, id: id, title: title);
          },
        ),
      );

      await tester.tap(find.text('Ep 4 : Clickable Show'));
      await tester.pumpAndSettle();
      expect(opened, (category: 'anime', id: 4242, title: 'Clickable Show'));

      // Also verify default onOpenTitle pushes AnilistMediaPage.
      await _pumpCalendar(
        tester,
        AnilistCalendarPage(
          discoverService: discover,
          signedIn: false,
          timezone: TimezonePref.utc,
          clock: () => now,
        ),
      );
      await tester.tap(find.text('Ep 4 : Clickable Show'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AnilistMediaPage), findsOneWidget);
    });

    testWidgets('empty schedule and error state with retry recover cleanly', (tester) async {
      final now = DateTime.utc(2026, 10, 29, 10, 0);
      var attempt = 0;
      final gql = _fakeGraphql((payload, auth) async {
        attempt++;
        if (attempt == 1) {
          return _jsonResponse({'errors': [{'message': 'Server error'}]}, statusCode: 500);
        }
        if (attempt == 2) {
          return _jsonResponse(_airingPageResponse(hasNextPage: false, schedules: const []));
        }
        return _jsonResponse(_airingPageResponse(
          hasNextPage: false,
          schedules: [
            _airingRowJson(
              id: 88,
              romaji: 'Recovered Anime',
              episode: 2,
              atUtc: DateTime.utc(2026, 10, 29, 16, 0),
            ),
          ],
        ));
      });

      final discover = AnilistDiscoverService(
        client: gql,
        titleLang: () => 'ro',
        signedIn: () => false,
        appAdult: () => false,
        clock: () => now,
      );

      await _pumpCalendar(
        tester,
        AnilistCalendarPage(
          discoverService: discover,
          signedIn: false,
          timezone: TimezonePref.utc,
          clock: () => now,
        ),
      );

      // Attempt 1 failed -> error state shown with retry button.
      expect(find.text("Couldn't load the schedule"), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);

      // Attempt 2 returns empty schedule -> empty schedule state shown.
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('No airing schedule available'), findsOneWidget);

      // Attempt 3 via refresh action in top-bar menu -> schedule recovers and displays episode.
      await tester.tap(find.byIcon(Icons.public_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();
      expect(find.text('Ep 2 : Recovered Anime'), findsOneWidget);
    });

    testWidgets('timezone menu shifts displayed times and day bucket from UTC to JST', (tester) async {
      final now = DateTime.utc(2026, 10, 29, 12, 0);
      final epAt = DateTime.utc(2026, 10, 29, 16, 0); // 16:00 UTC = 01:00 JST next day
      final gql = _fakeGraphql((payload, auth) async {
        return _jsonResponse(_airingPageResponse(
          hasNextPage: false,
          schedules: [
            _airingRowJson(id: 300, romaji: 'Timezone Test Show', episode: 7, atUtc: epAt),
          ],
        ));
      });

      final discover = AnilistDiscoverService(
        client: gql,
        titleLang: () => 'ro',
        signedIn: () => false,
        appAdult: () => false,
        clock: () => now,
      );

      await _pumpCalendar(
        tester,
        AnilistCalendarPage(
          discoverService: discover,
          signedIn: false,
          timezone: TimezonePref.utc,
          clock: () => now,
        ),
      );

      expect(find.text('16:00'), findsOneWidget);

      // Switch timezone to JST via top-bar menu.
      await tester.tap(find.byIcon(Icons.public_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('JST (Japan)'));
      await tester.pumpAndSettle();

      // Now shows 01:00 on the next day bucket in the timeline.
      expect(find.text('01:00'), findsOneWidget);
      expect(find.text('Ep 7 : Timezone Test Show'), findsOneWidget);
    });

    testWidgets('renders French translations completely without English leftovers', (tester) async {
      final now = DateTime.utc(2026, 10, 29, 10, 0);
      final discoverGql = _fakeGraphql((payload, auth) async {
        return _jsonResponse(_airingPageResponse(
          hasNextPage: false,
          schedules: [
            _airingRowJson(
              id: 10,
              romaji: 'Anime FR',
              episode: 1,
              atUtc: DateTime.utc(2026, 10, 29, 12, 0),
            ),
          ],
        ));
      });
      final listGql = _fakeGraphql((payload, auth) async {
        return _jsonResponse(_listCollectionResponse([
          _listEntryJson(mediaId: 10, title: 'Anime FR', status: 'CURRENT'),
        ]));
      });

      final discover = AnilistDiscoverService(
        client: discoverGql,
        titleLang: () => 'ro',
        signedIn: () => true,
        appAdult: () => false,
        clock: () => now,
      );
      final listService = AnilistListService(
        client: listGql,
        owner: () => 'alice',
        titleLang: () => 'ro',
        clock: () => now,
      );

      await _pumpCalendar(
        tester,
        AnilistCalendarPage(
          discoverService: discover,
          listService: listService,
          signedIn: true,
          timezone: TimezonePref.utc,
          clock: () => now,
        ),
        locale: const Locale('fr', 'FR'),
      );

      expect(find.text('Calendrier de diffusion'), findsOneWidget);
      expect(find.text('Ma liste'), findsOneWidget);
      expect(find.textContaining('Aujourd’hui'), findsOneWidget);
      expect(find.text('EN COURS'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.format_list_bulleted_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Tous'), findsOneWidget);
    });
  });
}
