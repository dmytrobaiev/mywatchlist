import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart' show SimklClient, SimklRateLimited;
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_relations_model.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_title_language.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';

export 'package:mywatchlist/services/api/SimKl/simkl_relations_model.dart';

/// Where the titles of a franchise come from.
enum SimklFranchiseSource {
  /// Simkl's relations, walked title by title (anime).
  relations,

  /// The TMDB collection of a movie, its parts in release order.
  collection,

  /// The franchises Simkl groups a show or a movie in (`franchises[].top_items`).
  franchise,
}

/// Simkl answered 429 for the title the watch order was opened from: nothing to show yet.
class SimklRelationsRateLimited implements Exception {
  const SimklRelationsRateLimited();

  @override
  String toString() => 'SimklRelationsRateLimited';
}

/// One Simkl record for the walk; null when Simkl has no such title or cannot be reached.
/// A [SimklRateLimited] stops the walk where it is.
typedef SimklRelationsFetch = Future<SimklTitle?> Function(int simklId, SimklKind kind);

/// A record already in memory elsewhere (the title pages' cache), without a request.
typedef SimklRelationsPeek = SimklTitle? Function(int simklId, SimklKind kind);

/// Persistent copy of the complete franchises (3 days), keyed by the opened title.
abstract class SimklRelationsStore {
  Future<Map<String, dynamic>?> read(String key, Duration maxAge);
  Future<void> write(String key, Map<String, dynamic> json, Duration maxAge);
}

/// The app's query cache (SQLite); does nothing when the database is not open (tests, web).
class _QueryCacheStore implements SimklRelationsStore {
  const _QueryCacheStore();

  @override
  Future<Map<String, dynamic>?> read(String key, Duration maxAge) async {
    try {
      final row = await QueryCache.instance.readDiskRaw(key, maxAge: maxAge);
      if (row == null) return null;
      final decoded = jsonDecode(row.payload);
      return decoded is Map<String, dynamic> && decoded['v'] == 1 ? decoded : null;
    } catch (_) {
      return null; // corrupt row or no database: walk again
    }
  }

  @override
  Future<void> write(String key, Map<String, dynamic> json, Duration maxAge) async {
    try {
      await QueryCache.instance.writeDiskRaw(
        key,
        jsonEncode(json),
        staleAfter: const Duration(hours: 24),
        expireAfter: maxAge,
        tags: const {'relations', 'simkl_relations'},
      );
    } catch (_) {
      // No disk: the franchise is walked again next session.
    }
  }
}

/// Every title of a franchise and how they relate: what the watch order, the relation graph
/// and the related grid are drawn from.
class SimklFranchiseGraph {
  final int rootId;
  final SimklKind rootKind;
  final SimklFranchiseSource source;
  final Map<int, SimklRelationEntry> nodes;
  final List<SimklRelationEdge> edges;

  /// Not [complete] when the walk stopped early ([rateLimited], or [bounded] by the node
  /// limit) or a title could not be read ([failed]: network, server error): shown, never
  /// aliased nor written to disk.
  final bool rateLimited;
  final bool bounded;
  final bool failed;

  final Map<(SimklKind, int, int), SimklWatchOrder> _orders = {};

  SimklFranchiseGraph({
    required this.rootId,
    required this.rootKind,
    required this.source,
    required this.nodes,
    required this.edges,
    this.rateLimited = false,
    this.bounded = false,
    this.failed = false,
  });

  bool get complete => !rateLimited && !bounded && !failed;

  /// The kinds of the franchise, the opened title's first.
  List<SimklKind> get kinds {
    final present = {for (final n in nodes.values) n.kind};
    return [
      if (present.contains(rootKind)) rootKind,
      for (final k in SimklKind.values)
        if (k != rootKind && present.contains(k)) k,
    ];
  }

  /// The watch order of the titles of [kind], centred on [focusId] (the opened title by default).
  SimklWatchOrder orderFor(SimklKind kind, {int? focusId, DateTime? now}) {
    final clock = now ?? DateTime.now();
    final focus = focusId ?? rootId;
    final day = clock.year * 10000 + clock.month * 100 + clock.day;
    return _orders[(kind, focus, day)] ??= () {
      final ofKind = {
        for (final e in nodes.entries)
          if (e.value.kind == kind) e.key: e.value,
      };
      final root = ofKind.containsKey(focus)
          ? focus
          : (ofKind.values.toList()..sort((a, b) => a.date.compareTo(b.date))).firstOrNull?.id ?? focus;
      return buildSimklWatchOrder(nodes: ofKind, edges: edges, rootId: root, kind: kind, now: clock);
    }();
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'root': rootId,
        'kind': rootKind.name,
        'src': source.name,
        'nodes': [for (final n in nodes.values) n.toJson()],
        'edges': [
          for (final e in edges) {'f': e.fromId, 't': e.toId, 'r': e.relationType},
        ],
      };

  static SimklFranchiseGraph? fromJson(Map<String, dynamic> json) {
    final root = json['root'];
    final rawNodes = json['nodes'];
    final rawEdges = json['edges'];
    if (root is! int || rawNodes is! List || rawEdges is! List) return null;
    final nodes = <int, SimklRelationEntry>{
      for (final raw in rawNodes)
        if (SimklRelationEntry.fromJson(raw) case final e?) e.id: e,
    };
    if (nodes.isEmpty) return null;
    return SimklFranchiseGraph(
      rootId: root,
      rootKind: SimklKind.values.firstWhere((k) => k.name == json['kind'], orElse: () => SimklKind.anime),
      source: SimklFranchiseSource.values
          .firstWhere((s) => s.name == json['src'], orElse: () => SimklFranchiseSource.relations),
      nodes: Map.unmodifiable(nodes),
      edges: List.unmodifiable([
        for (final raw in rawEdges)
          if (raw is Map && raw['f'] is int && raw['t'] is int && raw['r'] is String)
            SimklRelationEdge(raw['f'] as int, raw['t'] as int, raw['r'] as String),
      ]),
    );
  }
}

/// The franchise of a Simkl title, from Simkl and TMDB only:
///
/// - anime (and any title with Simkl `relations`): the relations walked breadth first, at most
///   [concurrency] records at a time, from every record's relations (`is_direct` ones become
///   edges, the others are only followed). The opened title follows every relation but
///   `character`, the others neither `character` nor `other`; at most [maxNodes] titles; a 429
///   stops the walk (the order shows what loaded, nothing is written to disk);
/// - a movie in a TMDB collection: the collection's parts in release order (TMDB through the
///   metadata API, the bundle the title page already loaded). A part's Simkl id is known when it
///   is the opened movie or in the record's Simkl franchises; the others are looked up when
///   tapped;
/// - a show (or a movie without collection) that Simkl groups in franchises: their titles.
///
/// The records walked stay in memory for the session ([cachedTitle], shared with the relation
/// graph: opening the graph after the watch order makes no request), the franchise itself is
/// kept for the session and, when complete, for [diskMaxAge] on disk.
class SimklRelationsService {
  SimklRelationsService({
    SimklRelationsFetch? fetch,
    SimklRelationsPeek? peek,
    Future<SimklTmdbTitle?> Function(SimklTmdbTarget target)? tmdbTitle,
    SimklRelationsStore store = const _QueryCacheStore(),
    this.maxNodes = 80,
    this.concurrency = 5,
    this.maxGraphs = 32,
    this.diskMaxAge = const Duration(days: 3),
    this.partialMaxAge = const Duration(minutes: 1),
    this.maxTitles = 200,
    String Function()? language,
    DateTime Function()? now,
  })  : _fetch = fetch ?? _detailFetch,
        _language = language ?? _appLanguage,
        _now = now ?? DateTime.now,
        _peek = peek ?? _detailPeek,
        _tmdbTitle = tmdbTitle ?? SimklTmdbClient.instance.title,
        _store = store;

  static SimklRelationsService instance = SimklRelationsService();

  /// The record straight from Simkl (`GET /{kind}/{id}`): a walk reads up to [maxNodes] of
  /// them, which would evict the title pages' episodes, pages and reviews from their cache.
  static Future<SimklTitle?> _detailFetch(int id, SimklKind kind) async {
    final data = await SimklClient.instance.getPublic('/${kind.api}/$id');
    return SimklTitle.fromJson(data, fallbackId: id, language: SimklTitlePreference.language, kind: kind);
  }

  /// The titles' languages: Simkl's title language and TMDB's (collection parts).
  static String _appLanguage() => '${SimklTitlePreference.language.name}.${SimklTmdbClient.instance.language}';

  static SimklTitle? _detailPeek(int id, SimklKind kind) =>
      SimklDetailService.instance.peek<SimklTitle>(SimklDetailService.titleKey(id, kind));

  final SimklRelationsFetch _fetch;
  final SimklRelationsPeek _peek;
  final Future<SimklTmdbTitle?> Function(SimklTmdbTarget target) _tmdbTitle;
  final SimklRelationsStore _store;
  final int maxNodes;
  final int concurrency;
  final int maxGraphs;
  final Duration diskMaxAge;

  /// A franchise that loaded only in part is walked again after this.
  final Duration partialMaxAge;

  /// Records kept for the walks (the oldest go first).
  final int maxTitles;

  final String Function() _language;
  final DateTime Function() _now;

  /// Records fetched (not found in memory) since the service was made (tests).
  @visibleForTesting
  int fetches = 0;

  final LinkedHashMap<String, SimklTitle> _titles = LinkedHashMap();
  final LinkedHashMap<String, SimklFranchiseGraph> _graphs = LinkedHashMap();
  final Expando<DateTime> _partialAt = Expando('simkl partial franchise');
  final Map<String, Future<SimklFranchiseGraph?>> _inflight = {};
  final LinkedHashMap<String, ValueNotifier<int>> _progress = LinkedHashMap();
  int _generation = 0;

  /// The key of a title: its titles are in the current languages, so another language is
  /// another key.
  String _key(int id, SimklKind kind) => '${_language()}:${kind.name}:$id';

  static String _diskKey(String key) => 'rel:simkl:$key';
  static String _aliasKey(String key) => 'rel:simkl:alias:$key';

  /// The record of [simklId] read by a walk this session, or by the title pages.
  SimklTitle? cachedTitle(int simklId, SimklKind kind) => _titles[_key(simklId, kind)] ?? _peek(simklId, kind);

  void _keepTitle(String key, SimklTitle t) {
    _titles.remove(key);
    _titles[key] = t;
    while (_titles.length > maxTitles) {
      _titles.remove(_titles.keys.first);
    }
  }

  /// The franchise of [simklId] when it is in memory (no request). A franchise that loaded
  /// only in part is forgotten after [partialMaxAge], so the next open walks it again.
  SimklFranchiseGraph? peek(int simklId, SimklKind kind) {
    final key = _key(simklId, kind);
    final g = _graphs.remove(key);
    if (g == null) return null;
    final partialAt = _partialAt[g];
    if (partialAt != null && _now().difference(partialAt) > partialMaxAge) return null;
    _graphs[key] = g; // most recent last
    return g;
  }

  /// Titles found so far by the running walk of [simklId].
  ValueListenable<int> progressOf(int simklId, SimklKind kind) => _progressFor(_key(simklId, kind));

  /// The progress counter of [key]. At most [maxGraphs] counters are kept: the oldest ones
  /// whose walk has ended are dropped (not disposed, since a screen may still listen to one).
  ValueNotifier<int> _progressFor(String key) {
    final existing = _progress[key];
    if (existing != null) return existing;
    final created = _progress[key] = ValueNotifier<int>(0);
    if (_progress.length > maxGraphs) {
      final stale = [
        for (final k in _progress.keys)
          if (k != key && !_inflight.containsKey(k)) k
      ];
      for (final k in stale.take(_progress.length - maxGraphs)) {
        _progress.remove(k);
      }
    }
    return created;
  }

  /// Forgets the session's franchises and records (the disk copy stays).
  void clear() {
    _generation++;
    _titles.clear();
    _graphs.clear();
    _inflight.clear();
  }

  /// The franchise of [simklId]: memory, then disk, then Simkl (and TMDB for a collection).
  /// Null when Simkl has no such title. Throws [SimklRelationsRateLimited] when Simkl limits the
  /// first request, and lets other failures of the first request through.
  Future<SimklFranchiseGraph?> load(int simklId, SimklKind kind, {bool force = false}) {
    final key = _key(simklId, kind);
    if (!force) {
      final hit = peek(simklId, kind);
      if (hit != null) return Future.value(hit);
      final running = _inflight[key];
      if (running != null) return running;
    }
    final generation = _generation;
    final future = _load(simklId, kind, force, generation);
    _inflight[key] = future;
    future.whenComplete(() {
      if (identical(_inflight[key], future)) _inflight.remove(key);
    }).ignore();
    return future;
  }

  Future<SimklFranchiseGraph?> _load(int id, SimklKind kind, bool force, int generation) async {
    final key = _key(id, kind);
    if (!force) {
      var saved = await _store.read(_diskKey(key), diskMaxAge);
      if (saved == null) {
        // Another title of a franchise walked in an earlier session.
        final alias = (await _store.read(_aliasKey(key), diskMaxAge))?['alias'];
        if (alias is String) saved = await _store.read(_diskKey(alias), diskMaxAge);
      }
      final restored = saved == null ? null : SimklFranchiseGraph.fromJson(saved);
      if (restored != null) {
        if (generation == _generation) _put(key, restored);
        return restored;
      }
    }
    final progress = _progressFor(key)..value = 0;
    final walk = _Walk(this, generation, force, progress);
    final root = await walk.fetchRoot(id, kind);
    if (root == null) return null;

    SimklFranchiseGraph? graph;
    // An anime film walks its Simkl relations (its series, OVAs, other films); the TMDB
    // collection only stands in when it has none.
    final animeMovie = root.kind == SimklKind.anime && root.animeType?.toLowerCase() == 'movie';
    if (root.kind == SimklKind.movie || (animeMovie && root.relations.isEmpty)) graph = await _collection(root);
    if (graph == null && root.relations.isNotEmpty) graph = await walk.relations(root);
    graph ??= _franchise(root);

    if (generation == _generation) {
      _put(key, graph);
      if (graph.complete) {
        unawaited(_store.write(_diskKey(key), graph.toJson(), diskMaxAge));
        for (final alias in _aliasesOf(graph)) {
          if (alias != key) unawaited(_store.write(_aliasKey(alias), {'v': 1, 'alias': key}, diskMaxAge));
        }
      }
    }
    return graph;
  }

  /// The keys of the titles that open [graph] too: any title of a complete walked franchise.
  Set<String> _aliasesOf(SimklFranchiseGraph graph) => {
        if (graph.source != SimklFranchiseSource.franchise && graph.complete)
          for (final n in graph.nodes.values)
            if (n.simklId != null) _key(n.simklId!, n.kind),
      };

  void _put(String rootKey, SimklFranchiseGraph graph) {
    if (!graph.complete) _partialAt[graph] ??= _now();
    final keys = <String>{rootKey, ..._aliasesOf(graph)};
    for (final k in keys) {
      _graphs.remove(k);
      _graphs[k] = graph;
    }
    while (_graphs.length > maxGraphs * 4) {
      _graphs.remove(_graphs.keys.first);
    }
  }

  /// The TMDB collection of a movie (null when it has none, or one part only).
  Future<SimklFranchiseGraph?> _collection(SimklTitle root) async {
    final target = SimklTmdbTarget.of(root.externalIds, movie: true);
    if (target == null) return null;
    final tmdb = await _tmdbTitle(target);
    final parts = tmdb?.collection?.parts ?? const <SimklTmdbTitleRef>[];
    if (parts.length < 2) return null;
    final known = <int, SimklFranchiseItem>{
      for (final f in root.franchises)
        for (final item in f.items)
          if (item.tmdbId != null) item.tmdbId!: item,
    };
    final rootEntry = simklEntryOf(root);
    final nodes = <int, SimklRelationEntry>{};
    final order = <int>[];
    for (final p in parts) {
      final SimklRelationEntry entry;
      if (p.id == target.id) {
        entry = rootEntry;
      } else if (known[p.id] case final f?) {
        entry = SimklRelationEntry(
          id: f.simklId,
          simklId: f.simklId,
          tmdbId: p.id,
          kind: f.kind,
          title: f.title,
          slug: f.slug,
          format: 'MOVIE',
          date: SimklRelationDate.parse(f.releaseDate ?? p.date?.toIso8601String(), fallbackYear: f.year ?? p.year),
          posterUrl: f.posterUrl ?? p.posterUrl,
        );
      } else {
        entry = SimklRelationEntry(
          id: -p.id,
          tmdbId: p.id,
          kind: SimklKind.movie,
          title: p.title,
          format: 'MOVIE',
          date: SimklRelationDate.parse(p.date?.toIso8601String(), fallbackYear: p.year),
          posterUrl: p.posterUrl,
        );
      }
      if (nodes.containsKey(entry.id)) continue;
      nodes[entry.id] = entry;
      order.add(entry.id);
    }
    if (!nodes.containsKey(rootEntry.id)) {
      nodes[rootEntry.id] = rootEntry; // TMDB lists the collection without the movie itself
      order.add(rootEntry.id);
    }
    return SimklFranchiseGraph(
      rootId: rootEntry.id,
      rootKind: rootEntry.kind,
      source: SimklFranchiseSource.collection,
      nodes: Map.unmodifiable(nodes),
      edges: List.unmodifiable(_chain(order, nodes)),
    );
  }

  /// The titles of the record's Simkl franchises (the record alone when it has none).
  SimklFranchiseGraph _franchise(SimklTitle root) {
    final rootEntry = simklEntryOf(root);
    final nodes = <int, SimklRelationEntry>{rootEntry.id: rootEntry};
    for (final f in root.franchises) {
      for (final item in f.items) {
        nodes.putIfAbsent(
          item.simklId,
          () => SimklRelationEntry(
            id: item.simklId,
            simklId: item.simklId,
            tmdbId: item.tmdbId,
            kind: item.kind,
            title: item.title,
            slug: item.slug,
            format: item.kind == SimklKind.movie ? 'MOVIE' : 'TV',
            date: SimklRelationDate.parse(item.releaseDate, fallbackYear: item.year),
            posterUrl: item.posterUrl,
          ),
        );
      }
    }
    final ids = nodes.keys.toList();
    return SimklFranchiseGraph(
      rootId: rootEntry.id,
      rootKind: rootEntry.kind,
      source: SimklFranchiseSource.franchise,
      nodes: Map.unmodifiable(nodes),
      edges: List.unmodifiable(_chain(ids, nodes)),
    );
  }

  /// Sequel edges between the titles of each kind in release order (a collection or a
  /// franchise has no relation words of its own: its order is the release order).
  static List<SimklRelationEdge> _chain(List<int> ids, Map<int, SimklRelationEntry> nodes) {
    final edges = <SimklRelationEdge>[];
    for (final kind in SimklKind.values) {
      final ofKind = [for (final id in ids) if (nodes[id]!.kind == kind) nodes[id]!]
        ..sort((a, b) => a.date.compareTo(b.date));
      for (var i = 1; i < ofKind.length; i++) {
        edges.add(SimklRelationEdge(ofKind[i - 1].id, ofKind[i].id, 'sequel'));
        edges.add(SimklRelationEdge(ofKind[i].id, ofKind[i - 1].id, 'prequel'));
      }
    }
    return edges;
  }
}

class _Walk {
  _Walk(this.service, this.generation, this.force, this.progress);

  final SimklRelationsService service;
  final int generation;
  final bool force;
  final ValueNotifier<int> progress;

  final Map<int, SimklRelationEntry> nodes = {};
  final Set<SimklRelationEdge> edges = {};
  final Map<int, Future<SimklTitle?>> _asked = {};
  bool rateLimited = false;
  bool bounded = false;
  bool failed = false;

  Future<SimklTitle?> fetchRoot(int id, SimklKind kind) async {
    try {
      return await _get(id, kind, root: true);
    } on SimklRateLimited {
      throw const SimklRelationsRateLimited();
    }
  }

  Future<SimklTitle?> _get(int id, SimklKind kind, {bool root = false}) {
    final known = _asked[id];
    if (known != null) return known;
    final key = service._key(id, kind);
    if (!force || !root) {
      final kept = service._titles[key] ?? (force ? null : service._peek(id, kind));
      if (kept != null) return _asked[id] = Future.value(kept);
    }
    if (_asked.length >= service.maxNodes) {
      bounded = true;
      return Future.value(null);
    }
    if (rateLimited) return Future.value(null);
    service.fetches++;
    return _asked[id] = service._fetch(id, kind).then((t) {
      if (t != null && service._generation == generation) service._keepTitle(key, t);
      return t;
    });
  }

  Future<SimklTitle?> _tryGet(int id, SimklKind kind) async {
    try {
      return await _get(id, kind);
    } on SimklRateLimited {
      rateLimited = true;
      return null;
    } catch (e) {
      // Network or server error: the franchise is shown without this title, never kept as whole.
      if (kDebugMode) debugPrint('SimklRelationsService: $id failed: $e');
      failed = true;
      return null;
    }
  }

  static bool _follow(String word, {required bool fromRoot}) =>
      word != 'character' && (fromRoot || word != 'other');

  void _add(SimklTitle t, {required bool fromRoot}) {
    if (!nodes.containsKey(t.simklId)) {
      nodes[t.simklId] = simklEntryOf(t);
      progress.value = nodes.length;
    }
    for (final r in t.relations) {
      final word = simklRelationWord(r.relationType);
      if (r.isDirect && _follow(word, fromRoot: fromRoot) && r.simklId != t.simklId) {
        edges.add(SimklRelationEdge(t.simklId, r.simklId, word));
      }
    }
  }

  /// Breadth-first walk of the relations of [root], one ring at a time.
  Future<SimklFranchiseGraph> relations(SimklTitle root) async {
    _add(root, fromRoot: true);
    final seen = <int>{root.simklId};
    var ring = <(int, SimklKind)>[
      for (final r in root.relations)
        if (_follow(simklRelationWord(r.relationType), fromRoot: true) && seen.add(r.simklId))
          (r.simklId, r.kind ?? root.kind),
    ];
    while (ring.isNotEmpty && !rateLimited) {
      final got = List<SimklTitle?>.filled(ring.length, null);
      var next = 0;
      Future<void> worker() async {
        while (next < ring.length) {
          final i = next++;
          got[i] = await _tryGet(ring[i].$1, ring[i].$2);
        }
      }

      await Future.wait([for (var w = 0; w < service.concurrency && w < ring.length; w++) worker()]);
      final following = <(int, SimklKind)>[];
      for (var i = 0; i < ring.length; i++) {
        final t = got[i];
        if (t == null) continue;
        _add(t, fromRoot: false);
        for (final r in t.relations) {
          if (_follow(simklRelationWord(r.relationType), fromRoot: false) && seen.add(r.simklId)) {
            following.add((r.simklId, r.kind ?? t.kind));
          }
        }
      }
      ring = following;
    }
    return SimklFranchiseGraph(
      rootId: root.simklId,
      rootKind: root.kind,
      source: SimklFranchiseSource.relations,
      nodes: Map.unmodifiable(nodes),
      edges: List.unmodifiable([
        for (final e in edges)
          if (nodes.containsKey(e.toId)) e,
      ]),
      rateLimited: rateLimited,
      bounded: bounded,
      failed: failed,
    );
  }
}

/// The franchise entry of a Simkl record.
SimklRelationEntry simklEntryOf(SimklTitle t) {
  final movie = t.kind == SimklKind.movie;
  final format = movie
      ? 'MOVIE'
      : switch (t.animeType?.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), ' ')) {
          'movie' => 'MOVIE',
          'ova' => 'OVA',
          'ona' => 'ONA',
          'special' || 'tv special' => 'SPECIAL',
          'music video' || 'music' => 'MUSIC',
          _ => 'TV',
        };
  final date = SimklRelationDate.parse(t.firstAired ?? t.released, fallbackYear: t.year);
  final status = switch (t.status?.toLowerCase()) {
    'ended' || 'finished' || 'released' => 'FINISHED',
    'ongoing' || 'airing' || 'returning series' => 'RELEASING',
    'tba' || 'upcoming' || 'planned' || 'in production' || 'announced' => 'NOT_YET_RELEASED',
    _ => '',
  };
  return SimklRelationEntry(
    id: t.simklId,
    simklId: t.simklId,
    tmdbId: int.tryParse(t.externalIds['tmdb'] ?? ''),
    kind: t.kind,
    title: t.title,
    slug: t.slug,
    format: format,
    episodes: movie || format == 'MOVIE' ? null : t.totalEpisodes,
    runtime: t.runtime,
    status: status,
    date: date,
    posterUrl: t.posterUrl,
  );
}
