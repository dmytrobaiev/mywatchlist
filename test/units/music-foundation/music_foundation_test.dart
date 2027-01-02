import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/services/music/animethemes_client.dart';
import 'package:mywatchlist/services/music/music_library.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_query_pack.dart';
import 'package:mywatchlist/services/music/music_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'music_fakes.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  group('MusicQueryPack', () {
    test('the bundled pack has every query, with its fragments in place', () {
      const pack = MusicQueryPack.bundled;
      for (final name in MusicQueryPack.required) {
        final q = pack.query(name);
        expect(q, isNot(contains('{{')), reason: name);
        expect(q, startsWith('query'), reason: name);
      }
    });

    test('a server pack for another schema, or missing a query, is ignored', () {
      final good = MusicQueryPack.bundled.toJson();
      expect(MusicQueryPack.fromJson(good), isNotNull);
      expect(MusicQueryPack.fromJson({...good, 'schema': 2}), isNull);
      final missing = Map<String, Object?>.of(MusicQueryPack.bundled.queries)..remove('season');
      expect(MusicQueryPack.fromJson({...good, 'queries': missing}), isNull);
    });

    test('the loader takes the server pack, keeps it a day, and falls back to the bundled one',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      var calls = 0;
      final server = {
        ...MusicQueryPack.bundled.toJson(),
        'version': 7,
      };
      final loader = MusicQueryPackLoader(
        cache: QueryCache(database: db),
        client: () => MockClient((r) async {
          calls++;
          expect(r.url.path, '/music/queries');
          return http.Response(jsonEncode(server), 200);
        }),
      );
      expect((await loader.load()).version, 7);
      expect((await loader.load()).version, 7);
      expect(calls, 1, reason: 'kept in memory');

      final offline = MusicQueryPackLoader(
        cache: QueryCache(database: await AppDatabase.inMemoryForTest(databaseFactoryFfi)),
        client: () => MockClient((_) async => throw const SocketException('offline')),
      );
      expect((await offline.load()).version, MusicQueryPack.bundled.version);
    });
  });

  group('AnimeThemesClient', () {
    test('sends the named query and its variables, and waits out a 429', () async {
      final sent = <Map<String, dynamic>>[];
      var first = true;
      final client = AnimeThemesClient(
        pack: bundledPackLoader(),
        client: () => MockClient((r) async {
          sent.add(jsonDecode(r.body) as Map<String, dynamic>);
          if (first) {
            first = false;
            return http.Response('', 429, headers: {'retry-after': '1'});
          }
          return http.Response.bytes(utf8.encode(fixture('animeBySlug')), 200);
        }),
      );
      final data = await client.query('animeBySlug', {'slug': 'kimetsu_no_yaiba'});
      expect(data['anime'], isA<Map>());
      expect(sent, hasLength(2));
      expect(sent.first['variables'], {'slug': 'kimetsu_no_yaiba'});
      expect(sent.first['query'], contains('anime(slug: \$slug)'));
    });

    test('GraphQL errors without data fail', () async {
      final client = AnimeThemesClient(
        pack: bundledPackLoader(),
        client: () => MockClient((_) async => http.Response(
            jsonEncode({'data': null, 'errors': [{'message': 'Unknown field'}]}), 200)),
      );
      expect(client.query('popular', {'first': 1}), throwsA(isA<MusicApiError>()));
    });
  });

  group('models (real AnimeThemes answers)', () {
    test('an anime: its ids, its cover (no AVIF), openings first, sound links', () {
      final data = jsonDecode(fixture('animeBySlug'))['data']['anime'];
      final anime = MusicAnime.fromJson(data)!;
      expect(anime.slug, 'kimetsu_no_yaiba');
      expect(anime.malId, 38000);
      expect(anime.kitsuId, isNotNull);
      expect(anime.anilistId, isNotNull);
      expect(anime.cover, isNot(endsWith('.avif')));
      final tracks = MusicTrack.ofAnime(data);
      expect(tracks, isNotEmpty);
      expect(tracks.first.theme.type, 'OP');
      expect(tracks.first.title, 'Gurenge');
      expect(tracks.first.theme.artists, contains('LiSA'));
      expect(tracks.first.performers.first.slug, 'lisa');
      expect(tracks.first.theme.main.audio, endsWith('.ogg'));
      expect(tracks.first.key, 'kimetsu_no_yaiba/OP1');
    });

    test('a track survives toJson / fromJson (playlists and history store it)', () {
      final data = jsonDecode(fixture('animeBySlug'))['data']['anime'];
      final track = MusicTrack.ofAnime(data).first;
      final again = MusicTrack.fromJson(jsonDecode(jsonEncode(track.toJson())))!;
      expect(again.key, track.key);
      expect(again.anime.malId, 38000);
      expect(again.theme.main.listenUrl, track.theme.main.listenUrl);
      expect(again.toThemeTrack().id, track.toThemeTrack().id);
    });

    test('with adult content off, adult versions are left out and a song with none is hidden', () {
      addTearDown(() => musicAdultAllowed = () => true);
      final data = jsonDecode(fixture('animeBySlug'))['data']['anime'] as Map<String, dynamic>;
      final theme = (data['themes'] as List).first as Map<String, dynamic>;
      for (final e in theme['entries'] as List) {
        (e as Map<String, dynamic>)['nsfw'] = true;
      }
      expect(MusicTrack.fromTheme(theme, anime: MusicAnime.fromJson(data)), isNotNull);
      musicAdultAllowed = () => false;
      expect(MusicTrack.fromTheme(theme, anime: MusicAnime.fromJson(data)), isNull);
      expect(MusicTrack.ofAnime(data).map((t) => t.theme.slug), isNot(contains('OP1')));
    });

    test('search, artist, series, popular, shuffle and season answers parse', () {
      final search = MusicSearchResult.fromJson(jsonDecode(fixture('search'))['data']['search']);
      expect(search.tracks.map((t) => t.title), contains('Gurenge'));

      final artist = MusicArtist.fromJson(jsonDecode(fixture('artist'))['data']['artist'])!;
      expect(artist.name, 'LiSA');
      expect(artist.tracks.length, greaterThan(10));
      expect({for (final t in artist.tracks) t.key}.length, artist.tracks.length, reason: 'no duplicates');

      final series = MusicSeries.fromJson(jsonDecode(fixture('series'))['data']['series'])!;
      expect(series.entries, isNotEmpty);
      final years = [for (final e in series.entries) e.anime.year ?? 0];
      expect(years, orderedEquals([...years]..sort()));

      final popular = jsonDecode(fixture('popular'))['data']['mostPopularEntries']['nodes'] as List;
      expect(MusicTrack.fromTheme(popular.first['theme']), isNotNull);

      final shuffled = jsonDecode(fixture('shuffle'))['data']['themeShuffle'] as List;
      expect(shuffled.map(MusicTrack.fromTheme).whereType<MusicTrack>(), isNotEmpty);
    });
  });

  group('MusicService', () {
    test('an anime is asked once: memory, then the disk after a restart', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final api = FixtureAnimeThemes();
      final service = MusicService(client: api.client, cache: QueryCache(database: db));
      final a = await service.animeBySlug('kimetsu_no_yaiba');
      await service.animeBySlug('kimetsu_no_yaiba');
      expect(a.tracks, isNotEmpty);
      expect(api.client.sent, 1);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final restarted = MusicService(client: api.client, cache: QueryCache(database: db));
      expect((await restarted.animeBySlug('kimetsu_no_yaiba')).tracks, isNotEmpty);
      expect(api.client.sent, 1, reason: 'read from the disk');
    });

    test('a failed read fails once, leaves no stray error and is asked again next time', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final api = FixtureAnimeThemes(failing: {'artist'});
      final service = MusicService(client: api.client, cache: QueryCache(database: db));
      await expectLater(service.artist('lisa'), throwsA(isA<MusicApiError>()));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await expectLater(service.artist('lisa'), throwsA(isA<MusicApiError>()));
      expect(api.names.where((n) => n == 'artist').length, greaterThanOrEqualTo(2));
    });

    test('a season is read page by page and sorted by title', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final api = FixtureAnimeThemes();
      final season = await MusicService(client: api.client, cache: QueryCache(database: db))
          .season(2022, 'FALL');
      expect(season.entries, isNotEmpty);
      final titles = [for (final e in season.entries) e.anime.title.toLowerCase()];
      expect(titles, orderedEquals([...titles]..sort()));
      expect(api.variables.last['season'], 'FALL');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
  });

  group('MusicLibrary', () {
    late AppDatabase db;
    late MusicLibrary library;
    late List<MusicTrack> tracks;

    setUp(() async {
      db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      library = MusicLibrary(db: db);
      tracks = MusicTrack.ofAnime(jsonDecode(fixture('animeBySlug'))['data']['anime']);
    });
    tearDown(() => db.close());

    test('playlists keep their order, skip doubles, reorder and cascade', () async {
      final id = await library.createPlaylist('Demon Slayer', tracks: tracks.take(2).toList());
      expect(await library.addToPlaylist(id, tracks), tracks.length - 2);
      expect((await library.playlistTracks(id)).map((t) => t.key), tracks.map((t) => t.key));
      await library.movePlaylistItem(id, 0, tracks.length - 1);
      expect((await library.playlistTracks(id)).last.key, tracks.first.key);
      await library.removeFromPlaylist(id, tracks[1].key);
      expect(await library.playlistTracks(id), hasLength(tracks.length - 1));
      final lists = await library.playlists();
      expect(lists.single.count, tracks.length - 1);
      await library.deletePlaylist(id);
      expect(await library.playlists(), isEmpty);
      expect(await db.raw.query('music_playlist_items'), isEmpty);
    });

    test('likes and history', () async {
      await library.ensureLoaded();
      expect(await library.toggleLike(tracks.first), isTrue);
      expect(library.isLiked(tracks.first.key), isTrue);
      expect((await library.liked()).single.key, tracks.first.key);
      expect(await library.toggleLike(tracks.first), isFalse);

      await library.recordPlay(tracks[0]);
      await library.recordPlay(tracks[1]);
      await library.recordPlay(tracks[0]);
      expect((await library.history()).map((t) => t.key), [tracks[0].key, tracks[1].key]);
      expect((await library.mostPlayed()).first.key, tracks[0].key);
      await library.clearHistory();
      expect(await library.history(), isEmpty);
    });
  });
}
