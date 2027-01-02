import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_character_screen.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_company_screen.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_person_screen.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cast_jsonapi.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_people_service.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/no_network.dart';

Map<String, dynamic> _img(String url) => {
      'views': [
        {'url': '$url/small.jpg'},
      ],
      'original': {'url': '$url/original.jpg'},
    };

Map<String, dynamic> _media(String type, String id, String title, {String? start, double? rating, int? users}) => {
      '__typename': type,
      'id': id,
      'slug': 's$id',
      'titles': {'canonical': title},
      'startDate': start,
      'averageRating': rating,
      'userCount': users,
      'posterImage': _img('https://media.kitsu.app/$id'),
      'subtype': type == 'Anime' ? 'TV' : 'manga',
      if (type == 'Anime') 'episodeCount': 12 else 'chapterCount': 100,
    };

Map<String, dynamic> _jsonApiImage(String url) => {'small': '$url/small.jpg', 'original': '$url/original.jpg'};

Map<String, dynamic> _jsonApiMedia(String type, String id, String title, {String? start, double? rating, int? users}) => {
      'id': id,
      'type': type,
      'attributes': {
        'canonicalTitle': title,
        'slug': 's$id',
        'startDate': start,
        'averageRating': rating?.toString(),
        'userCount': users,
        'posterImage': _jsonApiImage('https://media.kitsu.app/$id'),
        'subtype': type == 'anime' ? 'TV' : 'manga',
        if (type == 'anime') 'episodeCount': 12 else 'chapterCount': 100,
      },
    };

Map<String, dynamic> _ref(String type, String id) => {'type': type, 'id': id};

/// `/characters/38507?include=mediaCharacters.media,mediaCharacters.voices.person` in Kitsu's
/// JSON:API shape (the real answer for Spike Spiegel is in `test/units/kitsu-fix-voices`).
Map<String, dynamic> get _character => {
      'data': {
        'id': '38507',
        'type': 'characters',
        'attributes': {
          'canonicalName': 'Eren Yeager',
          'slug': 'eren-jager',
          'names': {'en': 'Eren Yeager', 'ja_jp': 'エレン・イェーガー', 'fr': 'Eren Jäger'},
          'otherNames': ['Eren Jaeger'],
          'description': 'The hero.\nHe fights <span class="spoiler">and dies</span>.',
          'image': {'original': 'https://media.kitsu.app/characters/38507.jpg'},
        },
        'relationships': {
          'mediaCharacters': {
            'data': [_ref('mediaCharacters', '1'), _ref('mediaCharacters', '2'), _ref('mediaCharacters', '404'), _ref('mediaCharacters', '3')],
          },
        },
      },
      'included': [
        for (final (id, media, voices) in [
          ('1', _ref('anime', '7442'), ['10', '11']),
          ('2', _ref('anime', '8671'), ['12']),
          ('3', _ref('manga', '20'), <String>[]),
        ])
          {
            'id': id,
            'type': 'mediaCharacters',
            'attributes': {'role': 'main'},
            'relationships': {
              'media': {'data': media},
              'voices': {'data': [for (final v in voices) _ref('characterVoices', v)]},
            },
          },
        for (final (id, locale, person) in [('10', 'en', '164'), ('11', 'ja_jp', '6097'), ('12', 'ja_jp', '6097')])
          {
            'id': id,
            'type': 'characterVoices',
            'attributes': {'locale': locale},
            'relationships': {
              'person': {'data': _ref('people', person)},
            },
          },
        {
          'id': '164',
          'type': 'people',
          'attributes': {'name': 'Bryce Papenbrook', 'image': _jsonApiImage('https://media.kitsu.app/p164')},
        },
        {
          'id': '6097',
          'type': 'people',
          'attributes': {'name': 'Yuki Kaji', 'image': _jsonApiImage('https://media.kitsu.app/p6097')},
        },
        _jsonApiMedia('anime', '7442', 'Attack on Titan', start: '2013-04-07', rating: 84, users: 500000),
        _jsonApiMedia('anime', '8671', 'Attack on Titan Season 2', start: '2017-04-01', rating: 83, users: 340000),
        _jsonApiMedia('manga', '20', 'Shingeki no Kyojin', start: '2009-09-09', rating: 85, users: 90000),
      ],
    };

Map<String, dynamic> get _person => {
      'id': '6097',
      'slug': 'yuki-kaji',
      'name': 'Yuki Kaji',
      'names': {'alternatives': [], 'original': '梶裕貴', 'romanized': null, 'localized': {}},
      'birthday': '1985-09-03',
      'description': {'en': 'Born in Tokyo &amp; raised in Saitama.'},
      'image': {'original': {'url': 'https://media.kitsu.app/people/6097.jpg'}},
      'voices': {
        'totalCount': 3,
        'pageInfo': {'hasNextPage': true, 'endCursor': 'Mw'},
        'nodes': [
          {
            'locale': 'ja_jp',
            'mediaCharacter': {
              'role': 'MAIN',
              'character': {'id': '38507', 'names': {'canonical': 'Eren Yeager'}, 'image': _img('c1')},
              'media': _media('Anime', '7442', 'Attack on Titan', start: '2013-04-07'),
            },
          },
          {
            'locale': 'ja_jp',
            'mediaCharacter': {
              'role': 'BACKGROUND',
              'character': {'id': '99', 'names': {'canonical': 'Titan Eren'}, 'image': _img('c2')},
              'media': _media('Anime', '7442', 'Attack on Titan', start: '2013-04-07'),
            },
          },
          null,
        ],
      },
      'mediaStaff': {
        'totalCount': 2,
        'pageInfo': {'hasNextPage': false, 'endCursor': 'Mg'},
        'nodes': [
          {'role': 'Theme Song Performance', 'media': _media('Anime', '11912', 'Bananya', start: '2016-07-05')},
          {'role': 'Inserted Song Performance', 'media': _media('Anime', '11912', 'Bananya', start: '2016-07-05')},
        ],
      },
    };

Map<String, dynamic> get _moreVoices => {
      'totalCount': 3,
      'pageInfo': {'hasNextPage': false, 'endCursor': 'NA'},
      'nodes': [
        {
          'locale': 'ja_jp',
          'mediaCharacter': {
            'role': 'MAIN',
            'character': {'id': '7', 'names': {'canonical': 'Alibaba'}, 'image': _img('c3')},
            'media': _media('Anime', '6000', 'Magi', start: '2012-10-07'),
          },
        },
      ],
    };

Map<String, dynamic> _anime(String id, String title, String start) => {
      'id': id,
      'type': 'anime',
      'attributes': {
        'canonicalTitle': title,
        'posterImage': {'small': 'https://media.kitsu.app/$id/small.jpg'},
        'subtype': 'TV',
        'startDate': start,
        'averageRating': '80.5',
        'userCount': 1000,
        'episodeCount': 24,
      },
    };

Map<String, dynamic> get _producer => {
      'data': {
        'id': '1',
        'type': 'producers',
        'attributes': {'name': 'Sunrise', 'slug': 'sunrise'},
        'relationships': {
          'productions': {
            'data': [
              {'type': 'mediaProductions', 'id': '10'},
              {'type': 'mediaProductions', 'id': '11'},
              {'type': 'mediaProductions', 'id': '12'},
            ],
          },
        },
      },
      'included': [
        for (final (pid, role, mid) in [('10', 'studio', '1'), ('11', 'producer', '1'), ('12', 'producer', '2')])
          {
            'id': pid,
            'type': 'mediaProductions',
            'attributes': {'role': role},
            'relationships': {
              'media': {
                'data': {'type': 'anime', 'id': mid},
              },
            },
          },
        _anime('1', 'Cowboy Bebop', '1998-04-03'),
        _anime('2', 'Code Geass', '2006-10-06'),
      ],
    };

/// Kitsu's two endpoints, answering from the fixtures; counts and keeps what it is sent.
class _FakeKitsu {
  final List<http.Request> requests = [];
  bool signedInProfile = true;

  List<http.Request> get graphql => [for (final r in requests) if (r.url.path.endsWith('/graphql')) r];

  late final MockClient client = MockClient((r) async {
    requests.add(r);
    if (!r.url.path.endsWith('/graphql')) {
      if (r.url.path.endsWith('/producers/1')) return _json(_producer);
      if (r.url.path.endsWith('/characters/38507')) return _json(_character);
      return http.Response('{"errors":[]}', 404);
    }
    final body = jsonDecode(r.body) as Map<String, dynamic>;
    final query = body['query'] as String;
    final data = <String, dynamic>{};
    if (query.startsWith('mutation')) {
      if (query.contains('create(')) {
        return _json({
          'data': {
            'favorite': {'create': {'result': {'id': 'fav9'}, 'errors': []}},
          },
        });
      }
      return _json({
        'data': {
          'favorite': {'delete': {'result': {'id': 'fav1'}, 'errors': []}},
        },
      });
    }
    if (query.contains('me: currentProfile')) {
      data['me'] = {
        'favorites': {
          'nodes': [
            {'id': 'fav1', 'item': {'__typename': 'Person', 'id': '6097'}},
            {'id': 'fav2', 'item': {'__typename': 'Anime'}},
          ],
        },
      };
    }
    if (query.contains('findPersonById')) {
      data['person'] = query.contains(r'after: $after') ? {'voices': _moreVoices} : _person;
    }
    return _json({'data': data});
  });

  static http.Response _json(Object json) =>
      http.Response(jsonEncode(json), 200, headers: {'content-type': 'application/json'});

  KitsuPeopleService service({required KitsuMemoryCache cache, bool signedIn = false}) => KitsuPeopleService(
        graphql: KitsuGraphql(client: client, auth: (send, {idempotent}) => send(client, 'tok')),
        http: KitsuHttp(publicClient: client, auth: (send, {idempotent}) => send(client, 'tok')),
        cache: cache,
        signedIn: () => signedIn,
        owner: () => 'taro',
      );
}

void main() {
  setUpAll(() async {
    forbidNetwork();
    sqfliteFfiInit();
    await initializeDateFormatting('en');
    await S.load(const Locale('en'));
  });

  late AppDatabase db;
  late KitsuDiskCache disk;
  late DateTime now;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ListStatusCache.instance = ListStatusCache();
    db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
    now = DateTime(2027, 1, 1, 12);
    disk = KitsuDiskCache(cache: QueryCache(database: db, clock: () => now), clock: () => now);
  });

  tearDown(() async {
    await KitsuDiskCache.flush();
    await db.close();
  });

  KitsuMemoryCache memory() => KitsuMemoryCache(disk: disk, clock: () => now);

  group('requests', () {
    test('character: open 1, reopen 0, restart 0, past 30 min 1, force 1', () async {
      final fake = _FakeKitsu();
      final cache = memory();
      final service = fake.service(cache: cache);
      final page = await service.characterPage('38507');
      expect(fake.requests, hasLength(1));
      expect(page.detail.name, 'Eren Yeager');
      expect(page.favouriteId, isNull);
      await service.characterPage('38507');
      expect(fake.requests, hasLength(1));
      await KitsuDiskCache.flush();
      final restarted = fake.service(cache: memory());
      await restarted.characterPage('38507');
      expect(fake.requests, hasLength(1));
      now = now.add(const Duration(minutes: 31));
      await restarted.characterPage('38507');
      expect(fake.requests, hasLength(2));
      await restarted.characterPage('38507', force: true);
      expect(fake.requests, hasLength(3));
      // Signed out: no account data asked, no token.
      expect(fake.requests.every((r) => !r.body.contains('currentProfile')), isTrue);
    });

    test('signed in: the favourites come in the same request, once for every page', () async {
      final fake = _FakeKitsu();
      final service = fake.service(cache: memory(), signedIn: true);
      final person = await service.personPage('6097');
      expect(fake.requests, hasLength(1));
      expect(fake.requests.single.body, contains('currentProfile'));
      expect(fake.requests.single.headers['Authorization'], 'Bearer tok');
      expect(person.favouriteId, 'fav1');
      final character = await service.characterPage('38507');
      expect(fake.requests, hasLength(2));
      // The character is JSON:API (GraphQL has no voices for it); the favourites are kept.
      expect(fake.requests.last.url.path, endsWith('/characters/38507'));
      expect(character.favouriteId, isNull);
      await service.characterPage('38507');
      await service.personPage('6097');
      expect(fake.requests, hasLength(2));
    });

    test('company: one JSON:API request with every production, reopen 0', () async {
      final fake = _FakeKitsu();
      final service = fake.service(cache: memory());
      final page = await service.companyPage('1');
      expect(fake.requests, hasLength(1));
      expect(fake.requests.single.url.path, endsWith('/producers/1'));
      expect(fake.requests.single.url.queryParameters['include'], 'productions.media');
      expect(page.name, 'Sunrise');
      expect(page.works.map((w) => '${w.media.title}: ${w.roles.join(',')}'), [
        'Cowboy Bebop: studio,producer',
        'Code Geass: producer',
      ]);
      expect(page.roles, ['studio', 'producer']);
      await service.companyPage('1');
      expect(fake.requests, hasLength(1));
    });

    test('an unknown character is a 404 and is not kept', () async {
      final fake = _FakeKitsu();
      final service = fake.service(cache: memory());
      await expectLater(service.characterPage('1'), throwsA(isA<KitsuHttpError>()));
      await expectLater(service.characterPage('1'), throwsA(isA<KitsuHttpError>()));
      expect(fake.requests, hasLength(2));
    });

    test('the next voices: one request per page, kept', () async {
      final fake = _FakeKitsu();
      final service = fake.service(cache: memory());
      final first = await service.personPage('6097');
      expect(first.voices.hasNext, isTrue);
      final more = await service.personVoices('6097', first.voices.endCursor!);
      await service.personVoices('6097', first.voices.endCursor!);
      expect(fake.requests, hasLength(2));
      expect(jsonDecode(fake.requests.last.body)['variables'], {'id': '6097', 'after': 'Mw'});
      expect(more.items.single.character.name, 'Alibaba');
    });

    test('the favourite toggle writes once and updates the kept favourites', () async {
      final fake = _FakeKitsu();
      final service = fake.service(cache: memory(), signedIn: true);
      await service.characterPage('38507');
      final added = await service.toggleFavourite(KitsuFavouriteKind.character, '38507', null);
      expect(added, 'fav9');
      expect(fake.requests.last.body, contains('CHARACTER'));
      expect((await service.characterPage('38507')).favouriteId, 'fav9');
      final removed = await service.toggleFavourite(KitsuFavouriteKind.person, '6097', 'fav1');
      expect(removed, isNull);
      expect(jsonDecode(fake.requests.last.body)['variables'], {'id': 'fav1'});
      expect((await service.personPage('6097')).favouriteId, isNull);
      // Page reads stayed cached: the character (JSON:API) with the favourites beside it, the
      // person, 2 writes.
      expect(fake.requests, hasLength(5));
    });
  });

  group('parsing', () {
    test('appearances keep every voice, Japanese first; null nodes are skipped', () {
      final page = KitsuCharacterPage.parse(kitsuCharacterFromJsonApi(_character))!;
      expect(page.appearances.items, hasLength(3));
      expect(page.appearances.items.first.voices.map((v) => v.locale), ['ja_jp', 'en']);
      expect(page.detail.names.original, 'エレン・イェーガー');
      expect(page.detail.names.localized, {'fr': 'Eren Jäger'});
      expect(page.detail.names.alternatives, ['Eren Jaeger']);
      expect(page.appearances.items.first.media.posterUrl, 'https://media.kitsu.app/7442/small.jpg');
      expect(page.appearances.items.first.media.score, 84);
    });

    test('voice roles group by title, staff roles by title', () {
      final page = KitsuPersonPage.parse(_person)!;
      final roles = KitsuVoiceRole.merge(const [], page.voices.items);
      expect(roles, hasLength(1));
      expect(roles.single.role, 'MAIN');
      expect(roles.single.characters.map((c) => c.name), ['Eren Yeager', 'Titan Eren']);
      final more = KitsuVoiceRole.merge(roles, KitsuPeopleChunk.parse(_moreVoices, KitsuVoiceNode.parse).items);
      expect(more.map((r) => r.media.title), ['Attack on Titan', 'Magi']);
      final credits = KitsuStaffCredit.merge(const [], page.staff.items);
      expect(credits.single.roles, ['Theme Song Performance', 'Inserted Song Performance']);
      expect(page.detail.name, 'Yuki Kaji');
      expect(page.detail.birthDate, DateTime(1985, 9, 3));
    });
  });

  group('screens', () {
    setUp(() {
      final view = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
      view.physicalSize = const Size(1080, 6000);
      view.devicePixelRatio = 2;
      addTearDown(view.reset);
    });

    Widget app(Widget home, {bool signedIn = false}) => KitsuCardScope(
          environment: KitsuCardEnvironment(signedIn: () => signedIn, cache: ListStatusCache.instance),
          child: MaterialApp(
            localizationsDelegates: const [S.delegate],
            supportedLocales: S.delegate.supportedLocales,
            locale: const Locale('en'),
            home: home,
          ),
        );

    testWidgets('character: names and description, then voice actors and appearances', (tester) async {
      final fake = _FakeKitsu();
      final service = fake.service(cache: KitsuMemoryCache(disk: KitsuDiskCache(cache: null), clock: () => now));
      await tester.runAsync(() => service.characterPage('38507'));
      await tester.pumpWidget(app(KitsuCharacterScreen(characterId: '38507', service: service)));
      await tester.pump();
      await tester.pump();
      expect(find.text('Eren Yeager'), findsWidgets);
      expect(find.text('Eren Jäger'), findsOneWidget);
      expect(find.text('Eren Jaeger'), findsOneWidget);
      await tester.tap(find.text('Details'));
      await tester.pump();
      expect(find.textContaining('Voice actors'), findsOneWidget);
      expect(find.text('Yuki Kaji'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
      expect(find.text('Attack on Titan'), findsOneWidget);
      expect(find.text('Shingeki no Kyojin'), findsNothing);
      await tester.tap(find.text('Manga'));
      await tester.pump();
      expect(find.text('Shingeki no Kyojin'), findsOneWidget);
      expect(fake.requests, hasLength(1));
      // Signed out: no heart.
      expect(find.byIcon(Icons.favorite_border), findsNothing);
    });

    testWidgets('person: born with age, grouped voice roles, the credits', (tester) async {
      final fake = _FakeKitsu();
      final service = fake.service(cache: KitsuMemoryCache(disk: KitsuDiskCache(cache: null), clock: () => now));
      await tester.runAsync(() => service.personPage('6097'));
      await tester.pumpWidget(app(
        KitsuPersonScreen(personId: '6097', service: service, now: () => DateTime(2027, 1, 1)),
        signedIn: false,
      ));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('41 years old'), findsOneWidget);
      expect(find.text('梶裕貴'), findsWidgets);
      await tester.tap(find.text('Details'));
      await tester.pump();
      expect(find.text('Attack on Titan'), findsOneWidget);
      expect(find.text('Eren Yeager, Titan Eren'), findsOneWidget);
      await tester.tap(find.text('Production credits').first);
      await tester.pump();
      expect(find.text('Bananya'), findsOneWidget);
    });

    testWidgets('company: name, roles, titles by year, role chips', (tester) async {
      final fake = _FakeKitsu();
      final service = fake.service(cache: KitsuMemoryCache(disk: KitsuDiskCache(cache: null), clock: () => now));
      await tester.runAsync(() => service.companyPage('1'));
      await tester.pumpWidget(app(KitsuCompanyScreen(companyId: '1', service: service)));
      await tester.pump();
      await tester.pump();
      expect(find.text('Sunrise'), findsWidgets);
      expect(find.text('2006'), findsOneWidget);
      expect(find.text('Cowboy Bebop'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilterChip, 'Studio'));
      await tester.pump();
      expect(find.text('Code Geass'), findsNothing);
      expect(find.text('Cowboy Bebop'), findsOneWidget);
    });
  });

  // Writes the documents the service sends, to check them against Kitsu by hand:
  // KITSU_PEOPLE_DUMP=/path flutter test test/units/kitsu-rework-people
  test('dump documents', () async {
    final out = Platform.environment['KITSU_PEOPLE_DUMP'];
    if (out == null) return;
    final fake = _FakeKitsu();
    final service = fake.service(cache: memory(), signedIn: true);
    await service.characterPage('38507');
    await service.personPage('6097');
    File(out).writeAsStringSync(jsonEncode([for (final r in fake.graphql) jsonDecode(r.body)]));
  });
}
