import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';

Object? fixtureJson(String name) => jsonDecode(File('test/units/simkl-detail/fixtures/$name').readAsStringSync());

void main() {
  group('movie bundle (TMDB 603, The Matrix)', () {
    final m = SimklTmdbTitle.fromJson(fixtureJson('tmdb_movie_603.json'), isTv: false)!;

    test('main fields', () {
      expect(m.id, 603);
      expect(m.isTv, isFalse);
      expect(m.title, 'The Matrix');
      expect(m.tagline, 'Believe the unbelievable.');
      expect(m.runtime, 136);
      expect(m.budget, greaterThan(0));
      expect(m.voteCount, 29689);
      expect(m.genres, isNotEmpty);
      expect(m.imdbId, 'tt0133093');
      expect(m.pageUrl, 'https://www.themoviedb.org/movie/603');
    });

    test('credits, images, videos, keywords', () {
      expect(m.credits.cast.first.name, 'Keanu Reeves');
      expect(m.credits.cast.first.character, 'Neo');
      expect(m.credits.crew, isNotEmpty);
      expect(m.posters, isNotEmpty);
      expect(m.backdrops, isNotEmpty);
      expect(m.logos, isNotEmpty);
      expect(m.logoFor('en'), endsWith('.png'), reason: 'SVG logos are asked as PNG');
      expect(m.videos.map((v) => v.type), contains('Trailer'));
      expect(m.videos.first.url, startsWith('https://www.youtube.com/watch?v='));
      expect(m.keywords.first, 'man vs machine');
    });

    test('collection parts in release order', () {
      expect(m.collection!.name, 'The Matrix Collection');
      expect(m.collection!.parts.map((p) => p.title), [
        'The Matrix',
        'The Matrix Reloaded',
        'The Matrix Revolutions',
        'The Matrix Resurrections',
      ]);
    });

    test('where to watch, certifications and release dates by country', () {
      final fr = m.providersIn('fr')!;
      expect(fr.stream.map((p) => p.name), contains('HBO Max'));
      expect(fr.link, contains('/movie/603'));
      expect(m.providersIn('ZZ'), isNull);
      expect(m.certificationIn('US'), 'R');
      expect(m.certificationIn('JP'), 'PG12');
      expect(m.certificationIn('ZZ'), 'R', reason: 'falls back on the US rating');
      final byCountry = m.releasesByCountry;
      expect(byCountry.map((r) => r.country).toSet(), {'DE', 'FR', 'GB', 'JP', 'US'});
      expect(byCountry.first.date, isNotNull);
    });

    test('recommendations, similar, reviews, lists, translations, alternative titles', () {
      expect(m.recommendations.first.title, 'The Matrix Reloaded');
      expect(m.recommendations.first.isTv, isFalse);
      expect(m.similar, isNotEmpty);
      expect(m.reviews.first.author, 'GeekMasher');
      expect(m.reviews.first.rating, 9.5);
      expect(m.lists.first.name, 'New English Movies');
      expect(m.lists.first.itemCount, greaterThan(0));
      expect(m.translationFor('en')?.overview, isNotNull, reason: 'the API keeps the asked language');
      expect(m.translationFor('en-GB')?.language, 'en', reason: 'same language, other country');
      expect(m.translationFor('fr'), isNull);
      expect(m.alternativeTitles, isNotEmpty);
      expect(m.seasons, isEmpty);
    });
  });

  group('show bundle (TMDB 85937, Demon Slayer)', () {
    final t = SimklTmdbTitle.fromJson(fixtureJson('tmdb_tv_85937.json'), isTv: true)!;

    test('main fields, seasons with the specials last', () {
      expect(t.isTv, isTrue);
      expect(t.title, 'Demon Slayer: Kimetsu no Yaiba');
      expect(t.originalTitle, '鬼滅の刃');
      expect(t.orderedSeasons.map((s) => s.number), [1, 2, 3, 4, 5, 0]);
      expect(t.networks.first.name, 'Fuji TV');
      expect(t.externalIds['tvdb_id'], '348545');
      expect(t.collection, isNull);
      expect(t.keywords.first, 'sibling relationship');
    });

    test('aggregate cast keeps the roles and episode counts', () {
      final first = t.credits.cast.first;
      expect(first.name, 'Natsuki Hanae');
      expect(first.character, 'Tanjirō Kamado (voice)');
      expect(first.episodeCount, 56);
    });

    test('content ratings by country', () {
      expect(t.certificationIn('US'), isNotNull);
      expect(t.releases.every((r) => r.date == null), isTrue);
    });
  });

  test('a show without a next episode (TMDB 46004)', () {
    final t = SimklTmdbTitle.fromJson(fixtureJson('tmdb_tv_46004.json'), isTv: true)!;
    expect(t.nextEpisode, isNull);
    expect(t.lastEpisode!.season, 5);
    expect(t.lastEpisode!.number, 12);
    expect(t.runtime, 24);
    expect(t.creators, isEmpty);
  });

  test('not a TMDB object', () {
    expect(SimklTmdbTitle.fromJson(null, isTv: false), isNull);
    expect(SimklTmdbTitle.fromJson({'error': 'x'}, isTv: true), isNull);
  });

  test('the TMDB target of a Simkl title', () {
    expect(SimklTmdbTarget.of({'tmdb': '603'}, movie: true)!.path, '/tmdb/movie/603');
    expect(SimklTmdbTarget.of({'tmdb': '85937'}, movie: false)!.path, '/tmdb/tv/85937');
    expect(SimklTmdbTarget.of({'imdb': 'tt1'}, movie: true), isNull);
  });

  test('the client parses once, keeps the title and the art for the session', () async {
    final calls = <Uri>[];
    final client = SimklTmdbClient(
      language: () => 'en',
      fetch: (uri) async {
        calls.add(uri);
        final body = switch (uri.path) {
          '/tmdb/movie/603' => fixtureJson('tmdb_movie_603.json'),
          '/art/simkl/831411' => fixtureJson('art_simkl_831411.json'),
          _ => null,
        };
        if (body == null) return http.Response('{}', 404);
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
      },
    );
    const target = SimklTmdbTarget(603, isTv: false);
    expect(client.peekTitle(target), isNull);
    final a = await client.title(target);
    final b = await client.title(target);
    expect(identical(a, b), isTrue);
    expect(client.peekTitle(target), same(a));
    final art = await client.art(831411);
    expect(art.background, isNotNull);
    expect(art.logos, isNotEmpty);
    await client.art(831411);
    expect(client.peekArt(831411), isNotNull);
    expect(calls.length, 2);
    expect(await client.title(const SimklTmdbTarget(1, isTv: true)), isNull);
  });
}
