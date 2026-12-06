import 'dart:async';
import 'dart:io' show Directory, File, Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/MAL/web/mal_conversations.dart';
import 'package:mywatchlist/services/api/MAL/web/mal_messages_api.dart';
import 'package:mywatchlist/services/api/MAL/web/mal_web_client.dart'
    show MalWebNoSession, MalWebSessionExpired;
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/forum/forum_common.dart' show ForumAvatarPictures;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mal_hub.dart';
import 'mal_hub_texts.dart';
import 'notification_backend.dart' show PluginNotificationBackend;
import 'notification_gate.dart' show NotificationGate, NotificationPurpose, TrackerChannel;
import 'notification_payload.dart' show NotificationPayload, PayloadKind;

/// Payloads of the hub's system notifications: `malhub:<item id>|<target url>`; a friend
/// update has no item id, a group summary is `malhub:` alone (opens the screen).
abstract final class MalHubPayload {
  static const String prefix = 'malhub:';

  static String item(MalNotificationItem i) => '$prefix${i.id}|${i.targetUrl ?? ''}';
  static String friend(FriendActivity a) => '$prefix|${a.link}';
  static const String screen = prefix;

  /// The MAL private messages inbox (used as the group summary payload when several PMs
  /// arrive, distinct from [screen] which opens the hub notifications screen).
  static const String messages = '$prefix|https://myanimelist.net/mymessages.php';

  /// A private message: no hub item, the message's page on MAL (with its thread when known).
  static String message(MalMessage m) =>
      '$prefix|${m.url}${m.threadId != null ? '&threadid=${m.threadId}' : ''}';

  static bool isHub(String? payload) => payload != null && payload.startsWith(prefix);

  /// The MAL messages page a payload points to (a thread, the inbox or the sent box);
  /// null for any other payload. These open in the app, not in the browser.
  static MalMessageLink? messageLink(String? payload) {
    final parsed = NotificationPayload.parse(payload);
    if (parsed != null && !parsed.isLegacy && parsed.tracker == AccountType.myanimelist) {
      if (parsed.kind == PayloadKind.messages) return const MalMessageLink();
      if (parsed.kind == PayloadKind.message && parsed.intId != null) {
        return MalMessageLink(id: parsed.intId, threadId: parsed.intExtra);
      }
    }
    return MalMessageLink.parse(parse(payload)?.url);
  }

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
        return MalMessageLink(
            id: id, sent: q['f'] == '1', threadId: int.tryParse(q['threadid'] ?? ''));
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
  messages('mal_messages');

  const MalHubChannel(this.id);
  final String id;

  /// The matching tracker channel contract (id, importance, localized channel metadata).
  TrackerChannel get trackerChannel => switch (this) {
        MalHubChannel.hub =>
          TrackerChannel.find(AccountType.myanimelist, NotificationPurpose.inbox)!,
        MalHubChannel.friends =>
          TrackerChannel.find(AccountType.myanimelist, NotificationPurpose.friends)!,
        MalHubChannel.messages =>
          TrackerChannel.find(AccountType.myanimelist, NotificationPurpose.messages)!,
      };
}

/// One chat message inside an Android `MessagingStyle` notification.
@immutable
class ChatNotificationMessage {
  const ChatNotificationMessage({
    required this.sender,
    required this.text,
    required this.timestamp,
    this.avatarPath,
  });

  final String sender;
  final String text;
  final DateTime timestamp;
  final String? avatarPath;
}

/// One system notification of the hub or private messages, text already translated.
@immutable
class HubSystemNotification {
  const HubSystemNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.payload,
    this.sender,
    this.avatarPath,
    this.threadId,
    this.messages = const [],
  });

  final int id;
  final String title;
  final String body;
  final String payload;

  /// Counterpart username for chat-style (`MessagingStyle`) private message notifications.
  final String? sender;

  /// Local file path to the sender's cached avatar for Android `Person.icon`; null if unavailable.
  final String? avatarPath;

  /// Conversation thread id when known (one notification per thread).
  final int? threadId;

  /// Ordered chat messages (oldest first) for Android `MessagingStyle`.
  final List<ChatNotificationMessage> messages;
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

/// Stable system notification id for a MAL private message thread (or standalone message
/// when MAL gave no thread id): one notification per conversation/thread.
int messageNotificationId({int? threadId, int? messageId}) {
  final key = threadId != null && threadId > 0 ? 'thread:$threadId' : 'msg:${messageId ?? 0}';
  return 0x60000000 | _fnv(key);
}

/// Convenience helper returning the thread/message notification id for [message].
int messageNotificationIdFor(MalMessage message) =>
    messageNotificationId(threadId: message.threadId, messageId: message.id);

const int hubSummaryId = 0x3FFFFFF0;
const int friendsSummaryId = 0x3FFFFFF1;
const int messagesSummaryId = 0x3FFFFFF2;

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
  static const String groupMessages = 'com.teen.mywatchlist.MAL_MESSAGES';

  @override
  bool get isSupported => !kIsWeb && Platform.isAndroid;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<bool> allowed() async {
    if (!isSupported) return false;
    return await _android?.areNotificationsEnabled() ?? false;
  }

  ({String name, String description, String group}) _channelMeta(MalHubChannel channel) {
    final s = S.current;
    return switch (channel) {
      MalHubChannel.hub => (
          name: s.Mn_Channel_Hub,
          description: s.Mn_Channel_Hub_Desc,
          group: groupHub,
        ),
      MalHubChannel.friends => (
          name: s.Mn_Channel_Friends,
          description: s.Mn_Channel_Friends_Desc,
          group: groupFriends,
        ),
      MalHubChannel.messages => (
          name: channel.trackerChannel.name,
          description: channel.trackerChannel.description,
          group: groupMessages,
        ),
    };
  }

  static Person _person(String name, String? avatarPath) => Person(
        name: name,
        key: name.toLowerCase(),
        icon: avatarPath != null && avatarPath.isNotEmpty
            ? BitmapFilePathAndroidIcon(avatarPath)
            : null,
      );

  /// Builds the Android details for a single notification on [channel].
  @visibleForTesting
  AndroidNotificationDetails buildAndroidDetails(MalHubChannel channel, HubSystemNotification n) {
    final meta = _channelMeta(channel);
    if (channel == MalHubChannel.messages) {
      final s = S.current;
      final me = Person(name: s.Pm_You, key: 'me');
      final chatLines = n.messages.isNotEmpty
          ? [
              for (final m in n.messages)
                Message(m.text, m.timestamp, _person(m.sender, m.avatarPath ?? n.avatarPath)),
            ]
          : [
              Message(
                n.body.isNotEmpty ? n.body : n.title,
                DateTime.now(),
                _person(n.sender ?? n.title, n.avatarPath),
              ),
            ];
      final largeIcon =
          n.avatarPath != null && n.avatarPath!.isNotEmpty ? FilePathAndroidBitmap(n.avatarPath!) : null;
      return AndroidNotificationDetails(
        channel.id,
        meta.name,
        channelDescription: meta.description,
        importance: Importance.high,
        priority: Priority.high,
        icon: PluginNotificationBackend.smallIcon,
        largeIcon: largeIcon,
        groupKey: meta.group,
        category: AndroidNotificationCategory.message,
        styleInformation: MessagingStyleInformation(
          me,
          groupConversation: false,
          messages: chatLines,
        ),
      );
    }
    return AndroidNotificationDetails(
      channel.id,
      meta.name,
      channelDescription: meta.description,
      icon: PluginNotificationBackend.smallIcon,
      groupKey: meta.group,
      category: AndroidNotificationCategory.social,
      styleInformation: BigTextStyleInformation(n.body, contentTitle: n.title),
    );
  }

  /// Builds the Android group summary notification spec when 2+ notifications are shown on
  /// [channel]. Private messages use [messagesSummaryId] and [MalHubPayload.messages] so they
  /// never overwrite [hubSummaryId] or route to the hub screen.
  @visibleForTesting
  ({
    int id,
    String title,
    String body,
    String payload,
    AndroidNotificationDetails android,
  }) buildSummarySpec(MalHubChannel channel, List<HubSystemNotification> notifications) {
    final s = S.current;
    final meta = _channelMeta(channel);
    final isMessages = channel == MalHubChannel.messages;
    final id = switch (channel) {
      MalHubChannel.hub => hubSummaryId,
      MalHubChannel.friends => friendsSummaryId,
      MalHubChannel.messages => messagesSummaryId,
    };
    final title = switch (channel) {
      MalHubChannel.hub => s.Mn_Summary(notifications.length),
      MalHubChannel.friends => s.Mn_Friends_Summary(notifications.length),
      MalHubChannel.messages => s.Pmn_Summary(notifications.length),
    };
    final payload = isMessages ? MalHubPayload.messages : MalHubPayload.screen;
    final lines = [
      for (final n in notifications.take(6))
        isMessages && n.sender != null && n.body.isNotEmpty ? '${n.sender}: ${n.body}' : n.title,
    ];
    return (
      id: id,
      title: title,
      body: notifications.first.title,
      payload: payload,
      android: AndroidNotificationDetails(
        channel.id,
        meta.name,
        channelDescription: meta.description,
        importance: isMessages ? Importance.high : Importance.defaultImportance,
        priority: isMessages ? Priority.high : Priority.defaultPriority,
        icon: PluginNotificationBackend.smallIcon,
        groupKey: meta.group,
        setAsGroupSummary: true,
        category:
            isMessages ? AndroidNotificationCategory.message : AndroidNotificationCategory.social,
        styleInformation: InboxStyleInformation(lines, contentTitle: title),
      ),
    );
  }

  @override
  Future<void> show(MalHubChannel channel, List<HubSystemNotification> notifications) async {
    if (!isSupported || notifications.isEmpty) return;
    for (final n in notifications) {
      await _plugin.show(
        id: n.id,
        title: n.title,
        body: n.body,
        payload: n.payload,
        notificationDetails: NotificationDetails(android: buildAndroidDetails(channel, n)),
      );
    }
    if (notifications.length < 2) return;
    final summary = buildSummarySpec(channel, notifications);
    await _plugin.show(
      id: summary.id,
      title: summary.title,
      body: summary.body,
      payload: summary.payload,
      notificationDetails: NotificationDetails(android: summary.android),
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
    _foreground = true;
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
    if (!_foreground || !_started) return;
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
    if (!_foreground || !_started) return;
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
      if (forceHub ||
          last == null ||
          now.difference(last) >= interval - const Duration(minutes: 1)) {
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
    if (_started) {
      WidgetsBinding.instance.removeObserver(this);
      if (hub.onItemsRead == _cancelShown) hub.onItemsRead = null;
    }
    _started = false;
  }

  /// Stops polling and disposes this poller's [ValueNotifier]s.
  void dispose() {
    stop();
    pushHub.dispose();
    pushFriends.dispose();
  }
}

// ---------------------------------------------------------------------------------------------
// MAL private messages in the poller
// ---------------------------------------------------------------------------------------------

/// Health of the MAL website session observed by [MalMessagesWatcher] when checking the
/// inbox. Exposed on [MalMessagesWatcher.sessionState] so Settings > Notifications can show
/// a missing or expired session with a Reconnect action.
enum MalPmSessionState {
  /// No inbox check has completed yet (or MAL OAuth is not signed in).
  unknown,

  /// The last inbox check succeeded with a valid MAL website session.
  ok,

  /// No MAL website session cookies are available ([MalWebNoSession]).
  missing,

  /// The stored MAL website session was rejected or expired ([MalWebSessionExpired]).
  expired,
}

/// Resolves and caches a local file path for a PM sender's avatar (null when unavailable).
typedef PmAvatarFetcher = Future<String?> Function(String username, String? knownUrl);

@immutable
class _ShownPm {
  const _ShownPm({required this.messageId, this.threadId, required this.notificationId});

  final int messageId;
  final int? threadId;
  final int notificationId;

  String encode() => '$messageId|${threadId ?? ''}|$notificationId';

  static _ShownPm? decode(String raw) {
    final parts = raw.split('|');
    if (parts.length != 3) return null;
    final msgId = int.tryParse(parts[0]);
    final notifId = int.tryParse(parts[2]);
    if (msgId == null || notifId == null) return null;
    final tid = parts[1].isEmpty ? null : int.tryParse(parts[1]);
    return _ShownPm(messageId: msgId, threadId: tid, notificationId: notifId);
  }
}

/// Looks at the first page of the MAL inbox, refreshes the unread count of the badges and
/// raises a high-importance chat-style (`MessagingStyle`) phone notification per thread on
/// the dedicated `mal_messages` channel for each unread message not seen before.
///
/// Decoupled from the airing reminders master switch: depends only on its own [push] switch
/// and [NotificationGate] (global notifications allowed + system permission). Runs a fast
/// foreground timer ([pollInterval], default 3 min) while the app is resumed, pausing in
/// the background and checking on resume when [pollInterval] has elapsed.
class MalMessagesWatcher with WidgetsBindingObserver {
  MalMessagesWatcher({
    MalMessagesApi? api,
    MalHubNotifier? notifier,
    bool Function()? mayNotify,
    NotificationGate? gate,
    bool Function()? canRead,
    Future<SharedPreferences> Function()? storage,
    DateTime Function()? clock,
    PmAvatarFetcher? fetchAvatar,
    this.pollInterval = const Duration(minutes: 3),
    this.firstDelay = const Duration(seconds: 5),
    this.resumeDelay = const Duration(seconds: 2),
    this.maxPerRun = 5,
  })  : _api = api,
        _notifier = notifier,
        _mayNotify = mayNotify,
        _gate = gate,
        _canRead = canRead ?? (() => UserManager.instance.isAuthenticated(AccountType.myanimelist)),
        _storage = storage ?? SharedPreferences.getInstance,
        _clock = clock ?? DateTime.now,
        _fetchAvatar = fetchAvatar;

  static MalMessagesWatcher instance = MalMessagesWatcher();

  static const String seenKey = 'mal_pm_seen_v1';
  static const String shownKey = 'mal_pm_shown_v1';
  static const String lastPollKey = 'mal_pm_last_poll_v1';
  static const String pushKey = 'mal_pm_push_v1';

  final MalMessagesApi? _api;
  final MalHubNotifier? _notifier;
  final bool Function()? _mayNotify;
  final NotificationGate? _gate;
  final bool Function() _canRead;
  final Future<SharedPreferences> Function() _storage;
  final DateTime Function() _clock;
  final PmAvatarFetcher? _fetchAvatar;

  /// Foreground inbox polling period while the app is resumed (2–5 min; default 3 min).
  final Duration pollInterval;
  final Duration firstDelay;
  final Duration resumeDelay;
  final int maxPerRun;

  /// The settings switch (on by default).
  final ValueNotifier<bool> push = ValueNotifier<bool>(true);

  /// Last observed health of the MAL website session required for private messages.
  final ValueNotifier<MalPmSessionState> sessionState =
      ValueNotifier<MalPmSessionState>(MalPmSessionState.unknown);

  Timer? _timer;
  bool _started = false;
  bool _foreground = true;
  Future<int>? _checking;

  bool get isStarted => _started;

  MalMessagesApi get api => _api ?? MalMessagesApi.instance;
  MalHubNotifier get notifier => _notifier ?? MalHubPoller.instance.notifier;

  Future<SharedPreferences> _fresh() async {
    final prefs = await _storage();
    try {
      await prefs.reload();
    } catch (_) {}
    return prefs;
  }

  Future<void> load() async {
    try {
      push.value = (await _fresh()).getBool(pushKey) ?? true;
    } catch (_) {}
  }

  Future<void> setPush(bool value) async {
    push.value = value;
    try {
      await (await _storage()).setBool(pushKey, value);
    } catch (_) {}
  }

  /// Starts fast foreground inbox polling (every [pollInterval] while resumed), pausing in
  /// the background and checking on resume if [pollInterval] has elapsed. Never throws.
  Future<void> start({Duration? initialDelay}) async {
    if (_started || !notifier.isSupported) return;
    _started = true;
    _foreground = true;
    await load();
    WidgetsBinding.instance.addObserver(this);
    _schedule(initialDelay ?? firstDelay);
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    if (!_foreground || !_started) return;
    _timer = Timer(delay, () async {
      await check();
      _schedule(pollInterval);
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
    if (!_foreground || !_started) return;
    final since = last == null ? pollInterval : _clock().difference(last);
    final wait = since >= pollInterval ? resumeDelay : pollInterval - since;
    _schedule(wait);
  }

  Future<DateTime?> _readTime(String key) async {
    try {
      final ms = (await _fresh()).getInt(key);
      return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    } catch (_) {
      return null;
    }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    if (_started) WidgetsBinding.instance.removeObserver(this);
    _started = false;
  }

  /// Stops foreground polling and disposes this watcher's [ValueNotifier]s.
  void dispose() {
    stop();
    push.dispose();
    sessionState.dispose();
  }

  Future<bool> _isAllowed(SharedPreferences prefs) async {
    if (!push.value) return false;
    final override = _mayNotify;
    if (override != null && !override()) return false;
    final gate = _gate;
    if (gate != null) {
      if (!await gate.mayNotify()) return false;
    } else {
      final globalOn = prefs.getBool(NotificationGate.switchKey) ?? NotificationGate.defaultSwitch;
      if (!globalOn) return false;
    }
    return notifier.allowed();
  }

  /// Cancels the system notification for a message or its thread when read in the app, and
  /// cancels [messagesSummaryId] if no PM notifications remain shown. Never throws.
  Future<void> cancelNotification({int? messageId, int? threadId}) async {
    final ids = <int>{};
    if (threadId != null && threadId > 0) ids.add(messageNotificationId(threadId: threadId));
    if (messageId != null && messageId > 0) ids.add(messageNotificationId(messageId: messageId));
    try {
      final prefs = await _fresh();
      final entries = _readShown(prefs);
      final kept = <_ShownPm>[];
      var removed = false;
      for (final e in entries) {
        final matchesMessage = messageId != null && e.messageId == messageId;
        final matchesThread = threadId != null && threadId > 0 && e.threadId == threadId;
        if (matchesMessage || matchesThread || ids.contains(e.notificationId)) {
          ids.add(e.notificationId);
          removed = true;
        } else {
          kept.add(e);
        }
      }
      for (final id in ids) {
        await notifier.cancel(id);
      }
      if (removed) {
        await _writeShown(prefs, kept);
        if (kept.isEmpty) await notifier.cancel(messagesSummaryId);
      }
    } catch (e) {
      for (final id in ids) {
        try {
          await notifier.cancel(id);
        } catch (_) {}
      }
      debugPrint('MAL messages cancel: $e');
    }
  }

  /// Convenience helper cancelling the notification for [message] (and optional resolved
  /// [threadId] discovered when loading the thread).
  Future<void> cancelForMessage(MalMessage message, {int? threadId}) =>
      cancelNotification(messageId: message.id, threadId: threadId ?? message.threadId);

  /// One look at the inbox; calls made during a look share it. Returns how many
  /// conversation notifications were raised. Never throws.
  Future<int> check() => _checking ??= _check().whenComplete(() => _checking = null);

  Future<int> _check() async {
    try {
      if (!_canRead()) {
        sessionState.value = MalPmSessionState.unknown;
        return 0;
      }
      final page = await api.inbox(); // also refreshes MalMessagesApi.unread
      sessionState.value = MalPmSessionState.ok;
      // The conversations too, so the messages screen opens on them (one page of each box,
      // added to what the list kept). Reading a box does not mark anything read.
      try {
        await MalConversationsSource(api: api).load(pages: 1, merge: true, firstInbox: page);
      } catch (e) {
        debugPrint('MAL conversations in the background: $e');
      }
      final now = _clock();
      final prefs = await _fresh();
      await prefs.setInt(lastPollKey, now.millisecondsSinceEpoch);

      // Cancel notifications for messages that have been read (or deleted) on MAL.
      final keptShown = await _cancelReadOnMal(page, prefs);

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
      if (fresh.isEmpty || !await _isAllowed(prefs)) return 0;

      // Group new unread messages by conversation/thread (preserving newest-first group order).
      final groups = <int, List<MalMessage>>{};
      for (final m in fresh) {
        final notifId = messageNotificationIdFor(m);
        (groups[notifId] ??= []).add(m);
      }

      final s = S.current;
      final notifications = <HubSystemNotification>[];
      final newShown = <_ShownPm>[];
      for (final entry in groups.entries.take(maxPerRun)) {
        final notifId = entry.key;
        final group = entry.value;
        final latest = group.first;
        final ordered = group.reversed.toList();
        final avatarPath = await _resolveAvatar(latest.counterpart, latest.avatarUrl);
        final chatMessages = [
          for (final m in ordered)
            ChatNotificationMessage(
              sender: m.counterpart,
              text: _messageBodyText(m),
              timestamp: parseMalMessageDate(m.date, now: now) ?? now,
              avatarPath: avatarPath,
            ),
        ];
        notifications.add(HubSystemNotification(
          id: notifId,
          title: s.Mhw_Message_From(latest.counterpart),
          body: _messageBodyText(latest),
          payload: MalHubPayload.message(latest),
          sender: latest.counterpart,
          avatarPath: avatarPath,
          threadId: latest.threadId,
          messages: chatMessages,
        ));
        for (final m in ordered) {
          newShown.add(_ShownPm(messageId: m.id, threadId: m.threadId, notificationId: notifId));
        }
      }

      await notifier.show(MalHubChannel.messages, notifications);
      await _writeShown(prefs, _dedupeShown([...newShown, ...keptShown]));
      return notifications.length;
    } on MalWebNoSession {
      sessionState.value = MalPmSessionState.missing;
      return 0;
    } on MalWebSessionExpired {
      sessionState.value = MalPmSessionState.expired;
      return 0;
    } catch (e) {
      debugPrint('MAL messages check: $e');
      return 0;
    }
  }

  Future<List<_ShownPm>> _cancelReadOnMal(MalMessagesPage page, SharedPreferences prefs) async {
    final entries = _readShown(prefs);
    if (entries.isEmpty) return const [];
    final byId = {for (final m in page.messages) m.id: m};
    final unreadNotifIds = {
      for (final m in page.messages)
        if (!m.isRead) messageNotificationIdFor(m),
    };
    final allFitOnPage = page.messages.length < MalMessagesApi.pageSize;
    final kept = <_ShownPm>[];
    final toCancel = <int>{};
    var changed = false;

    for (final e in entries) {
      final msg = byId[e.messageId];
      final isReadOrGone =
          page.unread == 0 || (msg != null && msg.isRead) || (msg == null && allFitOnPage);
      if (isReadOrGone) {
        changed = true;
        if (!unreadNotifIds.contains(e.notificationId)) {
          toCancel.add(e.notificationId);
        }
      } else {
        kept.add(e);
      }
    }
    // Keep any notification that still has another tracked unread entry.
    for (final e in kept) {
      toCancel.remove(e.notificationId);
    }

    if (changed) {
      for (final id in toCancel) {
        try {
          await notifier.cancel(id);
        } catch (e) {
          debugPrint('MAL messages cancel on read: $e');
        }
      }
      await _writeShown(prefs, kept);
      if (kept.isEmpty) {
        try {
          await notifier.cancel(messagesSummaryId);
        } catch (e) {
          debugPrint('MAL messages summary cancel: $e');
        }
      }
    }
    return kept;
  }

  Future<String?> _resolveAvatar(String username, String? knownUrl) async {
    final custom = _fetchAvatar;
    if (custom != null) {
      try {
        return await custom(username, knownUrl);
      } catch (_) {
        return null;
      }
    }
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      var url = (knownUrl != null && knownUrl.trim().isNotEmpty) ? knownUrl.trim() : null;
      url ??= ForumAvatarPictures.lookup(username);
      url ??= await api.pictures.of(username).timeout(const Duration(seconds: 5));
      if (url == null || url.isEmpty) return null;
      return await _downloadAvatar(username, url);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _downloadAvatar(String username, String url) async {
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/mal_pm_avatars');
      await dir.create(recursive: true);
      final key = username.trim().toLowerCase();
      final file = File('${dir.path}/${_fnv(key)}.img');
      if (await file.exists()) {
        final stat = await file.stat();
        if (stat.size > 0 && _clock().difference(stat.modified) < const Duration(days: 7)) {
          return file.path;
        }
      }
      final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
      await file.writeAsBytes(response.bodyBytes);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  static String _messageBodyText(MalMessage m) {
    final preview = m.preview.trim();
    if (preview.isNotEmpty) return preview;
    final subject = m.subject.trim();
    if (subject.isNotEmpty) return subject;
    return S.current.Pm_Message;
  }

  static List<_ShownPm> _readShown(SharedPreferences prefs) {
    final raw = prefs.getStringList(shownKey);
    if (raw == null || raw.isEmpty) return const [];
    return [for (final s in raw) if (_ShownPm.decode(s) case final e?) e];
  }

  static Future<void> _writeShown(SharedPreferences prefs, List<_ShownPm> entries) =>
      prefs.setStringList(shownKey, [for (final e in entries.take(100)) e.encode()]);

  static List<_ShownPm> _dedupeShown(List<_ShownPm> entries) {
    final out = <_ShownPm>[];
    final seen = <int>{};
    for (final e in entries) {
      if (seen.add(e.messageId)) out.add(e);
      if (out.length >= 100) break;
    }
    return out;
  }
}

/// [MalHubPoller] that also looks at the private messages: fast every 3 min while the app
/// is in the foreground (via [MalMessagesWatcher]), and on every hub/background poll round.
class MalHubMessagesPoller extends MalHubPoller {
  MalHubMessagesPoller({
    super.hub,
    super.notifier,
    NotificationPreferences Function()? readPrefs,
    super.storage,
    super.clock,
    super.malSignedIn,
    super.interval,
    super.friendsInterval,
    super.firstDelay,
    MalMessagesWatcher? watcher,
    NotificationGate? gate,
  })  : _watcher = watcher,
        _gate = gate,
        _store = storage ?? SharedPreferences.getInstance,
        super(readPrefs: readPrefs ?? (() => Preferences.current.notifications));

  final MalMessagesWatcher? _watcher;
  final NotificationGate? _gate;
  final Future<SharedPreferences> Function() _store;
  bool _ownsWatcher = false;

  late final MalMessagesWatcher watcher = _initWatcher();

  MalMessagesWatcher _initWatcher() {
    if (_watcher != null) return _watcher;
    if (identical(MalHubPoller.instance, this)) return MalMessagesWatcher.instance;
    _ownsWatcher = true;
    return MalMessagesWatcher(
      notifier: notifier,
      gate: _gate,
      storage: _store,
      clock: _clock,
      canRead: _malSignedIn,
    );
  }

  /// Reads the three switches from [prefs] (the background isolate does not run [start]).
  Future<void> loadSwitches(SharedPreferences prefs) async {
    pushHub.value = prefs.getBool(MalHubPoller.pushHubKey) ?? true;
    pushFriends.value = prefs.getBool(MalHubPoller.pushFriendsKey) ?? true;
    watcher.push.value = prefs.getBool(MalMessagesWatcher.pushKey) ?? true;
  }

  @override
  Future<void> start() async {
    if (isStarted || !notifier.isSupported) return;
    await watcher.load();
    await super.start();
    // super.start() triggers an immediate first poll() (which calls watcher.check()) after
    // firstDelay; schedule the fast foreground watcher starting one pollInterval later to
    // avoid a duplicate request at startup while keeping fast 3-min polling running.
    await watcher.start(
      initialDelay: firstDelay < watcher.pollInterval ? watcher.pollInterval : watcher.firstDelay,
    );
  }

  @override
  Future<void> poll({bool force = false, bool forceHub = false}) async {
    await super.poll(force: force, forceHub: forceHub);
    await watcher.check();
  }

  @override
  void stop() {
    watcher.stop();
    super.stop();
  }

  @override
  void dispose() {
    watcher.stop();
    if (_ownsWatcher) watcher.dispose();
    super.dispose();
  }
}
