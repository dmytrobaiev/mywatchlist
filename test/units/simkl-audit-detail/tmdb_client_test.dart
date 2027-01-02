import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_season.dart';

Object? _fixture(String name) => jsonDecode(File('test/units/simkl-detail/fixtures/$name').readAsStringSync());

/// A fake metadata API serving the show 85937 and the movie 603 (and any `/tmdb/movie/{n}`
/// as a copy of 603 with the id n), counting the requests per path.
class _Meta {
  final Map<String, int> calls = {};
  late final SimklTmdbClient client = SimklTmdbClient(
    language: () => 'en',
    fetch: (uri) async {
      calls[uri.path] = (calls[uri.path] ?? 0) + 1;
      Object? body;
      if (uri.path == '/tmdb/tv/85937') body = _fixture('tmdb_tv_85937.json');
      if (uri.path == '/art/simkl/1') body = {'background': 'https://example.org/b.jpg', 'logos': <Object>[]};
      final movie = RegExp(r'^/tmdb/movie/(\d+)$').firstMatch(uri.path);
      if (movie != null) body = {...(_fixture('tmdb_movie_603.json') as Map), 'id': int.parse(movie[1]!)};
      if (body == null) return http.Response('{}', 404);
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
    },
  );
}

void main() {
  const show = SimklTmdbTarget(85937, isTv: true);

  test('D1: the bundle is parsed on a background isolate, once; the seasons and the credits need no new request', () async {
    final meta = _Meta();
    final client = meta.client; // default parse: Isolate.run
    final results = await Future.wait([client.title(show), client.title(show)]);
    expect(results[0], isNotNull);
    expect(identical(results[0], results[1]), isTrue, reason: 'a request already running is shared');
    expect(meta.calls['/tmdb/tv/85937'], 1);

    final tv = await client.tv(85937);
    final seasons = SimklTmdbShowSeasons.fromJson(tv);
    expect(seasons, isNotNull);
    expect(seasons!.seasons, isNotEmpty);
    expect(tv!.containsKey('aggregate_credits'), isFalse, reason: 'the raw bundle is not kept');
    expect(tv.containsKey('images'), isFalse);

    final credits = await client.credits(85937, isTv: true);
    expect(credits, same(results[0]!.credits));
    expect(meta.calls['/tmdb/tv/85937'], 1);
  });

  test('D1: the full cast of a title not loaded yet still works', () async {
    final meta = _Meta();
    final credits = await meta.client.credits(603, isTv: false);
    expect(credits, isNotNull);
    expect(credits!.cast, isNotEmpty);
  });

  test('D8: force asks TMDB and the art again', () async {
    final meta = _Meta();
    final client = meta.client;
    final a = await client.title(show);
    expect(await client.title(show), same(a));
    final b = await client.title(show, force: true);
    expect(b, isNotNull);
    expect(identical(a, b), isFalse);
    expect(meta.calls['/tmdb/tv/85937'], 2);

    await client.art(1);
    await client.art(1);
    expect(meta.calls['/art/simkl/1'], 1);
    await client.art(1, force: true);
    expect(meta.calls['/art/simkl/1'], 2);
  });

  test('D10: only the last titles are kept', () async {
    final meta = _Meta();
    final client = SimklTmdbClient(
      language: () => 'en',
      parse: SimklTmdbClient.inline,
      fetch: _MetaFetch(meta).call,
    );
    for (var i = 1; i <= SimklTmdbClient.maxTitles + 1; i++) {
      expect(await client.title(SimklTmdbTarget(i, isTv: false)), isNotNull);
    }
    expect(client.peekTitle(const SimklTmdbTarget(1, isTv: false)), isNull, reason: 'the oldest one was dropped');
    expect(client.peekTitle(const SimklTmdbTarget(2, isTv: false)), isNotNull);
    expect(client.peekTitle(const SimklTmdbTarget(SimklTmdbClient.maxTitles + 1, isTv: false)), isNotNull);
  });

  test('D15: a season without a TMDB name has no English placeholder', () {
    final t = SimklTmdbTitle.fromJson({
      'id': 1,
      'name': 'Show',
      'seasons': [
        {'season_number': 3, 'episode_count': 10},
      ],
    }, isTv: true)!;
    expect(t.seasons.single.name, isEmpty);
  });

  test('D13: the derived lists are computed once per title', () {
    final t = SimklTmdbTitle.fromJson(_fixture('tmdb_tv_85937.json'), isTv: true)!;
    expect(identical(t.orderedSeasons, t.orderedSeasons), isTrue);
    expect(identical(t.pictures, t.pictures), isTrue);
    expect(identical(t.posterUrls, t.posterUrls), isTrue);
    expect(identical(t.credits.crewByDepartment, t.credits.crewByDepartment), isTrue);
    expect(const SimklTmdbImage('/a.SVG').large, endsWith('/a.png'));
  });
}

class _MetaFetch {
  final _Meta meta;
  _MetaFetch(this.meta);

  Future<http.Response> call(Uri uri) async {
    final movie = RegExp(r'^/tmdb/movie/(\d+)$').firstMatch(uri.path);
    if (movie == null) return http.Response('{}', 404);
    final body = {...(_fixture('tmdb_movie_603.json') as Map), 'id': int.parse(movie[1]!)};
    return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
  }
}
