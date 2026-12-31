import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/actions/detail_actions.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/settings/views/mal_home_settings.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/home_widgets/home_widgets.dart';
import 'package:mywatchlist/data/services/notifications/notification_models.dart';
import 'package:mywatchlist/data/services/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/ui/features/calendar/widgets/airing_schedule.dart';
import 'package:mywatchlist/ui/features/calendar/widgets/calendar_logic.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakePlatform implements HomeWidgetsPlatform {
  int widgets = 0;
  String pinResult = 'widget';
  bool calendarPinned = true;
  String? launch;
  int refreshed = 0;
  final pins = <String>[];
  void Function(String payload)? open;
  VoidCallback? stale;

  @override
  bool get isSupported => true;
  @override
  Future<int> count() async => widgets;
  @override
  Future<void> refresh() async => refreshed++;
  @override
  Future<String> pinAnime(
      {required int malId,
      required String title,
      String? cover,
      AnimeWidgetStyle style = AnimeWidgetStyle.card}) async {
    pins.add('$malId $title $cover ${style.name}');
    return pinResult;
  }

  @override
  Future<bool> pinCalendar() async {
    pins.add('calendar');
    return calendarPinned;
  }

  int missing = 0;
  @override
  Future<String?> takePayload() async {
    if (missing-- > 0) throw MissingPluginException();
    return launch;
  }
  @override
  void listen({required void Function(String payload) onOpen, required VoidCallback onStale}) {
    open = onOpen;
    stale = onStale;
  }
}

final now = DateTime.utc(2026, 12, 9, 9);

AiringCandidate candidate(int id, {String? image = 'https://cdn/x.jpg', String status = 'watching'}) =>
    AiringCandidate(malId: id, title: 'Anime $id', status: status, imageUrl: image);

AiringEpisode episode(int id, int ep, Duration fromNow) =>
    AiringEpisode(malId: id, episode: ep, airingAt: now.add(fromNow));

HomeWidgets service(FakePlatform platform, {List<AiringCandidate>? candidates}) => HomeWidgets(
      platform: platform,
      loadCandidates: () async => candidates ?? [candidate(1), candidate(2, image: null)],
      loadSchedule: (ids) async => [
        episode(1, 11, const Duration(hours: 6)),
        episode(2, 5, const Duration(days: 1)),
        episode(3, 1, const Duration(hours: 1)),
      ],
      fetchCover: (url, id) async => '/files/widget_covers/$id.jpg',
      clock: () => now,
    );

Future<Map<String, dynamic>?> savedSnapshot() async {
  final raw = (await SharedPreferences.getInstance()).getString(HomeWidgets.snapshotKey);
  return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
}

void main() {
  setUpAll(() => S.load(const Locale('en')));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('snapshot', () {
    test('the list\'s episodes of the last week and to come, the earliest first', () {
      final snap = buildSnapshot(
        candidates: [candidate(1), candidate(2)],
        schedule: [
          episode(2, 5, const Duration(days: 1)),
          episode(1, 10, const Duration(days: -8)),
          episode(1, 11, const Duration(days: -2)),
          episode(9, 3, const Duration(hours: 2)),
        ],
        covers: {1: '/c/1.jpg'},
        texts: widgetTexts('en'),
        now: now,
      );
      final eps = snap['episodes']! as List;
      expect(eps.map((e) => '${e['id']}/${e['episode']}'), ['1/11', '2/5'],
          reason: 'older than a week and titles out of the list are left out');
      expect(eps.first['cover'], '/c/1.jpg');
      expect(eps.last['cover'], '');
      expect(eps.first['at'], now.subtract(const Duration(days: 2)).millisecondsSinceEpoch);
      expect(snap['inList'], [1, 2]);
      expect(snap['view'], 'list');
      expect(eps.every((e) => e['show'] == true), isTrue);
    });

    test('the filter: a status keeps the others for the badges only, all adds the season', () {
      final schedule = [
        episode(1, 11, const Duration(hours: 2)),
        episode(2, 5, const Duration(hours: 3)),
        episode(9, 3, const Duration(hours: 4)),
        episode(9, 2, const Duration(days: -3)),
        episode(8, 7, const Duration(days: 9)),
      ];
      final candidates = [candidate(1), candidate(2, status: 'plan_to_watch')];
      Map<String, Object?> snap(String filter) => buildSnapshot(
            candidates: candidates,
            schedule: schedule,
            covers: const {},
            texts: const {},
            now: now,
            settings: HomeWidgetSettings(filter: filter, view: CalendarWidgetView.day),
            titles: {9: 'Season title'},
          );
      String shown(Map<String, Object?> s) => [
            for (final e in s['episodes']! as List)
              '${e['id']}${e['show'] == true ? '+' : '-'}',
          ].join(' ');
      expect(shown(snap(CalendarFilter.watching)), '1+ 2-');
      expect(shown(snap(CalendarFilter.planToWatch)), '1- 2+');
      expect(shown(snap(CalendarFilter.watchingOrPlanned)), '1+ 2+');
      expect(shown(snap(CalendarFilter.all)), '1+ 2+ 9+',
          reason: 'out of the list: only from yesterday, and not past eight days');
      expect((snap(CalendarFilter.all)['episodes'] as List).last['title'], 'Season title');
      expect(snap(CalendarFilter.all)['view'], 'day');
    });

    test('settings are read back, unknown values fall back to the defaults', () async {
      SharedPreferences.setMockInitialValues({HomeWidgetSettings.filterKey: 'nope'});
      final prefs = await SharedPreferences.getInstance();
      expect(HomeWidgetSettings.read(prefs), const HomeWidgetSettings());
      const next = HomeWidgetSettings(
          view: CalendarWidgetView.day, filter: CalendarFilter.all, animeStyle: AnimeWidgetStyle.round);
      await next.save(prefs);
      expect(HomeWidgetSettings.read(prefs), next);
    });

    test('texts are translated, the episode as an Android format', () async {
      final en = widgetTexts('en');
      expect(en['episode'], 'Ep %d');
      expect(en['upcoming'], 'Upcoming episodes');
      await S.load(const Locale('fr', 'FR'));
      expect(widgetTexts('fr_FR')['episode'], 'Ép. %d');
      expect(widgetTexts('fr_FR')['today'], "Aujourd'hui");
      await S.load(const Locale('en'));
    });
  });

  group('refresh', () {
    test('nothing is loaded without widgets on the home screen', () async {
      var loaded = false;
      final platform = FakePlatform();
      final widgets = HomeWidgets(
        platform: platform,
        loadCandidates: () async {
          loaded = true;
          return const [];
        },
      );
      await widgets.refresh();
      expect(loaded, isFalse);
      expect(await savedSnapshot(), isNull);
      expect((await SharedPreferences.getInstance()).getBool(HomeWidgets.activeKey), isFalse);
    });

    test('changing the settings redraws with them; all loads the season', () async {
      final platform = FakePlatform()..widgets = 1;
      var seasonLoads = 0;
      final widgets = HomeWidgets(
        platform: platform,
        loadCandidates: () async => [candidate(1)],
        loadSchedule: (ids) async => [episode(1, 11, const Duration(hours: 6)), episode(3, 1, const Duration(hours: 1))],
        fetchCover: (url, id) async => '/c/$id.jpg',
        loadSeason: () async {
          seasonLoads++;
          return {3: (title: 'Other', image: 'https://cdn/3.jpg')};
        },
        clock: () => now,
      );
      await widgets.refresh();
      expect(seasonLoads, 0);
      await widgets.updateSettings(const HomeWidgetSettings(filter: CalendarFilter.all));
      final snap = await savedSnapshot();
      expect(seasonLoads, 1);
      expect([for (final e in snap!['episodes'] as List) '${e['id']} ${e['title']} ${e['cover']}'],
          ['3 Other /c/3.jpg', '1 Anime 1 /c/1.jpg']);
      expect((snap['texts'] as Map)['empty'], S.current.Hsw_Empty_All);
      expect(platform.refreshed, 2);
    });

    test('with widgets: writes the snapshot, covers of the airing titles, redraws', () async {
      final platform = FakePlatform()..widgets = 2;
      var changed = 0;
      final widgets = service(platform)..onActiveChanged = () => changed++;
      await widgets.refresh();
      final snap = await savedSnapshot();
      expect((snap!['episodes'] as List).map((e) => e['id']), [1, 2]);
      expect((snap['episodes'] as List).first['cover'], '/files/widget_covers/1.jpg');
      expect((snap['episodes'] as List).last['cover'], '', reason: 'no picture for anime 2');
      expect(platform.refreshed, 1);
      expect(widgets.active, isTrue);
      expect(changed, 1, reason: 'the background job follows');
      expect((await SharedPreferences.getInstance()).getBool(HomeWidgets.activeKey), isTrue);
    });

    test('the background job only refreshes when widgets were seen, and draws nothing itself',
        () async {
      final platform = FakePlatform()..widgets = 1;
      await service(platform).refresh(background: true);
      expect(await savedSnapshot(), isNull);
      SharedPreferences.setMockInitialValues({HomeWidgets.activeKey: true});
      await service(platform).refresh(background: true);
      expect(await savedSnapshot(), isNotNull);
      expect(platform.refreshed, 0, reason: 'Android redraws on its own schedule');
    });

    test('a failing list keeps the last snapshot', () async {
      final platform = FakePlatform()..widgets = 1;
      await service(platform).refresh();
      final before = await savedSnapshot();
      await HomeWidgets(platform: platform, loadCandidates: () async => throw Exception('offline'))
          .refresh();
      expect(await savedSnapshot(), before);
    });
  });

  group('app', () {
    test('an unchanged snapshot is not written nor redrawn again (#527)', () async {
      final platform = FakePlatform()..widgets = 1;
      final widgets = service(platform);
      await widgets.refresh();
      await widgets.refresh();
      expect(platform.refreshed, 1);
      final other = service(platform, candidates: [candidate(1)]);
      await other.refresh();
      expect(platform.refreshed, 2, reason: 'another service has written nothing yet');
    });

    test('a widget tap opens its payload, at start (once) and while the app runs; a new widget refreshes',
        () async {
      final platform = FakePlatform()
        ..launch = 'anime:53913'
        ..missing = 3
        ..widgets = 1;
      final opened = <String>[];
      final widgets = service(platform)..onOpen = opened.add;
      final lists = ChangeNotifier();
      final accounts = ChangeNotifier();
      await widgets.loadLaunch(retry: Duration.zero);
      expect(widgets.takeLaunch(), 'anime:53913');
      expect(widgets.takeLaunch(), isNull, reason: 'opened once');
      await widgets.start(lists: lists, accounts: accounts);
      expect(opened, isEmpty, reason: 'the home shell opens the launch tap');
      platform.open!('calendar');
      expect(opened, ['calendar']);
      await pumpEventQueue();
      final first = platform.refreshed;
      platform.stale!();
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      await pumpEventQueue();
      expect(platform.refreshed, greaterThan(first));
    });

    testWidgets('the anime page menu adds the anime to the home screen', (tester) async {
      final platform = FakePlatform();
      HomeWidgets.instance = service(platform);
      final data = DetailData(
          id: 53913, category: 'anime', content: MalAnime(id: 53913, title: 'Ken deshita II'));
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(appBar: AppBar(actions: [overflowMenuAction(context, data)!])),
        ),
      ));
      await tester.tap(find.byTooltip(S.current.Show_Menu));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.current.Hsw_Add_Anime));
      await tester.pumpAndSettle();
      // The style sheet: card first (the default), then the picked style is remembered.
      expect(find.text(S.current.Hsw_Style_Round), findsOneWidget);
      expect(platform.pins, isEmpty);
      await tester.tap(find.text(S.current.Hsw_Style_Round));
      await tester.pumpAndSettle();
      expect(platform.pins, ['53913 Ken deshita II null round']);
      expect(HomeWidgets.instance.settings.value.animeStyle, AnimeWidgetStyle.round);

      platform.pinResult = 'unsupported';
      await tester.tap(find.byTooltip(S.current.Show_Menu));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.current.Hsw_Add_Anime));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.current.Hsw_Style_Card));
      await tester.pumpAndSettle();
      expect(platform.pins.last, '53913 Ken deshita II null card');
      expect(find.text(S.current.Hsw_Unsupported), findsOneWidget);
    });

    testWidgets('a manga page has no home screen entry', (tester) async {
      HomeWidgets.instance = service(FakePlatform());
      final data =
          DetailData(id: 2, category: 'manga', content: MalAnime(id: 2, title: 'Berserk'));
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(appBar: AppBar(actions: [overflowMenuAction(context, data)!])),
        ),
      ));
      await tester.tap(find.byTooltip(S.current.Show_Menu));
      await tester.pumpAndSettle();
      expect(find.text(S.current.Hsw_Add_Anime), findsNothing);
    });

    testWidgets('the settings add the calendar widget', (tester) async {
      tester.view.physicalSize = const Size(900, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final platform = FakePlatform();
      HomeWidgets.instance = service(platform);
      final prefs = await SharedPreferences.getInstance();
      final bloc = PreferencesBloc(store: PreferencesStore(prefs));
      final homeBloc = HomePreferencesBloc();
      addTearDown(bloc.close);
      addTearDown(homeBloc.close);
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: bloc),
          BlocProvider.value(value: homeBloc),
        ],
        child: const MaterialApp(home: HomeSettingsPage()),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.current.Hsw_Calendar_Widget));
      await tester.pumpAndSettle();
      // The setup page: day by day, Watching only, then add.
      await tester.tap(find.text(S.current.Hsw_View_Day));
      await tester.pump();
      await tester.tap(find.text(S.current.Kit_Status_Plan_To_Watch));
      await tester.pump();
      expect(HomeWidgets.instance.settings.value.view, CalendarWidgetView.day);
      expect(HomeWidgets.instance.settings.value.filter, CalendarFilter.watching,
          reason: 'Plan to Watch off: Watching stays');
      await tester.tap(find.text(S.current.Hsw_Add_Anime));
      await tester.pump();
      expect(platform.pins, ['calendar']);
      platform.calendarPinned = false;
      await tester.tap(find.text(S.current.Hsw_Add_Anime));
      await tester.pump();
      expect(find.text(S.current.Hsw_Unsupported), findsOneWidget);
      final saved = HomeWidgetSettings.read(prefs);
      expect(saved.view, CalendarWidgetView.day);
    });
  });
}
