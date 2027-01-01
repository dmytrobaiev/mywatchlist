import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';

/// What the Kitsu search looks for: titles, characters, people or users.
enum KitsuSearchKind {
  anime,
  manga,
  characters,
  people,
  users;

  bool get isMedia => this == anime || this == manga;
}

/// A character, person or user found by the search.
@immutable
class KitsuSearchHit {
  final KitsuSearchKind kind;
  final String id;
  final String name;

  /// The user's slug (their profile address), the character's or person's slug.
  final String? slug;
  final String? imageUrl;

  /// A second line (the character's other name).
  final String? detail;

  const KitsuSearchHit({
    required this.kind,
    required this.id,
    required this.name,
    this.slug,
    this.imageUrl,
    this.detail,
  });

  @override
  bool operator ==(Object other) => other is KitsuSearchHit && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}

/// A page of the search: its items and where the next one starts (an offset or a cursor), null
/// when it is the last.
@immutable
class KitsuSearchPage<T> {
  final List<T> items;
  final String? next;
  const KitsuSearchPage(this.items, {this.next});

  bool get hasNext => next != null;
}

/// The Kitsu search, over Kitsu's own API only:
///
/// - titles: JSON:API `/anime` or `/manga` with `filter[text]` and every filter of the sheet,
///   asking only the fields a card shows (no synopsis, no external ids);
/// - characters: JSON:API `/characters?filter[name]=`;
/// - people: Kitsu has no people search (JSON:API refuses a name or text filter, GraphQL has no
///   root field for it), so a name is looked up as the person's address (`findPersonBySlug`,
///   "Kana Hanazawa" and "Hanazawa Kana"), both in one request;
/// - users: GraphQL `searchProfileByUsername`, page by cursor.
///
/// Every answer goes through [kitsuCached] (memory, then the device, 10 minutes): typing a text
/// again, coming back to the results or opening the same page again sends nothing.
class KitsuSearchService {
  KitsuSearchService({KitsuCatalog? catalog, KitsuGraphql? graphql, KitsuMemoryCache? cache})
      : _catalog = catalog,
        _graphql = graphql,
        _cache = cache;

  static KitsuSearchService instance = KitsuSearchService();

  final KitsuCatalog? _catalog;
  final KitsuGraphql? _graphql;
  final KitsuMemoryCache? _cache;

  KitsuCatalog get catalog => _catalog ?? KitsuCatalog.instance;
  KitsuGraphql get _gql => _graphql ?? catalog.graphql;
  KitsuHttp get _http => catalog.http;

  /// How long a search answer is kept.
  static const Duration maxAge = Duration(minutes: 10);

  /// Kitsu's largest page of a media endpoint.
  static const int perPage = KitsuCatalog.maxPage;

  /// The request parameters of a page of titles of [query]: the card fields only.
  @visibleForTesting
  static Map<String, String> mediaParams(KitsuMediaQuery query, {required int limit, required int offset}) => {
        ...query.params(limit: limit, offset: offset, mappings: false),
        'fields[${query.isAnime ? 'anime' : 'manga'}]': KitsuCatalog.cardFields(query.isAnime),
      };

  /// A page of the titles of [query] from [offset].
  Future<KitsuSearchPage<KitsuMedia>> media(KitsuMediaQuery query,
      {int offset = 0, int limit = perPage, bool force = false}) {
    final size = limit.clamp(1, perPage);
    final lang = catalog.titleLang;
    final key = 'search:media:$lang:${KitsuDiskCache.stableHash([query.key, '$offset', '$size'])}';
    return kitsuCached<KitsuSearchPage<KitsuMedia>>(
      key,
      maxAge: maxAge,
      force: force,
      cache: _cache,
      load: () => _http.getJson(query.path, query: mediaParams(query, limit: size, offset: offset)),
      parse: (json) {
        final doc = KitsuDocument.from(json is Map<String, dynamic> ? json : const {});
        final items = KitsuCatalog.parse(doc, isAnime: query.isAnime, titleLang: lang);
        return KitsuSearchPage(items, next: doc.hasNext && items.isNotEmpty ? '${offset + items.length}' : null);
      },
    );
  }

  /// A page of the characters, people or users matching [text]; [after] is the `next` of the
  /// page before.
  Future<KitsuSearchPage<KitsuSearchHit>> hits(KitsuSearchKind kind, String text,
      {String? after, int limit = perPage, bool force = false}) {
    final q = text.trim();
    if (q.isEmpty || kind.isMedia) return Future.value(const KitsuSearchPage([]));
    final size = limit.clamp(1, perPage);
    final key = 'search:${kind.name}:${KitsuDiskCache.stableHash([q.toLowerCase(), after ?? '', '$size'])}';
    switch (kind) {
      case KitsuSearchKind.characters:
        final offset = int.tryParse(after ?? '') ?? 0;
        return kitsuCached(
          key,
          maxAge: maxAge,
          force: force,
          cache: _cache,
          load: () => _http.getJson('/characters', query: {
            'filter[name]': q,
            'fields[characters]': 'canonicalName,name,slug,image',
            'page[limit]': '$size',
            'page[offset]': '$offset',
          }),
          parse: (json) {
            final doc = KitsuDocument.from(json is Map<String, dynamic> ? json : const {});
            final items = parseCharacters(doc);
            return KitsuSearchPage(items, next: doc.hasNext && items.isNotEmpty ? '${offset + doc.data.length}' : null);
          },
        );
      case KitsuSearchKind.people:
        if (after != null) return Future.value(const KitsuSearchPage([]));
        final slugs = personSlugs(q);
        return kitsuCached(
          key,
          maxAge: maxAge,
          force: force,
          cache: _cache,
          load: () async {
            if (slugs.isEmpty) return const <String, dynamic>{};
            final page = await _gql.batch({
              for (var i = 0; i < slugs.length; i++)
                'p$i': 'findPersonBySlug(slug: ${_quote(slugs[i])}) { id slug name image { original { url } } }',
            });
            return page.data;
          },
          parse: (json) => KitsuSearchPage(parsePeople(json)),
        );
      case KitsuSearchKind.users:
        return kitsuCached(
          key,
          maxAge: maxAge,
          force: force,
          cache: _cache,
          load: () async => (await _gql.execute(usersDocument,
                  variables: {'username': q, 'first': size, if (after != null) 'after': after}))
              .data,
          parse: (json) {
            final root = json is Map ? json['searchProfileByUsername'] : null;
            final connection = KitsuConnection.parse(root, KitsuAuthor.parse);
            return KitsuSearchPage(
              [
                for (final a in connection.nodes)
                  KitsuSearchHit(
                    kind: KitsuSearchKind.users,
                    id: a.id,
                    name: a.name,
                    slug: a.slug,
                    imageUrl: a.avatar?.url,
                  ),
              ],
              next: connection.hasNextPage && connection.nodes.isNotEmpty ? connection.endCursor : null,
            );
          },
        );
      case KitsuSearchKind.anime:
      case KitsuSearchKind.manga:
        return Future.value(const KitsuSearchPage([]));
    }
  }

  /// How long the trending lists are kept.
  static const Duration trendingMaxAge = Duration(minutes: 30);

  /// Kitsu's trending anime or manga (of category [categoryId] when given), in Kitsu's order:
  /// the ids of `/trending`, then their cards in one request (`/trending` takes no fields).
  Future<List<KitsuMedia>> trending({required bool isAnime, String? categoryId, bool force = false}) {
    final lang = catalog.titleLang;
    final kind = isAnime ? 'anime' : 'manga';
    return kitsuCached<List<KitsuMedia>>(
      'search:trending:$kind:${categoryId ?? 'all'}:$lang',
      maxAge: trendingMaxAge,
      force: force,
      cache: _cache,
      load: () async {
        final json = await _http.getJson('/trending/$kind', query: {
          'limit': '$perPage',
          if (categoryId != null) ...{'in_category': 'true', 'category': categoryId},
        });
        final ids = [for (final r in KitsuDocument.from(json).data) '${r['id']}'];
        if (ids.isEmpty) return {'ids': <String>[], 'doc': const <String, dynamic>{}};
        final query = KitsuMediaQuery(isAnime: isAnime, filters: {'id': ids.join(',')});
        final doc = await _http.getJson(query.path, query: mediaParams(query, limit: perPage, offset: 0));
        return {'ids': ids, 'doc': doc};
      },
      parse: (json) {
        final m = json is Map ? json : const {};
        final ids = [for (final id in (m['ids'] is List ? m['ids'] as List : const [])) '$id'];
        final doc = KitsuDocument.from(m['doc'] is Map<String, dynamic> ? m['doc'] as Map<String, dynamic> : const {});
        final byId = {for (final t in KitsuCatalog.parse(doc, isAnime: isAnime, titleLang: lang)) '${t.id}': t};
        return [for (final id in ids) if (byId[id] != null) byId[id]!];
      },
    );
  }

  /// Kitsu's user search (`searchProfileByUsername`), the fields of a row.
  static const String usersDocument = r'''
query SearchUsers($username: String!, $first: Int!, $after: String) {
  searchProfileByUsername(username: $username, first: $first, after: $after) {
    pageInfo { hasNextPage endCursor } nodes { id name slug avatarImage { original { url width height } } }
  }
}''';

  static String _quote(String s) => '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

  /// The addresses a person typed as [text] can have on Kitsu: the words in the order typed,
  /// then reversed (Japanese order), e.g. `kana-hanazawa` and `hanazawa-kana`.
  @visibleForTesting
  static List<String> personSlugs(String text) {
    final words = [
      for (final w in text.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
        if (w.isNotEmpty) w,
    ];
    if (words.isEmpty) return const [];
    final direct = words.join('-');
    final reversed = words.reversed.join('-');
    return {direct, reversed}.toList();
  }

  @visibleForTesting
  static List<KitsuSearchHit> parseCharacters(KitsuDocument doc) {
    final out = <KitsuSearchHit>[];
    for (final r in doc.data) {
      final a = kitsuAttrs(r);
      final name = _text(a['canonicalName']) ?? _text(a['name']);
      if (name == null) continue;
      final image = a['image'];
      final other = _text(a['name']);
      out.add(KitsuSearchHit(
        kind: KitsuSearchKind.characters,
        id: '${r['id']}',
        name: name,
        slug: _text(a['slug']),
        // The original: Kitsu's resized character pictures are broken on its CDN.
        imageUrl: image is Map ? (_text(image['original']) ?? _text(image['medium'])) : null,
        detail: other != null && other != name ? other : null,
      ));
    }
    return out;
  }

  @visibleForTesting
  static List<KitsuSearchHit> parsePeople(Object? json) {
    if (json is! Map) return const [];
    final out = <KitsuSearchHit>[];
    final seen = <String>{};
    for (final key in (json.keys.map((k) => '$k').toList()..sort())) {
      final m = json[key];
      if (m is! Map) continue;
      final id = _text('${m['id'] ?? ''}');
      final name = _text(m['name']);
      if (id == null || name == null || !seen.add(id)) continue;
      final image = m['image'];
      final original = image is Map ? image['original'] : null;
      out.add(KitsuSearchHit(
        kind: KitsuSearchKind.people,
        id: id,
        name: name,
        slug: _text(m['slug']),
        imageUrl: original is Map ? _text(original['url']) : null,
      ));
    }
    return out;
  }

  static String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
}
