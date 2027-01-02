import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';

/// A title of an Explore strip with what its card shows.
@immutable
class KitsuExploreTitle {
  final KitsuMediaRef ref;

  /// Kitsu's approval, 0-100.
  final int? score;
  final int? popularity;
  final String? subtype;

  /// Episodes or chapters, 0 when unknown.
  final int total;

  const KitsuExploreTitle({required this.ref, this.score, this.popularity, this.subtype, this.total = 0});

  static KitsuExploreTitle? parse(Object? json) {
    final ref = KitsuMediaRef.parse(json);
    if (ref == null || json is! Map) return null;
    final rating = json['averageRating'];
    final users = json['userCount'];
    final total = json['episodeCount'] ?? json['chapterCount'];
    return KitsuExploreTitle(
      ref: ref,
      score: rating is num ? rating.round() : (rating is String ? double.tryParse(rating)?.round() : null),
      popularity: users is num ? users.toInt() : null,
      subtype: json['subtype'] is String ? json['subtype'] as String : null,
      total: total is num ? total.toInt() : 0,
    );
  }
}

/// The strips at the bottom of the Explore tab, read together in one request.
@immutable
class KitsuExploreStrips {
  /// The most liked reactions of the titles trending now.
  final List<KitsuReaction> reactions;

  /// What the people the user follows are watching (reading) now; empty signed out.
  final List<KitsuExploreTitle> following;

  const KitsuExploreStrips({this.reactions = const [], this.following = const []});
}

/// One of Kitsu's categories with its place in Kitsu's tree.
@immutable
class KitsuCategoryNode {
  final String id;
  final String slug;
  final String title;
  final bool nsfw;
  final String? parentId;

  const KitsuCategoryNode({
    required this.id,
    required this.slug,
    required this.title,
    this.nsfw = false,
    this.parentId,
  });
}

/// Kitsu's 240-odd categories as a tree (one request, kept a week).
@immutable
class KitsuCategoryTree {
  final List<KitsuCategoryNode> all;
  const KitsuCategoryTree(this.all);

  /// The categories under [parentSlug], adult ones only when [adult], by title.
  List<KitsuCategoryNode> childrenOf(String parentSlug, {bool adult = false}) {
    final parent = bySlug(parentSlug);
    if (parent == null) return const [];
    return [
      for (final c in all)
        if (c.parentId == parent.id && (adult || !c.nsfw)) c,
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  KitsuCategoryNode? bySlug(String slug) {
    for (final c in all) {
      if (c.slug == slug) return c;
    }
    return null;
  }

  String? titleOf(String slug) => bySlug(slug)?.title;
}

/// The reads of the Kitsu Explore tab: the bottom strips (one GraphQL request for all of them,
/// kept 30 minutes), the category tree (kept a week) and the random pick. Each goes through
/// [kitsuCached], so coming back to the tab sends nothing.
class KitsuExploreFeed {
  KitsuExploreFeed({KitsuGraphql? graphql, KitsuMemoryCache? cache, String? Function()? owner})
      : _graphql = graphql,
        _cache = cache,
        _owner = owner ?? (() => UserKitsuV2.instance.username);

  static KitsuExploreFeed instance = KitsuExploreFeed();

  final KitsuGraphql? _graphql;
  final KitsuMemoryCache? _cache;
  final String? Function() _owner;

  KitsuGraphql get _gql => _graphql ?? KitsuGraphql.instance;

  static const Duration stripsMaxAge = Duration(minutes: 30);
  static const Duration categoriesMaxAge = Duration(days: 7);

  static const String _image = 'original { url width height }';
  static const String _card = '__typename id slug titles { canonical } posterImage { $_image }';
  static const String _reaction = 'id reaction progress createdAt '
      'author { id name slug avatarImage { $_image } } likes(first: 1) { totalCount }';

  static String _reactions(String type) =>
      '... on $type { reactions(first: 2, sort: [{ on: UP_VOTES_COUNT, direction: DESCENDING }]) '
      '{ nodes { $_reaction } } }';

  /// The parts of the strips request of [isAnime] (the following strip only when [signedIn]).
  @visibleForTesting
  static Map<String, String> stripParts({required bool isAnime, required bool signedIn}) {
    final type = isAnime ? 'ANIME' : 'MANGA';
    return {
      'reactions': 'globalTrending(mediaType: $type, first: 12) { nodes { $_card '
          '${_reactions('Anime')} ${_reactions('Manga')} } }',
      if (signedIn)
        'following': 'localTrending(mediaType: $type, first: 20) { nodes { $_card '
            '... on Anime { averageRating userCount subtype episodeCount } '
            '... on Manga { averageRating userCount subtype chapterCount } } }',
    };
  }

  /// The bottom strips of [isAnime]'s Explore, one request.
  Future<KitsuExploreStrips> strips({required bool isAnime, required bool signedIn, bool force = false}) {
    final owner = signedIn ? (_owner() ?? '') : '';
    return kitsuCached<KitsuExploreStrips>(
      'explore:strips:${isAnime ? 'anime' : 'manga'}:$owner',
      maxAge: stripsMaxAge,
      force: force,
      cache: _cache,
      load: () async {
        final page = await _gql.batch(stripParts(isAnime: isAnime, signedIn: signedIn), auth: signedIn);
        if (page['reactions'] == null && (!signedIn || page['following'] == null)) {
          throw page.errors['reactions'] ?? const KitsuGraphqlError(['No data']);
        }
        return page.data;
      },
      parse: parseStrips,
    );
  }

  @visibleForTesting
  static KitsuExploreStrips parseStrips(Object? json) {
    final data = json is Map ? json : const {};
    final reactions = <KitsuReaction>[];
    final nodes = (data['reactions'] is Map ? (data['reactions'] as Map)['nodes'] : null);
    if (nodes is List) {
      for (final n in nodes) {
        final media = KitsuMediaRef.parse(n);
        final inner = n is Map && n['reactions'] is Map ? (n['reactions'] as Map)['nodes'] : null;
        if (media == null || inner is! List) continue;
        for (final r in inner) {
          if (r is! Map<String, dynamic>) continue;
          final parsed = KitsuReaction.parse(r);
          if (parsed == null) continue;
          reactions.add(KitsuReaction(
            id: parsed.id,
            text: parsed.text,
            progress: parsed.progress,
            author: parsed.author,
            createdAt: parsed.createdAt,
            likes: parsed.likes,
            media: media,
          ));
        }
      }
    }
    reactions.sort((a, b) => b.likes.compareTo(a.likes));
    final following = <KitsuExploreTitle>[];
    final f = data['following'] is Map ? (data['following'] as Map)['nodes'] : null;
    if (f is List) {
      for (final n in f) {
        final t = KitsuExploreTitle.parse(n);
        if (t != null) following.add(t);
      }
    }
    return KitsuExploreStrips(reactions: reactions, following: following);
  }

  /// Kitsu's category tree.
  Future<KitsuCategoryTree> categoryTree({bool force = false}) => kitsuCached<KitsuCategoryTree>(
        'explore:categories:tree',
        maxAge: categoriesMaxAge,
        force: force,
        cache: _cache,
        large: true,
        load: () async => (await _gql.execute(
                'query { categories(first: 400) { nodes { id slug title(locales: ["en"]) isNsfw parent { id } } } }'))
            .data,
        parse: parseTree,
      );

  @visibleForTesting
  static KitsuCategoryTree parseTree(Object? json) {
    final root = json is Map ? json['categories'] : null;
    final nodes = root is Map ? root['nodes'] : null;
    if (nodes is! List) return const KitsuCategoryTree([]);
    final out = <KitsuCategoryNode>[];
    for (final n in nodes) {
      if (n is! Map) continue;
      final slug = n['slug'];
      if (slug is! String || slug.isEmpty) continue;
      final title = n['title'];
      String? name;
      if (title is String) name = title;
      if (title is Map) {
        name = title['en'] is String ? title['en'] as String : null;
        name ??= title.values.whereType<String>().where((v) => v.isNotEmpty).firstOrNull;
      }
      final parent = n['parent'];
      out.add(KitsuCategoryNode(
        id: '${n['id']}',
        slug: slug,
        title: (name == null || name.isEmpty) ? _words(slug) : name,
        nsfw: n['isNsfw'] == true,
        parentId: parent is Map && parent['id'] != null ? '${parent['id']}' : null,
      ));
    }
    return KitsuCategoryTree(out);
  }

  static String _words(String slug) {
    final t = slug.replaceAll('-', ' ');
    return t.isEmpty ? slug : t[0].toUpperCase() + t.substring(1);
  }

  /// A random title of [isAnime] (never an adult one), null when Kitsu gives none. One request:
  /// the title page reads the rest.
  Future<KitsuMediaRef?> randomTitle({required bool isAnime}) async {
    final response = await _gql.execute(
        'query(\$type: MediaTypeEnum!) { randomMedia(mediaType: \$type, ageRatings: [G, PG, R]) { $_card } }',
        variables: {'type': isAnime ? KitsuMediaKind.anime.graphql : KitsuMediaKind.manga.graphql});
    return KitsuMediaRef.parse(response.data['randomMedia']);
  }
}
