import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar_logic.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar_views.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';

import '../../helpers/no_network.dart';
import '../simkl-redesign/fakes.dart';

/// Noon local time, so a couple of hours either side stays on the same day.
final _now = DateTime(2026, 10, 29, 12);

String _iso(Duration from) => _now.add(from).toUtc().toIso8601String();

FakeSimkl _fake() => FakeSimkl(
      api: {
        '/sync/activities': (_) => {},
        '/sync/all-items/anime': (_) => {
              'anime': [
                listItem(id: 1, watched: 0, total: 12),
                listItem(id: 3, watched: 1, total: 12),
              ],
            },
        '/ratings/anime': (_) => [],
      },
      cdnFiles: {
        '/calendar/v2/anime.json': () => {
              'calendar': [
                {
                  'simkl_id': 1,
                  'date': _iso(const Duration(hours: 2)),
                  'episode': {'episode': 1}
                },
                {
                  'simkl_id': 3,
                  'date': _iso(const Duration(hours: -3)),
                  'episode': {'episode': 4}
                },
                for (final n in [5, 6, 7])
                  {
                    'simkl_id': 2,
                    'date': _iso(const Duration(hours: 26)),
                    'episode': {'episode': n}
                  },
              ],
              'metadata': {
                '1': {
                  'title': 'Mine',
                  'ids': {'simkl_id': 1}
                },
                '2': {
                  'title': 'Other',
                  'ids': {'simkl_id': 2}
                },
                '3': {
                  'title': 'Past',
                  'ids': {'simkl_id': 3}
                },
              },
            },
      },
    );

Future<FakeSimkl> _pump(WidgetTester tester) async {
  final fake = _fake();
  await pumpPage(
    tester,
    SimklCalendarPage(
      service: SimklDiscoverService(client: fake.client, cdn: fake.cdn, signedIn: () => false),
      listService: SimklListService(client: fake.client, owner: () => 'me'),
      now: () => _now,
    ),
    height: 1400,
  );
  return fake;
}

SimklAiring _airing(int id, {int? season, int? episode, DateTime? at}) =>
    SimklAiring(SimklMedia(simklId: id, title: 'T$id', season: season, episode: episode, airDate: at));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
    await S.load(const Locale('en'));
  });

  setUp(() {
    SimklCatalogue.instance.reset(SimklKind.anime);
    SimklCalendarLayoutStore.instance.reset();
  });

  group('logic', () {
    test('episodes of one title at the same minute merge into one range', () {
      final at = DateTime.utc(2026, 1, 1, 8);
      final groups = simklGroupAirings([
        for (var n = 1; n <= 10; n++) _airing(1, season: 10, episode: n, at: at),
        _airing(2, season: 1, episode: 3, at: at),
        _airing(1, season: 10, episode: 11, at: at.add(const Duration(days: 7))),
      ]);
      expect(groups.length, 3);
      expect(groups.first.length, 10);
      expect(groups.first.episodeLabel, 'S10E01 - E10');
      expect(groups.first.premiereLabel, 'Season 10 premiere');
      expect(groups[1].episodeLabel, 'S01E03');
      expect(groups[1].premiereLabel, isNull);
      expect(SimklAiringGroup([_airing(4, episode: 1, at: at)]).premiereLabel, 'Premiere');
      expect(
          SimklAiringGroup([_airing(4, episode: 5, at: at), _airing(4, episode: 8, at: at)]).episodeLabel, 'Ep. 5 - 8');
    });

    test('the countdown uses its largest whole unit and ends once aired', () {
      final now = DateTime.utc(2026, 1, 1, 12);
      expect(simklCountdown(now.add(const Duration(days: 2, hours: 5)), now), (2, SimklCountdownUnit.days));
      expect(simklCountdown(now.add(const Duration(hours: 6, minutes: 40)), now), (6, SimklCountdownUnit.hours));
      expect(simklCountdown(now.add(const Duration(minutes: 35)), now), (35, SimklCountdownUnit.minutes));
      expect(simklCountdown(now.add(const Duration(seconds: 20)), now), (1, SimklCountdownUnit.minutes));
      expect(simklCountdown(now.subtract(const Duration(minutes: 1)), now), isNull);
      expect(simklCountdownUnitLabel((1, SimklCountdownUnit.days)), 'day');
      expect(simklCountdownUnitLabel((6, SimklCountdownUnit.hours)), 'hours');
    });

    test('the month grid is whole weeks from the first weekday', () {
      // December 2026 starts on a Tuesday.
      final sunday = simklMonthGrid(DateTime(2026, 12), 0);
      expect(sunday.first, DateTime(2026, 11, 29));
      expect(sunday.length % 7, 0);
      expect(sunday.last, DateTime(2027, 1, 2));
      final monday = simklMonthGrid(DateTime(2026, 12), 1);
      expect(monday.first, DateTime(2026, 11, 30));
      expect(monday.last, DateTime(2027, 1, 3));
      expect(simklWeekStart(DateTime(2026, 12, 6), 0), DateTime(2026, 12, 6));
      expect(simklWeekStart(DateTime(2026, 12, 6), 1), DateTime(2026, 11, 30));
    });
  });

  group('page', () {
    testWidgets('opens on the month with dots and today\'s list of my titles with countdowns', (tester) async {
      final fake = await _pump(tester);
      expect(find.byType(SimklMonthDots), findsOneWidget);
      expect(find.text('THURSDAY, OCTOBER 29'), findsOneWidget);
      expect(find.text('Mine'), findsOneWidget);
      expect(find.text('Past'), findsOneWidget);
      expect(find.text('Other'), findsNothing, reason: 'My anime first');
      expect(find.text('2'), findsWidgets);
      expect(find.text('HOURS'), findsOneWidget);
      expect(find.text('AIRED'), findsOneWidget);
      expect(find.text('Premiere'), findsOneWidget);
      expect(find.text('12 to watch'), findsOneWidget);
      // The past episode comes first (by air time).
      expect(tester.getTopLeft(find.text('Past')).dy, lessThan(tester.getTopLeft(find.text('Mine')).dy));
      expect(fake.writes(), isEmpty);
    });

    testWidgets('All anime, another day, and a season dropped at once as one row', (tester) async {
      await _pump(tester);
      await tester.tap(find.byKey(const ValueKey('simkl-calendar-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All anime').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('30').last); // Sep 30 is the first
      await tester.pumpAndSettle();
      expect(find.text('FRIDAY, OCTOBER 30'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);
      expect(find.textContaining('Ep. 5 - 7'), findsOneWidget);
      expect(find.text('3 EPS'), findsOneWidget);
      expect(find.text('Mine'), findsNothing);
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      expect(find.text('Mine'), findsOneWidget);
    });

    testWidgets('Upcoming lists what is still to come by day', (tester) async {
      await _pump(tester);
      await tester.tap(find.byKey(const ValueKey('simkl-calendar-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All anime').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upcoming'));
      await tester.pumpAndSettle();
      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('TOMORROW'), findsOneWidget);
      expect(find.text('Mine'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);
      expect(find.text('Past'), findsNothing, reason: 'already aired');
      expect(tester.getTopLeft(find.text('Mine')).dy, lessThan(tester.getTopLeft(find.text('Other')).dy));
    });

    testWidgets('search narrows the titles', (tester) async {
      await _pump(tester);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'pas');
      await tester.pump(const Duration(milliseconds: 300)); // the search waits for a pause
      await tester.pumpAndSettle();
      expect(find.text('Past'), findsOneWidget);
      expect(find.text('Mine'), findsNothing);
    });

    testWidgets('daily posters, their pager, and the week strip over poster columns', (tester) async {
      await _pump(tester);
      await tester.tap(find.byIcon(Icons.more_horiz_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Daily posters'));
      await tester.pumpAndSettle();
      expect(find.byType(SimklMonthPosters), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget, reason: 'two of my titles air today');
      await tester.tap(find.byKey(const ValueKey('simkl-calendar-poster-next')));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(SimklCalendarLayoutStore.instance.value, SimklCalendarLayout.posters);

      await tester.tap(find.text('October'));
      await tester.pumpAndSettle();
      expect(find.byType(SimklWeekStrip), findsOneWidget);
      expect(find.byType(SimklWeekPosters), findsOneWidget);
      expect(find.byType(SimklMonthPosters), findsNothing);
      await tester.tap(find.text('October'));
      await tester.pumpAndSettle();
      expect(find.byType(SimklMonthPosters), findsOneWidget, reason: 'back to the month layout in use');
    });
  });

  test('the calendar widgets stay Simkl-only (no MyAnimeList import)', () {
    for (final f in Directory('lib/widgets/Simkl/calendar').listSync().whereType<File>()) {
      final src = f.readAsStringSync();
      expect(src.contains('/MAL/'), isFalse, reason: f.path);
      expect(src.contains('home_sections.dart'), isFalse, reason: f.path);
      expect(src.contains('jikan'), isFalse, reason: f.path);
    }
  });
}
