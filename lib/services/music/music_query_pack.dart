import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/data/cache/query_cache.dart';

/// The GraphQL queries the music pages send to AnimeThemes, by name.
///
/// The app ships [MusicQueryPack.bundled]; once a day it asks MyWatchList's metadata server
/// (`/music/queries`) for a newer pack, so a change of AnimeThemes' schema is fixed on the
/// server without an app release. Queries use GraphQL aliases to keep the answers in the
/// shape the app reads ([schema]): when AnimeThemes renames or moves a field, the server's
/// pack aliases it back.
///
/// `{{NAME}}` in a query is replaced by the pack's fragment `NAME` (the fields of an anime and
/// of a theme are shared by every query).
@immutable
class MusicQueryPack {
  /// The answer shape the app reads. A pack for another shape is ignored.
  static const int schema = 1;

  /// Every query the app sends; a pack missing one is ignored.
  static const List<String> required = [
    'animeByExternal',
    'animeBySlug',
    'search',
    'shuffle',
    'season',
    'artist',
    'series',
    'popular',
  ];

  final int version;
  final Map<String, String> fragments;
  final Map<String, String> queries;

  const MusicQueryPack({required this.version, required this.fragments, required this.queries});

  /// The query [name] with its fragments in place.
  String query(String name) {
    final raw = queries[name];
    if (raw == null) throw ArgumentError.value(name, 'name', 'unknown music query');
    return raw.replaceAllMapped(RegExp(r'\{\{([A-Z_]+)\}\}'), (m) => fragments[m.group(1)] ?? '');
  }

  /// A pack from the server's JSON, or null when it is for another [schema] or incomplete.
  static MusicQueryPack? fromJson(Object? json) {
    if (json is! Map) return null;
    if (json['schema'] != schema) return null;
    final version = json['version'];
    final fragments = json['fragments'];
    final queries = json['queries'];
    if (version is! int || fragments is! Map || queries is! Map) return null;
    final q = <String, String>{
      for (final e in queries.entries)
        if (e.value is String) '${e.key}': e.value as String,
    };
    if (!required.every(q.containsKey)) return null;
    return MusicQueryPack(
      version: version,
      fragments: {
        for (final e in fragments.entries)
          if (e.value is String) '${e.key}': e.value as String,
      },
      queries: q,
    );
  }

  Map<String, Object?> toJson() =>
      {'schema': schema, 'version': version, 'fragments': fragments, 'queries': queries};

  /// The queries of this app version (AnimeThemes' schema of January 2027).
  static const MusicQueryPack bundled = MusicQueryPack(
    version: 1,
    fragments: {
      'ANIME': 'id slug year season format title { romaji english native } '
          'imagesV2 { facet link } resourcesV2 { site externalId }',
      'THEME': 'id slug type sequence '
          'song { title { romaji native } staff { role as relevance '
          'artist { slug name { main native } imagesV2 { facet link } } } } '
          'entries { version episodes spoiler nsfw '
          'videos { nodes { link nc overlap lyrics resolution audio { link } } } }',
    },
    queries: {
      'animeByExternal': r'query($site: ResourceSite!, $id: [Int!]) { '
          r'filterAnimeByExternalSite(site: $site, id: $id) { {{ANIME}} '
          r'series { nodes { slug title { romaji } } } themes { {{THEME}} } } }',
      'animeBySlug': r'query($slug: String!) { anime(slug: $slug) { {{ANIME}} '
          r'series { nodes { slug title { romaji } } } themes { {{THEME}} } } }',
      'search': r'query($q: String!, $first: Int) { search(search: $q, first: $first) { '
          r'anime { data { {{ANIME}} themes { {{THEME}} } } } '
          r'themes { data { {{THEME}} anime { {{ANIME}} } } } '
          r'artists { data { slug name { main native } imagesV2 { facet link } } } '
          r'series { data { slug title { romaji } } } } }',
      'shuffle': r'query($first: Int, $input: ThemeShuffleInput) { '
          r'themeShuffle(first: $first, input: $input) { {{THEME}} anime { {{ANIME}} } } }',
      'season': r'query($year: Int!, $season: AnimeSeason!, $first: Int, $after: String) { '
          r'animeyears(year: [$year]) { year season(season: $season) { season '
          r'anime(pagination: {first: $first, after: $after}) { pageInfo { hasNextPage endCursor } '
          r'nodes { {{ANIME}} themes { {{THEME}} } } } } } }',
      'artist': r'query($slug: String!) { artist(slug: $slug) { slug name { main native } '
          r'information imagesV2 { facet link } '
          r'songStaff { role as song { themes { {{THEME}} anime { {{ANIME}} } } } } } }',
      'series': r'query($slug: String!) { series(slug: $slug) { slug title { romaji } '
          r'anime { nodes { {{ANIME}} themes { {{THEME}} } } } } }',
      'popular': r'query($first: Int) { mostPopularEntries(pagination: {first: $first}) { '
          r'nodes { favoritesCount theme { {{THEME}} anime { {{ANIME}} } } } } }',
    },
  );
}

/// Loads the query pack: memory, then the copy saved on the device (a day), then the metadata
/// server, else [MusicQueryPack.bundled]. Never throws.
class MusicQueryPackLoader {
  MusicQueryPackLoader({http.Client Function()? client, QueryCache? cache})
      : _client = client,
        _cache = cache;

  static MusicQueryPackLoader instance = MusicQueryPackLoader();

  static final Uri endpoint = Uri.https('meta.mywatchlist.goddivor.dev', '/music/queries');
  static const String cacheKey = 'music:query-pack';
  static const Duration keepFor = Duration(days: 1);

  final http.Client Function()? _client;
  final QueryCache? _cache;

  MusicQueryPack? _pack;
  DateTime? _loadedAt;
  Future<MusicQueryPack>? _inFlight;

  /// The pack in memory (the bundled one until [load] ends).
  MusicQueryPack get current => _pack ?? MusicQueryPack.bundled;

  Future<MusicQueryPack> load() {
    final loaded = _loadedAt;
    if (_pack != null && loaded != null && DateTime.now().difference(loaded) < keepFor) {
      return Future.value(_pack!);
    }
    return _inFlight ??= _load().whenComplete(() => _inFlight = null);
  }

  Future<MusicQueryPack> _load() async {
    final qc = _cache ?? QueryCache.instance;
    final disk = await qc.readDiskRaw(cacheKey).catchError((_) => null);
    if (disk != null && !disk.isStaleAt(DateTime.now())) {
      final saved = _decode(disk.payload);
      if (saved != null) return _keep(saved);
    }
    final fetched = await _fetch();
    if (fetched != null) {
      unawaited(qc
          .writeDiskRaw(cacheKey, jsonEncode(fetched.toJson()),
              staleAfter: keepFor, expireAfter: const Duration(days: 60), tags: const {'music'})
          .catchError((_) {}));
      return _keep(fetched);
    }
    // The server is out of reach: the saved pack even if old, else the app's own.
    final old = disk == null ? null : _decode(disk.payload);
    return _keep(old ?? MusicQueryPack.bundled);
  }

  MusicQueryPack _keep(MusicQueryPack pack) {
    // A server pack older than the app's is ignored (the app was updated since).
    final use = pack.version >= MusicQueryPack.bundled.version ? pack : MusicQueryPack.bundled;
    _pack = use;
    _loadedAt = DateTime.now();
    return use;
  }

  static MusicQueryPack? _decode(String raw) {
    try {
      return MusicQueryPack.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<MusicQueryPack?> _fetch() async {
    final custom = _client?.call();
    final c = custom ?? http.Client();
    try {
      final res = await c.get(endpoint).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      return MusicQueryPack.fromJson(jsonDecode(utf8.decode(res.bodyBytes)));
    } catch (e) {
      if (kDebugMode) debugPrint('MusicQueryPack: $e');
      return null;
    } finally {
      c.close();
    }
  }

  @visibleForTesting
  void resetForTest() {
    _pack = null;
    _loadedAt = null;
    _inFlight = null;
  }
}
