import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_forum_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_calendar_source.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_my_library.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Kitsu/calendar/kitsu_calendar_logic.dart';
import 'package:mywatchlist/widgets/Kitsu/calendar/kitsu_calendar_page.dart';
import 'package:mywatchlist/widgets/Kitsu/calendar/kitsu_calendar_views.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_post_tile.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import '../kitsu-rework-foundation/fakes.dart';

// Shapes follow Kitsu's JSON:API and GraphQL answers; nothing here reaches Kitsu and nothing
// writes to an account (every write goes to the fake below).

final DateTime _now = DateTime.utc(2027, 1, 6, 12);

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

class _Fake {
  _Fake(this.route);

  final Object? Function(http.Request r) route;
  final List<http.Request> requests = [];
  late final MockClient client = MockClient((r) async {
    requests.add(r);
    final body = route(r);
    return body == null ? http.Response('{}', 404) : _json(body);
  });

  late final KitsuHttp rest = KitsuHttp(publicClient: client, auth: (send, {idempotent}) async => send(client, 'tok'));
  late final KitsuGraphql gql =
      KitsuGraphql(client: client, rest: rest, auth: (send, {idempotent}) async => send(client, 'tok'));

  int count(String path) => requests.where((r) => r.url.path.endsWith(path)).length;
}

// -- calendar ---------------------------------------------------------------------------------

Map<String, dynamic> _anime(String id, String title, {String status = 'current', int? episodes, String? next}) => {
      'id': id,
      'type': 'anime',
      'attributes': {
        'canonicalTitle': title,
        'titles': {'en_jp': title},
        'status': status,
        'slug': title.toLowerCase().replaceAll(' ', '-'),
        'episodeCount': episodes,
        'nextRelease': next,
      },
    };

Map<String, dynamic> _library() => {
      'data': [
        for (final (e, a, status, progress) in [
          ('101', '1', 'current', 4),
          ('102', '2', 'current', 0),
          ('103', '3', 'planned', 0),
        ])
          {
            'id': e,
            'type': 'libraryEntries',
            'attributes': {'status': status, 'progress': progress},
            'relationships': {
              'anime': {
                'data': {'type': 'anime', 'id': a}
              }
            },
          },
      ],
      'included': [
        _anime('1', 'Frieren', episodes: 12, next: '2027-01-08T15:00:00.000Z'),
        _anime('2', 'Dated Show'),
        _anime('3', 'No Date Show', status: 'upcoming'),
      ],
    };

/// Frieren: episodes 1-5 aired weekly (5 on Jan 1), 6 announced; Dated Show: episode 3 today.
Map<String, dynamic> _episodes() => {
      'data': {
        't1': {
          'episodes': {
            'nodes': [
              for (var n = 6; n >= 1; n--)
                {'number': n, 'releasedAt': DateTime.utc(2027, 1, 1).add(Duration(days: 7 * (n - 5))).toIso8601String()},
            ],
          },
        },
        't2': {
          'episodes': {
            'nodes': [
              {'number': 3, 'releasedAt': '2027-01-06T00:00:00.000Z'},
            ],
          },
        },
      },
    };

Map<String, dynamic> _allPage() => {
      'data': [
        _anime('1', 'Frieren', episodes: 12, next: '2027-01-08T15:00:00.000Z'),
        _anime('9', 'Popular Show', next: '2027-01-07T10:00:00.000Z'),
      ],
    };

_Fake _calendarFake() => _Fake((r) {
      if (r.url.path.endsWith('/library-entries')) return _library();
      if (r.url.path.endsWith('/anime')) return _allPage();
      if (r.body.contains('findAnimeById')) return _episodes();
      return null;
    });

KitsuCalendarSource _source(_Fake fake, KitsuMemoryCache cache, {bool signedIn = true}) => KitsuCalendarSource(
      http: fake.rest,
      graphql: fake.gql,
      viewer: kitsuTestViewer('42'),
      cache: cache,
      signedIn: () => signedIn,
      titleLang: () => 'ro',
      clock: () => _now,
    );

class _FakeLibrary extends KitsuMyLibrary {
  final List<(String, int?, ListEntryStatus?)> updates = [];

  @override
  Future<KitsuMyEntry> update(
    String entryId, {
    ListEntryStatus? status,
    int? progress,
    int? rating,
    int? reconsumeCount,
    bool? reconsuming,
    bool? private,
    String? notes,
    DateTime? startedAt,
    DateTime? finishedAt,
  }) async {
    updates.add((entryId, progress, status));
    return KitsuMyEntry(id: entryId, status: status ?? ListEntryStatus.current, progress: progress ?? 0);
  }
}

// -- feed -------------------------------------------------------------------------------------

Map<String, dynamic> _feedDoc({String? next = 'abc'}) => {
      'data': [
        {
          'id': 'g1',
          'type': 'activityGroups',
          'relationships': {
            'activities': {
              'data': [
                {'type': 'activities', 'id': 'a1'},
                {'type': 'activities', 'id': 'a2'},
              ]
            }
          },
        },
      ],
      'included': [
        {
          'id': 'a1',
          'type': 'activities',
          'attributes': {'foreignId': 'Post:100', 'verb': 'post', 'time': '2027-01-06T10:00:00Z'},
        },
        {
          'id': 'a2',
          'type': 'activities',
          'attributes': {'foreignId': 'Post:101', 'verb': 'post', 'time': '2027-01-06T09:00:00Z'},
        },
        {
          'id': '100',
          'type': 'posts',
          'attributes': {
            'content': 'Hello Frieren',
            'createdAt': '2027-01-06T10:00:00Z',
            'commentsCount': 2,
            'postLikesCount': 5,
          },
          'relationships': {
            'user': {
              'data': {'type': 'users', 'id': '7'}
            },
            'media': {
              'data': {'type': 'anime', 'id': '46474'}
            },
            'targetGroup': {
              'data': {'type': 'groups', 'id': '9'}
            },
          },
        },
        {
          'id': '101',
          'type': 'posts',
          'attributes': {'content': 'Second post', 'createdAt': '2027-01-06T09:00:00Z', 'postLikesCount': 0},
          'relationships': {
            'user': {
              'data': {'type': 'users', 'id': '42'}
            },
          },
        },
        {
          'id': '7',
          'type': 'users',
          'attributes': {'name': 'Alice', 'slug': 'alice'},
        },
        {
          'id': '42',
          'type': 'users',
          'attributes': {'name': 'me', 'slug': 'me'},
        },
        {
          'id': '46474',
          'type': 'anime',
          'attributes': {'canonicalTitle': 'Sousou no Frieren', 'slug': 'frieren'},
        },
        {
          'id': '9',
          'type': 'groups',
          'attributes': {'name': 'Anime Club'},
        },
      ],
      'links': {if (next != null) 'next': 'https://kitsu.app/api/edge/feeds/global/global?page[cursor]=$next'},
    };

Map<String, dynamic> _likesDoc() => {
      'data': [
        {
          'id': 'L1',
          'type': 'postLikes',
          'relationships': {
            'post': {
              'data': {'type': 'posts', 'id': '100'}
            }
          },
        },
      ],
    };

_Fake _feedFake() => _Fake((r) {
      final path = r.url.path;
      if (r.method == 'POST' && path.endsWith('/post-likes')) {
        return {
          'data': {'id': 'L9', 'type': 'postLikes'}
        };
      }
      if (r.method == 'POST' && path.endsWith('/posts')) {
        return {
          'data': {
            'id': '555',
            'type': 'posts',
            'attributes': {'content': jsonDecode(r.body)['data']['attributes']['content']},
          }
        };
      }
      if (path.endsWith('/post-likes')) return _likesDoc();
      if (path.contains('/feeds/')) return _feedDoc();
      if (path.endsWith('/groups')) return {'data': []};
      return null;
    });

KitsuFeedService _service(_Fake fake, KitsuMemoryCache cache, {bool signedIn = true, DateTime Function()? clock}) =>
    KitsuFeedService(
      http: fake.rest,
      graphql: fake.gql,
      viewer: kitsuTestViewer('42'),
      cache: cache,
      signedIn: () => signedIn,
      clock: clock,
    );

Future<void> _pump(WidgetTester tester, Widget home) async {
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.delegate.supportedLocales,
    home: home,
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  setUpAll(() async {
    forbidNetwork();
    SharedPreferences.setMockInitialValues({});
    await S.load(const Locale('en'));
  });

  group('calendar source', () {
    test('places nextRelease, the announced and aired episodes, and lists titles without a date', () async {
      final fake = _calendarFake();
      final data = await _source(fake, KitsuMemoryCache()).load(mine: true);
      final frieren = data.episodes.where((e) => e.media.title == 'Frieren').toList();
      // Episodes 1-5 on their days (date only), then 6 at nextRelease's time (exact).
      expect(frieren.map((e) => e.episode), [1, 2, 3, 4, 5, 6]);
      final next = frieren.last;
      expect(next.exact, isTrue);
      expect(next.at, DateTime.utc(2027, 1, 8, 15));
      expect(frieren.first.exact, isFalse);
      expect(next.entry?.id, '101');
      expect(next.entry?.progress, 4);
      expect(data.undated.map((u) => u.media.title), ['No Date Show']);
      final byDay = kitsuAiringsByDay(data.episodes, zone: TimezonePref.utc);
      expect(byDay[DateTime(2027, 1, 6)]!.single.first.media.title, 'Dated Show');
    });

    test('My titles costs 2 requests; a reopen costs none; All anime adds its pages only', () async {
      final fake = _calendarFake();
      final cache = KitsuMemoryCache();
      final source = _source(fake, cache);
      await source.load(mine: true);
      expect(fake.requests, hasLength(2));
      expect(fake.count('/library-entries'), 1);
      final lib = fake.requests.first.url.queryParameters;
      expect(lib['filter[status]'], 'current,planned');
      expect(lib['fields[anime]'], contains('nextRelease'));
      expect(lib['page[limit]'], '500');

      expect(source.peek(mine: true), isNotNull);
      await source.load(mine: true);
      // Another page open over the same cache: memory answers.
      await _source(fake, cache).load(mine: true);
      expect(fake.requests, hasLength(2));

      final all = await source.load(mine: false);
      expect(fake.count('/anime'), KitsuCalendarSource.allPages);
      expect(fake.requests, hasLength(2 + KitsuCalendarSource.allPages));
      expect(all.episodes.map((e) => e.media.title), contains('Popular Show'));
      // Frieren is in the library: its entry is kept, not doubled by the catalogue read.
      expect(all.episodes.where((e) => e.media.title == 'Frieren' && e.exact), hasLength(1));

      await source.load(mine: true, force: true);
      expect(fake.requests, hasLength(4 + KitsuCalendarSource.allPages));
    });

    test('signed out, only All anime is read, with no library request', () async {
      final fake = _calendarFake();
      final data = await _source(fake, KitsuMemoryCache(), signedIn: false).load(mine: true);
      expect(fake.count('/library-entries'), 0);
      expect(data.episodes.every((e) => e.entry == null), isTrue);
    });

    test('an episode label says when Kitsu gives no number', () {
      const media = KitsuCalendarTitle(id: 1, title: 'X');
      final g = KitsuAiringGroup([KitsuCalendarEpisode(media: media, at: DateTime.utc(2027))]);
      expect(g.episodeLabel, S.current.Kso_Next_Episode);
    });
  });

  group('calendar page', () {
    setUp(() => KitsuCalendarLayoutStore.instance.reset());

    testWidgets('Upcoming lists the coming episodes and the titles without a date', (tester) async {
      final fake = _calendarFake();
      await _pump(
        tester,
        KitsuCalendarPage(source: _source(fake, KitsuMemoryCache()), now: () => _now, zone: TimezonePref.utc),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Frieren'), findsOneWidget);
      expect(find.text(S.current.Kso_No_Date_Header.toUpperCase()), findsOneWidget);
      expect(find.text(S.current.Kso_No_Date), findsOneWidget);
      // Today's date-only episode reads "Today", not a countdown.
      expect(find.text('Dated Show'), findsOneWidget);
    });

    testWidgets('a long press on an aired episode asks, then saves through the library write', (tester) async {
      final fake = _calendarFake();
      final library = _FakeLibrary();
      await _pump(
        tester,
        KitsuCalendarPage(
          source: _source(fake, KitsuMemoryCache()),
          library: library,
          statusCache: ListStatusCache(),
          now: () => _now,
          zone: TimezonePref.utc,
        ),
      );
      await tester.tap(find.widgetWithText(Tab, S.current.Kit_Calendar));
      await tester.pumpAndSettle();
      final row = find.widgetWithText(KitsuCalendarRow, 'Dated Show');
      expect(row, findsOneWidget);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.longPress(row);
      await tester.pumpAndSettle();
      expect(library.updates, isEmpty, reason: 'nothing is written before the confirmation');
      await tester.tap(find.byIcon(Icons.check_rounded));
      await tester.pumpAndSettle();
      expect(library.updates, [('102', 3, null)]);
      final requests = fake.requests.length;
      await tester.pump(const Duration(milliseconds: 100));
      expect(fake.requests.length, requests, reason: 'the saved entry shows without a read');
    });
  });

  group('feed service', () {
    test('a feed page carries each post title, group and the like of the user', () async {
      final fake = _feedFake();
      final chunk = await _service(fake, KitsuMemoryCache()).feed(KitsuFeedScope.global);
      expect(chunk.page.items.map((i) => i.post?.id), ['100', '101']);
      expect(chunk.extras['100']?.media?.title, 'Sousou no Frieren');
      expect(chunk.extras['100']?.groupName, 'Anime Club');
      expect(chunk.liked, {'100': 'L1'});
      final feedQuery = fake.requests.first.url.queryParameters;
      expect(feedQuery['filter[kind]'], 'posts');
      expect(feedQuery['include'], contains('subject.media'));
      final likes = fake.requests.last.url.queryParameters;
      expect(likes['filter[postId]'], '100,101');
      expect(likes['filter[userId]'], '42');
    });

    test('reopening a feed sends nothing, a pull to refresh reads again', () async {
      final fake = _feedFake();
      final cache = KitsuMemoryCache();
      await _service(fake, cache).feed(KitsuFeedScope.global);
      expect(fake.requests, hasLength(2));
      await _service(fake, cache).feed(KitsuFeedScope.global);
      expect(fake.requests, hasLength(2));
      await _service(fake, cache).feed(KitsuFeedScope.global, force: true);
      expect(fake.requests, hasLength(4));
    });

    test('Following reads the signed-in timeline with the token', () async {
      final fake = _feedFake();
      await _service(fake, KitsuMemoryCache()).feed(KitsuFeedScope.following);
      expect(fake.requests.first.url.path, endsWith('/feeds/timeline/42'));
      expect(fake.requests.first.headers['Authorization'] ?? fake.requests.first.headers['authorization'],
          contains('tok'));
    });

    test('a like is a JSON:API post-like of the user', () async {
      final fake = _feedFake();
      final id = await _service(fake, KitsuMemoryCache()).likePost('100');
      expect(id, 'L9');
      final body = jsonDecode(fake.requests.last.body) as Map;
      expect(body['data']['type'], 'postLikes');
      expect(body['data']['relationships']['post']['data'], {'type': 'posts', 'id': '100'});
      expect(body['data']['relationships']['user']['data'], {'type': 'users', 'id': '42'});
    });

    test('a fourth post within a minute is refused before any request', () async {
      final fake = _feedFake();
      var now = _now;
      final service = _service(fake, KitsuMemoryCache(), clock: () => now);
      for (var i = 0; i < 3; i++) {
        await service.createPost(content: 'post $i', groupId: '9');
      }
      expect(fake.count('/posts'), 3);
      final body = jsonDecode(fake.requests.last.body) as Map;
      expect(body['data']['relationships']['targetGroup']['data'], {'type': 'groups', 'id': '9'});
      await expectLater(service.createPost(content: 'again'), throwsA(isA<KitsuPostLimit>()));
      expect(fake.count('/posts'), 3);
      now = now.add(const Duration(minutes: 1));
      await service.createPost(content: 'later');
      expect(fake.count('/posts'), 4);
    });

    test('likes and comments parse from JSON:API', () {
      expect(KitsuFeedService.parseLikes(_likesDoc(), 'post'), {'100': 'L1'});
      final replies = KitsuFeedService.parseComments({
        'data': [
          {
            'id': 'c1',
            'type': 'comments',
            'attributes': {'content': 'hi', 'likesCount': 3},
            'relationships': {
              'user': {
                'data': {'type': 'users', 'id': '7'}
              }
            },
          },
        ],
        'included': [
          {
            'id': '7',
            'type': 'users',
            'attributes': {'name': 'Alice'},
          },
        ],
      });
      expect(replies.replies.single.author.name, 'Alice');
      expect(replies.replies.single.likes, 3);
      expect(replies.hasMore, isFalse);
    });
  });

  group('forum page', () {
    testWidgets('signed in: Following, Global, News, Groups; a like is written at once', (tester) async {
      final fake = _feedFake();
      final service = _service(fake, KitsuMemoryCache());
      await _pump(tester, KitsuForumPage(feed: KitsuFeed(service: service), showAppBar: false));
      await tester.pump(const Duration(milliseconds: 100));
      for (final t in [S.current.Kf_Following_Button, S.current.Kit_Global, S.current.Kc_Tab_News, S.current.Kc_Tab_Groups]) {
        expect(find.text(t), findsOneWidget);
      }
      expect(fake.requests.first.url.path, endsWith('/feeds/timeline/42'));
      expect(find.byType(KitsuFeedPostTile), findsWidgets);
      expect(find.text('Sousou no Frieren'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      // Post 101 is not liked: its heart likes it.
      final tile = find.widgetWithText(KitsuFeedPostTile, 'Second post');
      await tester.tap(find.descendant(of: tile, matching: find.byIcon(Icons.favorite_border)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(fake.requests.where((r) => r.method == 'POST' && r.url.path.endsWith('/post-likes')), hasLength(1));
      expect(find.descendant(of: tile, matching: find.byIcon(Icons.favorite)), findsOneWidget);
    });

    testWidgets('signed out: no Following tab, no post button', (tester) async {
      final fake = _feedFake();
      await _pump(
        tester,
        KitsuForumPage(feed: KitsuFeed(service: _service(fake, KitsuMemoryCache(), signedIn: false)), showAppBar: false),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(S.current.Kf_Following_Button), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(fake.count('/post-likes'), 0);
    });
  });
}
