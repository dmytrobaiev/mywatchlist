import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/home/music_home_screen.dart';
import 'package:mywatchlist/screens/music/home/music_home_sections.dart';
import 'package:mywatchlist/screens/music/home/music_season_screen.dart';
import 'package:mywatchlist/screens/music/home/music_seasons.dart';
import 'package:mywatchlist/services/music/music_library.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_playback.dart';
import 'package:mywatchlist/services/music/music_service.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/accounts/models/account.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../music-foundation/music_fakes.dart';

class _FakeAccountBloc extends Fake implements AccountBloc {
  _FakeAccountBloc(AccountType tracker)
      : state = AccountLoaded(
          selectedAccountType: tracker,
          profileImageUrl: null,
          availableAccounts: [Account(name: 'me', typeAcc: tracker, imageUrl: '')],
        );

  @override
  AccountState state;
  @override
  Stream<AccountState> get stream => const Stream.empty();
  @override
  bool get isClosed => false;
}

/// A service whose season reads fail while [failing] (before its cache: see the report on
/// `MusicService._cached`, whose in-flight clean-up rethrows a failed read as uncaught).
class _FlakyService extends MusicService {
  _FlakyService({super.client, super.cache});

  bool failing = true;

  @override
  Future<MusicSeason> season(int year, String season) async {
    if (failing) throw Exception('down');
    return super.season(year, season);
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  AppDatabase? database;

  late FixtureAnimeThemes api;

  Future<void> boot(WidgetTester tester, {Set<String> failing = const {}, Map<String, Object?> answers = const {}}) async {
    await tester.runAsync(() async {
      database = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      api = FixtureAnimeThemes(noImages: true, failing: failing, answers: answers);
      MusicService.instance = MusicService(client: api.client, cache: QueryCache(database: database!));
      MusicLibrary.instance = MusicLibrary(db: database!);
      ThemePlayer.instance = ThemePlayer(backend: () => FakeMusicAudio());
      MusicPlayback.instance = MusicPlayback();
      ListStatusCache.instance = ListStatusCache(database: database!);
      await ListStatusCache.instance.ensureLoaded();
    });
  }

  tearDown(() async {
    ListStatusCache.instance.resetForTest();
    await database?.close();
    database = null;
  });


  /// Lets SQLite and the fake AnimeThemes answer, then draws.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 1));
    }
  }

  /// Drops the page and lets the last zero timers (requests sharing) run.
  Future<void> done(WidgetTester tester) async {
    await tester.runAsync(() => ListStatusCache.instance.flush());
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  }

  Future<void> pumpPage(WidgetTester tester, Widget page,
      {AccountType tracker = AccountType.myanimelist}) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(BlocProvider<AccountBloc>.value(
      value: _FakeAccountBloc(tracker),
      child: MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: page,
      ),
    ));
    await settle(tester);
  }

  List<MusicTrack> slugTracks() =>
      MusicTrack.ofAnime((jsonDecode(fixtureNoImages('animeBySlug'))['data'] as Map)['anime']);

  group('MusicSeasonId', () {
    test('knows the current season, the ones before it and their names', () {
      expect(MusicSeasonId.of(DateTime(2027, 1, 2)), const MusicSeasonId(2027, 'WINTER'));
      expect(MusicSeasonId.of(DateTime(2022, 11, 30)), const MusicSeasonId(2022, 'FALL'));
      expect(MusicSeasonId.of(DateTime(2022, 7, 1)).season, 'SUMMER');
      expect(const MusicSeasonId(2027, 'WINTER').lastSeasons(4), const [
        MusicSeasonId(2027, 'WINTER'),
        MusicSeasonId(2026, 'FALL'),
        MusicSeasonId(2026, 'SUMMER'),
        MusicSeasonId(2026, 'SPRING'),
      ]);
      final years = MusicSeasonId.years(DateTime(2027, 1, 2));
      expect(years.first, 2028);
      expect(years.last, 1963);
      expect(musicFormatLabel('TV_SHORT'), 'TV Short');
      expect(musicFormatLabel('MOVIE'), 'Movie');
    });

    test('"From your list" takes the watching, then the completed anime, at most 50', () {
      expect(MusicFromYourList.idsOf({1: 'completed', 2: 'plan_to_watch', 3: 'watching', 4: 'dropped'}),
          [3, 1]);
      expect(MusicFromYourList.idsOf({for (var i = 0; i < 80; i++) i: 'completed'}), hasLength(50));
      expect(MusicFromYourList.siteOf(AccountType.kitsu), 'KITSU');
      expect(MusicFromYourList.siteOf(AccountType.simkl), isNull);
    });
  });

  group('MusicHomeScreen', () {
    testWidgets('without a query shows the actions, the library, popular songs and seasons', (tester) async {
      await boot(tester);
      final played = slugTracks();
      await tester.runAsync(() async {
        await MusicLibrary.instance.recordPlay(played.first);
        await MusicLibrary.instance.createPlaylist('Road trip', tracks: played);
      });
      await pumpPage(tester, const MusicHomeScreen());

      final s = S.current;
      expect(find.text(s.Mh_Random), findsOneWidget);
      expect(find.text(s.Mh_Random_Openings), findsOneWidget);
      expect(find.text(s.Mh_This_Season), findsOneWidget);
      expect(find.text(s.Mh_Recent), findsOneWidget);
      expect(find.text(played.first.title), findsWidgets);
      expect(find.text(s.Mh_Liked), findsOneWidget);
      expect(find.text('Road trip'), findsOneWidget);
      expect(find.text(s.Music_New_Playlist), findsOneWidget);
      expect(find.text(s.Mh_Popular), findsOneWidget);
      expect(api.names, contains('popular'));
      expect(find.text('1'), findsOneWidget, reason: 'the popular songs are numbered');
      expect(find.text(s.Mh_Seasons), findsOneWidget);
      expect(find.text(MusicSeasonId.of(DateTime.now()).label), findsOneWidget);
      expect(find.text(s.Mh_Decade(1990)), findsOneWidget);
      expect(find.text(s.Music_Source), findsOneWidget);
      // No list entries: no "From your list".
      expect(find.text(s.Mh_From_List), findsNothing);
      expect(api.names, isNot(contains('animeByExternal')));

      // The library section follows changes.
      await tester.runAsync(() => MusicLibrary.instance.createPlaylist('Chill'));
      await settle(tester);
      expect(find.text('Chill'), findsOneWidget);
      await done(tester);
    });

    testWidgets('a query searches once after the pause and replaces the home with the results',
        (tester) async {
      await boot(tester);
      await pumpPage(tester, const MusicHomeScreen());
      final field = find.descendant(of: find.byKey(const ValueKey('music-search')), matching: find.byType(TextField));

      await tester.enterText(field, 'k');
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.names, isNot(contains('search')), reason: 'one letter does not search');

      await tester.enterText(field, 'ka');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(field, 'kaen');
      await tester.pump(const Duration(milliseconds: 200));
      expect(api.names.where((n) => n == 'search'), isEmpty, reason: 'still typing');
      await tester.pump(const Duration(milliseconds: 200));
      await settle(tester);
      expect(api.names.where((n) => n == 'search'), hasLength(1));
      expect(api.variables[api.names.indexOf('search')]['q'], 'kaen');

      final s = S.current;
      final result = MusicSearchResult.fromJson((jsonDecode(fixtureNoImages('search'))['data'] as Map)['search']);
      expect(find.text(s.Mh_Songs), findsOneWidget);
      expect(find.text(result.tracks.first.title), findsWidgets);
      expect(find.text(s.Mh_Anime), findsOneWidget);
      expect(find.text(result.anime.first.title), findsOneWidget);
      expect(find.text(s.Mh_Artists), findsOneWidget);
      expect(find.text(s.Mh_Franchises), findsOneWidget);
      expect(find.text(s.Mh_Random), findsNothing, reason: 'the home is hidden');

      // Clearing the query brings the home back.
      await tester.tap(find.byIcon(Icons.close_rounded));
      await settle(tester);
      expect(find.text(s.Mh_Random), findsOneWidget);
      await done(tester);
    });

    testWidgets('a search with nothing found says so', (tester) async {
      await boot(tester, answers: {
        'search': {
          'data': {
            'search': {'anime': {'data': []}, 'themes': {'data': []}, 'artists': {'data': []}, 'series': {'data': []}},
          },
        },
      });
      await pumpPage(tester, const MusicHomeScreen());
      await tester.enterText(
          find.descendant(of: find.byKey(const ValueKey('music-search')), matching: find.byType(TextField)), 'zzzz');
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester);
      expect(find.text(S.current.Mh_No_Results), findsOneWidget);
      await done(tester);
    });

    testWidgets('"From your list" asks AnimeThemes for the list\'s anime and shows them', (tester) async {
      await boot(tester);
      ListStatusCache.instance.putAll({
        38000: const CachedListStatus(status: 'watching'),
        5114: const CachedListStatus(status: 'completed'),
        1: const CachedListStatus(status: 'plan_to_watch'),
      }, tracker: AccountType.myanimelist);
      await pumpPage(tester, const MusicHomeScreen());

      final i = api.names.indexOf('animeByExternal');
      expect(i, isNonNegative);
      expect(api.variables[i]['site'], 'MAL');
      expect(api.variables[i]['id'], [38000, 5114]);
      expect(find.text(S.current.Mh_From_List), findsOneWidget);
      expect(find.text('Kimetsu no Yaiba'), findsWidgets);
      expect(find.text(S.current.Mh_Play_All), findsOneWidget);
      await done(tester);
    });

    testWidgets('"From your list" uses the active tracker and is hidden on Simkl', (tester) async {
      await boot(tester);
      ListStatusCache.instance.putAll({101922: const CachedListStatus(status: 'completed')},
          tracker: AccountType.anilist);
      await pumpPage(tester, const MusicHomeScreen(), tracker: AccountType.anilist);
      final i = api.names.indexOf('animeByExternal');
      expect(api.variables[i]['site'], 'ANILIST');
      expect(api.variables[i]['id'], [101922]);

      api.names.clear();
      await pumpPage(tester, const SizedBox());
      await pumpPage(tester, const MusicHomeScreen(), tracker: AccountType.simkl);
      expect(api.names, isNot(contains('animeByExternal')));
      expect(find.text(S.current.Mh_From_List), findsNothing);
      await done(tester);
    });
    testWidgets('"Pick a season" asks a season, then opens its page', (tester) async {
      await boot(tester);
      await pumpPage(tester, const MusicHomeScreen());
      final s = S.current;
      await tester.tap(find.byKey(const ValueKey('music-action-pick')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, s.Rg_Season_Spring));
      await tester.pump();
      final year = DateTime.now().year;
      await tester.tap(find.text('${s.Rg_Season_Spring} $year'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);
      expect(find.byType(MusicSeasonScreen), findsOneWidget);
      final i = api.names.lastIndexOf('season');
      expect(api.variables[i]['season'], 'SPRING');
      expect(api.variables[i]['year'], year);
      await done(tester);
    });
  });

  group('MusicSeasonScreen', () {
    testWidgets('loads the season, filters openings and endings, and the picker changes it',
        (tester) async {
      await boot(tester);
      final years = (jsonDecode(fixtureNoImages('season'))['data'] as Map)['animeyears'] as List;
      final fall = (years.first as Map)['season'];
      final nodes = ((fall is List ? fall.first : fall) as Map)['anime']['nodes'] as List;
      final season = MusicSeason(year: 2022, season: 'FALL', entries: [
        for (final a in nodes)
          if (MusicAnime.fromJson(a) case final anime? when MusicTrack.ofAnime(a).isNotEmpty)
            (anime: anime, tracks: MusicTrack.ofAnime(a)),
      ]..sort((a, b) => a.anime.title.toLowerCase().compareTo(b.anime.title.toLowerCase())));
      await pumpPage(tester, const MusicSeasonScreen(year: 2022, season: 'FALL'));

      final s = S.current;
      expect(api.names, contains('season'));
      expect(api.variables.last['year'], 2022);
      expect(api.variables.last['season'], 'FALL');
      expect(find.text('${s.Rg_Season_Fall} 2022'), findsOneWidget);
      final all = season.tracks;
      final openings = all.where((t) => t.theme.type == 'OP').length;
      final endings = all.where((t) => t.theme.type == 'ED').length;
      expect(find.text(s.Music_Track_Count(all.length)), findsOneWidget);
      expect(find.text(season.entries.first.anime.title), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, s.Mh_Openings));
      await tester.pump();
      expect(find.text(s.Music_Track_Count(openings)), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, s.Mh_Endings));
      await tester.pump();
      expect(find.text(s.Music_Track_Count(endings)), findsOneWidget);

      // Another season of the same year.
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, s.Rg_Season_Summer));
      await tester.pump();
      await tester.tap(find.widgetWithText(ChoiceChip, s.Rg_Season_Summer));
      await settle(tester);
      expect(api.variables.last['season'], 'SUMMER');
      expect(api.variables.last['year'], 2022);
      expect(find.text('${s.Rg_Season_Summer} 2022'), findsOneWidget);

      // Another year.
      await tester.ensureVisible(find.byKey(const ValueKey('music-season-year')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('music-season-year')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2021').last);
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.variables.last['year'], 2021);
      expect(api.variables.last['season'], 'SUMMER');
      await done(tester);
    });

    testWidgets('shows an error with "Try again" when AnimeThemes does not answer', (tester) async {
      await boot(tester);
      final flaky = _FlakyService(client: api.client, cache: QueryCache(database: database!));
      MusicService.instance = flaky;
      await pumpPage(tester, const MusicSeasonScreen(year: 2022, season: 'FALL'));
      await settle(tester);
      expect(find.text(S.current.Music_Try_Again), findsOneWidget);

      flaky.failing = false;
      await tester.tap(find.text(S.current.Music_Try_Again));
      await settle(tester);
      expect(find.text(S.current.Music_Try_Again), findsNothing);
      expect(find.byType(MusicTrackTile), findsWidgets);
      await done(tester);
    });
  });
}
