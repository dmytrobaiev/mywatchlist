import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_episode_sheet.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_season_screen.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_season_watch.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_seasons_routes.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_seasons_screen.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_season.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_title.dart' show SimklTmdbTarget;
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
  });

  group('TMDB seasons', () {
    test('a show lists its seasons in order, specials last', () {
      final got = SimklTmdbShowSeasons.fromJson(fixtureJson('tmdb_tv_1399.json'))!;
      expect(got.seasons.map((s) => s.number), [1, 2, 3, 4, 5, 6, 7, 8, 0]);
      expect(got.seasons.last.isSpecials, isTrue);
      expect(got.regularSeasonCount, 8);
      expect(got.imdbId, 'tt0944947');
      expect(got.lastAired, (season: 8, number: 6));
      expect(got.currentSeason, 8);
      final one = got.season(1)!;
      expect(one.name, 'Season 1');
      expect(one.episodeCount, 10);
      expect(one.airDate, DateTime(2011, 4, 17));

      final dal = SimklTmdbShowSeasons.fromJson(fixtureJson('tmdb_tv_46004.json'))!;
      expect(dal.seasons.map((s) => s.number), [1, 2, 3, 4, 5, 0]);
      expect(dal.seasons.first.name, 'Date A Live');
      expect(dal.seasons.last.voteAverage, isNull); // TMDB's 0 means nobody voted
    });

    test('a season reads its episodes, crew, guest stars and posters', () {
      final s = SimklTmdbSeason.fromJson(fixtureJson('tmdb_tv_1399_season_1.json'))!;
      expect(s.number, 1);
      expect(s.episodes.map((e) => e.number), [1, 2, 3]);
      final e = s.episodes.first;
      expect(e.name, 'Winter Is Coming');
      expect(e.season, 1);
      expect(e.runtime, greaterThan(0));
      expect(e.voteAverage, isNotNull);
      expect(e.stillUrl, startsWith('https://image.tmdb.org/t/p/w300/'));
      expect(e.directors.map((c) => c.name), ['Tim Van Patten']);
      expect(e.writers.map((c) => c.name), containsAll(['David Benioff', 'D.B. Weiss']));
      expect(e.guestStars, isNotEmpty);
      expect(e.guestStars.first.character, isNotEmpty);
      expect(e.tmdbUrl(1399), 'https://www.themoviedb.org/tv/1399/season/1/episode/1');
      expect(s.posters.first, s.posterPath);
      expect(s.posters.toSet().length, s.posters.length);

      final dal = SimklTmdbSeason.fromJson(fixtureJson('tmdb_tv_46004_season_1.json'))!;
      expect(dal.episodes.first.name, 'April 1X');
      expect(dal.episodes.first.directors.single.name, 'Keitaro Motonaga');
      // One person, several jobs: one crew entry.
      expect(dal.episodes.first.crew.where((c) => c.name == 'Keitaro Motonaga'), hasLength(1));
    });

    test('sortSeasons puts the specials last', () {
      const s = [
        SimklTmdbSeasonSummary(number: 0, name: 'Specials'),
        SimklTmdbSeasonSummary(number: 2, name: 'B'),
        SimklTmdbSeasonSummary(number: 1, name: 'A'),
      ];
      expect(sortSeasons(s).map((e) => e.number), [1, 2, 0]);
    });
  });

  group('watched marks', () {
    test('a show: TMDB SxEy is watched when its place in Simkl order is within the progress', () {
      final w = SimklSeasonWatch(simklId: 7, kind: SimklKind.tv, signedIn: () => true)
        ..seed(entry: entry(7, kind: SimklKind.tv, progress: 12), episodes: showEpisodes());
      expect(w.orderOf(2, 2), 12);
      expect(w.isWatched(1, 10), isTrue);
      expect(w.isWatched(2, 2), isTrue);
      expect(w.isWatched(2, 3), isFalse);
      expect(w.isNext(2, 3), isTrue);
      expect(w.isWatched(0, 1), isFalse); // specials are not counted
      expect(w.watchedIn(1, 10), 10);
      expect(w.watchedIn(2, 10), 2);
      expect(w.canMark(2, 3), isTrue);
      expect(w.canMark(3, 1), isFalse); // Simkl does not list it
    });

    test('not on the list: no marks', () {
      final w = SimklSeasonWatch(simklId: 7, kind: SimklKind.tv, signedIn: () => true)
        ..seed(episodes: showEpisodes());
      expect(w.isWatched(1, 1), isFalse);
      expect(w.canMark(1, 1), isFalse);
      expect(w.watchedIn(1, 10), isNull);
    });

    test('anime: only the mapped TMDB season, never markable', () {
      final w = SimklSeasonWatch(simklId: 9, kind: SimklKind.anime, signedIn: () => true, animeSeason: 1)
        ..seed(entry: entry(9, kind: SimklKind.anime, progress: 5, total: 12));
      expect(w.isWatched(1, 5), isTrue);
      expect(w.isWatched(1, 6), isFalse);
      expect(w.isNext(1, 6), isTrue);
      expect(w.isWatched(2, 1), isFalse);
      expect(w.canMark(1, 6), isFalse);
      w.animeSeason = null;
      expect(w.isWatched(1, 5), isFalse);
    });

    test('toggle sets the progress to the episode, or to the one before it', () async {
      final lists = FakeLists(SimklKind.tv);
      final w = SimklSeasonWatch(simklId: 7, kind: SimklKind.tv, lists: lists, signedIn: () => true)
        ..seed(entry: entry(7, kind: SimklKind.tv, progress: 12), episodes: showEpisodes());
      await w.toggle(2, 5);
      expect(lists.targets, [15]);
      expect(w.entry!.progress, 15);
      await w.toggle(1, 4);
      expect(lists.targets, [15, 3]);
      expect(w.isWatched(1, 4), isFalse);
    });
  });

  group('screens', () {
    Future<void> pump(WidgetTester tester, Widget home) async {
      SharedPreferences.setMockInitialValues({});
      await LanguageBloc.apply('en');
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: home,
      ));
      await tester.pumpAndSettle();
    }

    SimklSeasonWatch seeded({int progress = 2}) =>
        SimklSeasonWatch(simklId: 7, kind: SimklKind.tv, signedIn: () => false)
          ..seed(entry: entry(7, kind: SimklKind.tv, progress: progress, total: 73), episodes: showEpisodes(seasons: 8));

    testWidgets('openSimklSeasons pushes the seasons list, specials last; a tap opens the season', (tester) async {
      final client = fakeTmdb();
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => openSimklSeasons(context,
                tmdbTvId: 1399, simklId: 7, title: 'Game of Thrones', kind: SimklKind.tv, client: client, watch: seeded()),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(SimklSeasonsScreen), findsOneWidget);
      expect(find.text('Game of Thrones'), findsOneWidget);
      final first = tester.getTopLeft(find.text('Season 1')).dy;
      final specials = tester.getTopLeft(find.text('Specials')).dy;
      expect(specials, greaterThan(first));
      expect(find.text('Current season'), findsOneWidget);
      expect(find.text('2/10 watched'), findsOneWidget);

      await tester.tap(find.text('Season 1'));
      await tester.pumpAndSettle();
      expect(find.byType(SimklSeasonScreen), findsOneWidget);
      expect(find.text('1. Winter Is Coming'), findsOneWidget);
    });

    testWidgets('openSimklSeason lists the episodes with marks; a tap opens the sheet', (tester) async {
      final client = fakeTmdb();
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => openSimklSeason(context,
                tmdbTvId: 1399, seasonNumber: 1, simklId: 7, title: 'Game of Thrones', client: client, watch: seeded()),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Season 1'), findsOneWidget);
      expect(find.text('1. Winter Is Coming'), findsOneWidget);
      expect(find.text('3. Lord Snow'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));
      expect(find.text('Up next'), findsOneWidget);

      await tester.tap(find.text('3. Lord Snow'));
      await tester.pumpAndSettle();
      expect(find.byType(SimklEpisodeSheet), findsOneWidget);
      expect(find.text('Directed by'), findsOneWidget);
      expect(find.text('Guest stars'), findsOneWidget);
      expect(find.text('Open on TMDB'), findsOneWidget);
      expect(find.text('Open on IMDb'), findsOneWidget);
      expect(find.text('Mark as watched'), findsOneWidget);
      // The switcher walks the season.
      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Mark as unwatched'), findsOneWidget);
    });

    testWidgets('a season opens once its show is cached by the title page', (tester) async {
      final client = fakeTmdb();
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => openSimklSeason(context,
                tmdbTvId: 1399, seasonNumber: 1, simklId: 7, title: 'Game of Thrones', client: client, watch: seeded()),
            child: const Text('open'),
          ),
        ),
      );
      // The title page loads the whole bundle first: the seasons part then comes from memory.
      await tester.runAsync(() => client.title(const SimklTmdbTarget(1399, isTv: true)));
      expect(client.peekTitle(const SimklTmdbTarget(1399, isTv: true)), isNotNull);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't load this page"), findsNothing);
      expect(find.text('1. Winter Is Coming'), findsOneWidget);
    });

    testWidgets('openSimklTmdbEpisode opens the sheet on that episode, or reports TMDB lacks it', (tester) async {
      final client = fakeTmdb();
      final results = <bool>[];
      await pump(
        tester,
        Builder(
          builder: (context) => Column(children: [
            TextButton(
              onPressed: () async => results.add((await openSimklTmdbEpisode(context,
                      tmdbTvId: 1399, seasonNumber: 1, number: 3, simklId: 7, client: client, watch: seeded()))
                  .$1),
              child: const Text('known'),
            ),
            TextButton(
              onPressed: () async => results.add((await openSimklTmdbEpisode(context,
                      tmdbTvId: 1399, seasonNumber: 1, number: 99, simklId: 7, client: client, watch: seeded()))
                  .$1),
              child: const Text('unknown'),
            ),
          ]),
        ),
      );
      await tester.tap(find.text('unknown'));
      await tester.pumpAndSettle();
      expect(find.byType(SimklEpisodeSheet), findsNothing);
      expect(results, [false]);

      await tester.tap(find.text('known'));
      await tester.pumpAndSettle();
      expect(find.byType(SimklEpisodeSheet), findsOneWidget);
      expect(find.text('3. Lord Snow'), findsOneWidget);
      expect(find.text('Guest stars'), findsOneWidget);
    });

    testWidgets('SimklSeasonsRow shows the season cards and View all opens the list', (tester) async {
      await pump(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: SimklSeasonsRow(tmdbTvId: 46004, simklId: 9, title: 'Date A Live', kind: SimklKind.anime, client: fakeTmdb()),
          ),
        ),
      );
      expect(find.text('Seasons'), findsOneWidget);
      expect(find.text('Date A Live II'), findsOneWidget);
      expect(find.text('Current season'), findsOneWidget);
      await tester.tap(find.byTooltip('View all'));
      await tester.pumpAndSettle();
      expect(find.byType(SimklSeasonsScreen), findsOneWidget);
      expect(find.text('Date A Live V'), findsOneWidget);
    });

    testWidgets('the row hides itself when TMDB has nothing', (tester) async {
      await pump(
        tester,
        Scaffold(body: SimklSeasonsRow(tmdbTvId: 1, simklId: 1, title: 'x', client: fakeTmdb())),
      );
      expect(find.text('Seasons'), findsNothing);
    });
  });

  test('the seasons code imports nothing of MAL, Jikan, Tenrai or AniList', () {
    final files = [
      ...Directory('lib/screens/Simkl/seasons').listSync(recursive: true),
      ...Directory('lib/widgets/Simkl/seasons').listSync(recursive: true),
      ...Directory('lib/services/api/SimKl/tmdb')
          .listSync()
          .where((f) => f.path.split('/').last.startsWith('simkl_tmdb_season')),
    ].whereType<File>().where((f) => f.path.endsWith('.dart'));
    expect(files, isNotEmpty);
    final banned = RegExp(r"^import '[^']*(/MAL/|Jikan|Tenrai|Anilist|AniList|Kitsu|meta_api)", multiLine: true);
    for (final f in files) {
      expect(banned.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
    }
  });
}
