import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/services/api/mwl_api.dart';
import 'package:mywatchlist/services/api/relations/relations_timeline_model.dart';
import 'package:path_provider/path_provider.dart';

/// What one MAL API v2 `GET /anime/{id}` or `GET /manga/{id}` returned to the
/// graph collector.
@immutable
class MalGraphFetch {
  final Map<String, dynamic>? item;
  final bool rateLimited;

  const MalGraphFetch.ok(Map<String, dynamic> this.item) : rateLimited = false;
  const MalGraphFetch.failed()
      : item = null,
        rateLimited = false;
  const MalGraphFetch.rateLimited()
      : item = null,
        rateLimited = true;
}

/// Optional persistent store for completed MAL relation graphs (matches
/// `mywatchlist:master`'s 3-day temp-dir disk cache).
abstract class MalRelationsGraphStore {
  Future<Map<String, dynamic>?> read(
    String category,
    int malId,
    Duration maxAge,
  );

  Future<void> write(
    String category,
    int malId,
    Map<String, dynamic> json,
  );
}

class _FileMalRelationsGraphStore implements MalRelationsGraphStore {
  const _FileMalRelationsGraphStore();

  Future<File> _file(String category, int malId) async {
    final dir = await getTemporaryDirectory();
    final sep = Platform.pathSeparator;
    final folder =
        category == 'manga' ? 'mwl_mal_relations_manga' : 'mwl_mal_relations_anime';
    return File('${dir.path}$sep$folder$sep$malId.json');
  }

  @override
  Future<Map<String, dynamic>?> read(
    String category,
    int malId,
    Duration maxAge,
  ) async {
    if (AppDatabase.instanceOrNull != null) {
      final key = 'rel:mal:$category:$malId';
      final disk = await QueryCache.instance.readDiskRaw(key, maxAge: maxAge);
      if (disk != null) {
        try {
          final decoded = await MwlApi.decodeJson(disk.payload);
          if (decoded is Map<String, dynamic> && decoded['v'] == 1) {
            return decoded;
          }
        } catch (_) {
          // Corrupt disk row -> fall through.
        }
      }
      return null;
    }
    try {
      final file = await _file(category, malId);
      if (!await file.exists()) return null;
      final age = DateTime.now().difference(await file.lastModified());
      if (age >= maxAge) return null;
      final decoded = await MwlApi.decodeJson(await file.readAsString());
      if (decoded is Map<String, dynamic> && decoded['v'] == 1) {
        return decoded;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(
    String category,
    int malId,
    Map<String, dynamic> json,
  ) async {
    if (AppDatabase.instanceOrNull != null) {
      await QueryCache.instance.writeDiskRaw(
        'rel:mal:$category:$malId',
        jsonEncode(json),
        staleAfter: const Duration(hours: 24),
        expireAfter: const Duration(days: 3),
        tags: const <String>{'relations', 'mal_relations'},
      );
      return;
    }
    try {
      final file = await _file(category, malId);
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(json), flush: true);
    } catch (_) {
      // No disk (web, tests, full storage): graph will rebuild next time.
    }
  }
}

/// Collects a franchise's relation graph directly from MyAnimeList's API v2
/// using `mywatchlist:master`'s `AnimeGraphBuilder` walk strategy (root follows
/// valid relations + `other`, neighbours fetched 5 at a time without `other`,
/// never `character`, bounded at [maxNodes], stops cleanly on HTTP 429, 3-day
/// disk cache for complete graphs) and adapts it into `dev`'s
/// [RelationsTimeline].
class MalRelationsService {
  MalRelationsService({
    Future<MalGraphFetch> Function(int id, String category)? fetch,
    MalRelationsGraphStore store = const _FileMalRelationsGraphStore(),
    DateTime Function()? clock,
    this.maxNodes = 120,
    this.concurrency = 5,
    this.maxCachedGraphs = 48,
    this.diskMaxAge = const Duration(days: 3),
  })  : _fetch = fetch ?? fetchMalItem,
        _store = store,
        _clock = clock ?? DateTime.now;

  static MalRelationsService instance = MalRelationsService();

  /// MAL API v2 fields for anime (master's fields + episode/duration/date/manga links
  /// in the exact same single request so dev's timeline UI keeps full metadata).
  static const String animeFields =
      'alternative_titles,mean,media_type,status,start_date,start_season,'
      'num_episodes,average_episode_duration,related_anime,related_manga';

  /// MAL API v2 fields for manga.
  static const String mangaFields =
      'alternative_titles,mean,media_type,status,start_date,'
      'num_chapters,num_volumes,related_manga,related_anime';

  /// Same-media relation words followed by master's full walk (`character`
  /// never, `other` only from the root).
  static const Set<String> _followed = {
    'alternative_setting',
    'sequel',
    'prequel',
    'alternative_version',
    'side_story',
    'parent_story',
    'summary',
    'full_story',
    'spin_off',
  };

  static bool validRelation(Object? relation, {required bool includeOthers}) =>
      _followed.contains(relation) || (includeOthers && relation == 'other');

  static Future<MalGraphFetch> fetchMalItem(int id, String category) {
    final isManga = _normalizeCategory(category) == 'manga';
    final endpoint = isManga ? MalApi.mangaEndPoint : MalApi.animeEndPoint;
    final fields = isManga ? mangaFields : animeFields;
    return _fetchMal('$endpoint/$id?fields=$fields', id);
  }

  static Future<MalGraphFetch> _fetchMal(String url, int id) async {
    try {
      final response = await MalApi.authorizedGet(url);
      if (response.statusCode == 429) return const MalGraphFetch.rateLimited();
      if (response.statusCode != 200) return const MalGraphFetch.failed();
      final body = await MwlApi.decodeJson(response.body);
      return body is Map<String, dynamic>
          ? MalGraphFetch.ok(body)
          : const MalGraphFetch.failed();
    } catch (e) {
      if (kDebugMode) debugPrint('MalRelationsService: $id failed: $e');
      return const MalGraphFetch.failed();
    }
  }

  final Future<MalGraphFetch> Function(int id, String category) _fetch;
  final MalRelationsGraphStore _store;
  final DateTime Function() _clock;
  final int maxNodes;
  final int concurrency;
  final int maxCachedGraphs;
  final Duration diskMaxAge;

  final Map<String, _CachedMalGraph> _cache = {};
  final Set<_CachedMalGraph> _lruGraphs = {};
  final Map<String, _CachedMalGraph> _neighborCache = {};
  final Map<String, Map<String, dynamic>> _rawItemCache = {};

  /// The MAL answer for one title this service already read (the relation graph reuses it).
  Map<String, dynamic>? cachedRawItem(int id, String category) =>
      _rawItemCache['${_normalizeCategory(category)}:$id'];
  final Map<String, Future<_CachedMalGraph?>> _inFlight = {};
  final Map<String, Future<_CachedMalGraph?>> _neighborInFlight = {};
  final Map<String, Set<ValueChanged<int>>> _progressListeners = {};
  int _generation = 0;

  /// True when the full franchise graph (including detours & cross-media) is
  /// already loaded in session memory for [malId].
  bool hasFullCached({required int malId, required String category}) {
    final normCat = _normalizeCategory(category);
    return _cache.containsKey('$normCat:$malId');
  }

  RelationsTimeline? peek({required int malId, required String category}) {
    final normCat = _normalizeCategory(category);
    final cached = _cache['$normCat:$malId'];
    if (cached == null) return null;
    _touchGraph(cached);
    return cached.timelineFor(malId: malId, now: _clock());
  }

  /// Synchronously returns either the full cached timeline (if available) or a
  /// previously fetched 1-hop direct-neighbors timeline for [malId].
  RelationsTimeline? peekDirectNeighbors({
    required int malId,
    required String category,
  }) {
    final full = peek(malId: malId, category: category);
    if (full != null) return full;
    final normCat = _normalizeCategory(category);
    final neighbors = _neighborCache['$normCat:$malId'];
    if (neighbors == null) return null;
    return neighbors.timelineFor(malId: malId, now: _clock());
  }

  RelationsTimeline? peekByAnilistId({
    required int anilistId,
    required String category,
  }) =>
      peek(malId: anilistId, category: category);

  /// Fast 1-hop loader for the Detail screen's Related section: returns the
  /// full graph immediately if already cached (session or disk), otherwise
  /// fetches only [malId] and its direct 1-hop neighbors in a single parallel
  /// batch (zero recursion). Fetched raw MAL items are retained in session
  /// memory so opening the full timeline reuses them without re-fetching.
  Future<RelationsTimeline?> loadDirectNeighbors({
    required int malId,
    required String category,
    bool forceRefresh = false,
  }) async {
    final normCat = _normalizeCategory(category);
    final key = '$normCat:$malId';
    if (!forceRefresh) {
      final hit = peekDirectNeighbors(malId: malId, category: normCat);
      if (hit != null) return hit;
      final pendingFull = _inFlight[key];
      if (pendingFull != null) {
        final graph = await pendingFull;
        if (graph == null) return null;
        return graph.timelineFor(malId: malId, now: _clock());
      }
      final pendingNeighbors = _neighborInFlight[key];
      if (pendingNeighbors != null) {
        final graph = await pendingNeighbors;
        if (graph == null) return null;
        return graph.timelineFor(malId: malId, now: _clock());
      }
    }

    final generation = _generation;
    final future = _loadDirectNeighborsGraph(
      malId: malId,
      category: normCat,
      forceRefresh: forceRefresh,
      generation: generation,
    );
    _neighborInFlight[key] = future;
    try {
      final graph = await future;
      if (graph == null) return null;
      return graph.timelineFor(malId: malId, now: _clock());
    } finally {
      if (identical(_neighborInFlight[key], future)) {
        _neighborInFlight.remove(key);
      }
    }
  }

  Future<RelationsTimeline?> load({
    required int malId,
    required String category,
    bool forceRefresh = false,
    ValueChanged<int>? onProgress,
  }) async {
    final normCat = _normalizeCategory(category);
    final key = '$normCat:$malId';
    if (!forceRefresh) {
      final hit = peek(malId: malId, category: normCat);
      if (hit != null) return hit;
      final pending = _inFlight[key];
      if (pending != null) {
        if (onProgress != null) {
          _progressListeners.putIfAbsent(key, () => {}).add(onProgress);
        }
        try {
          final graph = await pending;
          if (graph == null) return null;
          if (identical(_cache[key], graph)) _touchGraph(graph);
          return graph.timelineFor(malId: malId, now: _clock());
        } finally {
          if (onProgress != null) {
            final set = _progressListeners[key];
            set?.remove(onProgress);
            if (set != null && set.isEmpty) _progressListeners.remove(key);
          }
        }
      }
    }

    if (onProgress != null) {
      _progressListeners.putIfAbsent(key, () => {}).add(onProgress);
    }
    final generation = _generation;
    final future = _loadGraph(
      malId: malId,
      category: normCat,
      forceRefresh: forceRefresh,
      generation: generation,
      onProgress: (count) {
        final listeners = _progressListeners[key];
        if (listeners == null) return;
        for (final listener in List<ValueChanged<int>>.of(listeners)) {
          listener(count);
        }
      },
    );
    _inFlight[key] = future;
    try {
      final graph = await future;
      if (graph == null) return null;
      return graph.timelineFor(malId: malId, now: _clock());
    } finally {
      if (onProgress != null) {
        final set = _progressListeners[key];
        set?.remove(onProgress);
        if (set != null && set.isEmpty) _progressListeners.remove(key);
      }
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    }
  }

  Future<RelationsTimeline?> loadByAnilistId({
    required int anilistId,
    required String category,
    bool forceRefresh = false,
    ValueChanged<int>? onProgress,
  }) =>
      load(
        malId: anilistId,
        category: category,
        forceRefresh: forceRefresh,
        onProgress: onProgress,
      );

  /// Clears in-memory session caches (disk cache is preserved across sessions).
  void clearCache() {
    _generation++;
    _cache.clear();
    _lruGraphs.clear();
    _neighborCache.clear();
    _rawItemCache.clear();
    _inFlight.clear();
    _neighborInFlight.clear();
    _progressListeners.clear();
  }

  Future<_CachedMalGraph?> _loadDirectNeighborsGraph({
    required int malId,
    required String category,
    required bool forceRefresh,
    required int generation,
  }) async {
    if (!forceRefresh) {
      final saved = await _store.read(category, malId, diskMaxAge);
      if (saved != null) {
        final restored = _CachedMalGraph.fromJson(saved, category: category);
        if (restored != null && restored.nodes.isNotEmpty) {
          if (_generation == generation) {
            _putCache(restored, rootKey: '$category:$malId');
          }
          return restored;
        }
      }
    }

    final walk = _MalWalk(
      service: this,
      category: category,
      forceRefresh: forceRefresh,
      generation: generation,
    );
    final root = await walk.fetch(malId);
    if (root == null) return null;
    await walk.visitDirectNeighbors(malId);
    if (walk.nodes.isEmpty) return null;

    final graph = _CachedMalGraph(
      rootMalId: malId,
      category: category,
      nodes: Map<int, RelationEntry>.unmodifiable(walk.nodes),
      edges: List<RelationEdge>.unmodifiable(walk.edges),
      crossMedia: List<RelationEntry>.unmodifiable(walk.crossMedia.values),
    );

    if (walk.complete && _generation == generation) {
      final key = '$category:$malId';
      _neighborCache.remove(key);
      _neighborCache[key] = graph;
      if (maxCachedGraphs > 0) {
        while (_neighborCache.length > maxCachedGraphs) {
          _neighborCache.remove(_neighborCache.keys.first);
        }
      }
    }
    return graph;
  }

  Future<_CachedMalGraph?> _loadGraph({
    required int malId,
    required String category,
    required bool forceRefresh,
    required int generation,
    ValueChanged<int>? onProgress,
  }) async {
    if (!forceRefresh) {
      final saved = await _store.read(category, malId, diskMaxAge);
      if (saved != null) {
        final restored = _CachedMalGraph.fromJson(saved, category: category);
        if (restored != null && restored.nodes.isNotEmpty) {
          if (_generation == generation) {
            _putCache(restored, rootKey: '$category:$malId');
          }
          return restored;
        }
      }
    }

    final walk = _MalWalk(
      service: this,
      category: category,
      forceRefresh: forceRefresh,
      generation: generation,
      onProgress: onProgress,
    );
    final root = await walk.fetch(malId);
    if (root == null) return null;
    await walk.visit(malId, includeOthers: true);
    if (walk.nodes.isEmpty) return null;

    final graph = _CachedMalGraph(
      rootMalId: malId,
      category: category,
      nodes: Map<int, RelationEntry>.unmodifiable(walk.nodes),
      edges: List<RelationEdge>.unmodifiable(walk.edges),
      crossMedia: List<RelationEntry>.unmodifiable(walk.crossMedia.values),
    );

    if (walk.complete && _generation == generation) {
      _putCache(graph, rootKey: '$category:$malId');
      unawaited(_store.write(category, malId, graph.toJson()));
    }
    return graph;
  }

  void _touchGraph(_CachedMalGraph graph) {
    if (_lruGraphs.remove(graph)) {
      _lruGraphs.add(graph);
    }
  }

  void _putCache(_CachedMalGraph graph, {required String rootKey}) {
    if (maxCachedGraphs <= 0) return;
    final keys = <String>{rootKey};
    for (final entry in graph.nodes.values) {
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
}

class _MalWalk {
  _MalWalk({
    required this.service,
    required this.category,
    required this.forceRefresh,
    required this.generation,
    this.onProgress,
  });

  final MalRelationsService service;
  final String category;
  final bool forceRefresh;
  final int generation;
  final ValueChanged<int>? onProgress;

  final Map<int, RelationEntry> nodes = {};
  final List<RelationEdge> edges = [];
  final Set<String> _seenEdges = {};
  final Map<int, RelationEntry> crossMedia = {};
  final Map<int, Future<Map<String, dynamic>?>> _fetched = {};

  bool rateLimited = false;
  bool bounded = false;

  bool get complete => !rateLimited && !bounded;

  String get _sameRelatedKey =>
      category == 'manga' ? 'related_manga' : 'related_anime';
  String get _crossRelatedKey =>
      category == 'manga' ? 'related_anime' : 'related_manga';
  String get _crossCategory => category == 'manga' ? 'anime' : 'manga';

  Future<Map<String, dynamic>?> fetch(int id) {
    final known = _fetched[id];
    if (known != null) return known;
    if (!forceRefresh) {
      final cachedRaw = service._rawItemCache['$category:$id'];
      if (cachedRaw != null) {
        return _fetched[id] = Future.value(cachedRaw);
      }
    }
    if (rateLimited) return Future.value(null);
    if (_fetched.length >= service.maxNodes) {
      bounded = true;
      return Future.value(null);
    }
    return _fetched[id] = service._fetch(id, category).then((result) {
      if (result.rateLimited) rateLimited = true;
      final item = result.item;
      if (item != null && service._generation == generation) {
        service._rawItemCache['$category:$id'] = item;
      }
      return item;
    });
  }

  void addNode(Map<String, dynamic> raw) {
    final id = raw['id'];
    if (id is! int || id <= 0) return;
    if (!nodes.containsKey(id)) {
      final entry = _parseMalEntry(raw, category: category);
      if (entry != null) {
        nodes[id] = entry;
        onProgress?.call(nodes.length);
      }
    }
    _collectCrossMedia(raw);
  }

  void _collectCrossMedia(Map<String, dynamic> raw) {
    final related = raw[_crossRelatedKey];
    if (related is! List) return;
    for (final item in related) {
      if (item is! Map) continue;
      final relRaw = (item['relation_type'] as String?)?.toLowerCase() ?? '';
      if (relRaw != 'adaptation' && relRaw != 'source') continue;
      final node = item['node'];
      if (node is! Map) continue;
      final cmId = node['id'];
      if (cmId is! int || cmId <= 0) continue;
      final relType = relRaw == 'source' ? 'SOURCE' : 'ADAPTATION';
      final existing = crossMedia[cmId];
      if (existing != null &&
          !(relType == 'SOURCE' && existing.relationType != 'SOURCE')) {
        continue;
      }
      final title = (node['title'] as String?)?.trim() ?? '';
      if (title.isEmpty) continue;
      final pic = node['main_picture'];
      String? cover;
      if (pic is Map) {
        cover = _nonEmpty(pic['large']) ?? _nonEmpty(pic['medium']);
      }
      crossMedia[cmId] = RelationEntry(
        anilistId: cmId,
        malId: cmId,
        category: _crossCategory,
        title: title,
        format: _crossCategory == 'manga' ? 'MANGA' : 'TV',
        status: '',
        startDate: const RelationDate(),
        coverUrl: cover,
        relationType: relType,
      );
    }
  }

  List<RelationEdge> edgesOf(
    int id,
    Map<String, dynamic> raw, {
    required bool includeOthers,
  }) {
    final related = raw[_sameRelatedKey];
    if (related is! List) return const [];
    final result = <RelationEdge>[];
    for (final item in related) {
      if (item is! Map) continue;
      final relRaw = item['relation_type'];
      final node = item['node'];
      final target = node is Map ? node['id'] : null;
      if (target is! int || target <= 0) continue;
      final allowed = MalRelationsService.validRelation(
        relRaw,
        includeOthers: includeOthers,
      );
      if (!allowed) continue;
      final mappedRel = _mapMalRelation(relRaw as String);
      result.add(RelationEdge(
        fromId: id,
        toId: target,
        relationType: mappedRel,
      ));
    }
    return result;
  }

  List<RelationEdge> unvisited(List<RelationEdge> list) =>
      [for (final e in list) if (!nodes.containsKey(e.toId)) e];

  void _addEdge(RelationEdge edge) {
    final key = '${edge.fromId}:${edge.toId}:${edge.relationType}';
    if (_seenEdges.add(key)) {
      edges.add(edge);
    }
  }

  /// Fast 1-hop fetch: loads only [id] and its direct valid neighbors in a
  /// single concurrent batch without recursing further into the franchise.
  Future<void> visitDirectNeighbors(int id) async {
    final item = await fetch(id);
    if (item == null) return;
    addNode(item);

    final ring = unvisited(edgesOf(id, item, includeOthers: true));
    if (ring.isEmpty) return;

    final neighbours = List<Map<String, dynamic>?>.filled(ring.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < ring.length) {
        final i = next++;
        neighbours[i] = await fetch(ring[i].toId);
      }
    }

    await Future.wait([
      for (var w = 0; w < service.concurrency && w < ring.length; w++) worker(),
    ]);

    for (final e in ring) {
      _addEdge(e);
    }
    for (final neighbour in neighbours) {
      if (neighbour != null) addNode(neighbour);
    }
    // Preserve edges between already-fetched 1-hop nodes (e.g. prequel -> root
    // or root -> sequel reciprocals) without fetching any 2nd-hop entries.
    for (var i = 0; i < ring.length; i++) {
      final neighbour = neighbours[i];
      if (neighbour == null) continue;
      for (final e in edgesOf(ring[i].toId, neighbour, includeOthers: false)) {
        if (nodes.containsKey(e.toId)) {
          _addEdge(e);
        }
      }
    }
  }

  /// Faithful port of `mywatchlist:master`'s `_Walk.visit`
  /// (`AnimeService::get_related_anime_with_graph`): fetch unvisited ring
  /// neighbours [service.concurrency] at a time, keep ring order, then recurse
  /// on newly discovered targets with `includeOthers: false`.
  Future<void> visit(int id, {required bool includeOthers}) async {
    final item = await fetch(id);
    if (item == null) return;
    addNode(item);

    final ring = unvisited(edgesOf(id, item, includeOthers: includeOthers));
    if (ring.isEmpty) return;

    final neighbours = List<Map<String, dynamic>?>.filled(ring.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < ring.length) {
        final i = next++;
        neighbours[i] = await fetch(ring[i].toId);
      }
    }

    await Future.wait([
      for (var w = 0; w < service.concurrency && w < ring.length; w++) worker(),
    ]);

    final combined = <RelationEdge>[];
    for (var i = 0; i < ring.length; i++) {
      final neighbour = neighbours[i];
      if (neighbour == null) continue;
      combined.addAll(edgesOf(ring[i].toId, neighbour, includeOthers: false));
    }
    for (final e in ring) {
      _addEdge(e);
    }
    for (final neighbour in neighbours) {
      if (neighbour != null) addNode(neighbour);
    }

    for (final edge in unvisited(combined)) {
      _addEdge(edge);
      await visit(edge.toId, includeOthers: false);
    }
  }
}

class _CachedMalGraph {
  final int rootMalId;
  final String category;
  final Map<int, RelationEntry> nodes;
  final List<RelationEdge> edges;
  final List<RelationEntry> crossMedia;
  final List<String> cacheKeys = <String>[];
  final Map<(int, int), RelationsTimeline> _timelineMemo = {};
  int _liveKeyCount = 0;

  _CachedMalGraph({
    required this.rootMalId,
    required this.category,
    required this.nodes,
    required this.edges,
    this.crossMedia = const [],
  });

  RelationsTimeline timelineFor({
    required int malId,
    required DateTime now,
  }) {
    final targetId = nodes.containsKey(malId) ? malId : rootMalId;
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

  Map<String, dynamic> toJson() => {
        'v': 1,
        'rootMalId': rootMalId,
        'nodes': [for (final e in nodes.values) _entryToJson(e)],
        'edges': [
          for (final e in edges)
            {'f': e.fromId, 't': e.toId, 'r': e.relationType},
        ],
        'cross': [for (final e in crossMedia) _entryToJson(e)],
      };

  static _CachedMalGraph? fromJson(
    Map<String, dynamic> json, {
    required String category,
  }) {
    final rootMalId = json['rootMalId'];
    final rawNodes = json['nodes'];
    final rawEdges = json['edges'];
    if (rootMalId is! int || rawNodes is! List || rawEdges is! List) {
      return null;
    }
    final nodes = <int, RelationEntry>{};
    for (final raw in rawNodes) {
      if (raw is! Map) continue;
      final entry = _entryFromJson(raw, defaultCategory: category);
      if (entry != null) nodes[entry.anilistId] = entry;
    }
    if (nodes.isEmpty) return null;
    final edges = <RelationEdge>[];
    for (final raw in rawEdges) {
      if (raw is! Map) continue;
      final f = raw['f'];
      final t = raw['t'];
      final r = raw['r'];
      if (f is int && t is int && r is String) {
        edges.add(RelationEdge(fromId: f, toId: t, relationType: r));
      }
    }
    final cross = <RelationEntry>[];
    final rawCross = json['cross'];
    if (rawCross is List) {
      final fallbackCat = category == 'manga' ? 'anime' : 'manga';
      for (final raw in rawCross) {
        if (raw is! Map) continue;
        final entry = _entryFromJson(raw, defaultCategory: fallbackCat);
        if (entry != null) cross.add(entry);
      }
    }
    return _CachedMalGraph(
      rootMalId: rootMalId,
      category: category,
      nodes: Map<int, RelationEntry>.unmodifiable(nodes),
      edges: List<RelationEdge>.unmodifiable(edges),
      crossMedia: List<RelationEntry>.unmodifiable(cross),
    );
  }
}

Map<String, dynamic> _entryToJson(RelationEntry e) => {
      'id': e.anilistId,
      'cat': e.category,
      't': e.title,
      if (e.titleEnglish != null) 'en': e.titleEnglish,
      if (e.titleNative != null) 'ja': e.titleNative,
      'fmt': e.format,
      if (e.episodes != null) 'ep': e.episodes,
      if (e.chapters != null) 'ch': e.chapters,
      if (e.volumes != null) 'vol': e.volumes,
      if (e.duration != null) 'dur': e.duration,
      if (e.season != null) 'sea': e.season,
      if (e.averageScore != null) 'sc': e.averageScore,
      'st': e.status,
      if (e.startDate.year != null) 'y': e.startDate.year,
      if (e.startDate.month != null) 'm': e.startDate.month,
      if (e.startDate.day != null) 'd': e.startDate.day,
      if (e.coverUrl != null) 'img': e.coverUrl,
      if (e.relationType != null) 'rel': e.relationType,
    };

RelationEntry? _entryFromJson(
  Map<dynamic, dynamic> json, {
  required String defaultCategory,
}) {
  final id = json['id'];
  final title = json['t'];
  if (id is! int || id <= 0 || title is! String || title.isEmpty) return null;
  return RelationEntry(
    anilistId: id,
    malId: id,
    category: (json['cat'] as String?) ?? defaultCategory,
    title: title,
    titleEnglish: json['en'] as String?,
    titleNative: json['ja'] as String?,
    format: (json['fmt'] as String?) ?? '',
    episodes: json['ep'] as int?,
    chapters: json['ch'] as int?,
    volumes: json['vol'] as int?,
    duration: json['dur'] as int?,
    season: json['sea'] as String?,
    averageScore: json['sc'] as int?,
    status: (json['st'] as String?) ?? '',
    startDate: RelationDate(
      year: json['y'] as int?,
      month: json['m'] as int?,
      day: json['d'] as int?,
    ),
    coverUrl: json['img'] as String?,
    relationType: json['rel'] as String?,
  );
}

String? _nonEmpty(Object? raw) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  return trimmed.isEmpty ? null : trimmed;
}

RelationEntry? _parseMalEntry(
  Map<String, dynamic> raw, {
  required String category,
}) {
  final id = raw['id'];
  if (id is! int || id <= 0) return null;
  final title = _nonEmpty(raw['title']);
  if (title == null) return null;

  final alt = raw['alternative_titles'];
  String? titleEn;
  String? titleJa;
  if (alt is Map) {
    titleEn = _nonEmpty(alt['en']);
    titleJa = _nonEmpty(alt['ja']);
  }

  final pic = raw['main_picture'];
  String? cover;
  if (pic is Map) {
    cover = _nonEmpty(pic['large']) ?? _nonEmpty(pic['medium']);
  }

  final startSeason = raw['start_season'];
  final seasonStr = startSeason is Map ? _nonEmpty(startSeason['season']) : null;
  final seasonYear = startSeason is Map && startSeason['year'] is int
      ? startSeason['year'] as int
      : null;

  final startDate = _parseMalStartDate(
    raw['start_date'] as String?,
    seasonYear: seasonYear,
    season: seasonStr,
  );

  final mean = raw['mean'];
  final averageScore =
      mean is num && mean > 0 ? (mean.toDouble() * 10.0).round() : null;

  final numEps = raw['num_episodes'];
  final episodes = numEps is int && numEps > 0 ? numEps : null;

  final numCh = raw['num_chapters'];
  final chapters = numCh is int && numCh > 0 ? numCh : null;

  final numVol = raw['num_volumes'];
  final volumes = numVol is int && numVol > 0 ? numVol : null;

  final avgDurSec = raw['average_episode_duration'];
  final durationMin =
      avgDurSec is int && avgDurSec > 0 ? (avgDurSec / 60).round() : null;

  return RelationEntry(
    anilistId: id,
    malId: id,
    category: category,
    title: title,
    titleEnglish: titleEn,
    titleNative: titleJa,
    format: _mapMalFormat(raw['media_type'] as String?, category: category),
    episodes: episodes,
    chapters: chapters,
    volumes: volumes,
    duration: durationMin != null && durationMin > 0 ? durationMin : null,
    season: seasonStr?.toUpperCase(),
    averageScore: averageScore,
    status: _mapMalStatus(raw['status'] as String?),
    startDate: startDate,
    coverUrl: cover,
  );
}

RelationDate _parseMalStartDate(
  String? rawDate, {
  int? seasonYear,
  String? season,
}) {
  int? year;
  int? month;
  int? day;
  if (rawDate != null && rawDate.trim().isNotEmpty) {
    final parts = rawDate.trim().split('-');
    year = int.tryParse(parts[0]);
    if (parts.length > 1) month = int.tryParse(parts[1]);
    if (parts.length > 2) day = int.tryParse(parts[2]);
  }
  year ??= seasonYear;
  if (month == null && season != null) {
    month = switch (season.toLowerCase()) {
      'winter' => 1,
      'spring' => 4,
      'summer' => 7,
      'fall' => 10,
      _ => null,
    };
  }
  return RelationDate(year: year, month: month, day: day);
}

String _mapMalFormat(String? mediaType, {required String category}) {
  return switch (mediaType?.toLowerCase()) {
    'tv' => 'TV',
    'movie' => 'MOVIE',
    'ova' => 'OVA',
    'ona' => 'ONA',
    'special' || 'tv_special' => 'SPECIAL',
    'music' => 'MUSIC',
    'cm' => 'CM',
    'pv' => 'PV',
    'manga' || 'manhwa' || 'manhua' || 'doujinshi' => 'MANGA',
    'novel' || 'light_novel' => 'NOVEL',
    'one_shot' => 'ONE_SHOT',
    _ => category == 'manga' ? 'MANGA' : 'TV',
  };
}

String _mapMalStatus(String? status) {
  return switch (status?.toLowerCase()) {
    'finished_airing' || 'finished' => 'FINISHED',
    'currently_airing' || 'currently_publishing' => 'RELEASING',
    'not_yet_aired' || 'not_yet_published' => 'NOT_YET_RELEASED',
    'on_hiatus' => 'HIATUS',
    'discontinued' => 'CANCELLED',
    _ => '',
  };
}

String _mapMalRelation(String relation) {
  return switch (relation.toLowerCase()) {
    'sequel' => 'SEQUEL',
    'prequel' => 'PREQUEL',
    'parent_story' || 'full_story' => 'PARENT',
    'side_story' => 'SIDE_STORY',
    'spin_off' => 'SPIN_OFF',
    'alternative_version' || 'alternative_setting' => 'ALTERNATIVE',
    'summary' => 'SUMMARY',
    'other' => 'OTHER',
    _ => 'OTHER',
  };
}
