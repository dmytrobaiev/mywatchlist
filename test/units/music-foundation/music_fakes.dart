import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/services/music/animethemes_client.dart';
import 'package:mywatchlist/services/music/music_query_pack.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';

// Shared fakes of the music tests (music foundation). Units import this file; they do not
// edit it.

/// A real AnimeThemes answer saved in `test/fixtures/music/<name>.json` (one per query of the
/// bundled pack: animeByExternal, animeBySlug, search, shuffle, season, artist, series,
/// popular).
String fixture(String name) => File('test/fixtures/music/$name.json').readAsStringSync();

/// [fixture] with every picture removed (`imagesV2` empty): widget tests use it, since a
/// network picture needs plugins a test does not have.
String fixtureNoImages(String name) => jsonEncode(_dropImages(jsonDecode(fixture(name))));

Object? _dropImages(Object? v) {
  if (v is Map) {
    return {for (final e in v.entries) e.key: e.key == 'imagesV2' ? const [] : _dropImages(e.value)};
  }
  if (v is List) return [for (final e in v) _dropImages(e)];
  return v;
}

/// A loader that never asks the server: the bundled pack.
MusicQueryPackLoader bundledPackLoader() => _BundledLoader();

class _BundledLoader extends MusicQueryPackLoader {
  @override
  Future<MusicQueryPack> load() => Future.value(MusicQueryPack.bundled);
}

/// The query a request body sends, from its root field.
String queryNameOf(String query) {
  if (query.contains('filterAnimeByExternalSite')) return 'animeByExternal';
  if (query.contains('themeShuffle')) return 'shuffle';
  if (query.contains('animeyears')) return 'season';
  if (query.contains('mostPopularEntries')) return 'popular';
  if (query.contains('search(search:')) return 'search';
  if (query.contains('artist(slug:')) return 'artist';
  if (query.contains('series(slug:')) return 'series';
  if (query.contains('anime(slug:')) return 'animeBySlug';
  throw ArgumentError('unknown query: $query');
}

/// An AnimeThemes that answers every query with its fixture (or [answers] when given), and
/// records what was asked. `client.sent` counts the requests.
class FixtureAnimeThemes {
  FixtureAnimeThemes({this.answers = const {}, this.failing = const {}, this.noImages = false}) {
    client = AnimeThemesClient(
      pack: bundledPackLoader(),
      client: () => MockClient((r) async {
        final body = jsonDecode(r.body) as Map<String, dynamic>;
        final name = queryNameOf(body['query'] as String);
        names.add(name);
        variables.add((body['variables'] as Map?)?.cast<String, dynamic>() ?? const {});
        if (failing.contains(name)) return http.Response('down', 503);
        final custom = answers[name];
        return http.Response.bytes(
            utf8.encode(custom == null ? (noImages ? fixtureNoImages(name) : fixture(name)) : jsonEncode(custom)),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
  }

  /// Answers replacing a fixture, by query name (the whole JSON body: `{data: …}`).
  final Map<String, Object?> answers;

  /// Queries answered with a 503.
  final Set<String> failing;

  /// Answers without pictures ([fixtureNoImages]): for widget tests.
  final bool noImages;

  late final AnimeThemesClient client;
  final List<String> names = [];
  final List<Map<String, dynamic>> variables = [];
}

/// An audio engine that plays nothing and records its calls (the player's tests).
class FakeMusicAudio implements ThemeAudioBackend {
  final List<String> calls = [];
  final _index = StreamController<int?>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _loading = StreamController<bool>.broadcast();
  final _completed = StreamController<bool>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration?>.broadcast();
  List<ThemeTrack> queue = [];
  int current = 0;

  /// Makes the engine say it plays song [i] (as just_audio does after a seek or a next).
  void emitIndex(int i) {
    current = i;
    _index.add(i);
  }

  void emitPlaying(bool p) => _playing.add(p);

  @override
  Future<void> setQueue(List<ThemeTrack> tracks, int index) async {
    queue = [...tracks];
    current = index;
    calls.add('queue ${tracks.length} @$index');
    _index.add(index);
  }

  @override
  Future<void> play() async {
    calls.add('play');
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _playing.add(false);
  }

  @override
  Future<void> seek(Duration position, {int? index}) async {
    calls.add('seek ${position.inSeconds}${index == null ? '' : ' @$index'}');
    if (index != null) emitIndex(index);
  }

  @override
  Future<void> next() async {
    calls.add('next');
    if (current + 1 < queue.length) emitIndex(current + 1);
  }

  @override
  Future<void> previous() async {
    calls.add('previous');
    if (current > 0) emitIndex(current - 1);
  }

  @override
  Future<void> setShuffle(bool enabled) async => calls.add('shuffle $enabled');
  @override
  Future<void> setRepeat(ThemeRepeat repeat) async => calls.add('repeat ${repeat.name}');
  @override
  Future<void> stop() async => calls.add('stop');
  @override
  Future<void> dispose() async {}
  @override
  Stream<int?> get indexStream => _index.stream;
  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<bool> get loadingStream => _loading.stream;
  @override
  Stream<bool> get completedStream => _completed.stream;
  @override
  Stream<Duration> get positionStream => _position.stream;
  @override
  Stream<Duration?> get durationStream => _duration.stream;
  @override
  bool get hasNext => current + 1 < queue.length;
  @override
  bool get hasPrevious => current > 0;
  @override
  Future<void> insert(int index, List<ThemeTrack> tracks) async {
    queue.insertAll(index, tracks);
    calls.add('insert @$index ${tracks.length}');
  }

  @override
  Future<void> removeAt(int index) async {
    queue.removeAt(index);
    calls.add('remove @$index');
  }

  @override
  Future<void> move(int from, int to) async {
    queue.insert(to, queue.removeAt(from));
    calls.add('move $from>$to');
  }
}
