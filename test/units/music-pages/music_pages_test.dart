import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/pages/music_anime_screen.dart';
import 'package:mywatchlist/screens/music/pages/music_artist_screen.dart';
import 'package:mywatchlist/screens/music/pages/music_page_parts.dart';
import 'package:mywatchlist/screens/music/pages/music_series_screen.dart';
import 'package:mywatchlist/services/music/music_library.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_playback.dart';
import 'package:mywatchlist/services/music/music_service.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../music-foundation/music_fakes.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase db;
  late FixtureAnimeThemes api;
  late FakeMusicAudio audio;
  late Set<String> failing;

  Future<void> setUpMusic(WidgetTester tester, {Set<String> fail = const {}}) async {
    failing = {...fail};
    await tester.runAsync(() async {
      await S.load(const Locale('en'));
      db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      api = FixtureAnimeThemes(noImages: true, failing: failing);
      audio = FakeMusicAudio();
      MusicService.instance = MusicService(client: api.client, cache: QueryCache(database: db));
      MusicLibrary.instance = MusicLibrary(db: db);
      ThemePlayer.instance = ThemePlayer(backend: () => audio);
      MusicPlayback.instance = MusicPlayback();
    });
  }

  /// Swaps AnimeThemes' answers (before the page opens).
  Future<void> answer(WidgetTester tester, Map<String, Object?> answers) async {
    await tester.runAsync(() async {
      api = FixtureAnimeThemes(noImages: true, answers: answers);
      MusicService.instance = MusicService(client: api.client, cache: QueryCache(database: db));
    });
  }

  /// Drops the page and lets the last SQLite writes and timers finish, then closes the base.
  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 1));
    }
    MusicPlayback.instance.resetForTest();
    await tester.runAsync(db.close);
  }

  /// Lets the real async work (SQLite, the fake server) run until the page has loaded.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      if (find.byKey(const ValueKey('music-page-loading')).evaluate().isEmpty) break;
    }
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1080, 40000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await settle(tester);
  }

  List<MusicTrack> fixtureTracks(String name, Object? Function(dynamic data) pick) =>
      MusicTrack.ofAnime(pick(jsonDecode(fixtureNoImages(name))['data']));

  /// Taps [title] and checks the player got [list] from that song.
  Future<void> tapAndCheckQueue(WidgetTester tester, String title, List<MusicTrack> list) async {
    final tile = find.widgetWithText(MusicTrackTile, title).first;
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump();
    final player = MusicPlayback.instance.player;
    expect(player.queue.map((t) => t.id), [for (final t in list) t.toThemeTrack().id]);
    final tapped = list.firstWhere((t) => t.title == title);
    expect(player.current?.id, tapped.toThemeTrack().id);
    expect(MusicPlayback.instance.current?.key, tapped.key);
    expect(audio.calls, contains('queue ${list.length} @${list.indexOf(tapped)}'));
  }

  group('MusicAnimeScreen', () {
    testWidgets('by slug: header, songs grouped by type with their episodes, one request',
        (tester) async {
      await setUpMusic(tester);
      await open(tester, const MusicAnimeScreen(slug: 'kimetsu_no_yaiba', title: 'Demon Slayer'));

      expect(api.names, ['animeBySlug']);
      expect(api.variables.single, {'slug': 'kimetsu_no_yaiba'});
      expect(find.text('Kimetsu no Yaiba'), findsWidgets);
      expect(find.text('Spring 2019 · TV'), findsOneWidget);
      expect(find.text('3 songs'), findsOneWidget);
      expect(find.byType(MusicPlayButtons), findsOneWidget);
      expect(find.text('Openings'), findsOneWidget);
      expect(find.text('Endings'), findsOneWidget);
      expect(find.text('Insert songs'), findsNothing);
      expect(find.byType(MusicTrackTile), findsNWidgets(3));
      expect(find.text('Episodes 1-26'), findsOneWidget);
      expect(find.text('Episode 19'), findsOneWidget);
      expect(find.text('Open the anime page'), findsOneWidget);

      // A rebuild does not ask again.
      await tester.pump();
      expect(api.names, hasLength(1));
      await done(tester);
    });

    testWidgets('tapping a song plays the anime from it', (tester) async {
      await setUpMusic(tester);
      await open(tester, const MusicAnimeScreen(slug: 'kimetsu_no_yaiba'));
      final tracks = fixtureTracks('animeBySlug', (d) => d['anime']);
      await tapAndCheckQueue(tester, tracks[1].title, tracks);
      await done(tester);
    });

    testWidgets('by MAL id, and the franchise opens the franchise page', (tester) async {
      await setUpMusic(tester);
      await open(tester, const MusicAnimeScreen(site: 'MAL', id: 38000, title: 'Kimetsu'));
      expect(api.names, ['animeByExternal']);
      expect(api.variables.single, {'site': 'MAL', 'id': [38000]});
      expect(find.byType(MusicTrackTile), findsNWidgets(3));
      expect(find.text('Franchise'), findsOneWidget);

      final chip = find.ancestor(of: find.text('Kimetsu no Yaiba').last, matching: find.byType(ListTile));
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(MusicSeriesScreen), findsOneWidget);
      expect(tester.widget<MusicSeriesScreen>(find.byType(MusicSeriesScreen)).slug, 'kimetsu_no_yaiba');
      await settle(tester);
      await done(tester);
    });

    testWidgets('an error shows with the given title, and retry loads the page', (tester) async {
      await setUpMusic(tester, fail: {'animeBySlug'});
      await open(tester, const MusicAnimeScreen(slug: 'kimetsu_no_yaiba', title: 'Demon Slayer'));
      expect(find.byType(MusicLoadError), findsOneWidget);
      expect(find.text('Demon Slayer'), findsOneWidget);

      failing.clear();
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await settle(tester);
      expect(find.byType(MusicLoadError), findsNothing);
      expect(find.byType(MusicTrackTile), findsNWidgets(3));
      await done(tester);
    });

    testWidgets('an anime AnimeThemes does not have shows the empty state', (tester) async {
      await setUpMusic(tester);
      await answer(tester, {
        'animeByExternal': {
          'data': {'filterAnimeByExternalSite': <Object>[]},
        },
      });
      await open(tester, const MusicAnimeScreen(site: 'MAL', id: 1, title: 'Unknown'));
      expect(find.text('Unknown'), findsOneWidget);
      expect(find.text('AnimeThemes has no songs for this anime.'), findsOneWidget);
      expect(find.byType(MusicTrackTile), findsNothing);
      await done(tester);
    });
  });

  group('MusicArtistScreen', () {
    testWidgets('header, songs newest first by year, anime row, one request', (tester) async {
      await setUpMusic(tester);
      await open(tester, const MusicArtistScreen(slug: 'lisa', name: 'LiSA'));
      expect(api.names, ['artist']);

      final artist = MusicArtist.fromJson(jsonDecode(fixtureNoImages('artist'))['data']['artist'])!;
      final years = musicArtistYears(artist.tracks);
      final ordered = [for (final y in years) ...y.tracks];
      expect(find.text('LiSA'), findsWidgets);
      expect(find.text('${ordered.length} songs'), findsOneWidget);
      expect(find.byType(MusicTrackTile), findsNWidgets(ordered.length));
      expect(find.text('${years.first.year}'), findsWidgets);
      for (var i = 1; i < years.length; i++) {
        expect((years[i].year ?? -1) < (years[i - 1].year ?? -1), isTrue);
      }
      expect(find.text('About'), findsNothing, reason: 'no information in the fixture');

      final distinct = {for (final t in ordered) t.anime.slug};
      expect(find.byType(MusicAnimeCard).evaluate().length, lessThanOrEqualTo(distinct.length));
      expect(find.byType(MusicAnimeCard), findsWidgets);
      await done(tester);
    });

    testWidgets('tapping a song plays every song of the artist from it', (tester) async {
      await setUpMusic(tester);
      await open(tester, const MusicArtistScreen(slug: 'lisa'));
      final artist = MusicArtist.fromJson(jsonDecode(fixtureNoImages('artist'))['data']['artist'])!;
      final ordered = [for (final y in musicArtistYears(artist.tracks)) ...y.tracks];
      await tapAndCheckQueue(tester, ordered[2].title, ordered);
      await done(tester);
    });

    testWidgets('an anime card opens the anime page', (tester) async {
      await setUpMusic(tester);
      await open(tester, const MusicArtistScreen(slug: 'lisa'));
      final card = find.byType(MusicAnimeCard).first;
      final slug = tester.widget<MusicAnimeCard>(card).anime.slug;
      await tester.tap(card);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.widget<MusicAnimeScreen>(find.byType(MusicAnimeScreen)).slug, slug);
      await settle(tester);
      await done(tester);
    });

    testWidgets('"About" shows the information and opens on tap', (tester) async {
      await setUpMusic(tester);
      final raw = jsonDecode(fixtureNoImages('artist')) as Map<String, dynamic>;
      (raw['data']['artist'] as Map)['information'] = 'A Japanese singer. ' * 30;
      await answer(tester, {'artist': raw});
      await open(tester, const MusicArtistScreen(slug: 'lisa'));
      expect(find.text('About'), findsOneWidget);
      Text body() => tester.widget<Text>(find.textContaining('A Japanese singer.'));
      expect(body().maxLines, 3);
      await tester.tap(find.text('About'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(body().maxLines, isNull);
      await done(tester);
    });

    testWidgets('an error shows, and retry loads the artist', (tester) async {
      await setUpMusic(tester, fail: {'artist'});
      await open(tester, const MusicArtistScreen(slug: 'lisa', name: 'LiSA'));
      expect(find.byType(MusicLoadError), findsOneWidget);
      failing.clear();
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await settle(tester);
      expect(find.byType(MusicTrackTile), findsWidgets);
      await done(tester);
    });
  });

  group('MusicSeriesScreen', () {
    testWidgets('header counts, anime in release order with their songs, one request', (tester) async {
      await setUpMusic(tester);
      await open(tester, const MusicSeriesScreen(slug: 'shingeki_no_kyojin', title: 'AoT'));
      expect(api.names, ['series']);

      final series = MusicSeries.fromJson(jsonDecode(fixtureNoImages('series'))['data']['series'])!;
      final entries = musicSeriesEntries(series);
      final ordered = [for (final e in entries) ...e.tracks];
      expect(find.text('Shingeki no Kyojin'), findsWidgets);
      expect(find.text('${entries.length} anime · ${ordered.length} songs'), findsOneWidget);
      expect(find.byType(MusicTrackTile), findsNWidgets(ordered.length));

      // 2013: the TV series (spring) before the OVA (fall).
      expect(entries.first.anime.slug, 'shingeki_no_kyojin');
      expect(entries[1].anime.slug, 'shingeki_no_kyojin_ova');
      for (var i = 1; i < entries.length; i++) {
        expect(compareMusicAnimeRelease(entries[i - 1].anime, entries[i].anime), lessThanOrEqualTo(0));
      }
      final firstY = tester.getTopLeft(find.text(entries.first.anime.title).last).dy;
      final secondY = tester.getTopLeft(find.text(entries[1].anime.title).last).dy;
      expect(firstY, lessThan(secondY));
      await done(tester);
    });

    testWidgets('tapping a song plays the whole franchise from it', (tester) async {
      await setUpMusic(tester);
      await open(tester, const MusicSeriesScreen(slug: 'shingeki_no_kyojin'));
      final series = MusicSeries.fromJson(jsonDecode(fixtureNoImages('series'))['data']['series'])!;
      final ordered = [for (final e in musicSeriesEntries(series)) ...e.tracks];
      await tapAndCheckQueue(tester, ordered[3].title, ordered);
      await done(tester);
    });

    testWidgets('an anime row opens the anime page', (tester) async {
      await setUpMusic(tester);
      await open(tester, const MusicSeriesScreen(slug: 'shingeki_no_kyojin'));
      final row = find.text('Shingeki no Kyojin OVA');
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.widget<MusicAnimeScreen>(find.byType(MusicAnimeScreen)).slug, 'shingeki_no_kyojin_ova');
      await settle(tester);
      await done(tester);
    });

    testWidgets('an error shows, and retry loads the franchise', (tester) async {
      await setUpMusic(tester, fail: {'series'});
      await open(tester, const MusicSeriesScreen(slug: 'shingeki_no_kyojin'));
      expect(find.byType(MusicLoadError), findsOneWidget);
      failing.clear();
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await settle(tester);
      expect(find.byType(MusicTrackTile), findsWidgets);
      await done(tester);
    });
  });

  test('labels: season and format line, episodes', () async {
    await S.load(const Locale('en'));
    expect(musicAnimeLine(const MusicAnime(slug: 'a', title: 'A', year: 2022, season: 'FALL', format: 'TV')),
        'Fall 2022 · TV');
    expect(musicAnimeLine(const MusicAnime(slug: 'a', title: 'A', year: 2014, format: 'MOVIE')), '2014 · Movie');
    expect(musicAnimeLine(const MusicAnime(slug: 'a', title: 'A')), '');
  });
}
