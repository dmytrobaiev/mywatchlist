import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/services/music/music_library.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_playback.dart';
import 'package:mywatchlist/services/music/music_service.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'music_fakes.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase db;
  late FakeMusicAudio audio;
  late ThemePlayer player;
  late MusicLibrary library;
  late FixtureAnimeThemes api;
  late MusicPlayback playback;
  late List<MusicTrack> tracks;

  setUp(() async {
    db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
    audio = FakeMusicAudio();
    player = ThemePlayer(backend: () => audio);
    library = MusicLibrary(db: db);
    api = FixtureAnimeThemes();
    playback = MusicPlayback(
      player: player,
      library: library,
      service: MusicService(client: api.client, cache: QueryCache(database: db)),
    );
    tracks = MusicTrack.ofAnime(jsonDecode(fixture('animeBySlug'))['data']['anime']);
  });
  tearDown(() => db.close());

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  test('plays a list, knows the music track playing and writes the history', () async {
    await playback.play(tracks, index: 1);
    await settle();
    expect(playback.current?.key, tracks[1].key);
    expect(player.queue, hasLength(tracks.length));
    expect((await library.history()).single.key, tracks[1].key);
  });

  test('play next, add to the queue, move and remove keep the song playing', () async {
    final first = tracks.take(2).toList();
    final rest = tracks.skip(2).toList();
    await playback.play(first);
    await settle();
    await playback.playNext([rest.first]);
    expect(player.queue[1].id, rest.first.toThemeTrack().id);
    await playback.addToQueue(rest);
    expect(player.queue.length, tracks.length, reason: 'a song already queued is not added twice');

    await player.move(0, 2);
    expect(player.current?.id, first.first.toThemeTrack().id, reason: 'still playing');
    expect(player.queue[2].id, first.first.toThemeTrack().id);

    await player.removeAt(0);
    expect(player.queue.length, tracks.length - 1);
    expect(player.current?.id, first.first.toThemeTrack().id);
  });

  test('shuffle mixes what comes next in the queue and off restores it', () async {
    await playback.play(tracks, index: 1);
    await settle();
    final order = [for (final t in player.queue) t.id];
    await player.toggleShuffle();
    expect(player.current?.id, order[1], reason: 'the song playing goes on');
    expect(player.queue.sublist(0, 2).map((t) => t.id), order.sublist(0, 2));
    expect({for (final t in player.queue) t.id}, order.toSet());
    await player.toggleShuffle();
    expect([for (final t in player.queue) t.id], order);
    expect(player.current?.id, order[1]);
  });

  test('radio adds random songs before the queue runs out', () async {
    await playback.playRadio();
    await settle();
    expect(playback.radio, isTrue);
    final start = player.queue.length;
    expect(start, greaterThan(0));
    // Near the end of the queue: more songs come.
    audio.emitIndex(start - 1);
    await settle();
    await settle();
    // The fixture answers the same songs: they are not queued twice, but more were asked.
    expect(api.names.where((n) => n == 'shuffle').length, greaterThanOrEqualTo(2));
    expect(player.queue.length, start);

    await playback.play(tracks);
    expect(playback.radio, isFalse);
  });
}
