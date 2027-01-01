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
import 'package:mywatchlist/pages/Kitsu/kitsu_media_page.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_section_prefs.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_character_screen.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cast_jsonapi.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media_detail.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_people_service.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/no_network.dart';
import '../kitsu-rework-title/fakes.dart';

/// Real JSON:API answers of kitsu.app (2027-01-01, Dart user agent, anonymous), trimmed:
/// `/anime/1/characters?include=character,voices.person&sort=role` (the first 6 of 20) and
/// `/characters/2?include=mediaCharacters.media,mediaCharacters.voices.person` (Spike Spiegel).
/// The same day Kitsu's GraphQL answered `voices.nodes: []` for both.
Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('test/units/kitsu-fix-voices/fixtures/$name.json').readAsStringSync()) as Map<String, dynamic>;

Map<String, dynamic> _bebopCast() => withoutPictures(_fixture('bebop_characters')) as Map<String, dynamic>;
Map<String, dynamic> _spike() => withoutPictures(_fixture('spike_spiegel')) as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    forbidNetwork();
    sqfliteFfiInit();
    await initializeDateFormatting();
    await S.load(const Locale('en'));
  });

  group('parsing the real answers', () {
    test("a title's characters: main first, every voice with its language, Japanese first", () {
      final json = kitsuCastFromJsonApi(_fixture('bebop_characters'), offset: 0);
      final cast = KitsuConnection.parse(json, KitsuCharacterRole.parse);
      expect(cast.nodes, hasLength(6));
      expect(cast.nodes.take(4).map((c) => c.role), everyElement('MAIN'));
      expect(cast.nodes[4].role, 'BACKGROUND', reason: "JSON:API's supporting is GraphQL's BACKGROUND");
      final spike = cast.nodes.first;
      expect(spike.name, 'Spike Spiegel');
      expect(spike.characterId, '2');
      expect(spike.characterSlug, 'spike-spiegel');
      // The original: Kitsu's resized copies of character pictures are broken.
      expect(spike.image?.url, 'https://media.kitsu.app/characters/images/2/original.jpg');
      expect(spike.voice!.name, 'Kouichi Yamadera');
      expect(spike.voice!.id, '47');
      expect(spike.voice!.image?.url, isNotNull);
      expect(spike.voices.length, greaterThan(3));
      expect(spike.voices.first.locale, 'ja_jp');
      expect(spike.voices.map((v) => v.locale), containsAll(['ja_jp', 'en', 'fr', 'de']));
      final firstOther = spike.voices.indexWhere((v) => !v.isJapanese);
      expect(spike.voices.skip(firstOther).every((v) => !v.isJapanese), isTrue);
      expect(cast.totalCount, 125);
      expect(cast.hasNextPage, isTrue);
      expect(kitsuOffsetOf(cast.endCursor), 6);
    });

    test("a character's appearances, each with its voices, and its names", () {
      final page = KitsuCharacterPage.parse(kitsuCharacterFromJsonApi(_fixture('spike_spiegel')))!;
      expect(page.detail.name, 'Spike Spiegel');
      expect(page.detail.slug, 'spike-spiegel');
      expect(page.detail.names.original, 'スパイク・スピーゲル');
      expect(page.detail.names.localized, isEmpty, reason: 'en is the display name, ja_jp the original');
      expect(page.detail.description, startsWith('Height'));
      expect(page.detail.imageUrl, isNotNull);
      final items = page.appearances.items;
      expect(items, hasLength(5));
      expect(page.appearances.hasNext, isFalse, reason: 'JSON:API includes every appearance');
      final bebop = items.firstWhere((a) => a.media.id == '1' && a.media.isAnime);
      expect(bebop.media.title, 'Cowboy Bebop');
      expect(bebop.media.posterUrl, isNotNull);
      expect(bebop.media.score, isNotNull);
      expect(bebop.role, 'MAIN');
      expect(bebop.voices.first.name, 'Kouichi Yamadera');
      expect(bebop.voices.first.locale, 'ja_jp');
      expect(bebop.voices.map((v) => v.locale).toSet().length, greaterThan(3));
      expect(items.where((a) => !a.media.isAnime).every((a) => a.voices.isEmpty), isTrue);
    });

    test('offsets and cursors are the same as GraphQL\'s', () {
      expect(kitsuOffsetOf(null), 0);
      expect(kitsuOffsetOf(KitsuPageArgs.afterOffset(20).after), 20);
      expect(kitsuOffsetOf(KitsuPageArgs.afterOffset(140).after), 140);
      expect(kitsuOffsetOf('not base64!'), 0);
    });
  });

  test('no GraphQL document asks the voices of a character any more', () {
    // GraphQL's voices of a character are always empty; a person's voices (person → voices →
    // mediaCharacter) are filled and stay.
    final voices = RegExp(r'(?<![A-Za-z0-9_])voices\s*\(');
    final offenders = <String>[];
    for (final dir in ['lib/services/api/Kitsu', 'lib/screens/Kitsu', 'lib/widgets/Kitsu', 'lib/pages/Kitsu']) {
      for (final f in Directory(dir).listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i].trim();
          if (line.startsWith('//')) continue;
          if (voices.hasMatch(line) && !line.contains('mediaCharacter')) offenders.add('${f.path}:${i + 1}');
        }
      }
    }
    expect(offenders, isEmpty);
    for (final kind in KitsuMediaKind.values) {
      for (final bySlug in [true, false]) {
        expect(KitsuGraphql.mediaDetailDocument(kind, bySlug: bySlug, mine: true), isNot(contains('voices')));
      }
    }
    expect(KitsuPeopleService.personFields, contains('voices('));
  });

  group('requests', () {
    late AppDatabase db;
    late DateTime now;
    late KitsuDiskCache disk;

    setUp(() async {
      db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      now = DateTime(2027, 1, 1, 12);
      disk = KitsuDiskCache(cache: QueryCache(database: db, clock: () => now), clock: () => now);
    });

    tearDown(() async {
      await KitsuDiskCache.flush();
      await db.close();
    });

    FakeKitsu site() => FakeKitsu(rest: {'/anime/1/characters': (_) => _fixture('bebop_characters')});

    KitsuMediaDetailService restart(FakeKitsu fake) =>
        KitsuMediaDetailService(graphql: fake.gql, cache: KitsuMemoryCache(disk: disk, clock: () => now));

    test('cast: one JSON:API request per page of 20; reopen 0, restart 0, force 1', () async {
      final fake = site();
      final service = restart(fake);
      final first = await service.characters(KitsuMediaKind.anime, '1', const KitsuPageArgs());
      expect(fake.count, 1);
      expect(fake.graphqlCount, 0);
      final q = fake.requests.single.url.queryParameters;
      expect(fake.requests.single.url.path, '/api/edge/anime/1/characters');
      expect(q['include'], 'character,voices.person');
      expect(q['sort'], 'role');
      expect(q['page[limit]'], '20');
      expect(q['page[offset]'], '0');
      expect(q['fields[characters]'], 'canonicalName,slug,image');
      expect(q['fields[characterVoices]'], 'locale,person');
      expect(q['fields[people]'], 'name,image');
      expect(first.nodes.first.voice!.name, 'Kouichi Yamadera');
      expect(service.peekCast(KitsuMediaKind.anime, '1'), isNotNull);
      // The full cast starts from the same page: nothing sent.
      await service.characters(KitsuMediaKind.anime, '1', const KitsuPageArgs(first: 5));
      expect(fake.count, 1);
      await KitsuDiskCache.flush();
      final later = restart(fake);
      final kept = await later.characters(KitsuMediaKind.anime, '1', const KitsuPageArgs());
      expect(kept.nodes.first.voices.first.name, 'Kouichi Yamadera');
      expect(fake.count, 1);
      // The next page, by its cursor.
      await later.characters(KitsuMediaKind.anime, '1', first.nextPage()!);
      expect(fake.count, 2);
      expect(fake.requests.last.url.queryParameters['page[offset]'], '6');
      await later.characters(KitsuMediaKind.anime, '1', const KitsuPageArgs(), force: true);
      expect(fake.count, 3);
    });

    test('character: one JSON:API request with every voice; reopen 0, restart 0', () async {
      final requests = <http.Request>[];
      final client = MockClient((r) async {
        requests.add(r);
        if (r.url.path.endsWith('/characters/2')) {
          return http.Response.bytes(utf8.encode(jsonEncode(_fixture('spike_spiegel'))), 200);
        }
        return http.Response('{}', 404);
      });
      KitsuPeopleService service() => KitsuPeopleService(
            graphql: KitsuGraphql(client: client, auth: (send, {idempotent}) => send(client, 'tok')),
            http: KitsuHttp(publicClient: client),
            cache: KitsuMemoryCache(disk: disk, clock: () => now),
            signedIn: () => false,
          );
      final page = await service().characterPage('2');
      expect(requests, hasLength(1));
      expect(requests.single.method, 'GET');
      expect(requests.single.url.queryParameters['include'], 'mediaCharacters.media,mediaCharacters.voices.person');
      expect(page.appearances.items.first.voices, isNotEmpty);
      await KitsuDiskCache.flush();
      await service().characterPage('2');
      expect(requests, hasLength(1));
    });
  });

  group('screens', () {
    setUp(() => KitsuSectionPrefs.instance.debugReset());

    testWidgets('title page: scrolling to Characters sends one request and shows the Japanese voice',
        (tester) async {
      final fake = FakeKitsu(
        graphql: {'findAnimeBySlug': (_) => animeAnswer()},
        rest: {'/anime/46474/characters': (_) => _bebopCast(), '/anime/46474': (_) => ratingsDocument()},
      );
      final service = fake.service();
      KitsuMediaPage page() => KitsuMediaPage(
            kind: KitsuMediaKind.anime,
            slug: 'sousou-no-frieren',
            title: 'Frieren',
            service: service,
            signedIn: false,
            statuses: ListStatusCache(),
          );
      await pumpPage(tester, page());
      expect(fake.count, 1, reason: 'the title: one GraphQL request');
      await tester.scrollUntilVisible(find.text('Spike Spiegel'), 300,
          scrollable: find.byType(Scrollable).first, maxScrolls: 60);
      await tester.pumpAndSettle();
      expect(find.text('Kouichi Yamadera'), findsOneWidget);
      expect(find.text('Japanese'), findsWidgets);
      final castRequests = fake.requests.where((r) => r.url.path.endsWith('/anime/46474/characters'));
      expect(castRequests, hasLength(1));
      expect(fake.graphqlCount, 1);
      final opened = fake.count;

      // Reopening: the section opens filled, nothing sent.
      await tester.pumpWidget(const SizedBox());
      await pumpPage(tester, page());
      await tester.scrollUntilVisible(find.text('Spike Spiegel'), 300,
          scrollable: find.byType(Scrollable).first, maxScrolls: 60);
      await tester.pumpAndSettle();
      expect(find.text('Kouichi Yamadera'), findsOneWidget);
      expect(fake.count, opened);
    });

    testWidgets('character page: the voice actors in every language, from the one request', (tester) async {
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final requests = <http.Request>[];
      final client = MockClient((r) async {
        requests.add(r);
        if (r.url.path.endsWith('/characters/2')) {
          return http.Response.bytes(utf8.encode(jsonEncode(_spike())), 200);
        }
        return http.Response('{}', 404);
      });
      final service = KitsuPeopleService(
        graphql: KitsuGraphql(client: client),
        http: KitsuHttp(publicClient: client),
        cache: KitsuMemoryCache(disk: KitsuDiskCache(cache: null)),
        signedIn: () => false,
      );
      await tester.runAsync(() => service.characterPage('2'));
      await tester.pumpWidget(KitsuCardScope(
        environment: KitsuCardEnvironment(signedIn: () => false, cache: ListStatusCache()),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.delegate.supportedLocales,
          locale: const Locale('en'),
          home: KitsuCharacterScreen(characterId: '2', service: service),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('スパイク・スピーゲル'), findsWidgets);
      await tester.tap(find.text('Details'));
      await tester.pump();
      expect(find.textContaining('Voice actors'), findsOneWidget);
      expect(find.text('Kouichi Yamadera'), findsWidgets);
      expect(find.text('English'), findsWidgets);
      expect(find.text('Cowboy Bebop'), findsWidgets);
      expect(requests, hasLength(1));
    });
  });
}
