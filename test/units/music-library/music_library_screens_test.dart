import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/library/music_history_screen.dart';
import 'package:mywatchlist/screens/music/library/music_liked_screen.dart';
import 'package:mywatchlist/screens/music/library/music_playlist_screen.dart';
import 'package:mywatchlist/screens/music/library/music_playlists_screen.dart';
import 'package:mywatchlist/services/music/music_library.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_playback.dart';
import 'package:mywatchlist/services/music/music_service.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../music-foundation/music_fakes.dart';

void main() {
  late AppDatabase db;
  late MusicLibrary library;
  late FakeMusicAudio audio;
  late List<MusicTrack> tracks;
  late S s;

  setUpAll(() async {
    sqfliteFfiInit();
    s = await S.load(const Locale('en'));
  });

  setUp(() async {
    db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
    var tick = 0;
    // Each write one second after the last, so "last first" orders are stable.
    library = MusicLibrary(db: db, clock: () => DateTime(2027).add(Duration(seconds: tick++)));
    MusicLibrary.instance = library;
    audio = FakeMusicAudio();
    final player = ThemePlayer(backend: () => audio);
    ThemePlayer.instance = player;
    final api = FixtureAnimeThemes(noImages: true);
    MusicService.instance = MusicService(client: api.client, cache: QueryCache(database: db));
    MusicPlayback.instance =
        MusicPlayback(player: player, library: library, service: MusicService.instance);
    tracks = MusicTrack.ofAnime(jsonDecode(fixtureNoImages('animeBySlug'))['data']['anime']);
    expect(tracks.length, greaterThanOrEqualTo(3), reason: 'the fixture has enough songs');
  });
  tearDown(() => db.close());

  /// Lets SQLite answer, then draws.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await settle(tester);
  }

  Future<T> run<T>(WidgetTester tester, Future<T> Function() f) async => (await tester.runAsync(f)) as T;

  List<String> titlesShown(WidgetTester tester) => [
        for (final t in tracks)
          if (find.text(t.title).evaluate().isNotEmpty) t.title,
      ];

  group('playlists', () {
    testWidgets('lists playlists with Liked songs and History, creates, renames and deletes one',
        (tester) async {
      await run(tester, () async {
        await library.createPlaylist('Chill', tracks: tracks.take(2).toList());
        await library.toggleLike(tracks.first);
      });
      await show(tester, const MusicPlaylistsScreen());
      expect(find.text(s.Ml_Liked), findsOneWidget);
      expect(find.text(s.History), findsOneWidget);
      expect(find.text('Chill'), findsOneWidget);
      expect(find.text(s.Music_Track_Count(2)), findsOneWidget);
      expect(find.text(s.Music_Track_Count(1)), findsOneWidget, reason: 'one liked song');

      // New playlist.
      await tester.tap(find.text(s.Music_New_Playlist));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Hype');
      await tester.tap(find.text(s.Music_Create));
      await tester.pump();
      await settle(tester);
      expect(find.text('Hype'), findsOneWidget);
      expect((await run(tester, library.playlists)).map((p) => p.name), containsAll(['Chill', 'Hype']));

      // Rename through the long-press menu.
      await tester.longPress(find.text('Chill'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.Ml_Rename));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Calm');
      await tester.tap(find.text(s.Save));
      await tester.pump();
      await settle(tester);
      expect(find.text('Calm'), findsOneWidget);
      expect(find.text('Chill'), findsNothing);

      // Delete, after confirming.
      await tester.longPress(find.text('Calm'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.Delete));
      await tester.pumpAndSettle();
      expect(find.text(s.Ml_Delete_Playlist('Calm')), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, s.Delete));
      await tester.pump();
      await settle(tester);
      expect(find.text('Calm'), findsNothing);
      expect((await run(tester, library.playlists)).map((p) => p.name), ['Hype']);
    });

    testWidgets('says when there is no playlist', (tester) async {
      await show(tester, const MusicPlaylistsScreen());
      expect(find.text(s.Ml_No_Playlists), findsOneWidget);
    });
  });

  group('a playlist', () {
    testWidgets('shows its songs in order, reorders and removes one with undo', (tester) async {
      final three = tracks.take(3).toList();
      final id = await run(tester, () => library.createPlaylist('Mix', tracks: three));
      await show(tester, MusicPlaylistScreen(id: id));
      expect(find.text('Mix'), findsOneWidget);
      expect(find.byIcon(Icons.drag_handle_rounded), findsNWidgets(3));
      double y(MusicTrack t) => tester.getTopLeft(find.text(t.title).first).dy;
      expect(y(three[0]) < y(three[1]) && y(three[1]) < y(three[2]), isTrue);

      // Drag the first song below the last one (the list's callback).
      tester.widget<SliverReorderableList>(find.byType(SliverReorderableList)).onReorder!(0, 3);
      await tester.pump();
      await settle(tester);
      expect((await run(tester, () => library.playlistTracks(id))).map((t) => t.key),
          [three[1].key, three[2].key, three[0].key]);
      expect(y(three[1]) < y(three[2]) && y(three[2]) < y(three[0]), isTrue);

      // Remove the middle song from its menu.
      await tester.tap(find.byIcon(Icons.more_vert_rounded).at(1));
      await settle(tester);
      await tester.tap(find.text(s.Ml_Remove_From_Playlist));
      await tester.pump();
      await settle(tester);
      expect((await run(tester, () => library.playlistTracks(id))).map((t) => t.key),
          [three[1].key, three[0].key]);
      expect(find.byIcon(Icons.drag_handle_rounded), findsNWidgets(2));

      // Undo puts it back at its place.
      await tester.tap(find.text(s.Ml_Undo));
      await tester.pump();
      await settle(tester);
      expect((await run(tester, () => library.playlistTracks(id))).map((t) => t.key),
          [three[1].key, three[2].key, three[0].key]);
    });

    testWidgets('closes when the playlist is deleted', (tester) async {
      final id = await run(tester, () => library.createPlaylist('Gone', tracks: [tracks.first]));
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => MusicPlaylistScreen(id: id))),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pump();
      await settle(tester);
      expect(find.text('Gone'), findsOneWidget);
      await run(tester, () => library.deletePlaylist(id));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(find.byType(MusicPlaylistScreen), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('tapping a song plays the playlist from it', (tester) async {
      final id = await run(tester, () => library.createPlaylist('Play', tracks: tracks.take(3).toList()));
      await show(tester, MusicPlaylistScreen(id: id));
      await tester.tap(find.text(tracks[1].title).first);
      await settle(tester);
      expect(audio.calls, contains('queue 3 @1'));
      expect(MusicPlayback.instance.current?.key, tracks[1].key);
    });
  });

  group('liked songs', () {
    testWidgets('shows the liked songs, last first, and follows the library', (tester) async {
      await show(tester, const MusicLikedScreen());
      expect(find.text(s.Ml_No_Liked), findsOneWidget);

      await run(tester, () async {
        await library.toggleLike(tracks[0]);
        await library.toggleLike(tracks[1]);
      });
      await settle(tester);
      expect(find.text(s.Ml_No_Liked), findsNothing);
      expect(titlesShown(tester), containsAll([tracks[0].title, tracks[1].title]));
      expect(tester.getTopLeft(find.text(tracks[1].title).first).dy,
          lessThan(tester.getTopLeft(find.text(tracks[0].title).first).dy));

      await run(tester, () => library.toggleLike(tracks[1]));
      await settle(tester);
      expect(find.text(tracks[1].title), findsNothing);
      expect(find.text(tracks[0].title), findsOneWidget);

      // Play plays the liked songs.
      await tester.tap(find.text(s.Music_Play));
      await settle(tester);
      expect(audio.calls, contains('queue 1 @0'));
    });
  });

  group('history', () {
    testWidgets('shows recent and most played, and clears', (tester) async {
      await run(tester, () async {
        await library.recordPlay(tracks[0]);
        await library.recordPlay(tracks[0]);
        await library.recordPlay(tracks[0]);
        await library.recordPlay(tracks[1]);
      });
      await show(tester, const MusicHistoryScreen());
      double y(MusicTrack t) => tester.getTopLeft(find.text(t.title).first).dy;
      expect(y(tracks[1]), lessThan(y(tracks[0])), reason: 'last played first');

      await tester.tap(find.text(s.Ml_Most_Played));
      await tester.pumpAndSettle();
      expect(y(tracks[0]), lessThan(y(tracks[1])), reason: 'most played first');

      // A new play shows up.
      await run(tester, () => library.recordPlay(tracks[2]));
      await settle(tester);
      expect(find.text(tracks[2].title), findsOneWidget);

      await tester.tap(find.byTooltip(s.Ml_Clear_History));
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.Ml_Clear));
      await tester.pump();
      await settle(tester);
      expect(find.text(s.Ml_No_History), findsOneWidget);
      expect(await run(tester, library.history), isEmpty);
    });
  });
}
