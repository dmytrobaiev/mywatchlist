import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_conversations.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_messages_api.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mywatchlist/data/services/notifications/mal_hub.dart';
import 'package:mywatchlist/data/services/notifications/mal_hub_texts.dart';
import 'package:mywatchlist/data/services/notifications/notification_backend.dart' show PluginNotificationBackend;
import 'package:mywatchlist/data/services/notifications/notification_gate.dart' show NotificationGate;

/// Payloads of the hub's system notifications: `malhub:<item id>|<target url>`; a friend
/// update has no item id, a group summary is `malhub:` alone (opens the screen).
abstract final class MalHubPayload {
  static const String prefix = 'malhub:';

  static String item(MalNotificationItem i) => '$prefix${i.id}|${i.targetUrl ?? ''}';
  static String friend(FriendActivity a) => '$prefix|${a.link}';
  static const String screen = prefix;

  /// A private message: no hub item, the message's page on MAL (with its thread when known).
  static String message(MalMessage m) =>
      '$prefix|${m.url}${m.threadId != null ? '&threadid=${m.threadId}' : ''}';

  static bool isHub(String? payload) => payload != null && payload.startsWith(prefix);

  /// The MAL messages page a hub payload points to (a thread, the inbox or the sent box);
  /// null for any other payload. These open in the app, not in the browser.
  static MalMessageLink? messageLink(String? payload) => MalMessageLink.parse(parse(payload)?.url);

  /// The item id and the url of a hub payload (both may be null); null when not one.
  static ({String? id, String? url})? parse(String? payload) {
    if (!isHub(payload)) return null;
    final rest = payload!.substring(prefix.length);
    final bar = rest.indexOf('|');
    final id = bar < 0 ? rest : rest.substring(0, bar);
    final url = bar < 0 ? '' : rest.substring(bar + 1);
    return (id: id.isEmpty ? null : id, url: url.isEmpty ? null : url);
  }
}

/// A `mymessages.php` link of MAL: `go=read&id=<id>[&f=1][&threadid=<t>]` is a thread
/// ([id] set, [sent] with `f=1`), no `go` is the inbox, `go=sent` the sent box. Compose
/// (`go=send`) and other pages are not one.
@immutable
class MalMessageLink {
  const MalMessageLink({this.id, this.sent = false, this.threadId});

  /// The message; null for a box.
  final int? id;
  final bool sent;
  final int? threadId;

  bool get isThread => id != null;

  static MalMessageLink? parse(String? url) {
    final uri = url == null ? null : Uri.tryParse(url.trim());
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    if (host.isNotEmpty && host != 'myanimelist.net' && host != 'www.myanimelist.net') return null;
    if (uri.path != '/mymessages.php') return null;
    final q = uri.queryParameters;
    final go = q['go'] ?? '';
    switch (go) {
      case '':
        return const MalMessageLink();
      case 'sent':
        return const MalMessageLink(sent: true);
      case 'read':
        final id = int.tryParse(q['id'] ?? '');
        if (id == null || id <= 0) return null;
        return MalMessageLink(id: id, sent: q['f'] == '1', threadId: int.tryParse(q['threadid'] ?? ''));
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is MalMessageLink && other.id == id && other.sent == sent && other.threadId == threadId;

  @override
  int get hashCode => Object.hash(id, sent, threadId);

  @override
  String toString() => 'MalMessageLink(id: $id, sent: $sent, threadId: $threadId)';
}

/// Which Android channel a system notification goes to.
enum MalHubChannel {
  hub('mal_hub'),
  friends('mal_friends_activity'),

  /// Private messages: high importance, chat style, one notification per conversation (#352).
  messages('mal_messages');

  const MalHubChannel(this.id);
  final String id;
}

/// One system notification of the hub, text already translated.
@immutable
class HubSystemNotification {
  const HubSystemNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.payload,
    this.sender,
    this.avatarUrl,
  });

  final int id;
  final String title;
  final String body;
  final String payload;

  /// The person who wrote it (private messages), shown in the chat style.
  final String? sender;
  final String? avatarUrl;
}

/// Stable 28-bit hash (FNV-1a), so a notification id survives app restarts.
int _fnv(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash & 0x0FFFFFFF;
}

/// System notification ids: far above the airing reminders (`malId * 8 + slot`).
int hubNotificationId(String itemId) => 0x40000000 | _fnv('hub:$itemId');
int friendNotificationId(String key) => 0x50000000 | _fnv('friend:$key');
const int hubSummaryId = 0x3FFFFFF0;
const int friendsSummaryId = 0x3FFFFFF1;

/// The part of the notification plugin the poller uses (a fake in tests).
abstract class MalHubNotifier {
  bool get isSupported;

  /// The system lets the app show notifications.
  Future<bool> allowed();

  /// Shows [notifications] in one Android group of [channel], with a summary when there
  /// are several.
  Future<void> show(MalHubChannel channel, List<HubSystemNotification> notifications);

  Future<void> cancel(int id);
}

/// [MalHubNotifier] on `flutter_local_notifications` (Android). The plugin is initialised by
/// `NotificationService.init`, whose tap handler receives these payloads too.
class PluginMalHubNotifier implements MalHubNotifier {
  PluginMalHubNotifier([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  static const String groupHub = 'com.teen.mywatchlist.MAL_HUB';
  static const String groupFriends = 'com.teen.mywatchlist.MAL_FRIENDS';

  @override
  bool get isSupported => !kIsWeb && Platform.isAndroid;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<bool> allowed() async {
    if (!isSupported) return false;
    return await _android?.areNotificationsEnabled() ?? false;
  }

  static const String groupMessages = 'com.teen.mywatchlist.MAL_MESSAGES';

  /// The picture of [url] for a chat notification, null when it cannot be read quickly.
  static Future<Uint8List?> _avatar(String? url) async {
    if (url == null || url.isEmpty) return null;
    try {
      final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 5));
      return response.statusCode == 200 ? response.bodyBytes : null;
    } catch (_) {
      return null;
    }
  }

  /// Private messages like a chat app: high importance (heads-up), the sender's name and
  /// picture (MessagingStyle), one notification per conversation, which a newer message
  /// replaces.
  Future<void> _showMessages(List<HubSystemNotification> notifications) async {
    final s = S.current;
    for (final n in notifications) {
      final avatar = await _avatar(n.avatarUrl);
      final sender = Person(
        name: n.sender ?? n.title,
        key: n.sender,
        icon: avatar == null ? null : ByteArrayAndroidIcon(avatar),
      );
      await _plugin.show(
        id: n.id,
        title: n.title,
        body: n.body,
        payload: n.payload,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            MalHubChannel.messages.id,
            s.Pmn_Channel,
            channelDescription: s.Pmn_Channel_Desc,
            icon: PluginNotificationBackend.smallIcon,
            importance: Importance.high,
            priority: Priority.high,
            groupKey: groupMessages,
            category: AndroidNotificationCategory.message,
            styleInformation: MessagingStyleInformation(
              const Person(name: 'Me'),
              conversationTitle: n.sender,
              messages: [Message(n.body, DateTime.now(), sender)],
            ),
          ),
        ),
      );
    }
  }

  @override
  Future<void> show(MalHubChannel channel, List<HubSystemNotification> notifications) async {
    if (!isSupported || notifications.isEmpty) return;
    if (channel == MalHubChannel.messages) return _showMessages(notifications);
    final s = S.current;
    final hub = channel == MalHubChannel.hub;
    final name = hub ? s.Mn_Channel_Hub : s.Mn_Channel_Friends;
    final description = hub ? s.Mn_Channel_Hub_Desc : s.Mn_Channel_Friends_Desc;
    final group = hub ? groupHub : groupFriends;
    for (final n in notifications) {
      await _plugin.show(
        id: n.id,
        title: n.title,
        body: n.body,
        payload: n.payload,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channel.id,
            name,
            channelDescription: description,
            icon: PluginNotificationBackend.smallIcon,
            groupKey: group,
            category: AndroidNotificationCategory.social,
            styleInformation: BigTextStyleInformation(n.body, contentTitle: n.title),
          ),
        ),
      );
    }
    if (notifications.length < 2) return;
    final summary = hub ? s.Mn_Summary(notifications.length) : s.Mn_Friends_Summary(notifications.length);
    await _plugin.show(
      id: hub ? hubSummaryId : friendsSummaryId,
      title: summary,
      body: notifications.first.title,
      payload: MalHubPayload.screen,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          name,
          channelDescription: description,
          icon: PluginNotificationBackend.smallIcon,
          groupKey: group,
          setAsGroupSummary: true,
          styleInformation: InboxStyleInformation(
            [for (final n in notifications.take(6)) n.title],
            contentTitle: summary,
          ),
        ),
      ),
    );
  }

  @override
  Future<void> cancel(int id) async {
    if (!isSupported) return;
    await _plugin.cancel(id: id);
  }
}

/// Polls MAL's notification hub (and, less often, the friends' activity) while the app runs,
/// and raises a system notification for each new unread item.
///
/// Battery: one page every [interval] (30 min) only while the app is in the foreground, a
/// check when it comes back if one is due, friends' feeds every [friendsInterval] (3 h). An
/// item is notified once (ids kept in SharedPreferences); the first run only notifies the
/// unread items of the last [firstRunWindow]. System notifications follow the master switch
/// of the notification settings, the system permission and the screen's own switches.
class MalHubPoller with WidgetsBindingObserver {
  MalHubPoller({
    MalNotificationsHub? hub,
    MalHubNotifier? notifier,
    NotificationPreferences Function()? readPrefs,
    Future<SharedPreferences> Function()? storage,
    DateTime Function()? clock,
    bool Function()? malSignedIn,
    this.interval = const Duration(minutes: 30),
    this.friendsInterval = const Duration(hours: 3),
    this.firstDelay = const Duration(seconds: 5),
    this.firstRunWindow = const Duration(days: 3),
    this.friendsWindow = const Duration(days: 7),
    this.maxPerRun = 10,
  })  : _hub = hub,
        _notifier = notifier ?? PluginMalHubNotifier(),
        _readPrefs = readPrefs ?? (() => Preferences.current.notifications),
        _storage = storage ?? SharedPreferences.getInstance,
        _clock = clock ?? DateTime.now,
        _malSignedIn =
            malSignedIn ?? (() => UserManager.instance.isAuthenticated(AccountType.myanimelist));

  static MalHubPoller instance = MalHubPoller();

  static const String seenKey = 'mal_hub_seen_v1';
  static const String shownKey = 'mal_hub_shown_v1';
  static const String lastPollKey = 'mal_hub_last_poll_v1';
  static const String unreadKey = 'mal_hub_unread_v1';
  static const String friendsSeenKey = 'mal_friends_seen_v1';
  static const String friendsLastPollKey = 'mal_friends_last_poll_v1';
  static const String pushHubKey = 'mal_hub_push_v1';
  static const String pushFriendsKey = 'mal_friends_push_v1';

  final MalNotificationsHub? _hub;
  final MalHubNotifier _notifier;
  final NotificationPreferences Function() _readPrefs;
  final Future<SharedPreferences> Function() _storage;
  final DateTime Function() _clock;
  final bool Function() _malSignedIn;

  final Duration interval;
  final Duration friendsInterval;
  final Duration firstDelay;
  final Duration firstRunWindow;
  final Duration friendsWindow;
  final int maxPerRun;

  MalNotificationsHub get hub => _hub ?? MalNotificationsHub.instance;
  MalHubNotifier get notifier => _notifier;

  /// The screen's switches (both on by default).
  final ValueNotifier<bool> pushHub = ValueNotifier<bool>(true);
  final ValueNotifier<bool> pushFriends = ValueNotifier<bool>(true);

  Timer? _timer;
  bool _started = false;
  bool _foreground = true;
  Future<void>? _polling;

  bool get isStarted => _started;

  /// The storage, read again from disk: the background job writes the same keys from another
  /// isolate, and a stale copy would notify its items a second time and drop its seen ids.
  Future<SharedPreferences> _fresh() async {
    final prefs = await _storage();
    try {
      await prefs.reload();
    } catch (_) {}
    return prefs;
  }

  /// Starts polling (called once by `NotificationService.init`). The bell shows the last known
  /// unread count at once, and the first round, [firstDelay] later, reads the hub whatever the
  /// time of the last poll (the background job may have polled a minute ago, which does not
  /// fill this process' hub). Never throws.
  Future<void> start() async {
    if (_started || !_notifier.isSupported) return;
    _started = true;
    try {
      final prefs = await _fresh();
      pushHub.value = prefs.getBool(pushHubKey) ?? true;
      pushFriends.value = prefs.getBool(pushFriendsKey) ?? true;
      restoreUnread(prefs);
    } catch (_) {}
    hub.onItemsRead = _cancelShown;
    WidgetsBinding.instance.addObserver(this);
    _schedule(firstDelay, forceHub: true);
  }

  /// Puts the unread count saved by the last hub poll on the bell while the hub has not been
  /// read in this process (a MyAnimeList account must be signed in).
  @visibleForTesting
  void restoreUnread(SharedPreferences prefs) {
    if (!_malSignedIn() || hub.loadedAt != null || hub.unread.value != 0) return;
    final saved = prefs.getInt(unreadKey) ?? 0;
    if (saved > 0) hub.unread.value = saved;
  }

  Future<void> setPushHub(bool value) => _setSwitch(pushHub, pushHubKey, value);
  Future<void> setPushFriends(bool value) => _setSwitch(pushFriends, pushFriendsKey, value);

  Future<void> _setSwitch(ValueNotifier<bool> notifier, String key, bool value) async {
    notifier.value = value;
    try {
      await (await _storage()).setBool(key, value);
    } catch (_) {}
  }

  void _schedule(Duration delay, {bool forceHub = false}) {
    _timer?.cancel();
    if (!_foreground) return;
    _timer = Timer(delay, () async {
      await poll(forceHub: forceHub);
      _schedule(interval);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _foreground = true;
        unawaited(_resume());
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _foreground = false;
        _timer?.cancel();
        _timer = null;
      case AppLifecycleState.inactive:
        break;
    }
  }

  Future<void> _resume() async {
    final last = await _readTime(lastPollKey);
    final since = last == null ? interval : _clock().difference(last);
    final wait = since >= interval ? const Duration(seconds: 5) : interval - since;
    _schedule(wait);
  }

  /// One polling round: the hub when due (or [force] / [forceHub]), then the friends when due
  /// (or [force]). The background job passes [forceHub]: its own period is the hub's, while
  /// the friends' pages (up to 40 feeds) keep their [friendsInterval]. Calls made during a
  /// round share it. Never throws.
  Future<void> poll({bool force = false, bool forceHub = false}) =>
      _polling ??= _poll(force, forceHub || force).whenComplete(() => _polling = null);

  Future<void> _poll(bool force, bool forceHub) async {
    try {
      final now = _clock();
      await _fresh();
      final last = await _readTime(lastPollKey);
      if (forceHub || last == null || now.difference(last) >= interval - const Duration(minutes: 1)) {
        await pollHub();
      }
      final lastFriends = await _readTime(friendsLastPollKey);
      if (force || lastFriends == null || now.difference(lastFriends) >= friendsInterval) {
        await pollFriends();
      }
    } catch (e) {
      debugPrint('MAL hub poll: $e');
    }
  }

  bool get _mayNotify => _readPrefs().enabled;

  /// Reads the hub and notifies its new unread items. Returns how many were notified.
  Future<int> pollHub() async {
    final feed = await hub.refresh(quiet: true);
    final prefs = await _fresh();
    if (feed == null) return 0;
    await prefs.setInt(lastPollKey, _clock().millisecondsSinceEpoch);
    final all = feed.all;
    await prefs.setInt(unreadKey, all.where((i) => !i.isRead).length);
    final stored = prefs.getStringList(seenKey);
    final seen = {...?stored};
    final first = stored == null;
    final now = _clock();

    // Items read elsewhere (MAL's website, another device): their system notification goes.
    final shown = {...?prefs.getStringList(shownKey)};
    final readNow = {for (final i in all) if (i.isRead && shown.contains(i.id)) i.id};
    if (readNow.isNotEmpty) await _cancelShown(readNow, prefs: prefs);

    final fresh = [
      for (final i in all)
        if (!i.isRead &&
            !seen.contains(i.id) &&
            (!first || (i.createdAt != null && now.difference(i.createdAt!) <= firstRunWindow)))
          i,
    ];
    await prefs.setStringList(seenKey, _capped([for (final i in all) i.id, ...seen], 400));
    if (fresh.isEmpty || !pushHub.value || !_mayNotify || !await _notifier.allowed()) return 0;
    final picked = fresh.take(maxPerRun).toList();
    final notifications = [
      for (final i in picked)
        () {
          final words = describeMalNotification(i);
          return HubSystemNotification(
            id: hubNotificationId(i.id),
            title: words.headline,
            body: words.detail ?? '',
            payload: MalHubPayload.item(i),
          );
        }(),
    ];
    await _notifier.show(MalHubChannel.hub, notifications);
    final nowShown = {...{for (final i in picked) i.id}, ...shown.difference(readNow)};
    await prefs.setStringList(shownKey, _capped(nowShown, 100));
    return notifications.length;
  }

  /// Reads the friends' feeds and notifies the titles they started, completed or dropped
  /// since the last check. The first check only remembers what is there. Returns how many were notified.
  Future<int> pollFriends() async {
    if (!pushFriends.value || !_mayNotify) return 0;
    final rows = await hub.loadActivity(force: true, quiet: true);
    final prefs = await _fresh();
    if (rows == null) return 0;
    await prefs.setInt(friendsLastPollKey, _clock().millisecondsSinceEpoch);
    final stored = prefs.getStringList(friendsSeenKey);
    final seen = {...?stored};
    await prefs.setStringList(friendsSeenKey, _capped([for (final r in rows) r.key, ...seen], 1500));
    if (stored == null) return 0;
    final now = _clock();
    final fresh = [
      for (final r in rows)
        if (r.isNews &&
            !seen.contains(r.key) &&
            r.date != null &&
            now.difference(r.date!) <= friendsWindow)
          r,
    ];
    if (fresh.isEmpty || !await _notifier.allowed()) return 0;
    final s = S.current;
    final notifications = [
      for (final r in fresh.take(maxPerRun))
        HubSystemNotification(
          id: friendNotificationId(r.key),
          title: r.isDropped
              ? s.Mn_Friend_Dropped(r.friend, r.title)
              : r.isCompleted
                  ? s.Mn_Friend_Completed(r.friend, r.title)
                  : s.Pc_Friend_Started(r.friend, r.title),
          body: friendProgressLabel(r, s) ?? '',
          payload: MalHubPayload.friend(r),
        ),
    ];
    await _notifier.show(MalHubChannel.friends, notifications);
    return notifications.length;
  }

  Future<void> _cancelShown(Iterable<String> ids, {SharedPreferences? prefs}) async {
    try {
      for (final id in ids) {
        await _notifier.cancel(hubNotificationId(id));
      }
      final store = prefs ?? await _storage();
      final shown = {...?store.getStringList(shownKey)}..removeAll(ids);
      await store.setStringList(shownKey, shown.toList());
      if (shown.isEmpty) await _notifier.cancel(hubSummaryId);
    } catch (e) {
      debugPrint('MAL hub cancel: $e');
    }
  }

  Future<DateTime?> _readTime(String key) async {
    try {
      final ms = (await _storage()).getInt(key);
      return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    } catch (_) {
      return null;
    }
  }

  static List<String> _capped(Iterable<String> ids, int max) {
    final out = <String>[];
    final seen = <String>{};
    for (final id in ids) {
      if (seen.add(id)) out.add(id);
      if (out.length >= max) break;
    }
    return out;
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    if (_started) WidgetsBinding.instance.removeObserver(this);
    _started = false;
  }
}

// ---------------------------------------------------------------------------------------------
// MAL private messages in the poller
// ---------------------------------------------------------------------------------------------

/// Looks at the first page of the MAL inbox, refreshes the unread count of the badges and
/// raises a phone notification for each unread message not seen before.
class MalMessagesWatcher {
  MalMessagesWatcher({
    MalMessagesApi? api,
    MalHubNotifier? notifier,
    FutureOr<bool> Function()? mayNotify,
    bool Function()? canRead,
    Future<SharedPreferences> Function()? storage,
    this.maxPerRun = 5,
  })  : _api = api,
        _notifier = notifier,
        _mayNotify = mayNotify ?? _gateOpen,
        _canRead = canRead ?? (() => UserManager.instance.isAuthenticated(AccountType.myanimelist)),
        _storage = storage ?? SharedPreferences.getInstance;

  static MalMessagesWatcher instance = MalMessagesWatcher();

  /// Private messages follow their own switch and the app-wide "allow notifications" gate,
  /// never the episode reminders' switch (#352).
  static FutureOr<bool> _gateOpen() async {
    try {
      return (await NotificationGate.shared()).switchOn;
    } catch (_) {
      return true;
    }
  }

  /// The notification of [m]'s conversation: one per thread, a newer message replaces it.
  static int notificationIdOf(MalMessage m) => idFor(messageId: m.id, threadId: m.threadId);

  static int idFor({required int messageId, int? threadId}) =>
      0x60000000 | ((threadId ?? messageId) & 0x0FFFFFFF);

  /// Removes the notification of a conversation: it was opened, so it is read.
  Future<void> cancelThread({required int messageId, int? threadId}) async {
    try {
      await notifier.cancel(idFor(messageId: messageId, threadId: threadId));
    } catch (_) {}
  }

  static const String seenKey = 'mal_pm_seen_v1';
  static const String pushKey = 'mal_pm_push_v1';

  final MalMessagesApi? _api;
  final MalHubNotifier? _notifier;
  final FutureOr<bool> Function() _mayNotify;
  final bool Function() _canRead;
  final Future<SharedPreferences> Function() _storage;
  final int maxPerRun;

  /// The settings switch (on by default).
  final ValueNotifier<bool> push = ValueNotifier<bool>(true);

  Future<int>? _checking;

  /// Longest time between two reads of the sent box by [check].
  static const Duration sentEvery = Duration(minutes: 15);
  String? _inboxShape;
  DateTime? _sentAt;

  MalMessagesApi get api => _api ?? MalMessagesApi.instance;
  MalHubNotifier get notifier => _notifier ?? MalHubPoller.instance.notifier;

  Future<void> load() async {
    try {
      push.value = (await _storage()).getBool(pushKey) ?? true;
    } catch (_) {}
  }

  Future<void> setPush(bool value) async {
    push.value = value;
    try {
      await (await _storage()).setBool(pushKey, value);
    } catch (_) {}
  }

  /// One look at the inbox; calls made during a look share it. Returns how many messages
  /// were notified. Never throws.
  Future<int> check() => _checking ??= _check().whenComplete(() => _checking = null);

  Future<int> _check() async {
    try {
      if (!_canRead()) return 0;
      final page = await api.inbox(); // also refreshes MalMessagesApi.unread
      // The conversations too, so the messages screen opens on them (one page of each box,
      // added to what the list kept). Reading a box does not mark anything read. The sent box
      // changes when the user writes: it is read when the inbox moved (a reply is likely) or
      // after [sentEvery]; otherwise the kept conversations give the sent rows. With nothing
      // kept (caches cleared, another user), it is read.
      final shape = [for (final m in page.messages) '${m.id}:${m.isRead}'].join(',');
      final now = DateTime.now();
      final lastSent = _sentAt;
      final readSent = shape != _inboxShape ||
          lastSent == null ||
          now.difference(lastSent) >= sentEvery ||
          MalConversationsCache.list == null;
      _inboxShape = shape;
      if (readSent) _sentAt = now;
      try {
        await MalConversationsSource(api: api)
            .load(pages: 1, merge: true, firstInbox: page, readSent: readSent);
      } catch (e) {
        debugPrint('MAL conversations in the background: $e');
      }
      final prefs = await _storage();
      // The background job writes the same list from another isolate.
      try {
        await prefs.reload();
      } catch (_) {}
      final stored = prefs.getStringList(seenKey);
      final seen = {...?stored};
      final ids = [for (final m in page.messages) '${m.id}'];
      await prefs.setStringList(seenKey, {...ids, ...seen}.take(200).toList());
      // The first look only remembers what is there.
      if (stored == null) return 0;
      final fresh = [
        for (final m in page.messages)
          if (!m.isRead && !seen.contains('${m.id}')) m,
      ];
      if (fresh.isEmpty || !push.value || !await _mayNotify() || !await notifier.allowed()) return 0;
      final s = S.current;
      // One per conversation: the newest message of each thread (the page is newest first).
      final threads = <int>{};
      final notifications = [
        for (final m in fresh)
          if (threads.add(notificationIdOf(m)))
            HubSystemNotification(
              id: notificationIdOf(m),
              title: s.Mhw_Message_From(m.counterpart),
              body: m.preview.isNotEmpty ? '${m.subject}\n${m.preview}' : m.subject,
              payload: MalHubPayload.message(m),
              sender: m.counterpart,
              avatarUrl: m.avatarUrl,
            ),
      ].take(maxPerRun).toList();
      await notifier.show(MalHubChannel.messages, notifications);
      return notifications.length;
    } catch (e) {
      debugPrint('MAL messages check: $e');
      return 0;
    }
  }
}

/// [MalHubPoller] that also looks at the private messages each time it polls (every 30
/// minutes in the app, and in the background job).
class MalHubMessagesPoller extends MalHubPoller {
  MalHubMessagesPoller({
    super.hub,
    super.notifier,
    NotificationPreferences Function()? readPrefs,
    Future<SharedPreferences> Function()? storage,
    super.clock,
    super.malSignedIn,
    MalMessagesWatcher? watcher,
  })  : _watcher = watcher,
        _readPrefsForWatcher = readPrefs ?? (() => Preferences.current.notifications),
        _store = storage ?? SharedPreferences.getInstance,
        super(readPrefs: readPrefs ?? (() => Preferences.current.notifications), storage: storage);

  final MalMessagesWatcher? _watcher;
  final NotificationPreferences Function() _readPrefsForWatcher;
  final Future<SharedPreferences> Function() _store;

  late final MalMessagesWatcher watcher = _watcher ??
      (identical(MalHubPoller.instance, this)
          ? MalMessagesWatcher.instance
          : MalMessagesWatcher(
              notifier: notifier,
              mayNotify: () => _readPrefsForWatcher().enabled,
              storage: _store,
            ));

  /// Reads the three switches from [prefs] (the background isolate does not run [start]).
  Future<void> loadSwitches(SharedPreferences prefs) async {
    pushHub.value = prefs.getBool(MalHubPoller.pushHubKey) ?? true;
    pushFriends.value = prefs.getBool(MalHubPoller.pushFriendsKey) ?? true;
    watcher.push.value = prefs.getBool(MalMessagesWatcher.pushKey) ?? true;
  }

  @override
  Future<void> start() async {
    await watcher.load();
    await super.start();
    // The app starts in the foreground (no resume event): read the inbox often from now on.
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _messagesTimer ??= Timer.periodic(messagesInterval, (_) => watcher.check());
    }
  }

  @override
  Future<void> poll({bool force = false, bool forceHub = false}) async {
    await super.poll(force: force, forceHub: forceHub);
    await watcher.check();
  }

  /// How often the inbox is read while the app is in the foreground (#352: a message must
  /// show within minutes, like a chat app; the hub itself stays at [interval]).
  static const Duration messagesInterval = Duration(minutes: 3);

  Timer? _messagesTimer;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    switch (state) {
      case AppLifecycleState.resumed:
        _messagesTimer?.cancel();
        _messagesTimer = Timer.periodic(messagesInterval, (_) => watcher.check());
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _messagesTimer?.cancel();
        _messagesTimer = null;
      case AppLifecycleState.inactive:
        break;
    }
  }
}
