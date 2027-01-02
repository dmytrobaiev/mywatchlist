import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cast_jsonapi.dart' show kitsuOffsetOf;
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart' show KitsuSessionExpired;

/// The signed-in user's side of one title as Kitsu sent it: their `myLibraryEntry` (null = not
/// in the library). A kept [KitsuMine] means "known", whatever the entry.
@immutable
class KitsuMine {
  final Map<String, dynamic>? entry;
  const KitsuMine(this.entry);

  static KitsuMine fromJson(Object? json) =>
      KitsuMine(json is Map && json['entry'] is Map<String, dynamic> ? json['entry'] as Map<String, dynamic> : null);

  Map<String, Object?> toJson() => {'entry': entry};
}

/// The id of the user's favourite of one title (null = not a favourite).
@immutable
class KitsuFavouriteMark {
  final String? id;
  const KitsuFavouriteMark(this.id);

  bool get isFavourite => id != null;

  static KitsuFavouriteMark fromJson(Object? json) =>
      KitsuFavouriteMark(json is Map && json['id'] != null ? '${json['id']}' : null);
}

/// Reads of the native Kitsu title page, on top of [KitsuGraphql].
///
/// - [detail]: ONE GraphQL request for everything the first screen shows; signed in, the same
///   request carries the user's library entry (kept apart, under the user's key: the title
///   itself is the same for everyone).
/// - [ratings]: the rating histogram, JSON:API (GraphQL has none), read when its section nears.
/// - [characters]: JSON:API (GraphQL's voices of a character are empty), pages of 20, the first
///   one read when the Characters section nears and shared with the full cast.
/// - [units], [staff], [reactions]: the pages after the first, when asked.
///
/// Every answer goes through [kitsuCached]: memory, then the device (`query_cache`), then one
/// request, each kept [ttl] (30 minutes). Reopening a title, or starting the app again within
/// that time, sends nothing; pull to refresh passes `force`.
class KitsuMediaDetailService {
  KitsuMediaDetailService({
    KitsuGraphql? graphql,
    this.ttl = const Duration(minutes: 30),
    KitsuMemoryCache? cache,
  })  : _graphql = graphql,
        _cache = cache;

  /// Replaced by tests.
  static KitsuMediaDetailService instance = KitsuMediaDetailService();

  /// Episodes or chapters of the first read.
  static const int unitsPage = 20;

  final KitsuGraphql? _graphql;
  final KitsuMemoryCache? _cache;
  final Duration ttl;

  KitsuGraphql get _gql => _graphql ?? KitsuGraphql.instance;

  /// When each user's side was last read from Kitsu or written, in this run.
  final Map<String, DateTime> _mineSetAt = {};

  /// Whether the user's side of [id] was read from Kitsu or written at [since] or later (not a
  /// copy kept from before).
  bool mineSetSince(String user, KitsuMediaKind kind, String id, DateTime since) {
    final at = _mineSetAt[mineKey(user, kind, id)];
    return at != null && !at.isBefore(since);
  }
  KitsuMemoryCache get cache => _cache ?? KitsuMemoryCache.instance;

  static String detailKey(KitsuMediaKind kind, String key) => 'title:v2:${kind.path}:$key';
  static String ratingsKey(KitsuMediaKind kind, String id) => 'title-ratings:${kind.path}:$id';
  static String mineKey(String user, KitsuMediaKind kind, String id) => 'title-mine:$user:${kind.path}:$id';
  static String favouriteKey(String user, KitsuMediaKind kind, String id) => 'title-fav:$user:${kind.path}:$id';
  static String _pageKey(String what, KitsuMediaKind kind, String id, KitsuPageArgs page) =>
      'title-$what:${kind.path}:$id:${page.first}:${page.after ?? ''}';

  /// The kept title of [key] (id or slug), whatever its age: shown at once while it reloads.
  KitsuMediaDetail? peek(KitsuMediaKind kind, String key) => cache.peek<KitsuMediaDetail>(detailKey(kind, key));

  /// The kept side of [user] for title [id] while it is fresh.
  KitsuMine? peekMine(String user, KitsuMediaKind kind, String id) =>
      cache.peek<KitsuMine>(mineKey(user, kind, id), maxAge: ttl);

  KitsuFavouriteMark? peekFavourite(String user, KitsuMediaKind kind, String id) =>
      cache.peek<KitsuFavouriteMark>(favouriteKey(user, kind, id), maxAge: ttl);

  KitsuRatingFrequencies? peekRatings(KitsuMediaKind kind, String id) =>
      cache.peek<KitsuRatingFrequencies>(ratingsKey(kind, id), maxAge: ttl);

  /// The kept page [page] of episodes or chapters while it is fresh.
  KitsuConnection<KitsuUnit>? peekUnits(KitsuMediaKind kind, String id, KitsuPageArgs page) =>
      cache.peek<KitsuConnection<KitsuUnit>>(_pageKey('units', kind, id, page), maxAge: ttl);

  /// The title by [id] (preferred) or [slug]. Null when Kitsu has no such title; throws on
  /// network and server errors.
  ///
  /// [user] (the signed-in username) asks the user's entry in the same request when it is not
  /// kept already ([peekMine]); it is kept under [mineKey], not with the title.
  Future<KitsuMediaDetail?> detail(
    KitsuMediaKind kind, {
    String? id,
    String? slug,
    bool force = false,
    String? user,
  }) async {
    assert(id != null || slug != null, 'give an id or a slug');
    final key = id ?? slug!;
    final found = await kitsuCached<KitsuMediaDetail?>(
      detailKey(kind, key),
      maxAge: ttl,
      force: force,
      large: true,
      cache: cache,
      keep: (json) => json is Map,
      load: () => _read(kind, id: id, slug: slug, user: user, force: force),
      parse: KitsuMediaDetail.parse,
    );
    if (found != null) {
      // Known under both keys: a tile opens by id, a related title or a link by slug.
      final at = cache.readAt(detailKey(kind, key));
      for (final other in {found.id, found.slug}) {
        if (other != key) cache.put(detailKey(kind, other), found, at: at);
      }
    }
    return found;
  }

  Future<Map<String, dynamic>?> _read(
    KitsuMediaKind kind, {
    String? id,
    String? slug,
    String? user,
    required bool force,
  }) async {
    final mine = user != null && (force || id == null || peekMine(user, kind, id) == null);
    Map<String, dynamic>? raw;
    try {
      raw = await _gql.mediaDetailJson(kind, id: id, slug: slug, units: unitsPage, auth: user != null, mine: mine);
    } on KitsuSessionExpired {
      if (user == null) rethrow;
      // The session is gone: the title still shows, without the user's side.
      raw = await _gql.mediaDetailJson(kind, id: id, slug: slug, units: unitsPage);
    }
    if (raw == null) return null;
    final copy = Map<String, dynamic>.of(raw);
    if (copy.containsKey('myLibraryEntry')) {
      final entry = copy.remove('myLibraryEntry');
      final titleId = '${copy['id']}';
      if (user != null) keepMine(user, kind, titleId, entry is Map<String, dynamic> ? entry : null);
    }
    return copy;
  }

  /// The user's entry of title [id]: kept, else one small request.
  Future<KitsuMine> mine(String user, KitsuMediaKind kind, String id, {bool force = false}) => kitsuCached<KitsuMine>(
        mineKey(user, kind, id),
        maxAge: ttl,
        force: force,
        cache: cache,
        load: () async {
          final entry = await _gql.myLibraryEntryJson(kind, id);
          _mineSetAt[mineKey(user, kind, id)] = DateTime.now();
          return {'entry': entry};
        },
        parse: KitsuMine.fromJson,
      );

  /// Keeps [entry] (Kitsu's `myLibraryEntry` object, null = not in the library) as the user's
  /// side of title [id], in memory and on the device: after a write, reopening sends nothing.
  void keepMine(String user, KitsuMediaKind kind, String id, Map<String, dynamic>? entry) {
    final key = mineKey(user, kind, id);
    _mineSetAt[key] = DateTime.now();
    final value = KitsuMine(entry);
    cache.put(key, value);
    unawaited(cache.disk.write(key, value.toJson(), maxAge: ttl));
  }

  /// Whether title [id] is one of [user]'s favourites: kept, else [lookup] (JSON:API, GraphQL
  /// has no such field).
  Future<KitsuFavouriteMark> favourite(
    String user,
    KitsuMediaKind kind,
    String id, {
    required Future<String?> Function() lookup,
    bool force = false,
  }) =>
      kitsuCached<KitsuFavouriteMark>(
        favouriteKey(user, kind, id),
        maxAge: ttl,
        force: force,
        cache: cache,
        load: () async => {'id': await lookup()},
        parse: KitsuFavouriteMark.fromJson,
      );

  /// Keeps the favourite [favouriteId] (null = removed) written just now.
  void keepFavourite(String user, KitsuMediaKind kind, String id, String? favouriteId) {
    final key = favouriteKey(user, kind, id);
    cache.put(key, KitsuFavouriteMark(favouriteId));
    unawaited(cache.disk.write(key, {'id': favouriteId}, maxAge: ttl));
  }

  /// The rating histogram of [id]; empty when nobody rated it. Throws on errors.
  Future<KitsuRatingFrequencies> ratings(KitsuMediaKind kind, String id, {bool force = false}) =>
      kitsuCached<KitsuRatingFrequencies>(
        ratingsKey(kind, id),
        maxAge: ttl,
        force: force,
        cache: cache,
        load: () => _gql.ratingFrequenciesJson(kind, id),
        parse: (json) => KitsuRatingFrequencies.parse(json is Map<String, dynamic> ? json : const {}),
      );

  Future<KitsuConnection<T>> _page<T>(
    String what,
    KitsuMediaKind kind,
    String id,
    KitsuPageArgs page,
    Future<Object?> Function() load,
    T? Function(Map<String, dynamic>) parseNode,
  ) =>
      kitsuCached<KitsuConnection<T>>(
        _pageKey(what, kind, id, page),
        maxAge: ttl,
        cache: cache,
        keep: (json) => json is Map,
        load: load,
        parse: (json) => KitsuConnection.parse(json, parseNode),
      );

  /// A page of episodes (anime) or chapters (manga).
  Future<KitsuConnection<KitsuUnit>> units(KitsuMediaKind kind, String id, KitsuPageArgs page) =>
      _page('units', kind, id, page, () => _gql.mediaUnitsJson(kind, id, page), KitsuUnit.parse);

  Future<KitsuConnection<KitsuReaction>> reactions(KitsuMediaKind kind, String id, KitsuPageArgs page) => _page(
      'reactions',
      kind,
      id,
      page,
      () async => (await _gql.mediaRootJson(KitsuGraphql.mediaReactionsDocument, kind, id, page))?['reactions'],
      KitsuReaction.parse);

  /// The characters of a JSON:API page (20): the title page's section and the full cast share
  /// the first one.
  static const int castPage = 20;

  /// The key of the page of characters starting at [offset] (JSON:API's page: its size is fixed,
  /// so the key is the offset alone).
  static String castKey(KitsuMediaKind kind, String id, int offset) => 'title-cast:jsonapi:v2:${kind.path}:$id:$offset';

  static KitsuPageArgs _castArgs(KitsuPageArgs page) =>
      KitsuPageArgs.afterOffset(kitsuOffsetOf(page.after), first: castPage);

  /// The kept first page of characters while it is fresh (the section opens filled).
  KitsuConnection<KitsuCharacterRole>? peekCast(KitsuMediaKind kind, String id) =>
      cache.peek<KitsuConnection<KitsuCharacterRole>>(castKey(kind, id, 0), maxAge: ttl);

  /// Characters, main ones first, with every voice actor and their language, Japanese first:
  /// ONE JSON:API request per page of 20 (Kitsu's GraphQL has no voices for characters). The
  /// title page's section reads the first page when it comes near; the full cast goes on from
  /// there. [page]'s cursor is the offset; its size is always [castPage].
  Future<KitsuConnection<KitsuCharacterRole>> characters(KitsuMediaKind kind, String id, KitsuPageArgs page,
      {bool force = false}) {
    final args = _castArgs(page);
    return kitsuCached<KitsuConnection<KitsuCharacterRole>>(
      castKey(kind, id, kitsuOffsetOf(args.after)),
      maxAge: ttl,
      force: force,
      cache: cache,
      keep: (json) => json is Map,
      load: () => _gql.mediaCastJson(kind, id, args),
      parse: (json) => KitsuConnection.parse(json, KitsuCharacterRole.parse),
    );
  }

  Future<KitsuConnection<KitsuStaffMember>> staff(KitsuMediaKind kind, String id, KitsuPageArgs page) => _page(
      'staff',
      kind,
      id,
      page,
      () async => (await _gql.mediaRootJson(KitsuGraphql.mediaStaffDocument, kind, id, page))?['staff'],
      KitsuStaffMember.parse);
}
