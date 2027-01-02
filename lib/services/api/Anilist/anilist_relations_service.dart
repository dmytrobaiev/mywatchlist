import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart' show AnilistMediaDetailService;
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_relations_model.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';

export 'package:mywatchlist/services/api/Anilist/anilist_relations_model.dart';

/// AniList answered 429 for the title the watch order was opened from: nothing to show yet.
class AnilistRelationsRateLimited implements Exception {
  const AnilistRelationsRateLimited();

  @override
  String toString() => 'AnilistRelationsRateLimited';
}

/// Persistent copy of the complete franchises (3 days), keyed by the opened title.
abstract class AnilistRelationsStore {
  Future<Map<String, dynamic>?> read(String key, Duration maxAge);
  Future<void> write(String key, Map<String, dynamic> json, Duration maxAge);
}

/// The app's query cache (SQLite); does nothing when the database is not open (tests, web).
class _QueryCacheStore implements AnilistRelationsStore {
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
        tags: const {'relations', 'anilist_relations'},
      );
    } catch (_) {
      // No disk: the franchise is walked again next session.
    }
  }
}

/// Every title of an AniList franchise and how they relate: what the watch order and the
/// relation graph are drawn from.
class AnilistFranchiseGraph {
  final int rootId;

  /// The media type the walk followed (the opened title's); the other type's titles are
  /// only the adaptations / sources of the walked ones.
  final AnilistRelationKind rootKind;
  final Map<int, AnilistRelationEntry> nodes;
  final List<AnilistRelationEdge> edges;

  /// Not [complete] when the walk stopped early ([rateLimited], or [bounded] by the node
  /// limit) or a title could not be read ([failed]: network, server error): shown, never
  /// aliased nor written to disk.
  final bool rateLimited;
  final bool bounded;
  final bool failed;

  /// What a running walk knows so far ([AnilistRelationsService.liveOf]): shown while the
  /// next answers come, never kept.
  final bool inProgress;

  final Map<(AnilistRelationKind, int, int), AnilistWatchOrder> _orders = {};

  AnilistFranchiseGraph({
    required this.rootId,
    required this.rootKind,
    required this.nodes,
    required this.edges,
    this.rateLimited = false,
    this.bounded = false,
    this.failed = false,
    this.inProgress = false,
  });

  bool get complete => !rateLimited && !bounded && !failed && !inProgress;

  /// The media types of the franchise, anime first.
  List<AnilistRelationKind> get kinds {
    final present = {for (final n in nodes.values) n.kind};
    return [
      for (final k in AnilistRelationKind.values)
        if (present.contains(k)) k,
    ];
  }

  /// The watch order of the titles of [kind], centred on [focusId] (the opened title by
  /// default). The other media type than the walked one is listed as adaptations.
  AnilistWatchOrder orderFor(AnilistRelationKind kind, {int? focusId, DateTime? now}) {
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
      return buildAnilistWatchOrder(
        nodes: ofKind,
        edges: edges,
        rootId: root,
        kind: kind,
        adaptations: kind != rootKind,
        now: clock,
      );
    }();
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'root': rootId,
        'kind': rootKind.name,
        'nodes': [for (final n in nodes.values) n.toJson()],
        'edges': [
          for (final e in edges) {'f': e.fromId, 't': e.toId, 'r': e.relationType},
        ],
      };

  static AnilistFranchiseGraph? fromJson(Map<String, dynamic> json) {
    final root = json['root'];
    final rawNodes = json['nodes'];
    final rawEdges = json['edges'];
    if (root is! int || rawNodes is! List || rawEdges is! List) return null;
    final nodes = <int, AnilistRelationEntry>{
      for (final raw in rawNodes)
        if (AnilistRelationEntry.fromJson(raw) case final e?) e.id: e,
    };
    if (nodes.isEmpty) return null;
    return AnilistFranchiseGraph(
      rootId: root,
      rootKind: AnilistRelationKind.of(json['kind']),
      nodes: Map.unmodifiable(nodes),
      edges: List.unmodifiable([
        for (final raw in rawEdges)
          if (raw is Map && raw['f'] is int && raw['t'] is int && raw['r'] is String)
            AnilistRelationEdge(raw['f'] as int, raw['t'] as int, raw['r'] as String),
      ]),
    );
  }
}

/// The franchise of an AniList title, from AniList only.
///
/// `Media.relations` carries each related title with its data, so only the titles whose own
/// relations are needed are asked, [batchSize] (at most 50) per request: one
/// `Page { media(id_in:) }`, one rate-limit token (AniList counts each root field, so aliased
/// `Media(id:)` parts would cost one token each). The answer goes two levels down (the
/// relations of each related title: id, type, adult flag), so one request walks two rings;
/// the titles seen only there are asked next for their card. When AniList refuses the deep
/// query, the session asks one level ([AnilistRelationsService] keeps walking):
///
/// - the walk follows the relations between titles of the opened title's media type
///   (prequel, sequel, parent, side story, spin-off, alternative, summary, compilation,
///   contains; `OTHER` from the opened title only), breadth first, at most [maxNodes] titles
///   asked (the franchise is then [AnilistFranchiseGraph.bounded]);
/// - `ADAPTATION` and `SOURCE` (the manga of an anime, the anime of a manga) are shown, never
///   walked; `CHARACTER` is neither; adult titles only with the adult setting on;
/// - a 429 stops the walk (what loaded shows, nothing is written to disk); a failed request
///   leaves its titles out and the franchise is not kept as whole.
///
/// The franchise is kept for the session and, when complete, for [diskMaxAge] on disk, under
/// every walked title (opening another season finds it). Keys hold the title language and
/// the adult setting.
class AnilistRelationsService {
  AnilistRelationsService({
    AnilistGraphql? client,
    AnilistRelationsStore store = const _QueryCacheStore(),
    this.maxNodes = 120,
    this.batchSize = 50,
    this.maxGraphs = 32,
    this.diskMaxAge = const Duration(days: 3),
    this.partialMaxAge = const Duration(minutes: 1),
    String Function()? titleLang,
    bool Function()? adult,
    DateTime Function()? now,
    Map<String, dynamic>? Function(int id)? rootOf,
  })  : _client = client,
        _store = store,
        _rootOf = rootOf ?? ((id) => AnilistMediaDetailService.instance.peek(id)?.walkRoot),
        _titleLang = titleLang ?? (() => Preferences.general.preferredTitle.name),
        _adult = adult ?? (() => Preferences.general.nsfw),
        _now = now ?? DateTime.now;

  static AnilistRelationsService instance = AnilistRelationsService();

  final AnilistGraphql? _client;
  final AnilistRelationsStore _store;
  final String Function() _titleLang;
  final bool Function() _adult;
  final DateTime Function() _now;

  /// The opened title and its relations when the title page already read them (no request
  /// for the first step of the walk).
  final Map<String, dynamic>? Function(int id) _rootOf;

  /// Titles one walk asks AniList for at most (walked, or shown and seen without their card).
  final int maxNodes;

  /// Titles asked per request (AniList pages hold 50 at most).
  final int batchSize;

  /// AniList takes the query with two levels of relations (false once it refused it).
  bool _deep = true;
  final int maxGraphs;
  final Duration diskMaxAge;

  /// A franchise that loaded only in part is walked again after this.
  final Duration partialMaxAge;

  AnilistGraphql get _gql => _client ?? AnilistGraphql.instance;

  /// Requests sent since the service was made.
  @visibleForTesting
  int requests = 0;

  final LinkedHashMap<String, AnilistFranchiseGraph> _graphs = LinkedHashMap();
  final Expando<DateTime> _partialAt = Expando('anilist partial franchise');
  final Map<String, Future<AnilistFranchiseGraph?>> _inflight = {};
  final Map<String, ValueNotifier<int>> _progress = {};
  final Map<String, ValueNotifier<AnilistFranchiseGraph?>> _live = {};
  int _generation = 0;

  /// What every title of a relation carries: enough for a row of the watch order.
  static const String _nodeFields = '''
    id type format status episodes chapters duration isAdult
    startDate { year month day }
    title { romaji english native }
    coverImage { large }
  ''';

  /// A walked title: its own data and its relations, each with the related title's data.
  static const String _mediaFields = '''
    $_nodeFields
    relations { edges { relationType(version: 2) node { $_nodeFields } } }
  ''';

  /// [_mediaFields] with the relations of each related title (what the walk needs to go
  /// through it: no card, asked later when shown).
  static const String _deepMediaFields = '''
    $_nodeFields
    relations { edges { relationType(version: 2) node {
      $_nodeFields
      relations { edges { relationType(version: 2) node { id type isAdult } } }
    } } }
  ''';

  String _key(int id) => '${_titleLang()}:${_adult() ? 1 : 0}:$id';

  static String _diskKey(String key) => 'rel:anilist:$key';
  static String _aliasKey(String key) => 'rel:anilist:alias:$key';

  /// The franchise of [mediaId] when it is in memory (no request). A franchise that loaded
  /// only in part is forgotten after [partialMaxAge], so the next open walks it again.
  AnilistFranchiseGraph? peek(int mediaId) {
    final key = _key(mediaId);
    final g = _graphs.remove(key);
    if (g == null) return null;
    final partialAt = _partialAt[g];
    if (partialAt != null && _now().difference(partialAt) > partialMaxAge) return null;
    _graphs[key] = g; // most recent last
    return g;
  }

  /// Titles found so far by the running walk of [mediaId].
  ValueListenable<int> progressOf(int mediaId) => _progress.putIfAbsent(_key(mediaId), () => ValueNotifier<int>(0));

  /// What the running walk of [mediaId] knows so far ([AnilistFranchiseGraph.inProgress]),
  /// updated after each answer; null before the first one and once the walk is over.
  ValueListenable<AnilistFranchiseGraph?> liveOf(int mediaId) =>
      _live.putIfAbsent(_key(mediaId), () => ValueNotifier<AnilistFranchiseGraph?>(null));

  /// Forgets the session's franchises (the disk copy stays).
  void clear() {
    _generation++;
    _graphs.clear();
    _inflight.clear();
  }

  /// The franchise of [mediaId]: memory, then disk, then AniList. Null when AniList has no
  /// such title. Throws [AnilistRelationsRateLimited] when AniList limits the first request,
  /// and lets other failures of the first request through. Callers opening the same title
  /// share one walk.
  Future<AnilistFranchiseGraph?> load(int mediaId, {bool force = false}) {
    final key = _key(mediaId);
    if (!force) {
      final hit = peek(mediaId);
      if (hit != null) return Future.value(hit);
      final running = _inflight[key];
      if (running != null) return running;
    }
    final generation = _generation;
    final future = _load(mediaId, key, force, generation);
    _inflight[key] = future;
    future.whenComplete(() {
      if (identical(_inflight[key], future)) _inflight.remove(key);
    }).ignore();
    return future;
  }

  Future<AnilistFranchiseGraph?> _load(int id, String key, bool force, int generation) async {
    if (!force) {
      var saved = await _store.read(_diskKey(key), diskMaxAge);
      if (saved == null) {
        // Another title of a franchise walked in an earlier session.
        final alias = (await _store.read(_aliasKey(key), diskMaxAge))?['alias'];
        if (alias is String) saved = await _store.read(_diskKey(alias), diskMaxAge);
      }
      final restored = saved == null ? null : AnilistFranchiseGraph.fromJson(saved);
      if (restored != null) {
        if (generation == _generation) _put(key, restored);
        return restored;
      }
    }
    final progress = _progress.putIfAbsent(key, () => ValueNotifier<int>(0))..value = 0;
    final live = _live.putIfAbsent(key, () => ValueNotifier<AnilistFranchiseGraph?>(null))..value = null;
    final AnilistFranchiseGraph? graph;
    try {
      graph = await _Walk(
        this,
        progress,
        titleLang: _titleLang(),
        adult: _adult(),
        onRing: (partial) => live.value = partial,
      ).run(id, known: _rootOf(id));
    } finally {
      live.value = null;
    }
    if (graph == null) return null;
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

  /// The keys of the titles that open [graph] too: the walked titles of a complete franchise.
  Set<String> _aliasesOf(AnilistFranchiseGraph graph) => {
        if (graph.complete)
          for (final n in graph.nodes.values)
            if (n.kind == graph.rootKind) _key(n.id),
      };

  void _put(String rootKey, AnilistFranchiseGraph graph) {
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
}

class _Walk {
  _Walk(this.service, this.progress, {required this.titleLang, required this.adult, this.onRing});

  final AnilistRelationsService service;
  final ValueNotifier<int> progress;
  final String titleLang;
  final bool adult;

  /// Called with what is known after each answer (the screens show it while the walk runs).
  final void Function(AnilistFranchiseGraph partial)? onRing;

  final Map<int, AnilistRelationEntry> nodes = {};
  final Set<AnilistRelationEdge> edges = {};
  bool rateLimited = false;
  bool bounded = false;
  bool failed = false;

  late final int rootId;
  late final AnilistRelationKind walkedKind;

  /// Titles whose relations were read (from their own answer, or one level down in another's).
  final Set<int> expanded = {};

  /// Titles the walk goes through (reached by a followed relation).
  final Set<int> walked = {};

  /// Titles sent to AniList.
  final Set<int> asked = {};

  /// Titles to ask, in the order they were found: a walked title not expanded yet, or any
  /// title seen without its card (one level down).
  final LinkedHashSet<int> pending = LinkedHashSet();

  /// Relations the walk goes through (between titles of the walked media type).
  static const Set<String> _followed = {
    'prequel',
    'sequel',
    'parent_story',
    'side_story',
    'spin_off',
    'alternative_version',
    'summary',
    'contains',
  };

  static bool _follows(String word, {required bool fromRoot}) =>
      _followed.contains(word) || (fromRoot && word == 'other');

  /// Asks AniList for [ids] in one request (one `Page`, one rate-limit token): the media json
  /// of each id that answered (a missing id is not on AniList). Throws what the request throws.
  Future<Map<int, Map<String, dynamic>>> _fetch(List<int> ids, {required bool deep}) async {
    service.requests++;
    final data = await service._gql.query(
      r'query ($ids: [Int]) { Page(page: 1, perPage: 50) { media(id_in: $ids) { '
      '${deep ? AnilistRelationsService._deepMediaFields : AnilistRelationsService._mediaFields}'
      ' } } }',
      variables: {'ids': ids},
    );
    final list = (data['Page'] as Map?)?['media'];
    return {
      if (list is List)
        for (final m in list)
          if (m is Map<String, dynamic> && m['id'] is num) (m['id'] as num).toInt(): m,
    };
  }

  AnilistRelationEntry? _entryOf(Object? json) {
    if (json is! Map) return null;
    final id = (json['id'] as num?)?.toInt();
    if (id == null || id <= 0) return null;
    String? text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    final titles = json['title'];
    final romaji = titles is Map ? text(titles['romaji']) : null;
    final english = titles is Map ? text(titles['english']) : null;
    final native = titles is Map ? text(titles['native']) : null;
    final title = switch (titleLang) {
          'en' => english ?? romaji,
          'ja' => native ?? romaji,
          _ => romaji,
        } ??
        english ??
        native;
    if (title == null) return null;
    final kind = AnilistRelationKind.of(json['type']);
    final cover = json['coverImage'];
    return AnilistRelationEntry(
      id: id,
      kind: kind,
      title: title,
      format: text(json['format']) ?? (kind == AnilistRelationKind.manga ? 'MANGA' : 'TV'),
      episodes: ((kind == AnilistRelationKind.anime ? json['episodes'] : json['chapters']) as num?)?.toInt(),
      runtime: (json['duration'] as num?)?.toInt(),
      status: text(json['status']) ?? '',
      date: AnilistRelationDate.of(json['startDate']),
      posterUrl: cover is Map ? text(cover['large']) : null,
    );
  }

  void _addNode(AnilistRelationEntry e) {
    if (nodes.containsKey(e.id)) return;
    nodes[e.id] = e;
    progress.value = nodes.length;
  }

  /// Reads the relations of [fromId] from [json]. A related title that carries its own
  /// relations (the level below, in a deep answer) is expanded too when the walk follows it;
  /// a title seen without its card, or walked and not expanded, is queued.
  void _expand(int fromId, Map json) {
    if (!expanded.add(fromId)) return;
    pending.remove(fromId);
    final fromRoot = fromId == rootId;
    final list = (json['relations'] as Map?)?['edges'];
    if (list is! List) return;
    for (final edge in list) {
      if (edge is! Map) continue;
      final word = anilistRelationWord(edge['relationType'] as String?);
      if (word == 'character' || (word == 'other' && !fromRoot)) continue;
      final node = edge['node'];
      if (node is! Map || (!adult && node['isAdult'] == true)) continue;
      final id = (node['id'] as num?)?.toInt();
      if (id == null || id <= 0 || id == fromId) continue;
      final entry = _entryOf(node);
      if (entry != null) _addNode(entry);
      edges.add(AnilistRelationEdge(fromId, id, word));
      final follows = AnilistRelationKind.of(node['type']) == walkedKind && _follows(word, fromRoot: fromRoot);
      if (follows) walked.add(id);
      if (follows && entry != null && node['relations'] is Map) _expand(id, node);
      if (!asked.contains(id) && (!nodes.containsKey(id) || (follows && !expanded.contains(id)))) {
        pending.add(id);
      }
    }
  }

  /// One answered title: its card, and its relations when the walk goes through it.
  void _take(int id, Map<String, dynamic> json) {
    final entry = _entryOf(json);
    if (entry == null) return;
    _addNode(entry);
    if (walked.contains(id) && entry.kind == walkedKind) _expand(id, json);
  }

  AnilistFranchiseGraph _graph({bool inProgress = false}) => AnilistFranchiseGraph(
        rootId: rootId,
        rootKind: walkedKind,
        nodes: Map.unmodifiable(nodes),
        edges: List.unmodifiable([
          for (final e in edges)
            if (nodes.containsKey(e.fromId) && nodes.containsKey(e.toId)) e,
        ]),
        rateLimited: rateLimited,
        bounded: bounded,
        failed: failed,
        inProgress: inProgress,
      );

  /// Walks the franchise of [root]; [known] is the root and its relations when the title
  /// page read them (the first request is skipped).
  Future<AnilistFranchiseGraph?> run(int root, {Map<String, dynamic>? known}) async {
    rootId = root;
    Map<String, dynamic>? rootJson = known != null && known['id'] == root && known['relations'] is Map ? known : null;
    if (rootJson == null) {
      asked.add(root);
      try {
        rootJson = (await _fetchWithFallback([root]))[root];
      } on AnilistRateLimited {
        throw const AnilistRelationsRateLimited();
      }
    }
    final rootEntry = _entryOf(rootJson);
    if (rootJson == null || rootEntry == null) return null;
    walkedKind = rootEntry.kind;
    walked.add(root);
    _addNode(rootEntry);
    _expand(root, rootJson);

    final perRequest = service.batchSize.clamp(1, 50);
    while (pending.isNotEmpty && !rateLimited) {
      final room = service.maxNodes - asked.length;
      if (room <= 0) {
        bounded = true;
        break;
      }
      onRing?.call(_graph(inProgress: true));
      pending.removeWhere((id) => nodes.containsKey(id) && (expanded.contains(id) || !walked.contains(id)));
      if (pending.isEmpty) break;
      final take = pending.take(perRequest < room ? perRequest : room).toList();
      pending.removeAll(take);
      asked.addAll(take);
      final got = await _tryFetch(take);
      for (final id in take) {
        final json = got[id];
        if (json != null) _take(id, json);
      }
    }
    return _graph();
  }

  /// The deep query (two levels of relations) until AniList refuses it while the one-level
  /// query of the same titles goes through; then one level for the rest of the session. When
  /// both are refused, a bad title is the cause and the deep query stays.
  Future<Map<int, Map<String, dynamic>>> _fetchWithFallback(List<int> ids) async {
    if (!service._deep) return _fetch(ids, deep: false);
    try {
      return await _fetch(ids, deep: true);
    } on AnilistRateLimited {
      rethrow;
    } on AnilistError catch (e) {
      if (e.statusCode < 400 || e.statusCode >= 500) rethrow;
      final shallow = await _fetch(ids, deep: false);
      if (kDebugMode) debugPrint('AnilistRelationsService: deep query refused ($e), one level from now on');
      service._deep = false;
      return shallow;
    }
  }

  /// [_fetchWithFallback] that never throws: a 429 stops the walk, a request AniList refuses
  /// as a whole (a bad title) is asked again in halves, any other failure leaves its titles
  /// out.
  Future<Map<int, Map<String, dynamic>>> _tryFetch(List<int> ids) async {
    try {
      return await _fetchWithFallback(ids);
    } on AnilistRateLimited {
      rateLimited = true;
      return const {};
    } on AnilistError catch (e) {
      if (ids.length > 1 && e.statusCode >= 400 && e.statusCode < 500) {
        final half = ids.length ~/ 2;
        final first = await _tryFetch(ids.sublist(0, half));
        if (rateLimited) return first;
        return {...first, ...await _tryFetch(ids.sublist(half))};
      }
      failed = true;
      return const {};
    } catch (e) {
      if (kDebugMode) debugPrint('AnilistRelationsService: $ids failed: $e');
      failed = true;
      return const {};
    }
  }
}
