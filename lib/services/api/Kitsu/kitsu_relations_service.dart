import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_relations_model.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_transport.dart' show KitsuHttpError, KitsuRateLimited;
import 'package:mywatchlist/user/preferences/preferences.dart';

export 'package:mywatchlist/services/api/Kitsu/kitsu_relations_model.dart';

/// Kitsu answered 429 for the title the watch order was opened from: nothing to show yet.
class KitsuRelationsRateLimited implements Exception {
  const KitsuRelationsRateLimited();

  @override
  String toString() => 'KitsuRelationsRateLimited';
}

/// Persistent copy of the complete franchises (3 days), keyed by the opened title.
abstract class KitsuRelationsStore {
  Future<Map<String, dynamic>?> read(String key, Duration maxAge);
  Future<void> write(String key, Map<String, dynamic> json, Duration maxAge);
}

/// The Kitsu rows of the app's query cache ([KitsuDiskCache]); does nothing when the database
/// is not open (tests, web).
class _DiskStore implements KitsuRelationsStore {
  const _DiskStore();

  @override
  Future<Map<String, dynamic>?> read(String key, Duration maxAge) async {
    try {
      final json = (await KitsuDiskCache.instance.read(key, maxAge: maxAge))?.json;
      return json is Map<String, dynamic> && json['v'] == 1 ? json : null;
    } catch (_) {
      return null; // corrupt row or no database: walk again
    }
  }

  @override
  Future<void> write(String key, Map<String, dynamic> json, Duration maxAge) =>
      KitsuDiskCache.instance.write(key, json, maxAge: maxAge, large: true);
}

/// Sends one GraphQL request made of [parts] (alias → root field): [KitsuGraphql.batch] in the
/// app, a fake in tests.
typedef KitsuRelationsFetch = Future<KitsuGraphqlBatch> Function(Map<String, String> parts);

/// Every title of a Kitsu franchise and how they relate: what the watch order and the
/// relation graph are drawn from.
class KitsuFranchiseGraph {
  final int rootId;

  /// The media type the walk followed (the opened title's); the other type's titles are
  /// only the adaptations / sources of the walked ones.
  final KitsuRelationKind rootKind;
  final Map<int, KitsuRelationEntry> nodes;
  final List<KitsuRelationEdge> edges;

  /// Not [complete] when the walk stopped early ([rateLimited], or [bounded] by the node
  /// limit) or a title could not be read ([failed]: network, server error): shown, never
  /// aliased nor written to disk.
  final bool rateLimited;
  final bool bounded;
  final bool failed;

  /// What a running walk knows so far ([KitsuRelationsService.liveOf]): shown while the
  /// next answers come, never kept.
  final bool inProgress;

  final Map<(KitsuRelationKind, int, int), KitsuWatchOrder> _orders = {};

  KitsuFranchiseGraph({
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
  List<KitsuRelationKind> get kinds {
    final present = {for (final n in nodes.values) n.kind};
    return [
      for (final k in KitsuRelationKind.values)
        if (present.contains(k)) k,
    ];
  }

  /// The watch order of the titles of [kind], centred on [focusId] (the opened title by
  /// default). The other media type than the walked one is listed as adaptations.
  KitsuWatchOrder orderFor(KitsuRelationKind kind, {int? focusId, DateTime? now}) {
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
      return buildKitsuWatchOrder(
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

  static KitsuFranchiseGraph? fromJson(Map<String, dynamic> json) {
    final root = json['root'];
    final rawNodes = json['nodes'];
    final rawEdges = json['edges'];
    if (root is! int || rawNodes is! List || rawEdges is! List) return null;
    final nodes = <int, KitsuRelationEntry>{
      for (final raw in rawNodes)
        if (KitsuRelationEntry.fromJson(raw) case final e?) e.id: e,
    };
    if (nodes.isEmpty) return null;
    return KitsuFranchiseGraph(
      rootId: root,
      rootKind: KitsuRelationKind.of(json['kind']),
      nodes: Map.unmodifiable(nodes),
      edges: List.unmodifiable([
        for (final raw in rawEdges)
          if (raw is Map && raw['f'] is int && raw['t'] is int && raw['r'] is String)
            KitsuRelationEdge(raw['f'] as int, raw['t'] as int, raw['r'] as String),
      ]),
    );
  }
}

/// The franchise of a Kitsu title, from Kitsu only (GraphQL `Media.relationships`).
///
/// Each relation carries the related title's data, so only the titles whose own relations are
/// needed are asked, [batchSize] per request: one GraphQL request with one aliased
/// `findAnimeById` / `findMangaById` per title ([KitsuGraphql.batch]). The answer goes two
/// levels down (the relations of each related title: id, type, sfw flag), so one request walks
/// two rings; the titles seen only there are asked next for their card. When Kitsu refuses the
/// deep query, the session asks one level ([KitsuRelationsService] keeps walking):
///
/// - the walk follows MAL's relations between titles of the opened title's media type
///   (prequel, sequel, parent and full story, side story, spin-off, alternative setting and
///   version, summary; `other` from the opened title only), breadth first, at most [maxNodes]
///   titles asked (the franchise is then [KitsuFranchiseGraph.bounded]);
/// - `adaptation` and `source` (the manga of an anime, the anime of a manga: Kitsu's
///   `ADAPTATION`) are shown, never walked; `character` is neither; titles Kitsu marks not safe
///   for work only with the adult setting on;
/// - a 429 stops the walk (what loaded shows, nothing is written to disk); a failed request
///   leaves its titles out and the franchise is not kept as whole.
///
/// Kitsu's franchises (`installments`, `releaseOrder`) are not used: the endpoint answers 500
/// or nothing (surveyed 2027-01-01), and GraphQL has no such field.
///
/// The franchise is kept for the session and, when complete, for [diskMaxAge] on disk
/// ([KitsuDiskCache]), under every walked title (opening another season finds it). Keys hold
/// the title language and the adult setting.
class KitsuRelationsService {
  KitsuRelationsService({
    KitsuRelationsFetch? fetch,
    KitsuRelationsStore store = const _DiskStore(),
    this.maxNodes = 120,
    this.batchSize = 20,
    this.maxGraphs = 32,
    this.diskMaxAge = const Duration(days: 3),
    this.partialMaxAge = const Duration(minutes: 1),
    String Function()? titleLang,
    bool Function()? adult,
    DateTime Function()? now,
  })  : _fetchParts = fetch,
        _store = store,
        _titleLang = titleLang ?? (() => Preferences.general.preferredTitle.name),
        _adult = adult ?? (() => Preferences.general.nsfw),
        _now = now ?? DateTime.now;

  static KitsuRelationsService instance = KitsuRelationsService();

  final KitsuRelationsFetch? _fetchParts;
  final KitsuRelationsStore _store;
  final String Function() _titleLang;
  final bool Function() _adult;
  final DateTime Function() _now;

  /// Titles one walk asks Kitsu for at most (walked, or shown and seen without their card).
  final int maxNodes;

  /// Titles asked per request (aliases of one GraphQL request).
  final int batchSize;

  /// Kitsu takes the query with two levels of relations (false once it refused it).
  bool _deep = true;
  final int maxGraphs;
  final Duration diskMaxAge;

  /// A franchise that loaded only in part is walked again after this.
  final Duration partialMaxAge;

  Future<KitsuGraphqlBatch> _send(Map<String, String> parts) =>
      (_fetchParts ?? KitsuGraphql.instance.batch)(parts);

  /// Requests sent since the service was made (tests, diagnostics).
  int requests = 0;

  final LinkedHashMap<String, KitsuFranchiseGraph> _graphs = LinkedHashMap();
  final Expando<DateTime> _partialAt = Expando('kitsu partial franchise');
  final Map<String, Future<KitsuFranchiseGraph?>> _inflight = {};
  final Map<String, ValueNotifier<int>> _progress = {};
  final Map<String, ValueNotifier<KitsuFranchiseGraph?>> _live = {};
  int _generation = 0;

  static const String _common = '__typename id status startDate sfw '
      'titles { canonical romanized translated original } posterImage { original { url } }';
  static const String _animeFields = 'subtype episodeCount episodeLength';
  static const String _mangaFields = 'subtype chapterCount';

  /// What every title of a relation carries: enough for a row of the watch order.
  static const String _nodeFields =
      '$_common ... on Anime { $_animeFields } ... on Manga { $_mangaFields }';

  /// How many relations of a title are read (Kitsu pages hold 50 at most).
  static const int _relations = 50;

  /// The relations of a walked title, each with the related title's data.
  static const String _relationFields =
      'relationships(first: $_relations) { nodes { kind destination { $_nodeFields } } }';

  /// [_relationFields] with the relations of each related title (what the walk needs to go
  /// through it: no card, asked later when shown).
  static const String _deepRelationFields = 'relationships(first: $_relations) { nodes { kind destination { '
      '$_nodeFields relationships(first: $_relations) { nodes { kind destination { __typename id sfw } } } } } }';

  /// One aliased root field of the batch: the title [uid] with its relations.
  static String part(int uid, {required bool deep}) {
    final anime = uid.isEven;
    final id = uid ~/ 2;
    return '${anime ? 'findAnimeById' : 'findMangaById'}(id: "$id") { '
        '$_common ${anime ? _animeFields : _mangaFields} ${deep ? _deepRelationFields : _relationFields} }';
  }

  String _key(int id) => '${_titleLang()}:${_adult() ? 1 : 0}:$id';

  static String _diskKey(String key) => 'rel:$key';
  static String _aliasKey(String key) => 'rel:alias:$key';

  /// The franchise of [mediaId] when it is in memory (no request). A franchise that loaded
  /// only in part is forgotten after [partialMaxAge], so the next open walks it again.
  KitsuFranchiseGraph? peek(int mediaId) {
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

  /// What the running walk of [mediaId] knows so far ([KitsuFranchiseGraph.inProgress]),
  /// updated after each answer; null before the first one and once the walk is over.
  ValueListenable<KitsuFranchiseGraph?> liveOf(int mediaId) =>
      _live.putIfAbsent(_key(mediaId), () => ValueNotifier<KitsuFranchiseGraph?>(null));

  /// Forgets the session's franchises (the disk copy stays).
  void clear() {
    _generation++;
    _graphs.clear();
    _inflight.clear();
  }

  /// The franchise of [mediaId] (a [kitsuRelationUid]): memory, then disk, then Kitsu. Null
  /// when Kitsu has no such title. Throws [KitsuRelationsRateLimited] when Kitsu limits the
  /// first request,
  /// and lets other failures of the first request through. Callers opening the same title
  /// share one walk.
  Future<KitsuFranchiseGraph?> load(int mediaId, {bool force = false}) {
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

  Future<KitsuFranchiseGraph?> _load(int id, String key, bool force, int generation) async {
    if (!force) {
      var saved = await _store.read(_diskKey(key), diskMaxAge);
      if (saved == null) {
        // Another title of a franchise walked in an earlier session.
        final alias = (await _store.read(_aliasKey(key), diskMaxAge))?['alias'];
        if (alias is String) saved = await _store.read(_diskKey(alias), diskMaxAge);
      }
      final restored = saved == null ? null : KitsuFranchiseGraph.fromJson(saved);
      if (restored != null) {
        if (generation == _generation) _put(key, restored);
        return restored;
      }
    }
    final progress = _progress.putIfAbsent(key, () => ValueNotifier<int>(0))..value = 0;
    final live = _live.putIfAbsent(key, () => ValueNotifier<KitsuFranchiseGraph?>(null))..value = null;
    final KitsuFranchiseGraph? graph;
    try {
      graph = await _Walk(
        this,
        progress,
        titleLang: _titleLang(),
        adult: _adult(),
        onRing: (partial) => live.value = partial,
      ).run(id);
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
  Set<String> _aliasesOf(KitsuFranchiseGraph graph) => {
        if (graph.complete)
          for (final n in graph.nodes.values)
            if (n.kind == graph.rootKind) _key(n.id),
      };

  void _put(String rootKey, KitsuFranchiseGraph graph) {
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

  final KitsuRelationsService service;
  final ValueNotifier<int> progress;
  final String titleLang;
  final bool adult;

  /// Called with what is known after each answer (the screens show it while the walk runs).
  final void Function(KitsuFranchiseGraph partial)? onRing;

  final Map<int, KitsuRelationEntry> nodes = {};
  final Set<KitsuRelationEdge> edges = {};
  bool rateLimited = false;
  bool bounded = false;
  bool failed = false;

  late final int rootId;
  late final KitsuRelationKind walkedKind;

  /// Titles whose relations were read (from their own answer, or one level down in another's).
  final Set<int> expanded = {};

  /// Titles the walk goes through (reached by a followed relation).
  final Set<int> walked = {};

  /// Titles sent to Kitsu.
  final Set<int> asked = {};

  /// Titles to ask, in the order they were found: a walked title not expanded yet, or any
  /// title seen without its card (one level down).
  final LinkedHashSet<int> pending = LinkedHashSet();

  /// Relations the walk goes through (between titles of the walked media type): MAL's.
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

  static bool _follows(String word, {required bool fromRoot}) =>
      _followed.contains(word) || (fromRoot && word == 'other');

  /// Asks Kitsu for [ids] in one request (one aliased root field per title): the media json
  /// of each id that answered (a missing id is not on Kitsu). A title whose part failed while
  /// the others answered marks the walk [failed]. Throws what the request throws.
  Future<Map<int, Map<String, dynamic>>> _fetch(List<int> ids, {required bool deep}) async {
    service.requests++;
    final batch = await service._send({
      for (final id in ids) 'm$id': KitsuRelationsService.part(id, deep: deep),
    });
    final out = <int, Map<String, dynamic>>{};
    for (final id in ids) {
      final json = batch['m$id'];
      if (json != null) {
        out[id] = json;
      } else if (batch.errors.containsKey('m$id')) {
        failed = true;
      }
    }
    return out;
  }

  String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

  /// The franchise id of a title json (`__typename` and `id`).
  int? _uidOf(Object? json) => json is Map ? kitsuRelationUid(KitsuRelationKind.of(json['__typename']), json['id']) : null;

  KitsuRelationEntry? _entryOf(Object? json) {
    if (json is! Map) return null;
    final kind = KitsuRelationKind.of(json['__typename']);
    final mediaId = _text('${json['id'] ?? ''}');
    final id = kitsuRelationUid(kind, mediaId);
    if (id == null || mediaId == null) return null;
    final titles = json['titles'];
    String? t(String k) => titles is Map ? _text(titles[k]) : null;
    final canonical = t('canonical');
    final title = switch (titleLang) {
          'en' => t('translated') ?? canonical,
          'ja' => t('original') ?? canonical,
          _ => canonical ?? t('romanized'),
        } ??
        t('romanized') ??
        t('translated') ??
        t('original');
    if (title == null) return null;
    final poster = json['posterImage'];
    final original = poster is Map ? poster['original'] : null;
    final seconds = (json['episodeLength'] as num?)?.toInt();
    return KitsuRelationEntry(
      id: id,
      mediaId: mediaId,
      kind: kind,
      title: title,
      format: _text(json['subtype'])?.toUpperCase() ?? (kind == KitsuRelationKind.manga ? 'MANGA' : 'TV'),
      episodes: ((kind == KitsuRelationKind.anime ? json['episodeCount'] : json['chapterCount']) as num?)?.toInt(),
      runtime: seconds == null || seconds <= 0 ? null : (seconds / 60).round(),
      status: _text(json['status'])?.toUpperCase() ?? '',
      date: KitsuRelationDate.parse(_text(json['startDate'])),
      posterUrl: original is Map ? _text(original['url']) : null,
    );
  }

  void _addNode(KitsuRelationEntry e) {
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
    final fromKind = fromId.isEven ? KitsuRelationKind.anime : KitsuRelationKind.manga;
    final list = (json['relationships'] as Map?)?['nodes'];
    if (list is! List) return;
    for (final edge in list) {
      if (edge is! Map) continue;
      final node = edge['destination'];
      if (node is! Map || (!adult && node['sfw'] == false)) continue;
      final id = _uidOf(node);
      if (id == null || id == fromId) continue;
      final toKind = KitsuRelationKind.of(node['__typename']);
      final word = kitsuRelationWord(edge['kind'] as String?, from: fromKind, to: toKind);
      if (word == 'character' || (word == 'other' && !fromRoot)) continue;
      final entry = node.containsKey('titles') ? _entryOf(node) : null;
      if (entry != null) _addNode(entry);
      edges.add(KitsuRelationEdge(fromId, id, word));
      final follows = toKind == walkedKind && _follows(word, fromRoot: fromRoot);
      if (follows) walked.add(id);
      if (follows && entry != null && node['relationships'] is Map) _expand(id, node);
      if (!asked.contains(id) && (!nodes.containsKey(id) || (follows && !expanded.contains(id)))) {
        pending.add(id);
      }
    }
  }

  /// One answered title: its card, and its relations when the walk goes through it.
  void _take(int id, Map<String, dynamic> json) {
    final entry = _entryOf(json);
    if (entry == null || entry.id != id) return;
    _addNode(entry);
    if (walked.contains(id) && entry.kind == walkedKind) _expand(id, json);
  }

  KitsuFranchiseGraph _graph({bool inProgress = false}) => KitsuFranchiseGraph(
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

  /// Walks the franchise of [root] (a [kitsuRelationUid]).
  Future<KitsuFranchiseGraph?> run(int root) async {
    rootId = root;
    walkedKind = root.isEven ? KitsuRelationKind.anime : KitsuRelationKind.manga;
    asked.add(root);
    final Map<String, dynamic>? rootJson;
    try {
      rootJson = (await _fetchWithFallback([root]))[root];
    } on KitsuRateLimited {
      throw const KitsuRelationsRateLimited();
    }
    final rootEntry = _entryOf(rootJson);
    if (rootJson == null || rootEntry == null) {
      if (failed) throw const KitsuGraphqlError(['The title could not be read']);
      return null;
    }
    walked.add(root);
    _addNode(rootEntry);
    _expand(root, rootJson);

    final perRequest = service.batchSize < 1 ? 1 : service.batchSize;
    while (pending.isNotEmpty && !rateLimited) {
      final room = service.maxNodes - asked.length;
      if (room <= 0) {
        bounded = true;
        break;
      }
      pending.removeWhere((id) => nodes.containsKey(id) && (expanded.contains(id) || !walked.contains(id)));
      if (pending.isEmpty) break;
      onRing?.call(_graph(inProgress: true));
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

  /// Kitsu refused the query as too deep or too complex (it answers 200 with errors only).
  static bool _tooComplex(KitsuGraphqlError e) =>
      e.messages.any((m) => RegExp('complex|depth|too (large|big|many)', caseSensitive: false).hasMatch(m));

  /// The deep query (two levels of relations) until Kitsu refuses it once; then one level.
  Future<Map<int, Map<String, dynamic>>> _fetchWithFallback(List<int> ids) async {
    if (service._deep) {
      try {
        return await _fetch(ids, deep: true);
      } on KitsuGraphqlError catch (e) {
        if (!_tooComplex(e)) rethrow;
        if (kDebugMode) debugPrint('KitsuRelationsService: deep query refused ($e), one level from now on');
        service._deep = false; // too complex for Kitsu: the rest of the session asks one level
      }
    }
    return _fetch(ids, deep: false);
  }

  /// [_fetchWithFallback] that never throws: a 429 stops the walk, a request Kitsu refuses
  /// as a whole (a bad title) is asked again in halves, any other failure leaves its titles
  /// out.
  Future<Map<int, Map<String, dynamic>>> _tryFetch(List<int> ids) async {
    try {
      return await _fetchWithFallback(ids);
    } on KitsuRateLimited {
      rateLimited = true;
      return const {};
    } catch (e) {
      final refused = e is KitsuGraphqlError || (e is KitsuHttpError && e.statusCode >= 400 && e.statusCode < 500);
      if (ids.length > 1 && refused) {
        final half = ids.length ~/ 2;
        final first = await _tryFetch(ids.sublist(0, half));
        if (rateLimited) return first;
        return {...first, ...await _tryFetch(ids.sublist(half))};
      }
      if (kDebugMode) debugPrint('KitsuRelationsService: $ids failed: $e');
      failed = true;
      return const {};
    }
  }
}
