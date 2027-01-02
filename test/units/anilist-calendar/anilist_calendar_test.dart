import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_logic.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_page.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_source.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

// Shapes follow AniList's `airingSchedules` and `Page.media(onList: true)` answers; every
// request goes to a fake sender.

final DateTime _day = DateTime.utc(2026, 11, 25);
final int _t = _day.millisecondsSinceEpoch ~/ 1000;

/// (media id, episode, airingAt, list status or null, progress).
final List<(int, int, int, String?, int)> _schedule = [
  (1, 1, _t + 3600, 'CURRENT', 0),
  (2, 4, _t + 7200, null, 0),
  (3, 2, _t + 36000, 'PLANNING', 0),
  (4, 9, _t + 86400 * 2, 'COMPLETED', 9),
];

Map<String, dynamic> _media(int id, {String? status, int progress = 0, bool adult = false}) => {
      'id': id,
      'type': 'ANIME',
      'format': 'TV',
      'status': 'RELEASING',
      'episodes': 12,
      'isAdult': adult,
      'title': {'romaji': 'Show $id'},
      'coverImage': {'large': 'https://x/$id.jpg'},
      if (status != null) 'mediaListEntry': {'id': 100 + id, 'status': status, 'progress': progress, 'score': 0},
    };

class _Fake {
  final List<String> queries = [];
  final List<Map<String, dynamic>> writes = [];

  late final AnilistGraphql gql = AnilistGraphql(sender: (body, {required auth}) async {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final query = json['query'] as String;
    final vars = (json['variables'] as Map?)?.cast<String, dynamic>() ?? const {};
    queries.add(query);
    Map<String, dynamic> data;
    if (query.contains('SaveMediaListEntry')) {
      writes.add(vars);
      data = {
        'SaveMediaListEntry': {'id': vars['id'], 'status': vars['status'] ?? 'CURRENT', 'progress': vars['progress'], 'score': 0},
      };
    } else if (query.contains('displayAdultContent')) {
      data = {
        'Viewer': {'options': {'displayAdultContent': false}},
      };
    } else if (query.contains('onList: true')) {
      data = {
        'Page': {
          'pageInfo': {'hasNextPage': false},
          'media': [
            for (final s in _schedule)
              if (s.$4 != null) _media(s.$1, status: s.$4, progress: s.$5),
          ],
        },
      };
    } else {
      final ids = (vars['ids'] as List?)?.cast<int>();
      data = {};
      final alias = RegExp(r'(w\d+p(\d+)): Page[\s\S]*?airingAt_greater: (\d+), airingAt_lesser: (\d+)');
      for (final m in alias.allMatches(query)) {
        final from = int.parse(m.group(3)!);
        final to = int.parse(m.group(4)!);
        final withEntry = query.contains('mediaListEntry');
        data[m.group(1)!] = {
          'pageInfo': {'hasNextPage': false},
          'airingSchedules': [
            for (final s in _schedule)
              if (s.$3 > from && s.$3 < to && (ids == null || ids.contains(s.$1)))
                {
                  'episode': s.$2,
                  'airingAt': s.$3,
                  'media': _media(s.$1, status: withEntry ? s.$4 : null, progress: s.$5),
                },
          ],
        };
      }
    }
    return http.Response(jsonEncode({'data': data}), 200);
  });
}

Future<_Fake> _pump(WidgetTester tester, {bool signedIn = true}) async {
  final fake = _Fake();
  final discover = AnilistDiscoverService(client: fake.gql, signedIn: () => signedIn, appAdult: () => false);
  final source = AnilistCalendarSource(client: fake.gql, discover: discover, titleLang: () => 'ro');
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: const [S.delegate],
    home: AnilistCalendarPage(
      source: source,
      write: AnilistListWrite(client: fake.gql),
      statusCache: ListStatusCache(),
      zone: TimezonePref.utc,
      now: () => _day.add(const Duration(hours: 2, minutes: 30)),
    ),
  ));
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AnilistCalendarLayoutStore.instance.reset();
  });

  test('day bounds follow the time zone setting', () {
    final day = DateTime(2026, 11, 25);
    expect(anilistDayStart(day, TimezonePref.utc), DateTime.utc(2026, 11, 25));
    expect(anilistDayStart(day, TimezonePref.jst), DateTime.utc(2026, 11, 24, 15));
    expect(anilistInZone(DateTime.utc(2026, 11, 24, 16), TimezonePref.jst), DateTime.utc(2026, 11, 25, 1));
    expect(anilistZoneDay(DateTime.utc(2026, 11, 24, 16), TimezonePref.jst), DateTime(2026, 11, 25));
  });

  test('statuses map to the list colours, REPEATING as watching', () {
    expect(anilistListStatus('CURRENT'), ListEntryStatus.current);
    expect(anilistListStatus('REPEATING'), ListEntryStatus.current);
    expect(anilistListStatus('PLANNING'), ListEntryStatus.planned);
    expect(anilistListStatus('PAUSED'), ListEntryStatus.onHold);
    expect(anilistListStatus(null), isNull);
  });

  test('a schedule page keeps the entry, drops adult titles, reads hasNextPage', () {
    final page = AnilistCalendarSource.parsePage({
      'pageInfo': {'hasNextPage': true},
      'airingSchedules': [
        {'episode': 1, 'airingAt': _t, 'media': _media(1, status: 'CURRENT', progress: 3)},
        {'episode': 1, 'airingAt': _t, 'media': _media(2, adult: true)},
        {'episode': 5, 'airingAt': _t + 60, 'media': _media(3)},
      ],
    });
    expect(page.items.map((a) => a.media.id), [1, 3]);
    expect(page.items.first.entry?.progress, 3);
    expect(page.items.last.entry, isNull);
    expect(page.hasNext, isTrue);
  });

  test('grouping by day merges a title airing several episodes at once and searches', () {
    final episodes = [
      for (final e in [1, 2])
        AnilistCalendarEpisode(media: AnilistCalendarSource.parsePage({
          'airingSchedules': [
            {'episode': e, 'airingAt': _t + 60, 'media': _media(7)},
          ],
        }).items.single.media, episode: e, at: DateTime.fromMillisecondsSinceEpoch((_t + 60) * 1000, isUtc: true)),
    ];
    final byDay = anilistAiringsByDay(episodes, zone: TimezonePref.utc);
    expect(byDay.keys, [DateTime(2026, 11, 25)]);
    expect(byDay.values.single.single.length, 2);
    expect(byDay.values.single.single.episodeLabel, 'Ep. 1 - 2 / 12');
    expect(anilistAiringsByDay(episodes, zone: TimezonePref.utc, query: 'nope'), isEmpty);
  });

  test('countdown units', () {
    final now = DateTime.utc(2026, 1, 1);
    expect(anilistCountdown(now.add(const Duration(days: 2, hours: 3)), now), (2, AnilistCountdownUnit.days));
    expect(anilistCountdown(now.add(const Duration(hours: 5)), now), (5, AnilistCountdownUnit.hours));
    expect(anilistCountdown(now.add(const Duration(seconds: 20)), now), (1, AnilistCountdownUnit.minutes));
    expect(anilistCountdown(now.subtract(const Duration(minutes: 1)), now), isNull);
  });

  testWidgets('My titles reads the list then only its episodes, batched; All shows every title', (tester) async {
    final fake = await _pump(tester);
    final scheduleRequests = fake.queries.where((q) => q.contains('airingSchedules')).toList();
    // The month grid covers five or six weeks: at most two requests of three pages.
    expect(scheduleRequests.length, lessThanOrEqualTo(2));
    expect(scheduleRequests.every((q) => q.contains(r'mediaId_in: $ids')), isTrue);
    expect(find.text('Show 1'), findsOneWidget);
    expect(find.text('Show 3'), findsOneWidget);
    expect(find.text('Show 2'), findsNothing, reason: 'not on the list');
    expect(find.textContaining('Ep. 1 / 12'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('anilist-calendar-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All anime').last);
    await tester.pumpAndSettle();
    expect(find.text('Show 2'), findsOneWidget);
    expect(find.text('Show 1'), findsOneWidget);
  });

  testWidgets('search narrows the day after the typing pauses', (tester) async {
    await _pump(tester);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'show 3');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Show 1'), findsOneWidget, reason: 'still typing');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('Show 1'), findsNothing);
    expect(find.text('Show 3'), findsOneWidget);
  });

  testWidgets('long press on an aired episode asks, then saves the progress', (tester) async {
    final fake = await _pump(tester);
    InkWell row(String title) =>
        tester.widget<InkWell>(find.ancestor(of: find.text(title), matching: find.byType(InkWell)).first);
    expect(row('Show 3').onLongPress, isNull, reason: 'not aired yet');
    expect(row('Show 1').onLongPress, isNotNull);

    await tester.longPress(find.text('Show 1'));
    await tester.pumpAndSettle();
    expect(fake.writes, isEmpty, reason: 'nothing saved before the confirmation');
    await tester.tap(find.text('Mark Ep. 1 watched'));
    await tester.pumpAndSettle();
    expect(fake.writes.single, {'id': 101, 'progress': 1});
    expect(find.text('Ep. 1 marked watched'), findsOneWidget);
    // The status cache writes its change a moment later.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Upcoming lists the coming episodes only, by day', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Upcoming'));
    await tester.pumpAndSettle();
    expect(find.text('Show 1'), findsNothing, reason: 'already aired');
    expect(find.text('Show 3'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
  });

  testWidgets('signed out: no filter, every title', (tester) async {
    await _pump(tester, signedIn: false);
    expect(find.byKey(const ValueKey('anilist-calendar-filter')), findsNothing);
    expect(find.text('Show 2'), findsOneWidget);
  });
}
