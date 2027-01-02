import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_notifications_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind;
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_notifications_service.dart';
import 'package:mywatchlist/widgets/Kitsu/notifications/kitsu_notification_bell.dart';
import 'package:mywatchlist/widgets/Kitsu/notifications/kitsu_notification_tile.dart';

import '../../helpers/no_network.dart';
import '../kitsu-rework-foundation/fakes.dart';

/// A `GET /feeds/notifications/7` answer: a reply, two likes of one post (one group), a new
/// episode and a follow.
Map<String, dynamic> inbox({String? next, bool images = true}) => {
      'data': [
        {
          'id': 'g1',
          'type': 'activityGroups',
          'attributes': {'group': 'a', 'isSeen': false, 'isRead': false},
          'relationships': {
            'activities': {
              'data': [
                {'type': 'activities', 'id': 'a1'},
              ],
            },
          },
        },
        {
          'id': 'g2',
          'type': 'activityGroups',
          'attributes': {'group': 'b', 'isSeen': false, 'isRead': false},
          'relationships': {
            'activities': {
              'data': [
                {'type': 'activities', 'id': 'a2'},
                {'type': 'activities', 'id': 'a3'},
              ],
            },
          },
        },
        {
          'id': 'g3',
          'type': 'activityGroups',
          'attributes': {'group': 'c', 'isSeen': true, 'isRead': true},
          'relationships': {
            'activities': {
              'data': [
                {'type': 'activities', 'id': 'a4'},
              ],
            },
          },
        },
        {
          'id': 'g4',
          'type': 'activityGroups',
          'attributes': {'group': 'd', 'isSeen': true, 'isRead': false},
          'relationships': {
            'activities': {
              'data': [
                {'type': 'activities', 'id': 'a5'},
              ],
            },
          },
        },
      ],
      'included': [
        _activity('a1', 'comment', actor: _ref('users', 'u1'), subject: _ref('comments', 'c1'),
            target: _ref('posts', 'p1')),
        _activity('a2', 'post_like', actor: _ref('users', 'u2'), subject: _ref('postLikes', 'l1'),
            target: _ref('posts', 'p2')),
        _activity('a3', 'post_like', actor: _ref('users', 'u3'), subject: _ref('postLikes', 'l2'),
            target: _ref('posts', 'p2')),
        _activity('a4', 'aired', actor: _ref('anime', '12'), subject: _ref('episodes', 'e5')),
        _activity('a5', 'follow', actor: _ref('users', 'u1'), subject: _ref('follows', 'f1')),
        _user('u1', 'Hana', images),
        _user('u2', 'Ren', images),
        _user('u3', 'Sora', images),
        {
          'id': 'c1',
          'type': 'comments',
          'attributes': {'content': 'Great\nepisode'},
        },
        {
          'id': 'p1',
          'type': 'posts',
          'attributes': {'content': 'My post'},
        },
        {
          'id': 'p2',
          'type': 'posts',
          'attributes': {'content': 'Liked post'},
        },
        {
          'id': '12',
          'type': 'anime',
          'attributes': {
            'canonicalTitle': 'Shingeki no Kyojin',
            'titles': {'en': 'Attack on Titan', 'en_jp': 'Shingeki no Kyojin'},
            if (images) 'posterImage': {'small': 'https://media.kitsu.app/p.jpg'},
          },
        },
        {
          'id': 'e5',
          'type': 'episodes',
          'attributes': {'number': 5},
        },
      ],
      'meta': {'unseenCount': 2, 'unreadCount': 3},
      'links': {if (next != null) 'next': 'https://kitsu.app/api/edge/feeds/notifications/7?page%5Bcursor%5D=$next'},
    };

Map<String, dynamic> _ref(String type, String id) => {'type': type, 'id': id};

Map<String, dynamic> _activity(String id, String verb,
        {Map<String, dynamic>? actor, Map<String, dynamic>? subject, Map<String, dynamic>? target}) =>
    {
      'id': id,
      'type': 'activities',
      'attributes': {'verb': verb, 'time': '2026-12-30T10:00:00.000Z', 'mentionedUsers': <int>[]},
      'relationships': {
        if (actor != null) 'actor': {'data': actor},
        if (subject != null) 'subject': {'data': subject},
        if (target != null) 'target': {'data': target},
      },
    };

Map<String, dynamic> _user(String id, String name, bool images) => {
      'id': id,
      'type': 'users',
      'attributes': {
        'name': name,
        'slug': name.toLowerCase(),
        if (images) 'avatar': {'small': 'https://media.kitsu.app/$id.png'},
      },
    };

/// The Kitsu JSON:API, answering the inbox and recording every request.
class _FakeKitsu {
  /// Widget tests: no picture to download.
  bool images = true;
  final List<http.Request> requests = [];
  late final MockClient client = MockClient((r) async {
    requests.add(r);
    if (r.method == 'POST') return http.Response('{"data":[]}', 200);
    return http.Response(jsonEncode(inbox(images: images)), 200, headers: {'content-type': 'application/vnd.api+json'});
  });

  KitsuHttp get http_ => KitsuHttp(auth: (send, {idempotent}) => send(client, 'tok'), publicClient: client);

  KitsuNotificationsService service({DateTime Function()? clock}) => KitsuNotificationsService(
        http: http_,
        viewer: kitsuTestViewer('7'),
        cache: KitsuMemoryCache(clock: clock),
        signedIn: true,
      );
}

/// Lets the fake requests answer and the frames run (network pictures never settle).
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  test('an inbox page is read into rows: kind, people, post, title, counts', () {
    final page = KitsuNotificationsService.parse(inbox(next: 'g4'), titleLang: 'en', myId: '7');
    expect(page.unseenCount, 2);
    expect(page.unreadCount, 3);
    expect(page.nextCursor, 'g4');
    final [reply, likes, aired, follow] = page.items;
    expect(reply.kind, KitsuNotificationKind.reply);
    expect(reply.user?.name, 'Hana');
    expect(reply.postId, 'p1');
    expect(reply.excerpt, 'Great\nepisode');
    expect(reply.isRead, isFalse);
    expect(likes.kind, KitsuNotificationKind.postLike);
    expect(likes.others, 1, reason: 'two people liked the post: one row');
    expect(likes.postId, 'p2');
    expect(aired.kind, KitsuNotificationKind.aired);
    expect(aired.mediaId, '12');
    expect(aired.mediaKind, KitsuMediaKind.anime);
    expect(aired.mediaTitle, 'Attack on Titan', reason: "the account's title language");
    expect(aired.unitNumber, 5);
    expect(aired.isRead, isTrue);
    expect(follow.kind, KitsuNotificationKind.follow);
    expect(follow.isSeen, isTrue);

    final s = S.current;
    expect(describeKitsuNotification(likes, s).lead, 'Ren and 1 other');
    expect(describeKitsuNotification(aired, s).text, 'Episode 5 of Attack on Titan is out');
  });

  test('a comment that mentions the user is a mention, not a reply', () {
    final json = inbox();
    ((json['included'] as List).first as Map)['attributes']['mentionedUsers'] = [7];
    final page = KitsuNotificationsService.parse(json, myId: '7');
    expect(page.items.first.kind, KitsuNotificationKind.commentMention);
  });

  test('the bell and the inbox share one request; the bell asks at most once a minute', () async {
    final kitsu = _FakeKitsu();
    var now = DateTime(2027, 1, 1, 12);
    final service = kitsu.service(clock: () => now);
    final count = KitsuUnreadCount(service: service, clock: () => now);
    await count.refresh();
    expect(count.count, 2);
    expect(kitsu.requests, hasLength(1));
    final get = kitsu.requests.single;
    expect(get.url.path, '/api/edge/feeds/notifications/7');
    expect(get.url.queryParameters['include'], 'actor,subject,target');

    await count.refresh();
    await service.page();
    expect(kitsu.requests, hasLength(1), reason: 'the inbox reuses the first page the bell read');

    now = now.add(const Duration(minutes: 2));
    await count.refresh();
    expect(kitsu.requests, hasLength(2), reason: 'a minute later the bell asks Kitsu again');
  });

  test('a count read before an account switch does not reach the new account', () async {
    final kitsu = _FakeKitsu();
    final count = KitsuUnreadCount(service: kitsu.service());
    final pending = count.refresh();
    count.clear();
    await pending;
    expect(count.count, 0);
  });

  test('marking read and seen posts the group ids, then forgets the kept page', () async {
    final kitsu = _FakeKitsu();
    final service = kitsu.service();
    await service.page();
    await service.markRead(['g1', 'g2']);
    await service.markSeen(const []);
    expect(kitsu.requests, hasLength(2), reason: 'nothing is sent for no id');
    final post = kitsu.requests.last;
    expect(post.method, 'POST');
    expect(post.url.path, '/api/edge/feeds/notifications/7/_read');
    expect(jsonDecode(post.body), ['g1', 'g2']);
    await service.page();
    expect(kitsu.requests, hasLength(3), reason: 'the inbox changed: read again');
  });

  testWidgets('the inbox shows the rows, marks the first page seen and filters by group', (tester) async {
    final kitsu = _FakeKitsu()..images = false;
    final service = kitsu.service();
    final count = KitsuUnreadCount(service: service);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [S.delegate],
      home: KitsuNotificationsPage(service: service, unread: count),
    ));
    await settle(tester);
    expect(find.byType(KitsuNotificationTile), findsNWidgets(4));
    expect(find.textContaining('liked your post'), findsOneWidget);
    final seen = kitsu.requests.where((r) => r.url.path.endsWith('/_seen')).toList();
    expect(seen, hasLength(1));
    expect(jsonDecode(seen.single.body), ['g1', 'g2'], reason: 'only the unseen rows');

    await tester.tap(find.widgetWithText(ChoiceChip, 'Episodes'));
    await settle(tester);
    expect(find.byType(KitsuNotificationTile), findsOneWidget);
    expect(find.textContaining('Attack on Titan'), findsNothing, reason: 'no title language set: canonical');
    expect(find.textContaining('Shingeki no Kyojin'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('kitsu-notifications-read-all')));
    await settle(tester);
    final read = kitsu.requests.where((r) => r.url.path.endsWith('/_read')).toList();
    expect(jsonDecode(read.single.body), ['g1', 'g2', 'g4']);
    expect(find.byKey(const ValueKey('kitsu-notifications-read-all')), findsNothing);
  });

  testWidgets('the bell shows the unseen count and asks nothing signed out', (tester) async {
    final kitsu = _FakeKitsu();
    final signedOut = KitsuUnreadCount(
      service: KitsuNotificationsService(http: kitsu.http_, viewer: kitsuTestViewer('7'), signedIn: false),
    );
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [S.delegate],
      home: Scaffold(body: KitsuNotificationBell(unread: signedOut, onOpen: () {})),
    ));
    await tester.pump();
    expect(kitsu.requests, isEmpty);
    expect(find.text('2'), findsNothing);

    final count = KitsuUnreadCount(service: kitsu.service());
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [S.delegate],
      home: Scaffold(body: KitsuNotificationBell(key: const ValueKey('signed-in'), unread: count, onOpen: () {})),
    ));
    await settle(tester);
    expect(find.text('2'), findsOneWidget);
    expect(kitsu.requests, hasLength(1));
  });
}
