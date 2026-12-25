import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/relations/relations_timeline_model.dart';

/// Fetches a franchise's same-media relation graph from AniList's public
/// GraphQL API by MAL id (`Media(idMal: ..., type: ...)` + batched BFS via
/// `Page(perPage: 50) { media(id_in: ...) }`) and builds a [RelationsTimeline].
class AnilistRelationsService {
  AnilistRelationsService({
    AnilistGraphql? graphql,
    DateTime Function()? clock,
    this.maxDepth = 8,
    this.maxNodes = 80,
  })  : _graphql = graphql,
        _clock = clock ?? DateTime.now;

  static AnilistRelationsService instance = AnilistRelationsService();

  final AnilistGraphql? _graphql;
  final DateTime Function()? _clock;
  final int maxDepth;
  final int maxNodes;

  AnilistGraphql get _gql => _graphql ?? AnilistGraphql.instance;

  /// Session cache keyed by `'$category:$malId'`; every entry discovered in a
  /// franchise shares the same graph so navigating between seasons is instant.
  final Map<String, _CachedGraph> _cache = {};
  final Map<String, Future<RelationsTimeline?>> _inFlight = {};

  /// Main-story continuity edges that are expanded transitively.
  static const Set<String> _spineEdgeTypes = {
    'PREQUEL',
    'SEQUEL',
    'PARENT',
  };

  /// Franchise-internal branch edges attached from spine nodes (expanded at
  /// most along their own PREQUEL/SEQUEL/PARENT chain so multi-part spin-offs
  /// stay connected without leaking into crossover franchises).
  static const Set<String> _branchEdgeTypes = {
    'SIDE_STORY',
    'SPIN_OFF',
    'ALTERNATIVE',
    'SUMMARY',
    'COMPILATION',
  };

  /// Leaf-only edges attached directly to main-spine nodes, never expanded
  /// further (prevents promotional CMs / crossovers from dragging in unrelated
  /// franchises). `CHARACTER` and `CONTAINS` are ignored completely.
  static const Set<String> _leafOnlyEdgeTypes = {
    'OTHER',
  };

  static const String _mediaFields = '''
    id
    idMal
    type
    format
    episodes
    chapters
    volumes
    status
    title {
      romaji
      english
      native
      userPreferred
    }
    startDate {
      year
      month
      day
    }
    coverImage {
      large
      medium
    }
    relations {
      edges {
        relationType
        node {
          id
          idMal
          type
          format
          episodes
          chapters
          volumes
          status
          title {
            romaji
            english
            native
            userPreferred
          }
          startDate {
            year
            month
            day
          }
          coverImage {
            large
            medium
          }
        }
      }
    }
  ''';

  static const String _rootQuery = '''
query RelationsRoot(\$idMal: Int!, \$type: MediaType!) {
  Media(idMal: \$idMal, type: \$type) {
    $_mediaFields
  }
}
''';

  static const String _batchQuery = '''
query RelationsBatch(\$ids: [Int!]!, \$type: MediaType!) {
  Page(page: 1, perPage: 50) {
    media(id_in: \$ids, type: \$type) {
      $_mediaFields
    }
  }
}
''';

  /// Returns a cached timeline synchronously if already fetched this session.
  RelationsTimeline? peek({required int malId, required String category}) {
    final normCat = _normalizeCategory(category);
    final cached = _cache['$normCat:$malId'];
    if (cached == null) return null;
    final targetId = cached.anilistIdForMal(malId) ?? cached.rootAnilistId;
    return buildRelationsTimeline(
      nodes: cached.nodes,
      edges: cached.edges,
      rootAnilistId: targetId,
      category: normCat,
      now: _clock?.call(),
    );
  }

  /// Loads the full same-media [RelationsTimeline] for MAL [malId] and
  /// [category] (`'anime'` or `'manga'`). Returns `null` when AniList has no
  /// matching media entry.
  Future<RelationsTimeline?> load({
    required int malId,
    required String category,
    bool forceRefresh = false,
  }) {
    final normCat = _normalizeCategory(category);
    final key = '$normCat:$malId';
    if (!forceRefresh) {
      final hit = peek(malId: malId, category: normCat);
      if (hit != null) return Future.value(hit);
      final pending = _inFlight[key];
      if (pending != null) return pending;
    }

    final future = _fetch(malId: malId, category: normCat);
    _inFlight[key] = future;
    future.whenComplete(() {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    });
    return future;
  }

  Future<RelationsTimeline?> _fetch({
    required int malId,
    required String category,
  }) async {
    final gqlType = category == 'manga' ? 'MANGA' : 'ANIME';
    final rootData = await _gql.query(
      _rootQuery,
      variables: {'idMal': malId, 'type': gqlType},
      auth: false,
    );
    final rootMedia = rootData['Media'];
    if (rootMedia is! Map<String, dynamic>) return null;

    final nodes = <int, RelationEntry>{};
    final edges = <RelationEdge>[];
    final seenEdges = <String>{};
    final expanded = <int>{};
    final spineIds = <int>{};
    var spineFrontier = <int>[];
    var branchFrontier = <int>[];

    void ingestMedia(
      Map<String, dynamic> raw, {
      required bool markExpanded,
      required bool asSpine,
    }) {
      final entry = _parseEntry(raw, category: category);
      if (entry == null) return;
      nodes[entry.anilistId] = entry;
      if (asSpine) spineIds.add(entry.anilistId);
      if (markExpanded) expanded.add(entry.anilistId);

      final rels = raw['relations'];
      final rawEdges = rels is Map ? rels['edges'] : null;
      if (rawEdges is! List) return;

      for (final item in rawEdges) {
        if (item is! Map) continue;
        final relType = (item['relationType'] as String?)?.toUpperCase() ?? '';
        final isSpineEdge = _spineEdgeTypes.contains(relType);
        final isBranchEdge = _branchEdgeTypes.contains(relType);
        final isLeafEdge = _leafOnlyEdgeTypes.contains(relType);

        // From branch nodes, only follow PREQUEL/SEQUEL/PARENT (never OTHER
        // or nested spin-off chains) to prevent crossover leakage.
        if (!asSpine && !isSpineEdge) continue;
        if (asSpine && !isSpineEdge && !isBranchEdge && !isLeafEdge) continue;

        final rawNode = item['node'];
        if (rawNode is! Map) continue;
        final nodeType = (rawNode['type'] as String?)?.toUpperCase() ?? '';
        if (nodeType != gqlType) continue;
        final child = _parseEntry(
          Map<String, dynamic>.from(rawNode),
          category: category,
        );
        if (child == null) continue;
        // Never include music videos / PVs in the watch-order timeline.
        if (child.format.toUpperCase() == 'MUSIC') continue;
        // Skip unrelated TV series linked only via OTHER (e.g. magazine collabs).
        if (isLeafEdge && child.format.toUpperCase() == 'TV') continue;
        if (!nodes.containsKey(child.anilistId) && nodes.length >= maxNodes) {
          continue;
        }
        nodes.putIfAbsent(child.anilistId, () => child);
        final edgeKey = '${entry.anilistId}:${child.anilistId}:$relType';
        if (seenEdges.add(edgeKey)) {
          edges.add(RelationEdge(
            fromId: entry.anilistId,
            toId: child.anilistId,
            relationType: relType,
          ));
        }

        if (isSpineEdge) {
          // A PARENT edge from a branch node promotes that parent onto the main spine.
          final childIsSpine = asSpine || relType == 'PARENT';
          if (childIsSpine) {
            spineIds.add(child.anilistId);
            if (!expanded.contains(child.anilistId)) {
              spineFrontier.add(child.anilistId);
            }
          } else if (!expanded.contains(child.anilistId)) {
            branchFrontier.add(child.anilistId);
          }
        } else if (isBranchEdge && !expanded.contains(child.anilistId)) {
          branchFrontier.add(child.anilistId);
        }
        // isLeafEdge (`OTHER`): intentionally never added to any frontier.
      }
    }

    final rootAnilistId = (rootMedia['id'] as int?) ?? 0;
    ingestMedia(rootMedia, markExpanded: true, asSpine: true);
    final resolvedRootId = rootAnilistId > 0 ? rootAnilistId : nodes.keys.first;

    // Batched BFS expansion: expand spine nodes fully (up to maxDepth) and
    // expand branch nodes once along their own PREQUEL/SEQUEL/PARENT chain.
    for (var depth = 0; depth < maxDepth; depth++) {
      final spineBatch = spineFrontier
          .where((id) => !expanded.contains(id))
          .toSet()
          .toList();
      final branchBatch = depth < 1
          ? branchFrontier
              .where((id) => !expanded.contains(id) && !spineIds.contains(id))
              .toSet()
              .toList()
          : const <int>[];
      final batchIds = <int>[
        ...spineBatch,
        ...branchBatch,
      ].take(50).toList();
      if (batchIds.isEmpty || nodes.length >= maxNodes) break;
      spineFrontier = <int>[];
      branchFrontier = <int>[];
      try {
        final pageData = await _gql.query(
          _batchQuery,
          variables: {'ids': batchIds, 'type': gqlType},
          auth: false,
        );
        final page = pageData['Page'];
        final mediaList = page is Map ? page['media'] : null;
        if (mediaList is List) {
          for (final raw in mediaList) {
            if (raw is Map) {
              final map = Map<String, dynamic>.from(raw);
              final id = map['id'] is int ? map['id'] as int : -1;
              ingestMedia(
                map,
                markExpanded: true,
                asSpine: spineIds.contains(id),
              );
            }
          }
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint('AnilistRelationsService BFS depth $depth failed: $e');
        }
        break;
      }
    }

    final cached = _CachedGraph(
      rootAnilistId: resolvedRootId,
      nodes: Map<int, RelationEntry>.unmodifiable(nodes),
      edges: List<RelationEdge>.unmodifiable(edges),
    );
    _cache['$category:$malId'] = cached;
    for (final entry in nodes.values) {
      if (entry.malId != null && entry.malId! > 0) {
        _cache['$category:${entry.malId}'] = cached;
      }
    }

    return buildRelationsTimeline(
      nodes: cached.nodes,
      edges: cached.edges,
      rootAnilistId: resolvedRootId,
      category: category,
      now: _clock?.call(),
    );
  }

  static String _normalizeCategory(String category) =>
      category.toLowerCase() == 'manga' ? 'manga' : 'anime';

  static RelationEntry? _parseEntry(
    Map<String, dynamic> raw, {
    required String category,
  }) {
    final id = raw['id'];
    if (id is! int || id <= 0) return null;
    final titleMap = raw['title'];
    String title = '';
    if (titleMap is Map) {
      title = (titleMap['romaji'] as String?)?.trim() ??
          (titleMap['userPreferred'] as String?)?.trim() ??
          (titleMap['english'] as String?)?.trim() ??
          (titleMap['native'] as String?)?.trim() ??
          '';
    }
    if (title.isEmpty) return null;
    final coverMap = raw['coverImage'];
    String? cover;
    if (coverMap is Map) {
      cover = (coverMap['large'] as String?)?.trim() ??
          (coverMap['medium'] as String?)?.trim();
      if (cover != null && cover.isEmpty) cover = null;
    }
    return RelationEntry(
      anilistId: id,
      malId: raw['idMal'] is int ? raw['idMal'] as int : null,
      category: category,
      title: title,
      format: (raw['format'] as String?)?.trim() ?? '',
      episodes: raw['episodes'] is int ? raw['episodes'] as int : null,
      chapters: raw['chapters'] is int ? raw['chapters'] as int : null,
      volumes: raw['volumes'] is int ? raw['volumes'] as int : null,
      status: (raw['status'] as String?)?.trim() ?? '',
      startDate: RelationDate.fromJson(raw['startDate']),
      coverUrl: cover,
    );
  }

  @visibleForTesting
  void clearCache() {
    _cache.clear();
    _inFlight.clear();
  }
}

class _CachedGraph {
  final int rootAnilistId;
  final Map<int, RelationEntry> nodes;
  final List<RelationEdge> edges;

  const _CachedGraph({
    required this.rootAnilistId,
    required this.nodes,
    required this.edges,
  });

  int? anilistIdForMal(int malId) {
    for (final e in nodes.values) {
      if (e.malId == malId) return e.anilistId;
    }
    return null;
  }
}
