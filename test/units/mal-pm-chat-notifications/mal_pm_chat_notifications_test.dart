import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/mal_web/message_thread_screen.dart';
import 'package:mywatchlist/services/api/MAL/web/mal_messages_api.dart';
import 'package:mywatchlist/services/api/MAL/web/mal_web_client.dart';
import 'package:mywatchlist/services/auth/mal_web_session.dart';
import 'package:mywatchlist/services/notifications/mal_hub.dart';
import 'package:mywatchlist/services/notifications/mal_hub_poller.dart';
import 'package:mywatchlist/services/notifications/notification_backend.dart';
import 'package:mywatchlist/services/notifications/notification_gate.dart';
import 'package:mywatchlist/services/notifications/notification_models.dart';
import 'package:mywatchlist/services/notifications/notification_payload.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/mal_web/message_tiles.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

class _FakeNotifier implements MalHubNotifier {
  bool permitted = true;
  bool supported = true;
  final Map<MalHubChannel, List<HubSystemNotification>> shownByChannel = {};
  final List<(MalHubChannel, List<HubSystemNotification>)> batches = [];
  final List<int> cancelled = [];

  @override
  bool get isSupported => supported;

  @override
  Future<bool> allowed() async => permitted;

  @override
  Future<void> show(MalHubChannel channel, List<HubSystemNotification> notifications) async {
    batches.add((channel, List.unmodifiable(notifications)));
    (shownByChannel[channel] ??= []).addAll(notifications);
  }

  @override
  Future<void> cancel(int id) async => cancelled.add(id);
}

class _FakeGateBackend implements NotificationBackend {
  _FakeGateBackend({this.granted = true});

  bool granted;

  @override
  bool get isSupported => true;

  @override
  Future<NotificationPermissions> permissions() async =>
      NotificationPermissions(notifications: granted);

  @override
  Future<NotificationPermissions> requestPermissions() async => permissions();

  @override
  Future<void> init(void Function(String? payload) onTap) async {}

  @override
  Future<String?> launchPayload() async => null;

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> schedule(PlannedNotification notification, NotificationLook look) async {}

  @override
  Future<int> pendingCount() async => 0;
}

class _FakeCookies implements WebViewCookies {
  String? jar;
  _FakeCookies([this.jar]);

  @override
  Future<String?> read(String url) async => jar;

  @override
  Future<void> clear(String url) async => jar = null;
}

class _FakeMessagesApi extends MalMessagesApi {
  _FakeMessagesApi({
    super.client,
    this.page = const MalMessagesPage([]),
  });

  MalMessagesPage page;
  Object? inboxError;
  int inboxReads = 0;

  @override
  Future<MalMessagesPage> inbox({int offset = 0}) async {
    inboxReads++;
    if (inboxError != null) throw inboxError!;
    MalMessagesApi.unread.value = page.unread;
    return page;
  }

  @override
  Future<MalMessagesPage> sent({int offset = 0}) async => const MalMessagesPage([]);

  @override
  Future<MalMessageThread> thread(MalMessage message) async {
    return MalMessageThread(
      subject: message.subject,
      counterpart: message.counterpart,
      threadId: message.threadId,
      messages: const [
        MalThreadMessage(sender: 'Ren_99', html: '<p>Hey!</p>', isMine: false),
      ],
    );
  }
}

class _FakeHubApi extends MalNotificationsApi {
  _FakeHubApi({required super.client});
  int fetches = 0;

  @override
  Future<MalNotificationFeed> fetch() async {
    fetches++;
    return const MalNotificationFeed();
  }
}

MalMessage _pm(
  int id, {
  String from = 'Ren_99',
  String subject = 'Hello',
  String preview = '',
  bool read = false,
  int? threadId,
  String? date,
  String? avatarUrl,
}) =>
    MalMessage(
      id: id,
      counterpart: from,
      subject: subject,
      preview: preview,
      isRead: read,
      threadId: threadId,
      date: date,
      avatarUrl: avatarUrl,
    );

Widget _testApp(Widget home, {Locale locale = const Locale('en')}) => MaterialApp(
      locale: locale,
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(body: home),
    );

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    MalMessagesApi.unread.value = 0;
    MalNotificationsHub.instance.unread.value = 0;
    await S.load(const Locale('en'));
  });

  group('dedicated mal_messages channel, MessagingStyle & F-31c summary', () {
    test('new unread PM posts to mal_messages (never mal_hub) with sender, threadId and chat messages',
        () async {
      final notifier = _FakeNotifier();
      final now = DateTime.utc(2026, 12, 6, 12, 0);
      final api = _FakeMessagesApi(page: MalMessagesPage([_pm(1, read: true, threadId: 10)]));
      final watcher = MalMessagesWatcher(
        api: api,
        notifier: notifier,
        canRead: () => true,
        clock: () => now,
        fetchAvatar: (user, known) async => '/tmp/avatars/$user.img',
      );

      // First look only records baseline.
      expect(await watcher.check(), 0);
      expect(notifier.shownByChannel, isEmpty);

      // New unread PM arrives.
      api.page = MalMessagesPage([
        _pm(2, from: 'Ren_99', subject: 'Watch party', preview: 'Starting at 8pm!', threadId: 70),
        _pm(1, read: true, threadId: 10),
      ]);
      expect(await watcher.check(), 1);

      expect(notifier.shownByChannel[MalHubChannel.hub], isNull);
      expect(notifier.shownByChannel[MalHubChannel.friends], isNull);
      final shown = notifier.shownByChannel[MalHubChannel.messages]!;
      expect(shown, hasLength(1));

      final n = shown.single;
      expect(n.id, messageNotificationId(threadId: 70, messageId: 2));
      expect(n.sender, 'Ren_99');
      expect(n.threadId, 70);
      expect(n.avatarPath, '/tmp/avatars/Ren_99.img');
      expect(n.title, S.current.Mhw_Message_From('Ren_99'));
      expect(n.body, 'Starting at 8pm!');
      expect(n.messages, hasLength(1));
      expect(n.messages.single.sender, 'Ren_99');
      expect(n.messages.single.text, 'Starting at 8pm!');
      expect(NotificationRoute.parse(n.payload)?.kind, NotificationRouteKind.malMessage);
      expect(NotificationRoute.parse(n.payload)?.threadId, 70);

      // Inspect Android details built by PluginMalHubNotifier.
      final pluginNotifier = PluginMalHubNotifier();
      final details = pluginNotifier.buildAndroidDetails(MalHubChannel.messages, n);
      expect(details.channelId, 'mal_messages');
      expect(details.importance, Importance.high);
      expect(details.priority, Priority.high);
      expect(details.category, AndroidNotificationCategory.message);
      expect(details.groupKey, PluginMalHubNotifier.groupMessages);
      expect(details.largeIcon, isA<FilePathAndroidBitmap>());
      expect(details.styleInformation, isA<MessagingStyleInformation>());
      final style = details.styleInformation! as MessagingStyleInformation;
      expect(style.groupConversation, isFalse);
      expect(style.messages, hasLength(1));
      expect(style.messages!.single.person?.name, 'Ren_99');
      expect(style.messages!.single.person?.icon, isA<BitmapFilePathAndroidIcon>());
      expect((style.messages!.single.person!.icon! as BitmapFilePathAndroidIcon).data,
          '/tmp/avatars/Ren_99.img');
    });

    test('multiple unread messages in the same thread produce one notification ordered oldest-first',
        () async {
      final notifier = _FakeNotifier();
      final api = _FakeMessagesApi(page: MalMessagesPage([_pm(1, read: true, threadId: 10)]));
      final watcher = MalMessagesWatcher(
        api: api,
        notifier: notifier,
        canRead: () => true,
      );
      await watcher.check();

      // Inbox is newest-first: message 12 then message 11, both in thread 70.
      api.page = MalMessagesPage([
        _pm(12, from: 'Ren_99', subject: 'Re: Hi', preview: 'Second line', threadId: 70),
        _pm(11, from: 'Ren_99', subject: 'Hi', preview: 'First line', threadId: 70),
        _pm(1, read: true, threadId: 10),
      ]);
      expect(await watcher.check(), 1);

      final shown = notifier.shownByChannel[MalHubChannel.messages]!;
      expect(shown, hasLength(1));
      expect(shown.single.id, messageNotificationId(threadId: 70));
      expect(shown.single.body, 'Second line');
      expect(shown.single.messages.map((m) => m.text).toList(), ['First line', 'Second line']);
    });

    test('avatar fetch failure falls back safely without dropping the notification', () async {
      final notifier = _FakeNotifier();
      final api = _FakeMessagesApi(page: const MalMessagesPage([]));
      final watcher = MalMessagesWatcher(
        api: api,
        notifier: notifier,
        canRead: () => true,
        fetchAvatar: (_, __) async => throw StateError('disk full'),
      );
      await watcher.check();

      api.page = MalMessagesPage([_pm(5, from: 'Aki', subject: 'Ping', threadId: 55)]);
      expect(await watcher.check(), 1);

      final n = notifier.shownByChannel[MalHubChannel.messages]!.single;
      expect(n.avatarPath, isNull);
      final details = PluginMalHubNotifier().buildAndroidDetails(MalHubChannel.messages, n);
      expect(details.largeIcon, isNull);
      final style = details.styleInformation! as MessagingStyleInformation;
      expect(style.messages!.single.person?.name, 'Aki');
      expect(style.messages!.single.person?.icon, isNull);
    });

    test('>=2 PM conversations use dedicated messagesSummaryId and MalHubPayload.messages (F-31c)',
        () async {
      final notifier = _FakeNotifier();
      final api = _FakeMessagesApi(page: const MalMessagesPage([]));
      final watcher = MalMessagesWatcher(
        api: api,
        notifier: notifier,
        canRead: () => true,
      );
      await watcher.check();

      api.page = MalMessagesPage([
        _pm(20, from: 'Ren_99', subject: 'One', preview: 'Hey', threadId: 70),
        _pm(21, from: 'Aki', subject: 'Two', preview: 'Yo', threadId: 80),
      ]);
      expect(await watcher.check(), 2);

      final shown = notifier.shownByChannel[MalHubChannel.messages]!;
      expect(shown, hasLength(2));

      final pluginNotifier = PluginMalHubNotifier();
      final pmSummary = pluginNotifier.buildSummarySpec(MalHubChannel.messages, shown);
      expect(pmSummary.id, messagesSummaryId);
      expect(pmSummary.id, isNot(hubSummaryId));
      expect(pmSummary.id, isNot(friendsSummaryId));
      expect(pmSummary.payload, MalHubPayload.messages);
      expect(pmSummary.payload, isNot(MalHubPayload.screen));
      expect(pmSummary.android.channelId, 'mal_messages');
      expect(pmSummary.android.groupKey, PluginMalHubNotifier.groupMessages);
      expect(pmSummary.android.setAsGroupSummary, isTrue);
      expect(pmSummary.android.importance, Importance.high);
      expect(pmSummary.android.priority, Priority.high);
      expect(pmSummary.title, S.current.Pmn_Summary(2));

      // Summary payload routes to MAL Messages inbox, not the hub screen.
      final route = NotificationRoute.parse(pmSummary.payload);
      expect(route?.kind, NotificationRouteKind.malMessages);
      expect(route?.sent, isFalse);

      // Hub summary remains intact and distinct.
      final hubSummary = pluginNotifier.buildSummarySpec(MalHubChannel.hub, shown);
      expect(hubSummary.id, hubSummaryId);
      expect(hubSummary.payload, MalHubPayload.screen);
      expect(hubSummary.android.channelId, 'mal_hub');

      // MalHubPayload.messageLink also understands NotificationPayload tracker-tagged formats.
      expect(
        MalHubPayload.messageLink(NotificationPayload.malMessages().encode()),
        const MalMessageLink(),
      );
      expect(
        MalHubPayload.messageLink(NotificationPayload.malMessage(42, threadId: 7).encode()),
        const MalMessageLink(id: 42, threadId: 7),
      );
    });
  });

  group('decoupled from airing master (NotificationGate)', () {
    test('PMs notify when airing master switch is OFF', () async {
      // Airing master explicitly OFF (subscribedAt == null).
      final prefs = await SharedPreferences.getInstance();
      final gate = NotificationGate(prefs, backend: _FakeGateBackend(granted: true));
      final notifier = _FakeNotifier();
      final api = _FakeMessagesApi(page: const MalMessagesPage([]));
      final watcher = MalMessagesWatcher(
        api: api,
        notifier: notifier,
        gate: gate,
        canRead: () => true,
      );
      final poller = MalHubMessagesPoller(
        hub: MalNotificationsHub(malSignedIn: () => false),
        notifier: notifier,
        readPrefs: () => const NotificationPreferences(), // airing master OFF!
        watcher: watcher,
      );

      expect(const NotificationPreferences().enabled, isFalse);
      await poller.poll(force: true); // baseline
      api.page = MalMessagesPage([_pm(30, from: 'Ren_99', subject: 'Hi', threadId: 90)]);
      await poller.poll(force: true);

      expect(notifier.shownByChannel[MalHubChannel.messages], hasLength(1));
      expect(notifier.shownByChannel[MalHubChannel.hub], isNull);
    });

    test('MalHubMessagesPoller default watcher is also decoupled from airing master', () async {
      final notifier = _FakeNotifier();
      final poller = MalHubMessagesPoller(
        hub: MalNotificationsHub(malSignedIn: () => false),
        notifier: notifier,
        readPrefs: () => const NotificationPreferences(), // airing master OFF!
        malSignedIn: () => true,
      );
      final savedApi = MalMessagesApi.instance;
      final api = _FakeMessagesApi(page: const MalMessagesPage([]));
      MalMessagesApi.instance = api;
      addTearDown(() => MalMessagesApi.instance = savedApi);

      await poller.poll(force: true); // baseline
      api.page = MalMessagesPage([_pm(31, from: 'Ren_99', subject: 'Still fires', threadId: 91)]);
      await poller.poll(force: true);

      expect(notifier.shownByChannel[MalHubChannel.messages], hasLength(1));
      poller.dispose();
    });

    test('honours NotificationGate switch, NotificationGate permission, and own push switch',
        () async {
      final prefs = await SharedPreferences.getInstance();
      final backend = _FakeGateBackend(granted: true);
      final gate = NotificationGate(prefs, backend: backend);
      final notifier = _FakeNotifier();
      final api = _FakeMessagesApi(page: const MalMessagesPage([]));
      final watcher = MalMessagesWatcher(
        api: api,
        notifier: notifier,
        gate: gate,
        canRead: () => true,
      );
      await watcher.check(); // baseline

      // 1. Global NotificationGate kill switch OFF -> blocked.
      await gate.setAllowed(false);
      api.page = MalMessagesPage([_pm(40, threadId: 100)]);
      expect(await watcher.check(), 0);

      // 2. Kill switch ON, OS permission denied -> blocked.
      backend.granted = false;
      await gate.setAllowed(true, requestPermission: false);
      api.page = MalMessagesPage([_pm(41, threadId: 101)]);
      expect(await watcher.check(), 0);

      // 3. Permission granted, PM push switch OFF -> blocked.
      backend.granted = true;
      await watcher.setPush(false);
      api.page = MalMessagesPage([_pm(42, threadId: 102)]);
      expect(await watcher.check(), 0);

      // 4. All ON -> notifies!
      await watcher.setPush(true);
      api.page = MalMessagesPage([_pm(43, threadId: 103)]);
      expect(await watcher.check(), 1);
    });

    test('default watcher without explicit gate checks NotificationGate.switchKey in prefs',
        () async {
      SharedPreferences.setMockInitialValues({NotificationGate.switchKey: false});
      final notifier = _FakeNotifier();
      final api = _FakeMessagesApi(page: const MalMessagesPage([]));
      final watcher = MalMessagesWatcher(
        api: api,
        notifier: notifier,
        canRead: () => true,
      );
      await watcher.check();
      api.page = MalMessagesPage([_pm(50, threadId: 110)]);
      expect(await watcher.check(), 0);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(NotificationGate.switchKey, true);
      api.page = MalMessagesPage([_pm(51, threadId: 111)]);
      expect(await watcher.check(), 1);
    });
  });

  group('cancelling notifications when thread is read', () {
    test('next poll cancels thread notification when message is seen read on MAL, then summary',
        () async {
      final notifier = _FakeNotifier();
      final api = _FakeMessagesApi(page: const MalMessagesPage([]));
      final watcher = MalMessagesWatcher(api: api, notifier: notifier, canRead: () => true);
      await watcher.check(); // baseline

      api.page = MalMessagesPage([
        _pm(60, from: 'Ren_99', subject: 'A', threadId: 200),
        _pm(61, from: 'Aki', subject: 'B', threadId: 201),
      ]);
      expect(await watcher.check(), 2);

      // Message 60 is now read on MAL, 61 is still unread.
      api.page = MalMessagesPage([
        _pm(60, from: 'Ren_99', subject: 'A', threadId: 200, read: true),
        _pm(61, from: 'Aki', subject: 'B', threadId: 201, read: false),
      ]);
      expect(await watcher.check(), 0);
      expect(notifier.cancelled, contains(messageNotificationId(threadId: 200)));
      expect(notifier.cancelled, isNot(contains(messageNotificationId(threadId: 201))));
      expect(notifier.cancelled, isNot(contains(messagesSummaryId)));

      // Message 61 is now also read on MAL -> thread 201 and summary both cancelled.
      api.page = MalMessagesPage([
        _pm(60, from: 'Ren_99', subject: 'A', threadId: 200, read: true),
        _pm(61, from: 'Aki', subject: 'B', threadId: 201, read: true),
      ]);
      expect(await watcher.check(), 0);
      expect(notifier.cancelled, contains(messageNotificationId(threadId: 201)));
      expect(notifier.cancelled, contains(messagesSummaryId));
    });

    test('does not cancel thread notification if another unread message remains in same thread',
        () async {
      final notifier = _FakeNotifier();
      final api = _FakeMessagesApi(page: const MalMessagesPage([]));
      final watcher = MalMessagesWatcher(api: api, notifier: notifier, canRead: () => true);
      await watcher.check();

      api.page = MalMessagesPage([
        _pm(71, from: 'Ren_99', subject: 'Re: A', threadId: 210),
        _pm(70, from: 'Ren_99', subject: 'A', threadId: 210),
      ]);
      expect(await watcher.check(), 1);

      // 70 read, 71 still unread in same thread 210.
      api.page = MalMessagesPage([
        _pm(71, from: 'Ren_99', subject: 'Re: A', threadId: 210, read: false),
        _pm(70, from: 'Ren_99', subject: 'A', threadId: 210, read: true),
      ]);
      expect(await watcher.check(), 0);
      expect(notifier.cancelled, isNot(contains(messageNotificationId(threadId: 210))));
    });

    testWidgets('opening MalMessageThreadScreen cancels the thread notification', (tester) async {
      final notifier = _FakeNotifier();
      final session = MalWebSession(
        cookies: _FakeCookies('MALSESSIONID=abc; is_logged_in=1'),
        platformSupported: true,
      );
      await tester.runAsync(() => session.captureFromWebView(username: 'me'));

      final msg = _pm(80, from: 'Ren_99', subject: 'Club night', threadId: 300);
      final api = _FakeMessagesApi(
        client: MalWebClient(session: session, minGap: Duration.zero),
        page: const MalMessagesPage([]),
      );
      final watcher = MalMessagesWatcher(api: api, notifier: notifier, canRead: () => true);
      await tester.runAsync(() async {
        await watcher.check();
        api.page = MalMessagesPage([msg]);
        expect(await watcher.check(), 1);
      });

      await tester.pumpWidget(_testApp(MalMessageThreadScreen(
        message: msg,
        api: api,
        session: session,
        watcher: watcher,
      )));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(notifier.cancelled, contains(messageNotificationId(threadId: 300)));
      expect(notifier.cancelled, contains(messagesSummaryId));
    });

    testWidgets('tapping an unread MalMessageTile cancels the thread notification', (tester) async {
      final notifier = _FakeNotifier();
      final msg = _pm(85, from: 'Aki', subject: 'Hi', threadId: 305);
      final api = _FakeMessagesApi(page: const MalMessagesPage([]));
      final watcher = MalMessagesWatcher(api: api, notifier: notifier, canRead: () => true);
      await tester.runAsync(() async {
        await watcher.check();
        api.page = MalMessagesPage([msg]);
        expect(await watcher.check(), 1);
      });

      var tapped = false;
      await tester.pumpWidget(_testApp(MalMessageTile(
        message: msg,
        watcher: watcher,
        onTap: () => tapped = true,
      )));
      await tester.tap(find.byType(MalMessageTile));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();

      expect(tapped, isTrue);
      expect(notifier.cancelled, contains(messageNotificationId(threadId: 305)));
      expect(notifier.cancelled, contains(messagesSummaryId));
    });
  });

  group('fast foreground polling & F-31c cleanup', () {
    test('default foreground PM pollInterval is 3 minutes (within 2-5 min)', () {
      final watcher = MalMessagesWatcher();
      expect(watcher.pollInterval, const Duration(minutes: 3));
      expect(watcher.pollInterval >= const Duration(minutes: 2), isTrue);
      expect(watcher.pollInterval <= const Duration(minutes: 5), isTrue);
      watcher.dispose();
    });

    testWidgets('fast PM foreground timer fires independently of 30-min hub poll and pauses in background',
        (tester) async {
      var now = DateTime.utc(2026, 12, 6, 12, 0);
      final notifier = _FakeNotifier();
      final session = MalWebSession(
        cookies: _FakeCookies('MALSESSIONID=abc; is_logged_in=1'),
        platformSupported: true,
      );
      expect(await session.captureFromWebView(username: 'me'), isTrue);
      expect(session.isConnected, isTrue);
      final hubApi = _FakeHubApi(client: MalWebClient(session: session, minGap: Duration.zero));
      final hub = MalNotificationsHub(
        api: hubApi,
        session: session,
        malSignedIn: () => true,
        malUsername: () => 'me',
        clock: () => now,
      );
      final prefs = await SharedPreferences.getInstance();
      final pmApi = _FakeMessagesApi(page: const MalMessagesPage([]));
      final watcher = MalMessagesWatcher(
        api: pmApi,
        notifier: notifier,
        canRead: () => true,
        storage: () async => prefs,
        clock: () => now,
        pollInterval: const Duration(minutes: 3),
        firstDelay: const Duration(seconds: 5),
        resumeDelay: const Duration(seconds: 2),
      );
      final poller = MalHubMessagesPoller(
        hub: hub,
        notifier: notifier,
        readPrefs: () => const NotificationPreferences(),
        storage: () async => prefs,
        clock: () => now,
        malSignedIn: () => true,
        interval: const Duration(minutes: 30),
        firstDelay: const Duration(seconds: 5),
        watcher: watcher,
      );

      await poller.start();
      expect(poller.isStarted, isTrue);
      expect(watcher.isStarted, isTrue);
      expect(hub.onItemsRead, isNotNull);

      // Initial startup poll at 5s: 1 hub fetch, 1 PM inbox read.
      now = now.add(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(hubApi.fetches, 1);
      expect(pmApi.inboxReads, 1);

      // 3 min later: fast PM timer fires, hub does NOT poll yet.
      now = now.add(const Duration(minutes: 3));
      await tester.pump(const Duration(minutes: 3));
      expect(hubApi.fetches, 1);
      expect(pmApi.inboxReads, 2);

      // Another 3 min later: fast PM timer fires again, hub still at 1.
      now = now.add(const Duration(minutes: 3));
      await tester.pump(const Duration(minutes: 3));
      expect(hubApi.fetches, 1);
      expect(pmApi.inboxReads, 3);

      // Background app -> timers paused; 10 min pass with zero reads.
      poller.didChangeAppLifecycleState(AppLifecycleState.paused);
      watcher.didChangeAppLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 10));
      await tester.pump(const Duration(minutes: 10));
      expect(hubApi.fetches, 1);
      expect(pmApi.inboxReads, 3);

      // Resume after 10 min (> 3 min PM interval, < 30 min hub interval):
      // PM watcher checks promptly (resumeDelay = 2s), hub still waits!
      poller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      watcher.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 3));
      expect(pmApi.inboxReads, 4);
      expect(hubApi.fetches, 1);

      // stop() clears timers, lifecycle observers, and hub.onItemsRead (F-31c).
      poller.stop();
      expect(poller.isStarted, isFalse);
      expect(watcher.isStarted, isFalse);
      expect(hub.onItemsRead, isNull);

      // No further polls after stop().
      now = now.add(const Duration(minutes: 40));
      await tester.pump(const Duration(minutes: 40));
      expect(pmApi.inboxReads, 4);
      expect(hubApi.fetches, 1);

      poller.dispose();
      watcher.dispose();
    });
  });

  group('sessionState ValueNotifier', () {
    test('transitions cleanly across unknown, missing, expired, ok, and sign-out', () async {
      final notifier = _FakeNotifier();
      var signedIn = true;
      final api = _FakeMessagesApi(page: const MalMessagesPage([]));
      final watcher = MalMessagesWatcher(
        api: api,
        notifier: notifier,
        canRead: () => signedIn,
      );
      final states = <MalPmSessionState>[];
      watcher.sessionState.addListener(() => states.add(watcher.sessionState.value));

      expect(watcher.sessionState.value, MalPmSessionState.unknown);

      // Missing MAL web session -> missing.
      api.inboxError = const MalWebNoSession();
      expect(await watcher.check(), 0);
      expect(watcher.sessionState.value, MalPmSessionState.missing);

      // Expired MAL web session -> expired.
      api.inboxError = const MalWebSessionExpired();
      expect(await watcher.check(), 0);
      expect(watcher.sessionState.value, MalPmSessionState.expired);

      // Reconnected & inbox succeeds -> ok.
      api.inboxError = null;
      expect(await watcher.check(), 0);
      expect(watcher.sessionState.value, MalPmSessionState.ok);

      // Transient network error preserves ok state.
      api.inboxError = Exception('temporary timeout');
      expect(await watcher.check(), 0);
      expect(watcher.sessionState.value, MalPmSessionState.ok);

      // Signed out of MAL OAuth -> resets to unknown.
      signedIn = false;
      expect(await watcher.check(), 0);
      expect(watcher.sessionState.value, MalPmSessionState.unknown);

      expect(states, [
        MalPmSessionState.missing,
        MalPmSessionState.expired,
        MalPmSessionState.ok,
        MalPmSessionState.unknown,
      ]);
      watcher.dispose();
    });
  });

  group('l10n strings (EN & FR)', () {
    test('EN and FR translations load cleanly with matching placeholders', () async {
      await S.load(const Locale('en'));
      expect(S.current.Pmn_Summary(1), '1 new message');
      expect(S.current.Pmn_Summary(3), '3 new messages');
      expect(S.current.Pmn_Session_Missing, isNotEmpty);
      expect(S.current.Pmn_Session_Expired, isNotEmpty);
      expect(S.current.Pmn_Reconnect, 'Reconnect');

      await S.load(const Locale('fr', 'FR'));
      expect(S.current.Pmn_Summary(1), '1 nouveau message');
      expect(S.current.Pmn_Summary(3), '3 nouveaux messages');
      expect(S.current.Pmn_Session_Missing, isNotEmpty);
      expect(S.current.Pmn_Session_Expired, isNotEmpty);
      expect(S.current.Pmn_Reconnect, 'Reconnecter');
    });
  });
}
