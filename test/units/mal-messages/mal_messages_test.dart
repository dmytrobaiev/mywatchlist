import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/social/views/mal_web/compose_message_screen.dart';
import 'package:mywatchlist/ui/features/social/views/mal_web/mal_chat_screen.dart';
import 'package:mywatchlist/ui/features/social/views/mal_web/message_thread_screen.dart';
import 'package:mywatchlist/ui/features/social/views/mal_web/messages_screen.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_conversations.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_messages_api.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_outbox.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_web_client.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_web_form_submitter.dart';
import 'package:mywatchlist/data/services/auth/mal_authresp.dart';
import 'package:mywatchlist/data/services/auth/mal_web_session.dart';
import 'package:mywatchlist/data/services/user/user_mal_v2.dart';
import 'package:mywatchlist/ui/features/social/widgets/mal_web/chat_tiles.dart';
import 'package:mywatchlist/ui/features/social/widgets/mal_web/message_tiles.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../mal-web-recaptcha/fake_mal_web_page.dart';

String _fixture(String name) => File('test/units/mal-messages/fixtures/$name').readAsStringSync();

/// A UTF-8 page (fixtures hold non-Latin-1 characters).
http.Response _page(String body, [int code = 200]) =>
    http.Response.bytes(utf8.encode(body), code, headers: {'content-type': 'text/html; charset=utf-8'});

/// No network pictures in widget tests.
String _noPictures(String html) => html.replaceAll(RegExp(r'data-src="[^"]*"'), '');

class _FakeCookies implements WebViewCookies {
  String? jar;
  _FakeCookies([this.jar]);

  @override
  Future<String?> read(String url) async => jar;

  @override
  Future<void> clear(String url) async => jar = null;
}

const _jar = 'MALSESSIONID=abc123; is_logged_in=1';

Future<MalWebSession> _connected() async {
  final session = MalWebSession(cookies: _FakeCookies(_jar), platformSupported: true);
  expect(await session.captureFromWebView(username: 'goddivor'), isTrue);
  return session;
}

MalWebSession _disconnected() => MalWebSession(cookies: _FakeCookies(), platformSupported: true);

/// A fake myanimelist.net: answers by path, records every request.
class _FakeMal {
  final List<http.Request> sent = [];
  http.Response Function(http.Request r)? onPost;
  String inbox = _fixture('inbox_reconstructed.html');
  bool loginWall = false;

  MalWebClient client(MalWebSession session) => MalWebClient(
        session: session,
        minGap: Duration.zero,
        clientFactory: () => MockClient((r) async {
          sent.add(r);
          if (loginWall) {
            return http.Response('', 303, headers: {
              'location': 'https://myanimelist.net/login.php?from=%2Fmymessages.php&error=login_required',
            });
          }
          final url = r.url.toString();
          if (r.method == 'POST') {
            return onPost?.call(r) ?? _page(_fixture('send_ok_reconstructed.html'));
          }
          if (url.contains('go=read')) return _page(_noPictures(_fixture('read_reconstructed.html')));
          if (url.contains('go=sent')) return _page(_fixture('sent_reconstructed.html'));
          if (url.contains('mymessages.php')) {
            return _page(url.contains('show=0') ? inbox : _fixture('inbox_empty_reconstructed.html'));
          }
          if (url.contains('prefix.json')) return _page(_fixture('prefix_user_2026-10.json'));
          return _page(_fixture('send_ok_reconstructed.html')); // a page with the csrf meta
        }),
      );
}

/// Every MAL form goes through a fake page; no picture is fetched.
late FakeMalWebPages _pages;

MalWebFormSubmitter _submitter(MalWebClient client) =>
    MalWebFormSubmitter(client: client, pageFactory: _pages, pollInterval: Duration.zero);

void main() {
  setUpAll(() => initializeDateFormatting());

  setUp(() {
    _pages = FakeMalWebPages();
    MalWebFormSubmitter.instance = MalWebFormSubmitter(pageFactory: _pages, pollInterval: Duration.zero);
    MalUserPictures.instance = MalUserPictures(
      gap: Duration.zero,
      readCache: (_) async => null,
      writeCache: (_, __) async {},
      fetch: (url) async => http.Response('', 404),
    );
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    MalMessagesApi.parseInline = true;
    MalMessagesApi.unread.value = 0;
    UserMalV2.instance
      ..authResponse = AuthResponse(accessToken: 'token')
      ..username = 'goddivor'
      ..needsReLogin = false;
  });

  tearDown(() {
    UserMalV2.instance
      ..authResponse = null
      ..username = null
      ..needsReLogin = false;
  });

  group('parsers', () {
    test('inbox rows: sender, subject, preview, date, unread, reply ids, delete box', () {
      final page = parseMessagesPage(_fixture('inbox_reconstructed.html'))!;
      expect(page.messages, hasLength(3));
      expect(page.unread, 2);
      final first = page.messages.first;
      expect(first.id, 90000003);
      expect(first.counterpart, 'Kineta');
      expect(first.subject, 'Frieren rewatch');
      expect(first.preview, "Are you joining the rewatch this weekend? I'll start Saturday.");
      expect(first.date, 'Today, 9:03 AM');
      expect(first.isRead, isFalse);
      expect(first.replyId, 90000003);
      expect(first.threadId, 70000001);
      expect(first.box, 1);
      expect(page.messages[1].subject, 'Club invite & list');
      expect(page.messages.last.isRead, isTrue);
    });

    test('sent box rows read with f=1 and box 2', () {
      final page = parseMessagesPage(_fixture('sent_reconstructed.html'), sent: true)!;
      expect(page.messages, hasLength(1));
      final m = page.messages.single;
      expect(m.id, 80000002);
      expect(m.counterpart, 'Kineta');
      expect(m.subject, 'Re: Frieren rewatch');
      expect(m.isSent, isTrue);
      expect(m.isRead, isTrue);
      expect(m.box, 2);
      expect(m.url, 'https://myanimelist.net/mymessages.php?go=read&id=80000002&f=1');
      // MAL marks sent rows read at once: it does not mean the recipient opened it.
      expect(m.recipientRead, isNull);
      // MAL keeps a sent row unread until the recipient opens it.
      final unopened = parseMessagesPage(
        _fixture('sent_reconstructed.html').replaceFirst('message read spot2', 'message unread spot2'),
        sent: true,
      )!;
      expect(unopened.messages.single.recipientRead, isFalse);
      expect(unopened.messages.single.isRead, isTrue);
    });

    test('an empty box, and a non-MAL page', () {
      final empty = parseMessagesPage(_fixture('inbox_empty_reconstructed.html'))!;
      expect(empty.messages, isEmpty);
      expect(empty.isEmpty, isTrue);
      expect(parseMessagesPage('<html><body>Just a moment...</body></html>'), isNull);
    });

    test('a read page: body after the header, reply ids, history oldest first', () {
      final t = parseMessageThread(
        _fixture('read_reconstructed.html'),
        subject: 'Frieren rewatch',
        counterpart: 'Kineta',
        me: 'goddivor',
      )!;
      expect(t.subject, 'Frieren rewatch');
      expect(t.counterpart, 'Kineta');
      expect(t.replyId, 90000003);
      expect(t.threadId, 70000001);
      expect(t.canReply, isTrue);
      expect(t.avatarUrl, 'https://cdn.myanimelist.net/images/userimages/1.jpg');
      expect(t.messages, hasLength(3));
      expect(t.messages[0].sender, 'goddivor');
      expect(t.messages[0].isMine, isTrue);
      expect(t.messages[1].sender, 'Kineta');
      final last = t.messages.last;
      expect(last.sender, 'Kineta');
      expect(last.date, 'Today, 9:03 AM');
      expect(last.html, contains('<br>'));
      expect(last.html, contains('<b>Saturday</b>'));
      expect(last.html, isNot(contains('Frieren rewatch')));
      expect(last.html, isNot(contains('lightLink')));
    });

    test('MAL dates', () {
      final now = DateTime(2026, 10, 28, 12);
      expect(parseMalMessageDate('Oct 27, 2026 4:12 PM', now: now), DateTime(2026, 10, 27, 16, 12));
      expect(parseMalMessageDate('Today, 9:03 AM', now: now), DateTime(2026, 10, 28, 9, 3));
      expect(parseMalMessageDate('Yesterday, 1:47 PM', now: now), DateTime(2026, 10, 27, 13, 47));
      expect(parseMalMessageDate('5 hours ago', now: now), DateTime(2026, 10, 28, 7));
      expect(parseMalMessageDate('whenever', now: now), isNull);
    });

    test('send answers', () {
      expect(() => checkSendAnswer(http.Response(_fixture('send_ok_reconstructed.html'), 200)), returnsNormally);
      expect(() => checkSendAnswer(http.Response('', 303)), returnsNormally);
      expect(
        () => checkSendAnswer(http.Response(_fixture('send_refused_reconstructed.html'), 200)),
        throwsA(isA<MalWebActionFailed>().having((e) => e.message, 'message', 'This user does not exist.')),
      );
      expect(() => checkSendAnswer(http.Response('', 500)), throwsA(isA<MalWebActionFailed>()));
    });

    test('user search answer (real page, 2026-10-28), subject and body helpers', () {
      final users = parseUserPrefix(_fixture('prefix_user_2026-10.json'));
      expect(users.map((u) => u.name), ['Toxinikke', 'Tiptoxinialex', 'YiXinigami']);
      expect(users.first.imageUrl, isNull); // MAL's placeholder picture is dropped
      expect(replySubject('Hello'), 'Re: Hello');
      expect(replySubject('RE: Hello'), 'RE: Hello');
      expect(messageBody('\r\n[b]Hi[/b]\r\nline <3\r\n'), '[b]Hi[/b]\nline <3');
    });
  });

  group('MalMessagesApi', () {
    test('inbox and sent read with the session; unread count follows', () async {
      final mal = _FakeMal();
      final api = MalMessagesApi(client: mal.client(await _connected()));
      final inbox = await api.inbox();
      expect(inbox.messages, hasLength(3));
      expect(MalMessagesApi.unread.value, 2);
      expect(mal.sent.last.url.toString(), 'https://myanimelist.net/mymessages.php?go=&show=0');
      expect(mal.sent.last.headers['Cookie'], contains('MALSESSIONID=abc123'));
      await api.sent();
      expect(mal.sent.last.url.toString(), 'https://myanimelist.net/mymessages.php?go=sent');
      await api.thread(inbox.messages.first);
      expect(mal.sent.last.url.toString(),
          'https://myanimelist.net/mymessages.php?go=read&id=90000003&threadid=70000001');
      expect(MalMessagesApi.unread.value, 1);
    });

    test('send and reply go through MAL\'s page; delete posts with the csrf token', () async {
      final mal = _FakeMal();
      final session = await _connected();
      final client = mal.client(session);
      final api = MalMessagesApi(
        client: client,
        submitter: MalWebFormSubmitter(client: client, pageFactory: _pages, pollInterval: Duration.zero),
      );
      await api.send(to: ' Kineta ', subject: ' Hi ', body: '[i]Hello[/i]\r\nthere');
      expect(mal.sent.where((r) => r.method == 'POST'), isEmpty);
      expect(_pages.last.loaded.toString(), 'https://myanimelist.net/mymessages.php?go=send&toname=Kineta');
      expect(_pages.last.filled, {
        'toname': 'Kineta',
        'subject': 'Hi',
        'message': '[i]Hello[/i]\nthere',
        'action_type': '',
      });
      expect(_pages.last.submitted, isTrue);

      final thread = parseMessageThread(_fixture('read_reconstructed.html'),
          subject: 'Frieren rewatch', counterpart: 'Kineta', me: 'goddivor')!;
      await api.reply(thread, 'Sure');
      expect(_pages.last.loaded.toString(),
          'https://myanimelist.net/mymessages.php?go=send&replyid=90000003&threadid=70000001&toname=Kineta');
      expect(_pages.last.filled['subject'], 'Re: Frieren rewatch');
      expect(_pages.last.filled['message'], 'Sure');

      // MAL's Delete form of the message page (seen 2026-11-20): `go=deletesent` for the sent
      // box, `go=delete` for the inbox, `id` = the row id, answered by a redirect.
      mal.onPost = (_) => http.Response('', 302, headers: {'location': 'https://myanimelist.net/mymessages.php?go=sent'});
      final sentBox = parseMessagesPage(
        _fixture('sent_reconstructed.html').replaceFirst('id="message_80000002"', 'id="message_30819492"'),
        sent: true,
      )!;
      final row = sentBox.messages.single;
      expect(row.id, 80000002);
      expect(row.rowId, 30819492);
      await api.delete(row);
      expect(mal.sent.last.url.toString(), 'https://myanimelist.net/mymessages.php?go=deletesent');
      expect(mal.sent.last.bodyFields, {
        'id': '30819492',
        'csrf_token': 'fixture0token0000000000000000000000000000',
      });
      final inbox = parseMessagesPage(_fixture('inbox_reconstructed.html'))!;
      await api.delete(inbox.messages.first);
      expect(mal.sent.last.url.toString(), 'https://myanimelist.net/mymessages.php?go=delete');
      expect(mal.sent.last.bodyFields['id'], '${inbox.messages.first.rowId}');

      mal.onPost = (_) => http.Response('<div class="badresult">Message not found</div>', 200);
      await expectLater(api.delete(row), throwsA(isA<MalWebActionFailed>()));
    });

    test('a sent message opened without its thread follows MAL\'s history link', () async {
      final session = await _connected();
      final page = _fixture('read_reconstructed.html');
      // A sent page: no Reply button, no history table, a "View Message History" link.
      final sentPage = page
          .replaceAll(RegExp(r'<div class="mt12 ac"><input[^>]*></div>'), '')
          .replaceAll(RegExp(r'<h2 class="mt16">Message History</h2>[\s\S]*?</table>'),
              '<div class="ac mt8 mb8"><a href="?go=read&amp;id=80000002&amp;threadid=70000001&amp;f=1"> View Message History</a></div>');
      expect(parseMessageThread(sentPage)!.historyThreadId, 70000001);
      expect(parseMessageThread(sentPage)!.hasHistory, isFalse);
      final urls = <String>[];
      final client2 = MalWebClient(
        session: session,
        minGap: Duration.zero,
        clientFactory: () => MockClient((r) async {
          urls.add(r.url.toString());
          return _page(r.url.toString().contains('threadid=') ? _noPictures(page) : sentPage);
        }),
      );
      final thread = await MalMessagesApi(client: client2)
          .thread(const MalMessage(id: 80000002, counterpart: 'Kineta', subject: 'Re: Frieren rewatch', isSent: true));
      expect(urls.last, contains('threadid=70000001'));
      expect(thread.messages.length, greaterThan(1));
    });

    test('rows as MAL writes them (2026-11-20): row id, no delete link, preview after the dash', () {
      const raw = '''<html><head><meta name="csrf_token" content="x"><title>My Messages - MyAnimeList.net</title></head>
<body class="page-common"><div id="myanimelist"><div id="contentWrapper"><h1 class="h1">My Messages</h1>
<form method="post" name="messageForm"><div class="message-container">
<div class="message read spot2 clearfix" id="message_30819492"> <div class="mym mym_checkboxes read"><input type="checkbox" id="msgchecker30819492" name="msg[]" value="0-30819492"><label for="msgchecker30819492"></label></div> <div class="mym mym_replied"></div> <div class="mym mym_user"><a href="/profile/Aiko">Aiko</a></div> <div class="mym mym_subject"> <a href="https://myanimelist.net/mymessages.php?go=read&amp;id=15296258&amp;f=1" class="subject-link">Re: hey there - <span class="text">Third test in the same thread</span></a> </div> <div class="mym mym_option"> <span class="mym_date">4 minutes ago</span> <span class="mym_actions"><a href="?toname=Aiko&amp;go=send">Send another</a></span> </div> </div>
</div></form></div></div></body></html>''';
      final m = parseMessagesPage(raw, sent: true)!.messages.single;
      expect(m.id, 15296258);
      expect(m.rowId, 30819492);
      expect(m.counterpart, 'Aiko');
      expect(m.subject, 'Re: hey there');
      expect(m.preview, 'Third test in the same thread');
      expect(m.url, 'https://myanimelist.net/mymessages.php?go=read&id=15296258&f=1');
    });

    test('MAL\'s refusal is reported with its text', () async {
      final mal = _FakeMal();
      final client = mal.client(await _connected());
      final pages = FakeMalWebPages(() => FakeMalWebPage(answer: _fixture('send_refused_reconstructed.html')));
      final api = MalMessagesApi(
        client: client,
        submitter: MalWebFormSubmitter(client: client, pageFactory: pages, pollInterval: Duration.zero),
      );
      expect(
        () => api.send(to: 'nobody', subject: 'Hi', body: 'Hello'),
        throwsA(isA<MalWebActionFailed>().having((e) => e.message, 'message', 'This user does not exist.')),
      );
    });

    test('no session: nothing is sent; a login redirect expires the session', () async {
      final mal = _FakeMal();
      final none = MalMessagesApi(client: mal.client(_disconnected()));
      await expectLater(none.inbox(), throwsA(isA<MalWebNoSession>()));
      await expectLater(none.send(to: 'a', subject: 'b', body: 'c'), throwsA(isA<MalWebNoSession>()));
      expect(mal.sent, isEmpty);

      final session = await _connected();
      mal.loginWall = true;
      final api = MalMessagesApi(client: mal.client(session));
      await expectLater(api.inbox(), throwsA(isA<MalWebSessionExpired>()));
      expect(session.state, MalWebSessionState.expired);
    });

    test('friends come first in suggestions, then MAL\'s user search', () async {
      final mal = _FakeMal();
      final api = MalMessagesApi(
        client: mal.client(await _connected()),
        friends: (me) async => const [MalUserSuggestion('Kineta', isFriend: true)],
      );
      expect((await api.friends()).single.name, 'Kineta');
      expect(await api.searchUsers('xi'), isEmpty);
      final found = await api.searchUsers('xini');
      expect(found, hasLength(3));
      expect(mal.sent.last.url.toString(), contains('/search/prefix.json?type=user&keyword=xini'));
    });
  });

  group('screens', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Widget app(Widget home) => MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.delegate.supportedLocales,
          home: home,
        );

    testWidgets('without a website session: one-tap Connect, no compose button', (tester) async {
      final session = _disconnected();
      final mal = _FakeMal();
      await tester.pumpWidget(app(MalMessagesScreen(api: MalMessagesApi(client: mal.client(session)), outbox: MalOutbox())));
      await settle(tester);
      expect(find.text(S.current.Pm_Connect_Title), findsOneWidget);
      expect(find.text(S.current.Ms_Connect), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(mal.sent, isEmpty);
    });

    testWidgets('one row per person, inbox and sent box together', (tester) async {
      late MalWebSession session;
      await tester.runAsync(() async => session = await _connected());
      final mal = _FakeMal();
      await tester.pumpWidget(app(MalMessagesScreen(api: MalMessagesApi(client: mal.client(session)), outbox: MalOutbox())));
      await settle(tester);
      // Kineta wrote to the user and got an answer: one conversation, not two rows.
      expect(find.byType(MalConversationTile), findsNWidgets(3));
      expect(find.text('Kineta'), findsOneWidget);
      expect(find.text('Archaeon'), findsOneWidget);
      expect(find.text('Xinil'), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(mal.sent.map((r) => r.url.toString()), contains('https://myanimelist.net/mymessages.php?go=sent'));
    });

    testWidgets('chat: one thread of bubbles, a message shows at once and gets its ticks', (tester) async {
      late MalWebSession session;
      await tester.runAsync(() async => session = await _connected());
      final mal = _FakeMal();
      final client = mal.client(session);
      final api = MalMessagesApi(client: client, submitter: _submitter(client));
      final outbox = MalOutbox(api: api);
      final inbox = parseMessagesPage(_fixture('inbox_reconstructed.html'))!;
      final sentBox = parseMessagesPage(_fixture('sent_reconstructed.html'), sent: true)!;
      final kineta = groupConversations(inbox.messages, sentBox.messages).firstWhere((c) => c.key == 'kineta');
      await tester.pumpWidget(app(MalChatScreen(counterpart: 'Kineta', conversation: kineta, api: api, outbox: outbox)));
      await settle(tester);
      // The inbox message and the sent one belong to the same thread: no bubble twice.
      expect(find.byType(MalChatBubble), findsNWidgets(3));
      expect(find.text(S.current.Pc_Subject('Frieren rewatch')), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Count me in');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      // At once: the bubble, a clock, an empty field.
      expect(find.byType(MalChatBubble), findsNWidgets(4));
      expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);

      await settle(tester);
      expect(_pages.last.submitted, isTrue);
      expect(_pages.last.filled['message'], 'Count me in');
      expect(find.byIcon(Icons.schedule_rounded), findsNothing);
      // The list runs from the bottom: the newest bubble is built first.
      final newest = tester.widgetList<MalChatBubble>(find.byType(MalChatBubble)).first;
      expect(newest.message.html, contains('Count me in'));
      expect(newest.message.state, MalSendState.sent);
      expect(find.byIcon(Icons.done_all_rounded), findsWidgets);
    });

    testWidgets('thread: bubbles, own messages labelled, reply box', (tester) async {
      late MalWebSession session;
      await tester.runAsync(() async => session = await _connected());
      final mal = _FakeMal();
      const message = MalMessage(
        id: 90000003,
        counterpart: 'Kineta',
        subject: 'Frieren rewatch',
        isRead: false,
        threadId: 70000001,
        replyId: 90000003,
      );
      await tester.pumpWidget(app(MalMessageThreadScreen(
        message: message,
        api: MalMessagesApi(client: mal.client(session), submitter: _submitter(mal.client(session))),
        session: session,
      )));
      await settle(tester);
      expect(find.byType(MalMessageBubble), findsNWidgets(3));
      expect(find.textContaining(S.current.Pm_You), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Count me in');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await settle(tester);
      expect(_pages.last.submitted, isTrue);
      expect(_pages.last.filled['message'], 'Count me in');
      expect(find.byType(MalMessageBubble), findsNWidgets(4));
    });

    testWidgets('compose: required fields, then MAL\'s form', (tester) async {
      late MalWebSession session;
      await tester.runAsync(() async => session = await _connected());
      final mal = _FakeMal();
      final api = MalMessagesApi(
        client: mal.client(session),
        friends: (_) async => const [],
        submitter: _submitter(mal.client(session)),
      );
      await tester.pumpWidget(app(ComposeMalMessageScreen(to: 'Kineta', api: api, session: session)));
      await settle(tester);
      expect(find.text('Kineta'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.send_rounded));
      await settle(tester);
      expect(find.text(S.current.Pm_Subject_Required), findsOneWidget);
      expect(find.text(S.current.Pm_Body_Required), findsOneWidget);
      expect(_pages.pages, isEmpty);

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(1), 'Hello');
      await tester.enterText(fields.at(2), 'See you [b]Saturday[/b]');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await settle(tester);
      expect(_pages.last.loaded.toString(), 'https://myanimelist.net/mymessages.php?go=send&toname=Kineta');
      expect(_pages.last.filled['message'], 'See you [b]Saturday[/b]');
    });
  });
}
