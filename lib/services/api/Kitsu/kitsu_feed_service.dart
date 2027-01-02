import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart' show KitsuDocument, kitsuAttrs;
import 'package:mywatchlist/services/api/Kitsu/kitsu_viewer.dart';
import 'package:mywatchlist/user/user_manager.dart';

/// The title a post is about, as a feed read includes it.
@immutable
class KitsuPostMedia {
  final KitsuMediaKind kind;
  final String id;
  final String? slug;
  final String title;
  final String? posterUrl;
  const KitsuPostMedia({required this.kind, required this.id, required this.title, this.slug, this.posterUrl});
}

/// What a feed read says of a post beyond [KitsuFeedPost]: its title and its group.
@immutable
class KitsuPostExtras {
  final KitsuPostMedia? media;
  final String? groupId;
  final String? groupName;
  const KitsuPostExtras({this.media, this.groupId, this.groupName});

  static const KitsuPostExtras none = KitsuPostExtras();
}

/// One page of a feed with the extras of its posts.
@immutable
class KitsuFeedChunk {
  final KitsuFeedPage page;
  final Map<String, KitsuPostExtras> extras;

  /// Like id by post id: the posts the signed-in user liked (empty signed out).
  final Map<String, String> liked;
  const KitsuFeedChunk(this.page, {this.extras = const {}, this.liked = const {}});
}

/// Which feed a list reads.
@immutable
class KitsuFeedScope {
  /// Stable part of the cache key.
  final String key;

  /// The JSON:API path; `{me}` is replaced by the signed-in user's id.
  final String path;
  final bool auth;
  const KitsuFeedScope._(this.key, this.path, {this.auth = false});

  /// The people the signed-in user follows (`/feeds/timeline/:me`).
  static const KitsuFeedScope following = KitsuFeedScope._('timeline', '/feeds/timeline/{me}', auth: true);

  /// The whole site.
  static const KitsuFeedScope global = KitsuFeedScope._('global', '/feeds/global/global');

  /// The Kitsu News Network (group 596).
  static const KitsuFeedScope news = KitsuFeedScope._('group:596', '/feeds/group/596');

  static KitsuFeedScope group(String id) => KitsuFeedScope._('group:$id', '/feeds/group/$id');

  static KitsuFeedScope media(KitsuMediaKind kind, String id) =>
      KitsuFeedScope._('media:${kind.typename}-$id', '/feeds/media_aggr/${kind.typename}-$id');

  @override
  bool operator ==(Object other) => other is KitsuFeedScope && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// Kitsu allows three new posts a minute: the fourth waits [retryAfter].
class KitsuPostLimit implements Exception {
  final Duration retryAfter;
  const KitsuPostLimit(this.retryAfter);

  @override
  String toString() => 'KitsuPostLimit(${retryAfter.inSeconds}s)';
}

/// The Kitsu community's reads and writes beyond [KitsuGraphql]'s: feeds with the title and
/// group of each post, the signed-in user's likes, a post's thread and the rest of a comment's
/// replies, the groups directory, and the writes (like, post, comment, delete).
///
/// Reads are cached in memory and on the device ([kitsuCached]): reopening a feed, a post or the
/// groups within their age sends nothing; `force` (pull to refresh) reads Kitsu again. Writes go
/// through `sendAuthenticated` (JSON:API, the user's token), only on the user's tap, and drop
/// what they make stale. New posts are held to Kitsu's three a minute ([postsPerMinute]).
class KitsuFeedService {
  KitsuFeedService({
    KitsuHttp? http,
    KitsuGraphql? graphql,
    KitsuViewer? viewer,
    KitsuMemoryCache? cache,
    bool Function()? signedIn,
    DateTime Function()? clock,
  })  : _http = http,
        _graphql = graphql,
        _viewer = viewer,
        _cache = cache,
        _signedIn = signedIn ?? (() => UserManager.instance.isAuthenticated(AccountType.kitsu)),
        _clock = clock ?? DateTime.now;

  /// Replaced by tests.
  static KitsuFeedService instance = KitsuFeedService();

  static const Duration feedAge = Duration(minutes: 10);
  static const Duration groupsAge = Duration(hours: 1);
  static const int postsPerMinute = 3;
  static const int pageSize = 20;

  final KitsuHttp? _http;
  final KitsuGraphql? _graphql;
  final KitsuViewer? _viewer;
  final KitsuMemoryCache? _cache;
  final bool Function() _signedIn;
  final DateTime Function() _clock;

  KitsuHttp get _rest => _http ?? KitsuHttp.instance;
  KitsuGraphql get _gql => _graphql ?? KitsuGraphql.instance;
  KitsuViewer get _me => _viewer ?? KitsuViewer.instance;
  KitsuMemoryCache get _memory => _cache ?? KitsuMemoryCache.instance;

  bool get signedIn => _signedIn();

  /// The signed-in user's Kitsu id, null signed out (or when the account cannot be read).
  Future<String?> viewerId() async {
    if (!signedIn) return null;
    try {
      return await _me.id();
    } catch (_) {
      return null;
    }
  }

  /// The signed-in user's name and picture (shown on what they just posted).
  Future<KitsuFeedUser?> viewer() async {
    if (!signedIn) return null;
    try {
      final data = await _me.get(maxAge: null);
      final id = data.id;
      if (id == null) return null;
      return KitsuFeedUser(id: id, name: data.name, slug: data.slug, avatarUrl: data.avatarUrl);
    } catch (_) {
      return null;
    }
  }

  // -- feeds ----------------------------------------------------------------------------------

  /// One page of [scope] (posts only, newest first) with each post's title and group and, signed
  /// in, which of them the user liked.
  Future<KitsuFeedChunk> feed(KitsuFeedScope scope, {String? cursor, bool force = false}) async {
    final me = await viewerId();
    if (scope.auth && me == null) throw const KitsuSessionExpired();
    final path = scope.path.replaceAll('{me}', me ?? '');
    final key = 'feed:${scope.key}${scope.auth ? ':$me' : ''}:${cursor ?? '0'}';
    final chunk = await kitsuCached<KitsuFeedChunk>(
      key,
      maxAge: feedAge,
      force: force,
      large: true,
      cache: _cache,
      load: () => _rest.getJson(path, auth: scope.auth, query: {
        'filter[kind]': 'posts',
        'include': 'subject,subject.user,subject.media,subject.target_group',
        'fields[anime]': 'canonicalTitle,posterImage,slug',
        'fields[manga]': 'canonicalTitle,posterImage,slug',
        'fields[groups]': 'name,slug',
        'page[limit]': '$pageSize',
        if (cursor != null) 'page[cursor]': cursor,
      }),
      parse: (json) => parseFeed(json is Map<String, dynamic> ? json : const {}),
    );
    if (me == null) return chunk;
    final ids = [
      for (final i in chunk.page.items)
        if (i.post != null) i.post!.id,
    ];
    if (ids.isEmpty) return chunk;
    try {
      final liked = await postLikes(ids, force: force);
      return KitsuFeedChunk(chunk.page, extras: chunk.extras, liked: liked);
    } catch (_) {
      return chunk;
    }
  }

  /// A feed document with the title and group of each included post.
  @visibleForTesting
  static KitsuFeedChunk parseFeed(Map<String, dynamic> json) {
    final page = KitsuFeedPage.parse(json);
    final doc = KitsuDocument.from(json);
    final extras = <String, KitsuPostExtras>{};
    for (final item in page.items) {
      final post = item.post;
      if (post == null) continue;
      final res = doc.included['posts:${post.id}'];
      if (res == null) continue;
      final media = doc.related(res, 'media');
      final group = doc.related(res, 'targetGroup') ?? doc.related(res, 'target_group');
      extras[post.id] = KitsuPostExtras(
        media: media == null ? null : _postMedia(media),
        groupId: group == null ? null : '${group['id']}',
        groupName: group == null ? null : kitsuAttrs(group)['name'] as String?,
      );
    }
    return KitsuFeedChunk(page, extras: extras);
  }

  static KitsuPostMedia? _postMedia(Map<String, dynamic> res) {
    final a = kitsuAttrs(res);
    final title = a['canonicalTitle'];
    final poster = a['posterImage'];
    String? pic(String k) => poster is Map && poster[k] is String ? poster[k] as String : null;
    if (title is! String) return null;
    return KitsuPostMedia(
      kind: res['type'] == 'manga' ? KitsuMediaKind.manga : KitsuMediaKind.anime,
      id: '${res['id']}',
      slug: a['slug'] as String?,
      title: title,
      posterUrl: pic('small') ?? pic('medium') ?? pic('original'),
    );
  }

  // -- likes ----------------------------------------------------------------------------------

  /// Like id by post id, for the [postIds] the signed-in user liked (one request per page).
  Future<Map<String, String>> postLikes(List<String> postIds, {bool force = false}) =>
      _likes('post', postIds, force: force);

  /// Like id by comment id, for the [commentIds] the signed-in user liked.
  Future<Map<String, String>> commentLikes(List<String> commentIds, {bool force = false}) =>
      _likes('comment', commentIds, force: force);

  Future<Map<String, String>> _likes(String subject, List<String> ids, {required bool force}) async {
    final me = await viewerId();
    if (me == null || ids.isEmpty) return const {};
    return kitsuCached<Map<String, String>>(
      'likes:$subject:$me:${KitsuDiskCache.stableIdsHash(ids)}',
      maxAge: feedAge,
      force: force,
      cache: _cache,
      load: () => _rest.getJson('/$subject-likes', auth: true, query: {
        'filter[${subject}Id]': ids.join(','),
        'filter[userId]': me,
        'include': subject,
        'fields[${subject}s]': 'createdAt',
        'page[limit]': '${ids.length.clamp(1, 20)}',
      }),
      parse: (json) => parseLikes(json is Map<String, dynamic> ? json : const {}, subject),
    );
  }

  @visibleForTesting
  static Map<String, String> parseLikes(Map<String, dynamic> json, String subject) {
    final doc = KitsuDocument.from(json);
    return {
      for (final like in doc.data)
        if (((like['relationships'] as Map?)?[subject] as Map?)?['data'] case final Map ref) '${ref['id']}': '${like['id']}',
    };
  }

  Future<void> _forgetLikes(String subject) async {
    final me = await viewerId();
    if (me != null) await _memory.forgetPrefix('likes:$subject:$me:');
  }

  /// Likes post [postId]; returns the like id (what [unlikePost] takes).
  Future<String> likePost(String postId) => _like('post', postId);

  Future<void> unlikePost(String likeId) => _unlike('post', likeId);

  Future<String> likeComment(String commentId) => _like('comment', commentId);

  Future<void> unlikeComment(String likeId) => _unlike('comment', likeId);

  Future<String> _like(String subject, String id) async {
    final me = await _requireMe();
    final json = await _rest.postJson('/$subject-likes', {
      'data': {
        'type': '${subject}Likes',
        'relationships': {
          subject: {
            'data': {'type': '${subject}s', 'id': id}
          },
          'user': {
            'data': {'type': 'users', 'id': me}
          },
        },
      },
    });
    await _forgetLikes(subject);
    final data = json['data'];
    return data is Map ? '${data['id']}' : '';
  }

  Future<void> _unlike(String subject, String likeId) async {
    await _rest.deleteJson('/$subject-likes/$likeId');
    await _forgetLikes(subject);
  }

  Future<String> _requireMe() async {
    final me = await viewerId();
    if (me == null) throw const KitsuSessionExpired();
    return me;
  }

  // -- posts and comments ---------------------------------------------------------------------

  static const String _image = 'original { url width height }';
  static const String _author = 'id name slug avatarImage { $_image }';
  static const String _commentFields = 'id content contentFormatted createdAt author { $_author } likes(first: 1) { totalCount }';

  @visibleForTesting
  static const String threadDocument = '''
query KitsuPostThread(\$id: ID!, \$first: Int!, \$after: String) {
  findPostById(id: \$id) {
    id content contentFormatted isSpoiler isNsfw createdAt
    author { $_author }
    media { __typename id slug titles { canonical } posterImage { $_image } }
    likes(first: 1) { totalCount }
    comments(first: 1) { totalCount }
    thread: comments(first: \$first, after: \$after, sort: [{ on: CREATED_AT, direction: ASCENDING }]) {
      totalCount pageInfo { hasNextPage endCursor }
      nodes {
        $_commentFields
        replies(first: 5, sort: [{ on: CREATED_AT, direction: ASCENDING }]) { totalCount nodes { $_commentFields } }
      }
    }
  }
}''';

  /// A post with a page of its comments (each with its first replies); null when deleted.
  Future<KitsuPostThread?> thread(String postId, {KitsuPageArgs page = const KitsuPageArgs(), bool force = false}) =>
      kitsuCached<KitsuPostThread?>(
        'post:$postId:${page.after ?? ''}',
        maxAge: feedAge,
        force: force,
        large: true,
        cache: _cache,
        load: () async =>
            (await _gql.execute(threadDocument, variables: {'id': postId, ...page.toVariables()})).data,
        parse: parseThread,
      );

  @visibleForTesting
  static KitsuPostThread? parseThread(Object? json) {
    final root = json is Map ? json['findPostById'] : null;
    if (root is! Map<String, dynamic>) return null;
    final post = KitsuPost.parse(root);
    if (post == null) return null;
    return KitsuPostThread(post, KitsuConnection.parse(root['thread'], KitsuComment.parse));
  }

  /// The replies of comment [commentId] from [offset], oldest first, and whether more follow.
  Future<({List<KitsuComment> replies, bool hasMore})> replies(String commentId, {int offset = 0, bool force = false}) =>
      kitsuCached<({List<KitsuComment> replies, bool hasMore})>(
        'replies:$commentId:$offset',
        maxAge: feedAge,
        force: force,
        cache: _cache,
        load: () => _rest.getJson('/comments', query: {
          'filter[parentId]': commentId,
          'include': 'user',
          'fields[users]': 'name,slug,avatar',
          'fields[comments]': 'content,contentFormatted,createdAt,likesCount,user',
          'sort': 'createdAt',
          'page[limit]': '$pageSize',
          'page[offset]': '$offset',
        }),
        parse: (json) => parseComments(json is Map<String, dynamic> ? json : const {}),
      );

  @visibleForTesting
  static ({List<KitsuComment> replies, bool hasMore}) parseComments(Map<String, dynamic> json) {
    final doc = KitsuDocument.from(json);
    final out = <KitsuComment>[];
    for (final r in doc.data) {
      final c = _comment(r, doc.related(r, 'user'));
      if (c != null) out.add(c);
    }
    return (replies: out, hasMore: doc.hasNext);
  }

  static KitsuComment? _comment(Map<String, dynamic> r, Map<String, dynamic>? user, {KitsuFeedUser? fallback}) {
    final a = kitsuAttrs(r);
    final ua = user == null ? const <String, dynamic>{} : kitsuAttrs(user);
    final avatar = ua['avatar'];
    final avatarUrl = avatar is Map ? (avatar['small'] ?? avatar['medium'] ?? avatar['original']) as String? : fallback?.avatarUrl;
    final name = ua['name'] as String? ?? fallback?.name;
    final userId = user == null ? fallback?.id : '${user['id']}';
    if (name == null || userId == null) return null;
    return KitsuComment(
      id: '${r['id']}',
      content: a['content'] as String? ?? '',
      contentHtml: a['contentFormatted'] as String?,
      createdAt: DateTime.tryParse('${a['createdAt'] ?? ''}'),
      author: KitsuAuthor(
        id: userId,
        name: name,
        slug: ua['slug'] as String? ?? fallback?.slug,
        avatar: avatarUrl == null ? null : KitsuImage(avatarUrl),
      ),
      likes: (a['likesCount'] as num?)?.toInt() ?? 0,
      repliesCount: (a['repliesCount'] as num?)?.toInt() ?? 0,
    );
  }

  /// Keeps new posts to [postsPerMinute]: the times of the last ones.
  final List<DateTime> _posted = [];

  /// How long before a new post is allowed, zero when it is.
  Duration postWait() {
    final now = _clock();
    _posted.removeWhere((t) => now.difference(t) >= const Duration(minutes: 1));
    if (_posted.length < postsPerMinute) return Duration.zero;
    return const Duration(minutes: 1) - now.difference(_posted.first);
  }

  /// Posts [content] on the user's feed, in group [groupId], or about a title. Throws
  /// [KitsuPostLimit] past three posts a minute.
  Future<KitsuFeedPost> createPost({
    required String content,
    bool spoiler = false,
    bool nsfw = false,
    String? groupId,
    KitsuMediaKind? mediaKind,
    String? mediaId,
  }) async {
    final wait = postWait();
    if (wait > Duration.zero) throw KitsuPostLimit(wait);
    final me = await _requireMe();
    _posted.add(_clock());
    final json = await _rest.postJson('/posts', {
      'data': {
        'type': 'posts',
        'attributes': {'content': content, 'spoiler': spoiler, 'nsfw': nsfw},
        'relationships': {
          'user': {
            'data': {'type': 'users', 'id': me}
          },
          if (groupId != null)
            'targetGroup': {
              'data': {'type': 'groups', 'id': groupId}
            },
          if (mediaKind != null && mediaId != null)
            'media': {
              'data': {'type': mediaKind.path, 'id': mediaId}
            },
        },
      },
    });
    await _memory.forgetPrefix('feed:');
    final data = json['data'];
    final a = data is Map<String, dynamic> ? kitsuAttrs(data) : const <String, dynamic>{};
    return KitsuFeedPost(
      id: data is Map ? '${data['id']}' : '',
      content: a['content'] as String? ?? content,
      contentHtml: a['contentFormatted'] as String?,
      isSpoiler: a['spoiler'] == true || spoiler,
      isNsfw: a['nsfw'] == true || nsfw,
      createdAt: DateTime.tryParse('${a['createdAt'] ?? ''}') ?? _clock(),
      user: await viewer(),
    );
  }

  /// Comments [content] on post [postId], or replies to comment [parentId] of it.
  Future<KitsuComment> createComment({required String postId, required String content, String? parentId}) async {
    final me = await _requireMe();
    final json = await _rest.postJson('/comments', {
      'data': {
        'type': 'comments',
        'attributes': {'content': content},
        'relationships': {
          'post': {
            'data': {'type': 'posts', 'id': postId}
          },
          'user': {
            'data': {'type': 'users', 'id': me}
          },
          if (parentId != null)
            'parent': {
              'data': {'type': 'comments', 'id': parentId}
            },
        },
      },
    });
    await _forgetPost(postId, parentId);
    final data = json['data'];
    final fallback = await viewer();
    final comment = data is Map<String, dynamic> ? _comment(data, null, fallback: fallback) : null;
    return comment ??
        KitsuComment(
          id: data is Map ? '${data['id']}' : '',
          content: content,
          createdAt: _clock(),
          author: KitsuAuthor(id: me, name: fallback?.name ?? '', slug: fallback?.slug),
        );
  }

  Future<void> deletePost(String postId) async {
    await _rest.deleteJson('/posts/$postId');
    await _memory.forgetPrefix('feed:');
    await _memory.forgetPrefix('post:$postId:');
  }

  Future<void> deleteComment(String commentId, {required String postId, String? parentId}) async {
    await _rest.deleteJson('/comments/$commentId');
    await _forgetPost(postId, parentId);
  }

  Future<void> _forgetPost(String postId, String? parentId) async {
    await _memory.forgetPrefix('post:$postId:');
    if (parentId != null) await _memory.forgetPrefix('replies:$parentId:');
  }

  // -- groups ---------------------------------------------------------------------------------

  /// A page of the groups directory, most recently active first; [query] searches by name.
  Future<KitsuGroupPage> groups({int offset = 0, String? query, String sort = '-lastActivityAt', bool force = false}) {
    final q = query?.trim() ?? '';
    return kitsuCached<KitsuGroupPage>(
      'groups:$sort:${q.toLowerCase()}:$offset',
      maxAge: groupsAge,
      force: force,
      cache: _cache,
      load: () => _rest.getJson('/groups', query: {
        'sort': sort,
        'page[limit]': '$pageSize',
        'page[offset]': '$offset',
        'fields[groups]': 'name,slug,membersCount,tagline,lastActivityAt,nsfw,avatar',
        if (q.isNotEmpty) 'filter[query]': q,
      }),
      parse: (json) => parseGroups(json is Map<String, dynamic> ? json : const {}, offset),
    );
  }

  @visibleForTesting
  static KitsuGroupPage parseGroups(Map<String, dynamic> json, int offset) {
    final doc = KitsuDocument.from(json);
    final groups = [
      for (final r in doc.data)
        if (KitsuGroup.parse(r) case final g?) g,
    ];
    final total = (doc.meta['count'] as num?)?.toInt();
    return KitsuGroupPage(groups, total, doc.hasNext ? offset + doc.data.length : null);
  }
}
