import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/screens/Simkl/person/simkl_person_screen.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';

import 'fakes.dart';

void main() {
  group('SimklTmdbPerson', () {
    final person = SimklTmdbPerson.fromJson(fixtureJson('tmdb_person_17419.json'), language: 'en-US')!;

    test('reads the profile', () {
      expect(person.id, 17419);
      expect(person.name, 'Bryan Cranston');
      expect(person.knownForDepartment, 'Acting');
      expect(person.birthday, DateTime(1956, 3, 7));
      expect(person.deathday, isNull);
      expect(person.placeOfBirth, 'Hollywood, California, USA');
      expect(person.alsoKnownAs, hasLength(3));
      expect(person.pageUrl, 'https://www.themoviedb.org/person/17419');
      expect(person.ageAt(DateTime(2026, 3, 6)), 69);
      expect(person.ageAt(DateTime(2026, 3, 7)), 70);
    });

    test('lists the main photo first, each photo once, as w500 URLs', () {
      expect(person.pictureUrls, [
        'https://image.tmdb.org/t/p/w500/7Jahy5LZX2Fo8fGJltMreAI49hC.jpg',
        'https://image.tmdb.org/t/p/w500/uwGQELv3FGIGm2KU20tOkcKQ54E.jpg',
        'https://image.tmdb.org/t/p/w500/npjWqPD1Ex8VNNDjy9bbV7CbWHt.jpg',
      ]);
    });

    test('turns the external ids into links, empty ones left out', () {
      expect(person.externalIds.containsKey('tiktok_id'), isFalse);
      expect(person.externalIds.containsKey('youtube_id'), isFalse);
      expect(person.linkUrls, [
        'https://www.imdb.com/name/nm0186505',
        'https://www.instagram.com/bryancranston',
        'https://x.com/BryanCranston',
        'https://www.facebook.com/BryanCranston',
        'https://www.bryancranston.com',
      ]);
    });

    test('picks the biography of the app language, else the English one', () {
      final json = fixtureJson('tmdb_person_17419.json');
      final fr = SimklTmdbPerson.fromJson(json, language: 'fr-FR')!;
      expect(fr.biography, 'Bryan Lee Cranston est un acteur américain.');
      expect(fr.biographyLanguage, 'fr');
      // No German text: TMDB's top-level English biography, marked English for the translator.
      final de = SimklTmdbPerson.fromJson(json, language: 'de-DE')!;
      expect(de.biography, startsWith('Bryan Lee Cranston is'));
      expect(de.biographyLanguage, 'en');
    });

    test('merges the credits of a title per department', () {
      final bbActing = person.credits.where((c) => c.id == 1396 && c.department == 'Acting').toList();
      expect(bbActing, hasLength(1));
      expect(bbActing.single.roles, ['Walter White', 'Heisenberg']);
      expect(bbActing.single.roleLine, 'Walter White / Heisenberg');
      expect(bbActing.single.episodeCount, 62);
      expect(bbActing.single.isTv, isTrue);
      expect(bbActing.single.year, 2008);
      expect(person.credits.where((c) => c.id == 1396), hasLength(3));
      expect(person.departments, ['Acting', 'Directing', 'Production', 'Writing']);
    });

    test('known for: most voted titles of the main department, talk shows left out', () {
      expect(person.knownFor().map((c) => c.title), [
        'Breaking Bad',
        'Drive',
        'El Camino: A Breaking Bad Movie',
        'Malcolm in the Middle',
        'Untitled Project',
      ]);
    });

    test('filmography filters by media and department and sorts', () {
      final movies = simklFilmography(person, department: 'Acting', media: SimklCreditMedia.movie);
      // Newest first, undated last.
      expect(movies.map((c) => c.id), [559969, 64682, 999001]);
      final oldest = simklFilmography(person, department: 'Acting', media: SimklCreditMedia.tv, sort: SimklCreditSort.oldest);
      expect(oldest.map((c) => c.id), [2004, 1396, 22803]);
      final popular = simklFilmography(person, department: 'Acting', sort: SimklCreditSort.popular);
      expect(popular.first.id, 22803);
      expect(simklFilmography(person, department: 'Writing').single.title, 'Sneaky Pete');
    });

    test('a person without id or name is null', () {
      expect(SimklTmdbPerson.fromJson({'id': 1}), isNull);
      expect(SimklTmdbPerson.fromJson('nope'), isNull);
    });
  });

  group('SimklTmdbCredits', () {
    test('movie credits: cast by billing order, crew jobs merged per department', () {
      final credits = SimklTmdbCredits.fromJson(fixtureJson('tmdb_movie_64682.json'));
      expect(credits.cast.map((c) => c.name), ['Ryan Gosling', 'Carey Mulligan', 'Bryan Cranston']);
      expect(credits.cast.first.character, 'Driver');
      expect(credits.cast.first.profileUrl, 'https://image.tmdb.org/t/p/w185/lyUyVARQKhGxaxy0FbPJCQRpiaW.jpg');
      expect(credits.cast[1].profileUrl, isNull);
      final crew = credits.crewByDepartment;
      expect(crew.keys, ['Directing', 'Writing', 'Sound']);
      expect(crew['Sound']!.single.jobLine, 'Original Music Composer, Music');
    });

    test('tv aggregate credits: every character and the episode count', () {
      final credits = SimklTmdbCredits.fromJson(fixtureJson('tmdb_tv_1396.json'));
      expect(credits.cast.map((c) => c.name), ['Bryan Cranston', 'Aaron Paul']);
      expect(credits.cast.first.roles, ['Walter White', 'Heisenberg']);
      expect(credits.cast.first.episodeCount, 62);
      final crew = credits.crewByDepartment;
      expect(crew.keys, ['Directing', 'Writing', 'Production']);
      expect(crew['Production']!.single.jobLine, 'Executive Producer, Producer');
      expect(crew['Writing']!.single.episodeCount, 13);
    });

    test('nothing usable gives empty credits', () {
      expect(SimklTmdbCredits.fromJson(null).isEmpty, isTrue);
      expect(SimklTmdbCredits.fromJson({'credits': {'cast': 'x'}}).isEmpty, isTrue);
    });
  });

  group('SimklTmdbClient', () {
    test('asks the metadata API with the language and keeps the answer', () async {
      final meta = FakeMeta({'/tmdb/person/17419': () => fixtureJson('tmdb_person_17419.json')});
      final client = meta.client(language: 'fr-FR');
      final person = await client.person(17419);
      expect(person!.biography, 'Bryan Lee Cranston est un acteur américain.');
      expect(meta.calls.single.toString(), 'https://meta.mywatchlist.goddivor.dev/tmdb/person/17419?lang=fr-FR');
      expect(client.peekPerson(17419), same(person));
      await client.person(17419);
      await client.personJson(17419);
      expect(meta.calls, hasLength(1));
    });

    test('shares a request already running', () async {
      final gate = Completer<void>();
      var calls = 0;
      final client = SimklTmdbClient(
        language: () => 'en',
        fetch: (uri) async {
          calls++;
          await gate.future;
          return jsonResponse(fixtureJson('tmdb_movie_64682.json'));
        },
      );
      final a = client.movie(64682);
      final b = client.credits(64682, isTv: false);
      gate.complete();
      expect((await a)!['title'], 'Drive');
      expect((await b)!.cast, hasLength(3));
      expect(calls, 1);
    });

    test('routes of movies, shows and seasons', () async {
      final meta = FakeMeta({
        '/tmdb/tv/1396': () => fixtureJson('tmdb_tv_1396.json'),
        '/tmdb/tv/1396/season/2': () => {'season_number': 2},
      });
      final client = meta.client();
      expect((await client.credits(1396, isTv: true))!.cast.first.name, 'Bryan Cranston');
      expect((await client.season(1396, 2))!['season_number'], 2);
      expect(meta.calls.map((u) => u.path), ['/tmdb/tv/1396', '/tmdb/tv/1396/season/2']);
    });

    test('a 404 or a failure is null and is asked again', () async {
      var fail = true;
      var calls = 0;
      final client = SimklTmdbClient(
        language: () => 'en',
        fetch: (uri) async {
          calls++;
          if (fail) throw const SocketExceptionLike();
          return http.Response('nope', 404);
        },
      );
      expect(await client.person(1), isNull);
      fail = false;
      expect(await client.person(1), isNull);
      expect(await client.credits(5, isTv: false), isNull);
      expect(calls, 3);
    });
  });

  group('SimklTmdbLookup', () {
    test('finds the Simkl title of a TMDB show and keeps it', () async {
      final search = FakeSimklSearch({
        'show:1399': () => [
              {
                'type': 'tv',
                'title': 'Game of Thrones',
                'poster': '57/5742576cd8f59fcb0',
                'year': 2011,
                'ids': {'simkl': 17465, 'slug': 'game-of-thrones'},
              }
            ],
      });
      final lookup = search.lookup();
      final media = await lookup.find(1399, isTv: true);
      expect(media!.simklId, 17465);
      expect(media.kind, SimklKind.tv);
      expect(media.slug, 'game-of-thrones');
      expect(search.calls.single.path, '/search/id');
      expect(search.calls.single.queryParameters['tmdb'], '1399');
      expect(search.calls.single.queryParameters['type'], 'show');
      await lookup.find(1399, isTv: true);
      expect(search.calls, hasLength(1));
    });

    test('a TMDB show Simkl files as anime opens as anime', () async {
      final search = FakeSimklSearch({
        'show:37854': () => [
              {'type': 'anime', 'title': 'One Piece', 'ids': {'simkl': 38636, 'slug': 'one-piece'}, 'anime_type': 'tv'}
            ],
        'movie:27205': () => [
              {'type': 'movie', 'title': 'Inception', 'ids': {'simkl': 472214, 'slug': 'inception'}}
            ],
      });
      final lookup = search.lookup();
      expect((await lookup.find(37854, isTv: true))!.kind, SimklKind.anime);
      final movie = await lookup.find(27205, isTv: false);
      expect(movie!.kind, SimklKind.movie);
      expect(search.calls.last.queryParameters['type'], 'movie');
    });

    test('an unknown title is null, a failure throws', () async {
      final search = FakeSimklSearch({});
      final lookup = search.lookup();
      expect(await lookup.find(5, isTv: false), isNull);
      search.status = 500;
      await expectLater(lookup.find(6, isTv: false), throwsA(isA<SimklHttpError>()));
    });
  });
}

class SocketExceptionLike implements Exception {
  const SocketExceptionLike();
}
