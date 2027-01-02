import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_feed_service.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';

export 'package:mywatchlist/services/api/Kitsu/kitsu_feed_service.dart'
    show KitsuFeedChunk, KitsuFeedScope, KitsuFeedService, KitsuPostExtras, KitsuPostLimit, KitsuPostMedia;

/// Loads one Kitsu feed page by page for a list screen: the posts of a feed, newest first, with
/// the cursor kept between pages, the title and group of each post ([extrasOf]) and the
/// signed-in user's likes ([likeOf]).
///
/// Items are deduplicated by post id across pages. A failed first load keeps [error] set until
/// [reload]; a failed next page keeps the posts already shown and sets [loadMoreFailed] so the
/// list can offer a retry. [reload] (pull to refresh, retry) reads Kitsu again; the first load
/// takes the kept answer, so reopening a feed sends nothing.
class KitsuFeedController extends ChangeNotifier {
  /// A feed read page by page, without extras.
  KitsuFeedController(Future<KitsuFeedPage> Function(String? cursor) fetch)
      : _fetch = ((cursor, _) async => KitsuFeedChunk(await fetch(cursor)));

  /// A feed read with the extras of each page; `force` is true on [reload].
  KitsuFeedController.chunks(Future<KitsuFeedChunk> Function(String? cursor, bool force) fetch) : _fetch = fetch;

  final Future<KitsuFeedChunk> Function(String? cursor, bool force) _fetch;

  final List<KitsuFeedPost> _posts = [];
  final Set<String> _seen = {};
  final Map<String, KitsuPostExtras> _extras = {};
  final Map<String, String> _likes = {};
  String? _cursor;
  bool _hasMore = true;
  bool _loading = false;
  bool _loaded = false;
  bool _force = false;
  Object? _error;
  bool _loadMoreFailed = false;
  bool _disposed = false;

  /// Bumped on [reload] so a page that answers late for an older load is ignored.
  int _generation = 0;

  List<KitsuFeedPost> get posts => List.unmodifiable(_posts);
  int get length => _posts.length;
  KitsuFeedPost operator [](int index) => _posts[index];
  bool get hasMore => _hasMore;
  bool get isLoading => _loading;

  /// True once a first page answered (even empty).
  bool get isLoaded => _loaded;
  Object? get error => _error;
  bool get loadMoreFailed => _loadMoreFailed;

  /// The first load is running and nothing is shown yet.
  bool get isFirstLoad => _loading && _posts.isEmpty;

  /// The title and group of post [id].
  KitsuPostExtras extrasOf(String id) => _extras[id] ?? KitsuPostExtras.none;

  /// The signed-in user's like of post [id], null when they did not like it.
  String? likeOf(String id) => _likes[id];

  /// Starts again from the first page, read from Kitsu (pull to refresh, retry).
  Future<void> reload() {
    _generation++;
    _posts.clear();
    _seen.clear();
    _extras.clear();
    _likes.clear();
    _cursor = null;
    _hasMore = true;
    _loading = false;
    _loaded = false;
    _force = true;
    _error = null;
    _loadMoreFailed = false;
    return loadMore();
  }

  /// Loads the next page; does nothing while loading or on the last page.
  Future<void> loadMore() async {
    if (_loading || !_hasMore) return;
    final generation = _generation;
    final force = _force;
    _loading = true;
    _loadMoreFailed = false;
    _notify();
    try {
      final chunk = await _fetch(_cursor, force);
      if (generation != _generation) return;
      _force = false;
      final page = chunk.page;
      for (final item in page.items) {
        final post = item.post;
        if (post != null && _seen.add(post.id)) _posts.add(post);
      }
      _extras.addAll(chunk.extras);
      _likes.addAll(chunk.liked);
      _cursor = page.nextCursor;
      _hasMore = page.hasMore;
      _loaded = true;
      _error = null;
    } catch (e) {
      if (generation != _generation) return;
      if (_posts.isEmpty) {
        _error = e;
      } else {
        _loadMoreFailed = true;
      }
      _hasMore = _posts.isNotEmpty;
    } finally {
      if (generation == _generation) {
        _loading = false;
        _notify();
      }
    }
  }

  /// Shows [post] first (the user just posted it).
  void insert(KitsuFeedPost post, [KitsuPostExtras extras = KitsuPostExtras.none]) {
    if (!_seen.add(post.id)) return;
    _posts.insert(0, post);
    _extras[post.id] = extras;
    _loaded = true;
    _error = null;
    _notify();
  }

  /// Post [id] is gone (the user deleted it).
  void remove(String id) {
    _posts.removeWhere((p) => p.id == id);
    _seen.remove(id);
    _notify();
  }

  /// Post [id] is now liked with [likeId] (null: not liked) and has [count] likes.
  void setLike(String id, String? likeId, int count) {
    final i = _posts.indexWhere((p) => p.id == id);
    if (likeId == null) {
      _likes.remove(id);
    } else {
      _likes[id] = likeId;
    }
    if (i >= 0) _posts[i] = copyFeedPost(_posts[i], likesCount: count);
    _notify();
  }

  /// Post [id] has [count] comments now (the user commented on its page).
  void setComments(String id, int count) {
    final i = _posts.indexWhere((p) => p.id == id);
    if (i < 0) return;
    _posts[i] = copyFeedPost(_posts[i], commentsCount: count);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// [post] with other counts.
KitsuFeedPost copyFeedPost(KitsuFeedPost post, {int? likesCount, int? commentsCount}) => KitsuFeedPost(
      id: post.id,
      content: post.content,
      contentHtml: post.contentHtml,
      isSpoiler: post.isSpoiler,
      isNsfw: post.isNsfw,
      createdAt: post.createdAt,
      commentsCount: commentsCount ?? post.commentsCount,
      likesCount: likesCount ?? post.likesCount,
      user: post.user,
    );

/// The feeds the community screens read, through [KitsuFeedService] (cached in memory and on the
/// device, with each post's title, group and the user's likes).
///
/// Built with only a [KitsuGraphql] client (older tests), the feeds are read through that
/// client's own JSON:API calls, uncached and without extras.
class KitsuFeed {
  KitsuFeed({KitsuGraphql? client, KitsuHttp? http, KitsuFeedService? service, KitsuMemoryCache? cache})
      : _client = client,
        _legacy = client != null && http == null && service == null,
        service = service ??
            ((client == null && http == null && cache == null)
                ? KitsuFeedService.instance
                : KitsuFeedService(graphql: client, http: http, cache: cache));

  final KitsuGraphql? _client;
  final bool _legacy;

  /// Reads and writes of the community screens.
  final KitsuFeedService service;

  KitsuGraphql get _gql => _client ?? KitsuGraphql.instance;

  /// The official Kitsu News Network group: its feed is the Kitsu news.
  static const String newsGroupId = '596';

  /// Kitsu's site, for what the app does not show.
  static const String siteUrl = 'https://kitsu.app';

  static String postUrl(String id) => '$siteUrl/posts/$id';
  static String groupUrl(String slugOrId) => '$siteUrl/groups/$slugOrId';

  KitsuFeedController _scoped(KitsuFeedScope scope, Future<KitsuFeedPage> Function(String? cursor) legacy) =>
      _legacy
          ? KitsuFeedController(legacy)
          : KitsuFeedController.chunks((cursor, force) => service.feed(scope, cursor: cursor, force: force));

  /// The people the signed-in user follows.
  KitsuFeedController following() => KitsuFeedController.chunks(
      (cursor, force) => service.feed(KitsuFeedScope.following, cursor: cursor, force: force));

  /// Latest posts of the whole site.
  KitsuFeedController latest() => _scoped(KitsuFeedScope.global, (c) => _gql.globalFeed(cursor: c));

  /// News posts (group 596).
  KitsuFeedController news() => group(newsGroupId);

  /// Posts of one group.
  KitsuFeedController group(String groupId) =>
      _scoped(KitsuFeedScope.group(groupId), (c) => _gql.groupFeed(groupId, cursor: c));

  /// Posts about one title.
  KitsuFeedController media(KitsuMediaKind kind, String mediaId) =>
      _scoped(KitsuFeedScope.media(kind, mediaId), (c) => _gql.mediaFeed(kind, mediaId, cursor: c));

  /// The latest [limit] news posts, for a home row (the News tab's first page: one read for both).
  Future<List<KitsuFeedPost>> newsPosts({int limit = 10}) async {
    final page = _legacy
        ? await _gql.groupFeed(newsGroupId, limit: limit)
        : (await service.feed(KitsuFeedScope.news)).page;
    return [
      for (final item in page.items)
        if (item.post != null) item.post!,
    ].take(limit).toList();
  }

  /// A page of the groups directory.
  Future<KitsuGroupPage> groups({int offset = 0, String sort = '-lastActivityAt', String? query, bool force = false}) =>
      _legacy
          ? _gql.groups(offset: offset, sort: sort, query: query)
          : service.groups(offset: offset, sort: sort, query: query, force: force);

  /// A post with a page of its comments.
  Future<KitsuPostThread?> thread(String postId, [KitsuPageArgs page = const KitsuPageArgs(), bool force = false]) =>
      _legacy ? _gql.post(postId, page) : service.thread(postId, page: page, force: force);
}
