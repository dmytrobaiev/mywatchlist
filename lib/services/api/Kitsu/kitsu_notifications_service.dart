import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind;
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart' show KitsuDocument, kitsuAttrs;
import 'package:mywatchlist/services/api/Kitsu/kitsu_viewer.dart';
import 'package:mywatchlist/user/base_user.dart' show AuthStatus;
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';

/// What a Kitsu notification is about (the `verb` of its activities, as Kitsu's own
/// `NotificationPresenter` reads it).
enum KitsuNotificationKind {
  /// Someone followed the user.
  follow,

  /// Someone mentioned the user in a post.
  postMention,

  /// Someone mentioned the user in a comment.
  commentMention,

  /// Someone replied to a post or a comment of the user.
  reply,

  /// Someone liked a post of the user.
  postLike,

  /// Someone liked a comment of the user.
  commentLike,

  /// A new episode or chapter of a title in the library came out.
  aired,

  /// Someone voted for a reaction of the user.
  reactionVote,

  /// Someone invited the user to a group.
  invited,

  /// A verb this build does not know.
  other;

  bool get hasUser => this != aired;

  bool get isPost => switch (this) {
        postMention || commentMention || reply || postLike || commentLike || reactionVote => true,
        _ => false,
      };
}

/// The inbox groups (chips of the notifications page). Kitsu has no filter for them: the
/// loaded rows are sorted out on the device.
enum KitsuNotificationGroup {
  all,
  episodes,
  activity,
  follows;

  bool contains(KitsuNotificationKind kind) => switch (this) {
        all => true,
        episodes => kind == KitsuNotificationKind.aired,
        activity => kind.isPost,
        follows => kind == KitsuNotificationKind.follow || kind == KitsuNotificationKind.invited,
      };
}

/// The user an activity comes from.
@immutable
class KitsuNotificationUser {
  final String id;
  final String name;
  final String? slug;
  final String? avatarUrl;

  const KitsuNotificationUser({required this.id, required this.name, this.slug, this.avatarUrl});
}

/// One row of the inbox: one Kitsu activity group (several likes of one post are one group).
@immutable
class KitsuNotification {
  /// The activity group id (what `_read` / `_seen` take).
  final String id;
  final KitsuNotificationKind kind;

  /// The `verb` Kitsu sent.
  final String verb;

  /// The latest person of the group, null for a new episode.
  final KitsuNotificationUser? user;

  /// How many other people are in the group ("and 3 others").
  final int others;
  final DateTime? time;
  final bool isRead;
  final bool isSeen;

  /// The post the notification is about (mentions, replies, likes).
  final String? postId;

  /// The title it is about (a new episode, a voted reaction).
  final String? mediaId;
  final KitsuMediaKind? mediaKind;
  final String? mediaTitle;
  final String? posterUrl;

  /// The episode or chapter number of a new release.
  final int? unitNumber;

  /// The text of the post, comment or reaction, when Kitsu sent it.
  final String? excerpt;

  const KitsuNotification({
    required this.id,
    required this.kind,
    this.verb = '',
    this.user,
    this.others = 0,
    this.time,
    this.isRead = false,
    this.isSeen = false,
    this.postId,
    this.mediaId,
    this.mediaKind,
    this.mediaTitle,
    this.posterUrl,
    this.unitNumber,
    this.excerpt,
  });

  KitsuNotification copyWith({bool? isRead, bool? isSeen}) => KitsuNotification(
        id: id,
        kind: kind,
        verb: verb,
        user: user,
        others: others,
        time: time,
        isRead: isRead ?? this.isRead,
        isSeen: isSeen ?? this.isSeen,
        postId: postId,
        mediaId: mediaId,
        mediaKind: mediaKind,
        mediaTitle: mediaTitle,
        posterUrl: posterUrl,
        unitNumber: unitNumber,
        excerpt: excerpt,
      );
}

/// One page of the inbox, with the counts Kitsu sends on every page.
@immutable
class KitsuNotificationPage {
  final List<KitsuNotification> items;

  /// The cursor of the next page, null on the last one.
  final String? nextCursor;
  final int unseenCount;
  final int unreadCount;

  const KitsuNotificationPage(this.items, {this.nextCursor, this.unseenCount = 0, this.unreadCount = 0});

  bool get hasNext => nextCursor != null;
}

/// The Kitsu inbox: `GET /feeds/notifications/:userId` (activity groups, newest first, with
/// `meta.unseenCount` / `meta.unreadCount`), `POST …/_read` and `POST …/_seen` with the group
/// ids.
///
/// The first page is kept [maxAge] in memory and on the device ([kitsuCached]): the bell and
/// the inbox share it, so opening the inbox right after the bell asked sends nothing.
class KitsuNotificationsService {
  KitsuNotificationsService({KitsuHttp? http, KitsuViewer? viewer, KitsuMemoryCache? cache, bool? signedIn})
      : _http = http,
        _viewer = viewer,
        _cache = cache,
        _signedIn = signedIn;

  /// Replaced by tests.
  static KitsuNotificationsService instance = KitsuNotificationsService();

  /// How old the first page may be when the bell or the inbox read it.
  static const Duration maxAge = Duration(minutes: 1);

  /// Rows per page (Kitsu's page size for feeds).
  static const int pageSize = 20;

  /// What every row shows: who, the post or comment, the title of a new episode.
  static const String include = 'actor,subject,target';

  final KitsuHttp? _http;
  final KitsuViewer? _viewer;
  final KitsuMemoryCache? _cache;
  final bool? _signedIn;
  KitsuHttp get _api => _http ?? KitsuHttp.instance;
  KitsuViewer get _me => _viewer ?? KitsuViewer.instance;

  bool get signedIn => _signedIn ?? UserKitsuV2.instance.status == AuthStatus.AUTHENTICATED;

  /// Requests sent (tests).
  @visibleForTesting
  int requests = 0;

  static String _path(String userId) => '/feeds/notifications/$userId';

  static String firstPageKey(String userId) => 'notifications:$userId:first';

  /// One page of the inbox ([cursor] null = the first, cached [maxAge]; [force] reads Kitsu).
  Future<KitsuNotificationPage> page({String? cursor, bool force = false}) async {
    final userId = await _me.id();
    final titleLang = _me.current()?.prefs.titleLang;
    Future<Object?> load() {
      requests++;
      return _api.getJson(_path(userId), auth: true, query: {
        'include': include,
        'page[limit]': '$pageSize',
        if (cursor != null) 'page[cursor]': cursor,
      });
    }

    if (cursor != null) return parse(await load(), titleLang: titleLang, myId: userId);
    return kitsuCached<KitsuNotificationPage>(
      firstPageKey(userId),
      maxAge: maxAge,
      force: force,
      cache: _cache,
      load: load,
      parse: (json) => parse(json, titleLang: titleLang, myId: userId),
    );
  }

  /// The number of notifications Kitsu has not shown yet (the bell badge): the first page's
  /// `unseenCount`, from the shared first page.
  Future<int> unseenCount({bool force = false}) async => (await page(force: force)).unseenCount;

  /// Marks [ids] read on Kitsu (nothing sent for none).
  Future<void> markRead(Iterable<String> ids) => _mark('_read', ids);

  /// Marks [ids] seen on Kitsu (the bell badge counts the unseen ones).
  Future<void> markSeen(Iterable<String> ids) => _mark('_seen', ids);

  Future<void> _mark(String action, Iterable<String> ids) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return;
    final userId = await _me.id();
    requests++;
    final response = await _api.transport.send(
      'POST',
      _api.uri('${_path(userId)}/$action'),
      headers: const {'Accept': KitsuHttp.mime, 'Content-Type': 'application/json'},
      body: jsonEncode(list),
      auth: true,
      write: true,
      label: '${_path(userId)}/$action',
    );
    if (response.statusCode < 200 || response.statusCode >= 300) throw KitsuHttpError(response.statusCode);
    // The kept first page no longer says what Kitsu has: the next read asks again.
    await (_cache ?? KitsuMemoryCache.instance).forget(firstPageKey(userId));
  }

  // -- parsing ------------------------------------------------------------------------------------

  static String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

  static String? _id(Object? v) => v == null ? null : _text('$v');

  static int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));

  static String? _image(Object? v) {
    if (v is! Map) return null;
    return _text(v['small']) ?? _text(v['medium']) ?? _text(v['tiny']) ?? _text(v['original']);
  }

  static KitsuNotificationKind kindOf(String verb, {required bool mentionsMe}) => switch (verb) {
        'follow' => KitsuNotificationKind.follow,
        'post' => KitsuNotificationKind.postMention,
        'comment' => mentionsMe ? KitsuNotificationKind.commentMention : KitsuNotificationKind.reply,
        'post_like' => KitsuNotificationKind.postLike,
        'comment_like' => KitsuNotificationKind.commentLike,
        'aired' => KitsuNotificationKind.aired,
        'vote' || 'media_reaction_vote' => KitsuNotificationKind.reactionVote,
        'invited' => KitsuNotificationKind.invited,
        _ => KitsuNotificationKind.other,
      };

  static String? _title(Map<String, dynamic> media, String? titleLang) {
    final a = kitsuAttrs(media);
    final titles = a['titles'] is Map ? a['titles'] as Map : const {};
    final en = _text(titles['en']) ?? _text(titles['en_us']);
    final romaji = _text(titles['en_jp']);
    final canonical = _text(a['canonicalTitle']);
    return switch (titleLang) {
          'en' => en ?? canonical ?? romaji,
          'ro' => romaji ?? canonical ?? en,
          _ => canonical ?? en ?? romaji,
        } ??
        _text(a['slug']);
  }

  static KitsuNotificationUser? _user(Map<String, dynamic>? user) {
    if (user == null || user['type'] != 'users') return null;
    final id = _id(user['id']);
    if (id == null) return null;
    final a = kitsuAttrs(user);
    return KitsuNotificationUser(
      id: id,
      name: _text(a['name']) ?? _text(a['slug']) ?? id,
      slug: _text(a['slug']),
      avatarUrl: _image(a['avatar']),
    );
  }

  static String? _cursorOf(Object? links) {
    final next = links is Map ? links['next'] : null;
    if (next is! String) return null;
    final uri = Uri.tryParse(next);
    return _text(uri?.queryParameters['page[cursor]']);
  }

  /// Reads one `GET /feeds/notifications/:id` document (also used by tests).
  static KitsuNotificationPage parse(Object? json, {String? titleLang, String? myId}) {
    if (json is! Map<String, dynamic>) return const KitsuNotificationPage([]);
    final doc = KitsuDocument.from(json);
    final me = myId ?? _id(((json['meta'] as Map?)?['feed'] as Map?)?['id']);
    final items = <KitsuNotification>[];
    for (final group in doc.data) {
      final id = _id(group['id']);
      if (id == null) continue;
      final attrs = kitsuAttrs(group);
      final activities = doc.relatedAll(group, 'activities');
      // A non-aggregated answer: the row is the activity itself.
      final list = activities.isEmpty && group['type'] == 'activities' ? [group] : activities;
      if (list.isEmpty) continue;
      final first = list.first;
      final a = kitsuAttrs(first);
      final verb = _text(a['verb']) ?? '';
      final mentioned = a['mentionedUsers'];
      final mentionsMe = me != null && mentioned is List && mentioned.map((e) => '$e').contains(me);
      final kind = kindOf(verb, mentionsMe: mentionsMe);
      final actor = doc.related(first, 'actor');
      final subject = doc.related(first, 'subject');
      final target = doc.related(first, 'target');
      final users = <String>{};
      for (final act in list) {
        final u = doc.related(act, 'actor');
        final uid = u != null && u['type'] == 'users' ? _id(u['id']) : null;
        if (uid != null) users.add(uid);
      }
      final user = kind.hasUser ? _user(actor) : null;

      String? postId;
      String? excerpt;
      String? mediaId;
      KitsuMediaKind? mediaKind;
      String? mediaTitle;
      String? poster;
      int? unit;
      Map<String, dynamic>? ref(Map<String, dynamic>? r, String name) => r == null ? null : doc.related(r, name);
      String? refId(Map<String, dynamic>? r, String name) {
        final data = r == null ? null : ((r['relationships'] as Map?)?[name] as Map?)?['data'];
        return data is Map ? _id(data['id']) : null;
      }

      void media(Map<String, dynamic>? m) {
        if (m == null) return;
        final type = m['type'];
        if (type != 'anime' && type != 'manga') return;
        mediaId = _id(m['id']);
        mediaKind = type == 'anime' ? KitsuMediaKind.anime : KitsuMediaKind.manga;
        mediaTitle = _title(m, titleLang);
        poster = _image(kitsuAttrs(m)['posterImage']);
      }

      switch (kind) {
        case KitsuNotificationKind.postMention:
          if (subject?['type'] == 'posts') postId = _id(subject!['id']);
          excerpt = _text(kitsuAttrs(subject ?? const {})['content']);
        case KitsuNotificationKind.commentMention || KitsuNotificationKind.reply:
          postId = target?['type'] == 'posts' ? _id(target!['id']) : refId(subject, 'post');
          excerpt = _text(kitsuAttrs(subject ?? const {})['content']);
        case KitsuNotificationKind.postLike:
          postId = target?['type'] == 'posts' ? _id(target!['id']) : refId(subject, 'post');
          excerpt = _text(kitsuAttrs(target ?? const {})['content']);
        case KitsuNotificationKind.commentLike:
          postId = target?['type'] == 'comments' ? refId(target, 'post') : refId(subject, 'post');
          excerpt = _text(kitsuAttrs(target ?? const {})['content']);
        case KitsuNotificationKind.aired:
          media(actor);
          media(ref(subject, 'media') ?? ref(subject, 'anime') ?? ref(subject, 'manga'));
          unit = _int(kitsuAttrs(subject ?? const {})['number']);
        case KitsuNotificationKind.reactionVote:
          final reaction = target?['type'] == 'mediaReactions' ? target : subject;
          excerpt = _text(kitsuAttrs(reaction ?? const {})['reaction']);
          media(ref(reaction, 'media') ?? ref(reaction, 'anime') ?? ref(reaction, 'manga'));
          if (mediaId == null) {
            final data = ((reaction?['relationships'] as Map?)?['media'] as Map?)?['data'];
            if (data is Map && (data['type'] == 'anime' || data['type'] == 'manga')) {
              mediaId = _id(data['id']);
              mediaKind = data['type'] == 'anime' ? KitsuMediaKind.anime : KitsuMediaKind.manga;
            }
          }
        case KitsuNotificationKind.follow || KitsuNotificationKind.invited || KitsuNotificationKind.other:
          break;
      }
      items.add(KitsuNotification(
        id: id,
        kind: kind,
        verb: verb,
        user: user,
        others: user == null ? 0 : (users.length - 1).clamp(0, 1 << 30),
        time: DateTime.tryParse('${a['time'] ?? ''}')?.toLocal(),
        isRead: attrs['isRead'] == true || (attrs.isEmpty && a['isRead'] == true),
        isSeen: attrs['isSeen'] == true || (attrs.isEmpty && a['isSeen'] == true),
        postId: postId,
        mediaId: mediaId,
        mediaKind: mediaKind,
        mediaTitle: mediaTitle,
        posterUrl: poster,
        unitNumber: unit,
        excerpt: excerpt,
      ));
    }
    final meta = doc.meta;
    return KitsuNotificationPage(
      items,
      nextCursor: _cursorOf(json['links']),
      unseenCount: _int(meta['unseenCount']) ?? 0,
      unreadCount: _int(meta['unreadCount']) ?? 0,
    );
  }
}

/// The number on the Kitsu bell: Kitsu's unseen count, asked when the bell appears and when
/// the app comes back (never on a timer), at most once a [minInterval] unless forced.
class KitsuUnreadCount extends ChangeNotifier {
  KitsuUnreadCount({KitsuNotificationsService? service, DateTime Function()? clock})
      : _service = service,
        _clock = clock ?? DateTime.now {
    _ensureRegistered();
  }

  static KitsuUnreadCount instance = KitsuUnreadCount();

  static void _clearSingleton() => instance.clear();

  static void _ensureRegistered() => SessionScopedCaches.register(AccountType.kitsu, _clearSingleton);

  /// Shortest time between two reads unless a refresh is forced.
  static const Duration minInterval = Duration(minutes: 1);

  final KitsuNotificationsService? _service;
  final DateTime Function() _clock;
  KitsuNotificationsService get _svc => _service ?? KitsuNotificationsService.instance;

  int _count = 0;
  DateTime? _last;
  bool _loading = false;

  /// Bumped by [clear]: a read started for the previous account does not set the badge.
  int _epoch = 0;

  int get count => _count;

  void _set(int value) {
    if (value == _count) return;
    _count = value;
    notifyListeners();
  }

  /// Forgets the kept count and the time of the last read (sign-out, account switch).
  void clear() {
    _epoch++;
    _last = null;
    _set(0);
  }

  /// The inbox was opened and marked seen: the badge goes.
  void markedSeen() {
    _last = _clock();
    _set(0);
  }

  /// The inbox read a first page: its count is the newest.
  void update(int unseen) {
    _last = _clock();
    _set(unseen);
  }

  /// Asks Kitsu for the count (through the shared first page). A failure keeps the number on
  /// screen: a badge never reports an error.
  Future<void> refresh({bool force = false}) async {
    _ensureRegistered();
    if (!_svc.signedIn) {
      _last = null;
      _set(0);
      return;
    }
    if (_loading) return;
    final last = _last;
    if (!force && last != null && _clock().difference(last) < minInterval) return;
    _loading = true;
    final epoch = _epoch;
    try {
      final value = await _svc.unseenCount(force: force);
      if (epoch != _epoch) return;
      _last = _clock();
      _set(value);
    } catch (_) {
      // keep the last count
    } finally {
      _loading = false;
    }
  }
}
