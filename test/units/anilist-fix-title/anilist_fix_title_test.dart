import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_screen.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_section_prefs.dart';
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_community_sections.dart';
import 'package:mywatchlist/screens/Anilist/person/anilist_full_cast_screen.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_follow_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_profile_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_relations_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/services/api/Anilist/meta/anilist_art_client.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_logic.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import '../anilist-rework-relations/fakes.dart';
import 'frieren_fixture.dart';

// Every AniList answer here is a fake of the real shape; the tests count the requests the
// screens and services send.

http.Response _ok(Object data) => http.Response(jsonEncode({'data': data}), 200,
    headers: const {'content-type': 'application/json; charset=utf-8'});

Map<String, dynamic> _person(int id, String name) =>
    {'id': id, 'name': {'userPreferred': name}, 'image': {'medium': null}, 'favourites': id};

Map<String, dynamic> _ref(int id, String title, {String type = 'ANIME'}) => {
      'id': id,
      'type': type,
      'format': type == 'MANGA' ? 'MANGA' : 'TV',
      'status': 'FINISHED',
      'seasonYear': 2020,
      'title': {'userPreferred': title, 'romaji': title, 'english': null, 'native': null},
      'coverImage': {'large': null},
      'weightedScore': 80,
      'mediaListEntry': null,
      'episodes': 12,
      'chapters': null,
      'duration': 24,
      'isAdult': false,
      'startDate': {'year': 2020, 'month': 1, 'day': 1},
    };

/// A title page answer: 12 characters (more on AniList), 2 staff, relations, recommendations.
Map<String, dynamic> _media({String type = 'ANIME'}) => {
      'id': 1,
      'idMal': null,
      'type': type,
      'format': type == 'MANGA' ? 'MANGA' : 'TV',
      'status': 'FINISHED',
      'siteUrl': 'https://anilist.co/anime/1',
      'isAdult': false,
      'isFavourite': false,
      'title': {'romaji': 'Show', 'english': null, 'native': null, 'userPreferred': 'Show'},
      'startDate': {'year': 2020, 'month': 1, 'day': 10},
      'episodes': type == 'MANGA' ? null : 12,
      'chapters': type == 'MANGA' ? 40 : null,
      'duration': 24,
      'genres': ['Drama'],
      'popularity': 10,
      'favourites': 1,
      'coverImage': {'extraLarge': null, 'large': null, 'color': null},
      'nextAiringEpisode': null,
      'airingSchedule': {'nodes': []},
      'aired': {'pageInfo': {'hasNextPage': false}, 'nodes': []},
      'streamingEpisodes': [],
      'characters': {
        'pageInfo': {'hasNextPage': true},
        'edges': [
          for (var i = 1; i <= 12; i++)
            {'role': 'MAIN', 'node': _person(i, 'Character $i'), 'voiceActors': [
              {..._person(100 + i, 'Actor $i'), 'languageV2': 'Japanese'},
            ]},
        ],
      },
      'staff': {
        'pageInfo': {'hasNextPage': false},
        'edges': [
          {'role': 'Director', 'node': _person(201, 'Director Person')},
          {'role': 'Script', 'node': _person(201, 'Director Person')},
        ],
      },
      'relations': {
        'edges': [
          {'relationType': 'SEQUEL', 'node': _ref(2, 'Show 2')},
          {'relationType': 'SOURCE', 'node': _ref(3, 'Show manga', type: 'MANGA')},
        ],
      },
      'recommendations': {'pageInfo': {'hasNextPage': false}, 'nodes': []},
      'reviews': {'nodes': []},
      'trends': {'nodes': []},
      'mediaListEntry': null,
    };

class _Fake {
  final List<String> reads = [];
  final List<Map<String, dynamic>> vars = [];
  String type = 'ANIME';

  int count(String part) => reads.where((q) => q.contains(part)).length;

  late final AnilistGraphql client = AnilistGraphql(sender: (body, {required auth}) async {
    final d = jsonDecode(body) as Map<String, dynamic>;
    final q = d['query'] as String;
    reads.add(q);
    vars.add((d['variables'] as Map?)?.cast<String, dynamic>() ?? const {});
    if (q.contains('media: Media(')) {
      return _ok({'media': _media(type: type), 'threads': {'pageInfo': {'hasNextPage': false}, 'threads': []}});
    }
    if (q.contains('activities(')) {
      return _ok({
        'Page': {
          'pageInfo': {'hasNextPage': false},
          'activities': [
            {
              '__typename': 'ListActivity',
              'id': 55,
              'likeCount': 3,
              'replyCount': 1,
              'isLiked': false,
              'isSubscribed': false,
              'isPinned': false,
              'createdAt': DateTime(2026, 10, 28, 15).millisecondsSinceEpoch ~/ 1000,
              'status': 'watched episode',
              'progress': '3 - 4',
              'user': {'id': 9, 'name': 'Friend', 'avatar': {'medium': null}},
              'media': {'id': 1, 'type': 'ANIME', 'title': {'userPreferred': 'Show'}, 'coverImage': {'large': null}},
            },
          ],
        },
      });
    }
    if (q.contains('characters(page')) {
      final v = vars.last;
      return _ok({
        'Media': {
          'characters': {
            'pageInfo': {'hasNextPage': false},
            'edges': [
              for (var i = 0; i < 3; i++)
                {'role': 'SUPPORTING', 'node': _person(500 + i, 'Later ${v['page']}-$i'), 'voiceActors': []},
            ],
          },
        },
      });
    }
    if (q.contains('airingSchedules(mediaId')) {
      final pages = RegExp(r'p(\d+): Page\(page: (\d+)').allMatches(q).map((m) => int.parse(m.group(2)!)).toList();
      return _ok({
        for (final p in pages)
          'p$p': {
            'pageInfo': {'hasNextPage': p < 7},
            'airingSchedules': [
              for (var e = (p - 1) * 50 + 1; e <= p * 50 && e <= 330; e++) {'episode': e, 'airingAt': 1600000000 + e * 604800},
            ],
          },
      });
    }
    throw StateError('Unexpected read: $q');
  });

  AnilistMediaDetailService service({bool signedIn = false}) =>
      AnilistMediaDetailService(client: client, signedIn: signedIn, userScope: () => 'anon', adultScope: () => false, titleLang: () => 'romaji');
}

AnilistArtClient _art(List<Uri> asked) => AnilistArtClient(
      language: () => 'en',
      fetch: (uri) async {
        asked.add(uri);
        return http.Response(jsonEncode({'logos': []}), 200);
      },
    );

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale('en'),
      home: home,
    );

void main() {
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting('en');
    await S.load(const Locale('en'));
  });

  group('episode dates', () {
    test('Frieren (real shape): every episode has its date, the premiere ones included', () {
      final d = AnilistMediaDetail.fromJson(jsonDecode(frierenSchedule) as Map<String, dynamic>);
      final eps = anilistEpisodes(d);
      expect(eps, hasLength(28));
      expect(eps.every((e) => e.airingAt != null), isTrue);
      for (final e in eps.take(4)) {
        final at = e.airingAt!;
        expect((at.year, at.month, at.day), (2023, 9, 29), reason: 'episode ${e.number}');
      }
      expect(eps[4].airingAt, DateTime.fromMillisecondsSinceEpoch(1696600800 * 1000, isUtc: true));
      expect(eps.first.title, "The Journey's End");
    });

    test('without a schedule, only episode 1 takes the start date', () {
      final json = jsonDecode(frierenSchedule) as Map<String, dynamic>;
      json['aired'] = {'nodes': []};
      final eps = anilistEpisodes(AnilistMediaDetail.fromJson(json));
      expect(eps.first.airingAt, isNotNull);
      expect(eps[1].airingAt, isNull);
    });

    test('a schedule that starts weeks after the start dates episode 1 only', () {
      final json = jsonDecode(frierenSchedule) as Map<String, dynamic>;
      json['startDate'] = {'year': 2023, 'month': 8, 'day': 1};
      final eps = anilistEpisodes(AnilistMediaDetail.fromJson(json));
      expect(eps.first.airingAt, isNotNull);
      expect(eps[1].airingAt, isNull);
      expect(eps[4].airingAt, isNotNull);
    });

    test('a long schedule is read in pages of 50, five per request, and kept', () async {
      final fake = _Fake();
      final service = fake.service();
      final aired = await service.airedSchedule(1);
      expect(aired, hasLength(330));
      expect(fake.count('airingSchedules(mediaId'), 2); // pages 1-5, then 6-7
      await service.airedSchedule(1);
      expect(fake.count('airingSchedules(mediaId'), 2);
    });
  });

  group('title page service', () {
    test('concurrent asks share one request; a reopen within 30 minutes sends nothing', () async {
      var now = DateTime(2026, 10, 29, 12);
      final fake = _Fake();
      final service = AnilistMediaDetailService(
          client: fake.client, signedIn: false, userScope: () => 'anon', adultScope: () => false,
          titleLang: () => 'romaji', clock: () => now);
      await Future.wait([service.detail(1), service.detail(1)]);
      expect(fake.reads, hasLength(1));
      now = now.add(const Duration(minutes: 29));
      expect(service.peekFresh(1), isNotNull);
      await service.detail(1);
      expect(fake.reads, hasLength(1));
      now = now.add(const Duration(minutes: 2));
      expect(service.peekFresh(1), isNull);
      expect(service.peek(1), isNotNull, reason: 'a stale page still shows while it reloads');
      await service.detail(1);
      expect(fake.reads, hasLength(2));
    });

    test('the open read asks the first pages with their next-page flags and the walk fields', () async {
      final fake = _Fake();
      final d = (await fake.service().detail(1))!;
      final q = fake.reads.single;
      expect(q, contains('characters(perPage: 12'));
      expect(q, contains('staff(perPage: 12'));
      expect(q, contains('recommendations(perPage: 15'));
      expect(d.moreCharacters, isTrue);
      expect(d.moreStaff, isFalse);
      expect(d.characters.first.character.favourites, 1);
      expect(d.walkRoot?['relations'], isA<Map>());
    });

    test('pages go on where the first page ended', () {
      expect(AnilistMediaDetailService.alignedPage(12), (page: 2, perPage: 12));
      expect(AnilistMediaDetailService.alignedPage(24), (page: 2, perPage: 24));
      expect(AnilistMediaDetailService.alignedPage(48), (page: 2, perPage: 48));
      expect(AnilistMediaDetailService.alignedPage(96), (page: 3, perPage: 48));
      expect(AnilistMediaDetailService.alignedPage(15), (page: 2, perPage: 15));
      expect(AnilistMediaDetailService.alignedPage(0), (page: 1, perPage: 25));
    });
  });

  group('title page screen', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      AnilistSectionPrefs.instance.debugReset();
    });

    final arts = <List<Uri>, AnilistArtClient>{};

    Future<void> open(WidgetTester tester, _Fake fake, AnilistMediaDetailService service, List<Uri> art) async {
      tester.view.physicalSize = const Size(800, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(AnilistDetailScreen(
        key: UniqueKey(),
        id: 1,
        service: service,
        social: AnilistSocialService(client: fake.client, signedIn: false),
        art: arts.putIfAbsent(art, () => _art(art)),
        clock: () => DateTime(2026, 10, 29),
      )));
      await tester.pumpAndSettle();
    }

    Future<void> scrollToEnd(WidgetTester tester) async {
      for (var i = 0; i < 40; i++) {
        await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -1200));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    testWidgets('cold open: 1 request, +1 for the recent activity; reopen: 0', (tester) async {
      final fake = _Fake();
      final service = fake.service();
      final art = <Uri>[];
      await open(tester, fake, service, art);
      // One read for the whole first screen (the recent activity waits for its section: on
      // this short test page it is already near the screen).
      expect(fake.count('media: Media('), 1);
      expect(fake.reads.length - fake.count('activities('), 1);
      expect(art, hasLength(1));

      await scrollToEnd(tester);
      expect(fake.count('activities('), 1);
      expect(fake.reads, hasLength(2));

      // Recent activity in the Following rows' look: no title, no reply row.
      expect(find.byType(AnilistActivityRow), findsOneWidget);
      expect(find.text('Friend'), findsOneWidget);
      expect(find.textContaining('Watched episodes 3–4', findRichText: true), findsOneWidget);
      expect(find.textContaining(' of', findRichText: true), findsNothing);

      // Leave and open the same title again: nothing is asked.
      await tester.pumpWidget(const SizedBox());
      await open(tester, fake, service, art);
      await scrollToEnd(tester);
      expect(fake.reads, hasLength(2));
      expect(art, hasLength(1));
    });

    testWidgets('Related: MAL\'s "Watch order" link and "View All", no icon buttons', (tester) async {
      final fake = _Fake();
      await open(tester, fake, fake.service(), []);
      final link = find.byKey(const ValueKey('anilist-related-order'));
      await tester.scrollUntilVisible(link, 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.descendant(of: link, matching: find.text('Watch order')), findsOneWidget);
      expect(find.byIcon(Icons.account_tree_outlined), findsNothing);
      expect(find.byIcon(Icons.format_list_numbered_rounded), findsNothing);
      final seeAll = find.byKey(const ValueKey('anilist-see-all'));
      await tester.scrollUntilVisible(seeAll, 300,
          scrollable: find.ancestor(of: find.byKey(const ValueKey('anilist-card-anime-2-0')), matching: find.byType(Scrollable)).first);
      await tester.tap(seeAll);
      await tester.pumpAndSettle();
      expect(find.text('Related anime'), findsOneWidget);
      expect(find.text('All (2)'), findsOneWidget);
      expect(find.text('Sequel (1)'), findsOneWidget);
      expect(find.text('Source (1)'), findsOneWidget);
      expect(fake.reads, hasLength(1));
    });

    testWidgets('a manga says "Reading order"', (tester) async {
      final fake = _Fake()..type = 'MANGA';
      await open(tester, fake, fake.service(), []);
      final link = find.byKey(const ValueKey('anilist-related-order'));
      await tester.scrollUntilVisible(link, 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.descendant(of: link, matching: find.text('Reading order')), findsOneWidget);
    });

    testWidgets('"View all" characters of a manga reuses the first page and goes on from row 13', (tester) async {
      // An anime's title page rows carry only the Japanese voice actor: its full cast reads
      // again with every language (test/units/anilist-fix-voices). A manga has none.
      final fake = _Fake()..type = 'MANGA';
      await open(tester, fake, fake.service(), []);
      final viewAll = find.byKey(const ValueKey('anilist-view-all-characters'));
      await tester.scrollUntilVisible(viewAll, 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(viewAll);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(AnilistFullCastScreen), findsOneWidget);
      expect(find.text('Character 1'), findsOneWidget);
      List<Map<String, dynamic>> pages() =>
          [for (var i = 0; i < fake.reads.length; i++) if (fake.reads[i].contains('characters(page')) fake.vars[i]];
      expect(pages(), isEmpty, reason: 'the first 12 rows come from the title page');
      // Near the end of the list, the next page starts at row 13.
      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -600));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(pages(), hasLength(1));
      expect((pages().single['page'], pages().single['perPage']), (2, 12));
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -600));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Later 2-0'), findsOneWidget);
    });
  });

  group('full cast', () {
    testWidgets('a manga has no voice-actor language picker', (tester) async {
      final fake = _Fake();
      await tester.pumpWidget(_app(AnilistFullCastScreen(
        mediaId: 1,
        isAnime: false,
        service: fake.service(),
        firstCast: AnilistPeoplePage([
          AnilistCastEdge(character: const AnilistMediaPerson(id: 1, name: 'Heroine'), role: 'MAIN'),
        ], hasNext: false),
      )));
      await tester.pumpAndSettle();
      expect(find.text('Heroine'), findsOneWidget);
      expect(find.byIcon(Icons.record_voice_over_outlined), findsNothing);
      expect(fake.reads, isEmpty);
    });
  });

  group('activity row', () {
    AnilistActivity list(String status, String progress) =>
        AnilistActivity(id: 1, kind: AnilistActivityKind.list, status: status, progress: progress);

    test('says what was done without the title, with the status colour', () {
      expect(AnilistActivityRow.action(list('read chapter', '32 - 37')), ('Read chapters 32–37', 'CURRENT'));
      expect(AnilistActivityRow.action(list('watched episode', '5')), ('Watched episode 5', 'CURRENT'));
      expect(AnilistActivityRow.action(list('completed', '')), ('Completed', 'COMPLETED'));
      expect(AnilistActivityRow.action(const AnilistActivity(id: 2, kind: AnilistActivityKind.text)), isNull);
    });
  });

  group('watch order', () {
    Map<String, dynamic> rootOf(int id) => {
          ...franchise[id]!,
          'relations': {
            'edges': [
              for (final (type, to) in relations[id]!) {'relationType': type, 'node': franchise[to]},
            ],
          },
        };

    test('opened from the title page it skips the title read; again: 0 requests', () async {
      final cold = FakeAnilist();
      await relationsService(cold).load(1);

      final anilist = FakeAnilist();
      final service = AnilistRelationsService(
        client: AnilistGraphql(sender: anilist.send),
        store: MemoryRelationsStore(),
        titleLang: () => 'en',
        adult: () => false,
        rootOf: (id) => id == 1 ? rootOf(1) : null,
      );
      final graph = await service.load(1);
      expect(graph!.nodes.keys, containsAll([1, 2, 3, 10, 11, 100]));
      expect(anilist.requests.length, lessThanOrEqualTo(cold.requests.length));
      expect(anilist.askedIds, isNot(contains(1)));
      final before = anilist.requests.length;
      await service.load(1);
      expect(anilist.requests.length, before);
      expect(service.peek(1), same(graph));
    });
  });

  group('profile', () {
    test('open: profile, counts and stats once each; again: 0 requests', () async {
      final reads = <String>[];
      final client = AnilistGraphql(sender: (body, {required auth}) async {
        final q = (jsonDecode(body) as Map)['query'] as String;
        reads.add(q);
        if (q.contains('followers: Page')) {
          return _ok({
            'followers': {'pageInfo': {'total': 3}, 'followers': []},
            'following': {'pageInfo': {'total': 4}, 'following': []},
          });
        }
        if (q.contains('followers(userId')) {
          return _ok({'Page': {'pageInfo': {'hasNextPage': false, 'total': 3}, 'followers': []}});
        }
        if (q.contains('User(name')) {
          return _ok({
            'User': {'id': 7, 'name': 'Other', 'statistics': {'anime': {}, 'manga': {}}, 'favourites': {}},
          });
        }
        throw StateError('Unexpected read: $q');
      });
      final profiles = AnilistProfileService(client: client, signedIn: false);
      final follow = AnilistFollowService(client: client, signedIn: false);

      Future<void> visit() async {
        final p = await profiles.load(username: 'Other');
        await follow.counts(p.data.id);
        await follow.users(p.data.id, AnilistSocialList.followers);
      }

      await visit();
      final cold = reads.length;
      expect(cold, 3);
      await visit();
      expect(reads, hasLength(cold));
      await Future.wait([profiles.load(username: 'x', force: true), profiles.load(username: 'x')]);
      expect(reads, hasLength(cold + 1), reason: 'concurrent asks share one request');
    });
  });

  group('calendar', () {
    test('a month: its weeks in batched pages; again: 0 requests and kept weeks show at once', () async {
      final reads = <String>[];
      final client = AnilistGraphql(sender: (body, {required auth}) async {
        final q = (jsonDecode(body) as Map)['query'] as String;
        reads.add(q);
        final aliases = RegExp(r'(w\d+p\d+): Page').allMatches(q).map((m) => m.group(1)!);
        return _ok({
          for (final a in aliases) a: {'pageInfo': {'hasNextPage': false}, 'airingSchedules': []},
        });
      });
      final source = AnilistCalendarSource(
        client: client,
        discover: AnilistDiscoverService(client: client, signedIn: () => false, appAdult: () => false),
        titleLang: () => 'ro',
      );
      final grid = anilistMonthGrid(DateTime(2026, 11), DateTime.monday % 7);
      final weeks = [for (var i = 0; i < grid.length; i += 7) grid[i]];
      expect(source.peekWeeks(weeks, mine: false, zone: TimezonePref.utc), isNull);
      await source.weeks(weeks, mine: false, zone: TimezonePref.utc);
      final cold = reads.length;
      expect(cold, (weeks.length / 3).ceil()); // one page per week, 3 pages per request
      expect(source.requests, cold);
      await source.weeks(weeks, mine: false, zone: TimezonePref.utc);
      expect(reads, hasLength(cold));
      expect(source.peekWeeks(weeks, mine: false, zone: TimezonePref.utc), isNotNull);
    });
  });

}
