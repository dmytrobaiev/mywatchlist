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
    this.maxCachedGraphs = 48,
  })  : _graphql = graphql,
        _clock = clock ?? DateTime.now;

  static AnilistRelationsService instance = AnilistRelationsService();

  final AnilistGraphql? _graphql;
  final DateTime Function() _clock;
  final int maxDepth;
  final int maxNodes;
  final int maxCachedGraphs;

  AnilistGraphql get _gql => _graphql ?? AnilistGraphql.instance;

  /// Session cache keyed by `'$category:$malId'`; every entry discovered in a
  /// franchise shares the same graph so navigating between seasons is instant.
  final Map<String, _CachedGraph> _cache = {};

  /// Active cached franchise graphs ordered from least-recently-used to
  /// most-recently-used for bounded franchise-level LRU eviction.
  final Set<_CachedGraph> _lruGraphs = {};

  /// Active in-flight crawls keyed by `'$category:$malId'` (including sibling
  /// MAL IDs discovered mid-crawl so concurrent loads coalesce cleanly).
  final Map<String, _InFlightGraph> _inFlight = {};

  /// Incremented by [clearCache] so pre-clear in-flight fetches never
  /// repopulate [_cache] afterwards.
  int _generation = 0;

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

  static const String _mediaNodeFragment =
      'fragment MediaNode on Media {'
      'id idMal type format episodes chapters volumes duration season '
      'averageScore status '
      'nextAiringEpisode { episode } '
      'title { romaji english native userPreferred } '
      'startDate { year month day } '
      'coverImage { large medium }'
      '}';

  static const String _rootQuery =
      'query RelationsRoot(\$idMal: Int!, \$type: MediaType!) {'
      'Media(idMal: \$idMal, type: \$type) {'
      '...MediaNode '
      'relations { edges { relationType node { ...MediaNode } } }'
      '}'
      '} '
      '$_mediaNodeFragment';

  static const String _rootByIdQuery =
      'query RelationsRootById(\$id: Int!, \$type: MediaType!) {'
      'Media(id: \$id, type: \$type) {'
      '...MediaNode '
      'relations { edges { relationType node { ...MediaNode } } }'
      '}'
      '} '
      '$_mediaNodeFragment';

  static const String _batchQuery =
      'query RelationsBatch(\$ids: [Int!]!, \$type: MediaType!, \$perPage: Int!) {'
      'Page(page: 1, perPage: \$perPage) {'
      'media(id_in: \$ids, type: \$type) {'
      'id '
      'relations { edges { relationType node { ...MediaNode } } }'
      '}'
      '}'
      '} '
      '$_mediaNodeFragment';

  /// Returns a cached timeline synchronously if already fetched this session.
  RelationsTimeline? peek({required int malId, required String category}) {
    final normCat = _normalizeCategory(category);
    final cached = _cache['$normCat:$malId'];
    if (cached == null) return null;
    _touchGraph(cached);
    return cached.timelineFor(malId: malId, now: _clock());
  }

  /// Returns a cached timeline synchronously by AniList media ID.
  RelationsTimeline? peekByAnilistId({
    required int anilistId,
    required String category,
  }) {
    final normCat = _normalizeCategory(category);
    final cached = _cache['al:$normCat:$anilistId'];
    if (cached == null) return null;
    _touchGraph(cached);
    return cached.timelineForAnilistId(anilistId: anilistId, now: _clock());
  }

  /// Loads the full same-media [RelationsTimeline] by AniList [anilistId] and
  /// [category] (`'anime'` or `'manga'`). Useful when seeding a cross-media tab
  /// whose primary link has no MAL ID yet.
  Future<RelationsTimeline?> loadByAnilistId({
    required int anilistId,
    required String category,
    bool forceRefresh = false,
  }) async {
    final normCat = _normalizeCategory(category);
    final key = 'al:$normCat:$anilistId';
    if (!forceRefresh) {
      final hit = peekByAnilistId(anilistId: anilistId, category: normCat);
      if (hit != null) return hit;
      final pending = _inFlight[key];
      if (pending != null) {
        final graph = await pending.future;
        if (graph != null) {
          if (identical(_cache[key], graph)) _touchGraph(graph);
          return graph.timelineForAnilistId(
            anilistId: anilistId,
            now: _clock(),
          );
        }
      }
    }
    final flight = _startFetch(
      anilistId: anilistId,
      category: normCat,
      key: key,
    );
    final graph = await flight.future;
    if (graph == null) return null;
    return graph.timelineForAnilistId(anilistId: anilistId, now: _clock());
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
    }
    return _loadAsync(
      malId: malId,
      category: normCat,
      key: key,
      forceRefresh: forceRefresh,
    );
  }

  Future<RelationsTimeline?> _loadAsync({
    required int malId,
    required String category,
    required String key,
    required bool forceRefresh,
  }) async {
    if (!forceRefresh) {
      final pending = _inFlight[key];
      if (pending != null) {
        if (pending.primaryKey == key) {
          final graph = await pending.future;
          if (graph == null) return null;
          if (identical(_cache[key], graph)) _touchGraph(graph);
          return graph.timelineFor(malId: malId, now: _clock());
        }
        // Attached via sibling discovery on an in-flight franchise crawl:
        // reuse the shared graph if it contains our malId, else fall back to
        // our own fetch.
        try {
          final graph = await pending.future;
          if (graph != null && graph.anilistIdForMal(malId) != null) {
            if (identical(_cache[key], graph)) _touchGraph(graph);
            return graph.timelineFor(malId: malId, now: _clock());
          }
        } catch (_) {
          // Fall through to own fetch below.
        }
        final hit = peek(malId: malId, category: category);
        if (hit != null) return hit;
        final nextPending = _inFlight[key];
        if (nextPending != null && !identical(nextPending, pending)) {
          final graph = await nextPending.future;
          if (graph != null &&
              (nextPending.primaryKey == key ||
                  graph.anilistIdForMal(malId) != null)) {
            if (identical(_cache[key], graph)) _touchGraph(graph);
            return graph.timelineFor(malId: malId, now: _clock());
          }
        }
      }
    }

    final flight = _startFetch(malId: malId, category: category, key: key);
    final graph = await flight.future;
    if (graph == null) return null;
    return graph.timelineFor(malId: malId, now: _clock());
  }

  _InFlightGraph _startFetch({
    int? malId,
    int? anilistId,
    required String category,
    required String key,
  }) {
    final generation = _generation;
    final flight = _InFlightGraph(key);
    flight.registeredKeys.add(key);
    _inFlight[key] = flight;

    Future<_CachedGraph?> run() async {
      try {
        return await _fetchGraph(
          malId: malId,
          anilistId: anilistId,
          category: category,
          generation: generation,
          onDiscoverMal: (siblingMalId) {
            if (siblingMalId == null || siblingMalId <= 0) return;
            if (_generation != generation) return;
            final sibKey = '$category:$siblingMalId';
            if (!_inFlight.containsKey(sibKey)) {
              _inFlight[sibKey] = flight;
              flight.registeredKeys.add(sibKey);
            }
          },
        );
      } finally {
        for (final k in flight.registeredKeys) {
          if (identical(_inFlight[k], flight)) {
            _inFlight.remove(k);
          }
        }
      }
    }

    flight.future = run();
    return flight;
  }

  Future<_CachedGraph?> _fetchGraph({
    int? malId,
    int? anilistId,
    required String category,
    required int generation,
    required void Function(int? siblingMalId) onDiscoverMal,
  }) async {
    final gqlType = category == 'manga' ? 'MANGA' : 'ANIME';
    final rootData = anilistId != null
        ? await _gql.query(
            _rootByIdQuery,
            variables: {'id': anilistId, 'type': gqlType},
            auth: false,
          )
        : await _gql.query(
            _rootQuery,
            variables: {'idMal': malId, 'type': gqlType},
            auth: false,
          );
    final rootMedia = rootData['Media'];
    if (rootMedia is! Map<String, dynamic>) return null;

    final nodes = <int, RelationEntry>{};
    final edges = <RelationEdge>[];
    final crossMedia = <int, RelationEntry>{};
    final seenEdges = <String>{};
    final expanded = <int>{};
    final spineIds = <int>{};
    var spineFrontier = <int>{};
    var branchFrontier = <int>{};

    void ingestMedia(
      Map<dynamic, dynamic> raw, {
      required bool markExpanded,
      required bool asSpine,
      required bool collectBranches,
    }) {
      final rawId = raw['id'];
      if (rawId is! int || rawId <= 0) return;
      var entry = nodes[rawId];
      if (entry == null) {
        entry = _parseEntry(raw, category: category);
        if (entry == null) return;
        nodes[rawId] = entry;
        onDiscoverMal(entry.malId);
      }
      if (asSpine) spineIds.add(rawId);
      if (markExpanded) expanded.add(rawId);

      final rels = raw['relations'];
      final rawEdges = rels is Map ? rels['edges'] : null;
      if (rawEdges is! List) return;

      for (final item in rawEdges) {
        if (item is! Map) continue;
        final relType = (item['relationType'] as String?)?.toUpperCase() ?? '';
        final rawNode = item['node'];
        if (rawNode is! Map) continue;
        final nodeType = (rawNode['type'] as String?)?.toUpperCase() ?? '';

        // Capture direct cross-media SOURCE / ADAPTATION links attached to
        // main-spine nodes (e.g. Source Manga / Light Novel for an Anime) in
        // a separate shelf without mixing them into same-media nodes or BFS.
        if (nodeType != gqlType) {
          if (asSpine &&
              (relType == 'ADAPTATION' || relType == 'SOURCE') &&
              (nodeType == 'ANIME' || nodeType == 'MANGA')) {
            final cmId = rawNode['id'];
            if (cmId is int && cmId > 0) {
              final existing = crossMedia[cmId];
              // Prefer SOURCE label if the same node is reached by both edges.
              if (existing == null ||
                  (relType == 'SOURCE' && existing.relationType != 'SOURCE')) {
                final rawFormat =
                    (rawNode['format'] as String?)?.trim().toUpperCase() ?? '';
                if (rawFormat != 'MUSIC') {
                  final cmCat = nodeType == 'MANGA' ? 'manga' : 'anime';
                  final cmEntry = _parseEntry(
                    rawNode,
                    category: cmCat,
                    relationType: relType,
                  );
                  if (cmEntry != null) {
                    crossMedia[cmId] = cmEntry;
                  }
                }
              }
            }
          }
          continue;
        }

        final isSpineEdge = _spineEdgeTypes.contains(relType);
        final isBranchEdge = _branchEdgeTypes.contains(relType);
        final isLeafEdge = _leafOnlyEdgeTypes.contains(relType);

        // From branch nodes, only follow PREQUEL/SEQUEL/PARENT (never OTHER
        // or nested spin-off chains) to prevent crossover leakage.
        if (!asSpine && !isSpineEdge) continue;
        if (asSpine && !isSpineEdge && !isBranchEdge && !isLeafEdge) continue;

        final childId = rawNode['id'];
        if (childId is! int || childId <= 0) continue;

        final rawFormat =
            (rawNode['format'] as String?)?.trim().toUpperCase() ?? '';
        // Never include music videos / PVs in the watch-order timeline.
        if (rawFormat == 'MUSIC') continue;
        // Skip unrelated TV series linked only via OTHER (e.g. magazine collabs).
        if (isLeafEdge && rawFormat == 'TV') continue;

        var child = nodes[childId];
        if (child == null) {
          if (nodes.length >= maxNodes) continue;
          child = _parseEntry(rawNode, category: category);
          if (child == null) continue;
          nodes[childId] = child;
          onDiscoverMal(child.malId);
        }

        final edgeKey = '$rawId:$childId:$relType';
        if (seenEdges.add(edgeKey)) {
          edges.add(RelationEdge(
            fromId: rawId,
            toId: childId,
            relationType: relType,
          ));
        }

        if (isSpineEdge) {
          // A PARENT edge from a branch node promotes that parent onto the main spine.
          final childIsSpine = asSpine || relType == 'PARENT';
          if (childIsSpine) {
            spineIds.add(childId);
            if (!expanded.contains(childId)) {
              spineFrontier.add(childId);
            }
          } else if (collectBranches && !expanded.contains(childId)) {
            branchFrontier.add(childId);
          }
        } else if (collectBranches && isBranchEdge && !expanded.contains(childId)) {
          branchFrontier.add(childId);
        }
        // isLeafEdge (`OTHER`): intentionally never added to any frontier.
      }
    }

    final rootAnilistId = (rootMedia['id'] as int?) ?? 0;
    ingestMedia(
      rootMedia,
      markExpanded: true,
      asSpine: true,
      collectBranches: true,
    );
    if (nodes.isEmpty) return null;
    final resolvedRootId = rootAnilistId > 0 ? rootAnilistId : nodes.keys.first;

    var bfsFailed = false;
    // Batched BFS expansion: expand spine nodes fully (up to maxDepth) and
    // expand branch nodes once along their own PREQUEL/SEQUEL/PARENT chain.
    for (var depth = 0; depth < maxDepth; depth++) {
      if (nodes.length >= maxNodes) break;
      final pendingIds = <int>[
        for (final id in spineFrontier)
          if (!expanded.contains(id)) id,
        if (depth < 1)
          for (final id in branchFrontier)
            if (!expanded.contains(id) && !spineIds.contains(id)) id,
      ];
      spineFrontier = <int>{};
      branchFrontier = <int>{};
      if (pendingIds.isEmpty) break;

      var failedThisDepth = false;
      for (var offset = 0; offset < pendingIds.length; offset += 50) {
        if (nodes.length >= maxNodes) break;
        final end =
            offset + 50 < pendingIds.length ? offset + 50 : pendingIds.length;
        final chunk = pendingIds.sublist(offset, end);
        try {
          final pageData = await _gql.query(
            _batchQuery,
            variables: {
              'ids': chunk,
              'type': gqlType,
              'perPage': chunk.length,
            },
            auth: false,
          );
          // Mark every requested ID expanded so missing/deleted IDs are never re-queried.
          expanded.addAll(chunk);
          final page = pageData['Page'];
          final mediaList = page is Map ? page['media'] : null;
          if (mediaList is List) {
            for (final raw in mediaList) {
              if (raw is Map) {
                final id = raw['id'] is int ? raw['id'] as int : -1;
                ingestMedia(
                  raw,
                  markExpanded: true,
                  asSpine: spineIds.contains(id),
                  collectBranches: false,
                );
              }
            }
          }
        } catch (e) {
          if (kDebugMode) {
            debugPrint('AnilistRelationsService BFS depth $depth failed: $e');
          }
          bfsFailed = true;
          failedThisDepth = true;
          break;
        }
      }
      if (failedThisDepth) break;
    }

    final crossList = List<RelationEntry>.unmodifiable(crossMedia.values);
    final cached = _CachedGraph(
      rootAnilistId: resolvedRootId,
      category: category,
      nodes: Map<int, RelationEntry>.unmodifiable(nodes),
      edges: List<RelationEdge>.unmodifiable(edges),
      crossMedia: crossList,
    );
    // Skip caching partial graphs on transient BFS failures or after clearCache().
    if (!bfsFailed && _generation == generation) {
      final rootKey = anilistId != null
          ? 'al:$category:$anilistId'
          : '$category:$malId';
      _putCache(cached, rootKey: rootKey);
    }
    return cached;
  }

  void _touchGraph(_CachedGraph graph) {
    if (_lruGraphs.remove(graph)) {
      _lruGraphs.add(graph);
    }
  }

  void _putCache(_CachedGraph graph, {required String rootKey}) {
    if (maxCachedGraphs <= 0) return;
    final keys = <String>{rootKey};
    for (final entry in graph.nodes.values) {
      keys.add('al:${graph.category}:${entry.anilistId}');
      final m = entry.malId;
      if (m != null && m > 0) {
        keys.add('${graph.category}:$m');
      }
    }
    graph.cacheKeys.addAll(keys);
    for (final k in keys) {
      final prev = _cache[k];
      if (identical(prev, graph)) continue;
      if (prev != null) {
        prev._liveKeyCount--;
        if (prev._liveKeyCount <= 0) {
          _lruGraphs.remove(prev);
        }
      }
      _cache[k] = graph;
      graph._liveKeyCount++;
    }
    _lruGraphs.remove(graph);
    _lruGraphs.add(graph);

    while (_lruGraphs.length > maxCachedGraphs) {
      final evicted = _lruGraphs.first;
      _lruGraphs.remove(evicted);
      for (final k in evicted.cacheKeys) {
        if (identical(_cache[k], evicted)) {
          _cache.remove(k);
        }
      }
      evicted._liveKeyCount = 0;
    }
  }

  static String _normalizeCategory(String category) =>
      category.toLowerCase() == 'manga' ? 'manga' : 'anime';

  static String? _nonEmptyString(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static RelationEntry? _parseEntry(
    Map<dynamic, dynamic> raw, {
    required String category,
    String? relationType,
  }) {
    final id = raw['id'];
    if (id is! int || id <= 0) return null;
    final titleMap = raw['title'];
    String title = '';
    String? titleEnglish;
    String? titleNative;
    if (titleMap is Map) {
      final romaji = _nonEmptyString(titleMap['romaji']);
      final userPref = _nonEmptyString(titleMap['userPreferred']);
      titleEnglish = _nonEmptyString(titleMap['english']);
      titleNative = _nonEmptyString(titleMap['native']);
      title = romaji ?? userPref ?? titleEnglish ?? titleNative ?? '';
    }
    if (title.isEmpty) return null;
    final coverMap = raw['coverImage'];
    String? cover;
    if (coverMap is Map) {
      cover = _nonEmptyString(coverMap['large']) ??
          _nonEmptyString(coverMap['medium']);
    }
    final nextAiring = raw['nextAiringEpisode'];
    final nextEp = nextAiring is Map && nextAiring['episode'] is int
        ? nextAiring['episode'] as int
        : null;
    return RelationEntry(
      anilistId: id,
      malId: raw['idMal'] is int ? raw['idMal'] as int : null,
      category: category,
      title: title,
      titleEnglish: titleEnglish,
      titleNative: titleNative,
      format: (raw['format'] as String?)?.trim() ?? '',
      episodes: raw['episodes'] is int ? raw['episodes'] as int : null,
      chapters: raw['chapters'] is int ? raw['chapters'] as int : null,
      volumes: raw['volumes'] is int ? raw['volumes'] as int : null,
      duration: raw['duration'] is int ? raw['duration'] as int : null,
      season: _nonEmptyString(raw['season']),
      averageScore:
          raw['averageScore'] is int ? raw['averageScore'] as int : null,
      nextAiringEpisode: nextEp,
      status: (raw['status'] as String?)?.trim() ?? '',
      startDate: RelationDate.fromJson(raw['startDate']),
      coverUrl: cover,
      relationType: relationType,
    );
  }

  /// Clears in-memory session caches (called by NavigationMemory on idle/sign-out and tests).
  void clearCache() {
    _generation++;
    _cache.clear();
    _lruGraphs.clear();
    _inFlight.clear();
  }
}

class _InFlightGraph {
  final String primaryKey;
  final List<String> registeredKeys = <String>[];
  late final Future<_CachedGraph?> future;

  _InFlightGraph(this.primaryKey);
}

class _CachedGraph {
  final int rootAnilistId;
  final String category;
  final Map<int, RelationEntry> nodes;
  final List<RelationEdge> edges;
  final List<RelationEntry> crossMedia;
  final Map<int, int> malToAnilistId;
  final List<String> cacheKeys = <String>[];
  final Map<(int, int), RelationsTimeline> _timelineMemo = {};
  int _liveKeyCount = 0;

  _CachedGraph({
    required this.rootAnilistId,
    required this.category,
    required this.nodes,
    required this.edges,
    this.crossMedia = const [],
  }) : malToAnilistId = _buildMalIndex(nodes);

  static Map<int, int> _buildMalIndex(Map<int, RelationEntry> nodes) {
    final index = <int, int>{};
    for (final e in nodes.values) {
      final m = e.malId;
      if (m != null) {
        index.putIfAbsent(m, () => e.anilistId);
      }
    }
    return index;
  }

  int? anilistIdForMal(int malId) => malToAnilistId[malId];

  RelationsTimeline timelineFor({
    required int malId,
    required DateTime now,
  }) {
    final targetId = anilistIdForMal(malId) ?? rootAnilistId;
    return timelineForAnilistId(anilistId: targetId, now: now);
  }

  RelationsTimeline timelineForAnilistId({
    required int anilistId,
    required DateTime now,
  }) {
    final targetId = nodes.containsKey(anilistId) ? anilistId : rootAnilistId;
    final dayStamp = now.year * 10000 + now.month * 100 + now.day;
    final memoKey = (targetId, dayStamp);
    final existing = _timelineMemo[memoKey];
    if (existing != null) return existing;
    final built = buildRelationsTimeline(
      nodes: nodes,
      edges: edges,
      rootAnilistId: targetId,
      category: category,
      crossMedia: crossMedia,
      now: now,
    );
    _timelineMemo[memoKey] = built;
    return built;
  }
}
