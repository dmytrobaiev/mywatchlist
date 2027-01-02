import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/services/music/animethemes_client.dart';
import 'package:mywatchlist/services/music/music_models.dart';

/// Every read of the music pages. Answers are kept in memory and in the app's SQLite
/// `query_cache` (tag `music`, no tracker: the music is the same for every account), and a
/// request already on its way is shared.
class MusicService {
  MusicService({AnimeThemesClient? client, QueryCache? cache, DateTime Function()? clock})
      : _client = client,
        _cache = cache,
        _clock = clock ?? DateTime.now;

  static MusicService instance = MusicService();

  final AnimeThemesClient? _client;
  final QueryCache? _cache;
  final DateTime Function() _clock;

  AnimeThemesClient get _api => _client ?? AnimeThemesClient.instance;
  QueryCache get _qc => _cache ?? QueryCache.instance;

  final Map<String, ({DateTime at, Object? data})> _memory = {};
  final Map<String, Future<Object?>> _inFlight = {};

  /// The tracks of an anime by its id on a tracker (`MAL`, `ANILIST`, `KITSU`); an empty list
  /// when AnimeThemes does not have it.
  Future<({MusicAnime? anime, List<MusicTrack> tracks})> animeByExternal(String site, int id) async {
    final data = await _cached('anime-ext:$site:$id', const Duration(days: 1), () async {
      final d = await _api.query('animeByExternal', {'site': site, 'id': [id]});
      final list = d['filterAnimeByExternalSite'];
      return list is List && list.isNotEmpty ? list.first : null;
    });
    return (anime: MusicAnime.fromJson(data), tracks: MusicTrack.ofAnime(data));
  }

  /// The anime [slug] of AnimeThemes and its tracks.
  Future<({MusicAnime? anime, List<MusicTrack> tracks})> animeBySlug(String slug) async {
    final data = await _cached('anime:$slug', const Duration(days: 1), () async {
      return (await _api.query('animeBySlug', {'slug': slug}))['anime'];
    });
    return (anime: MusicAnime.fromJson(data), tracks: MusicTrack.ofAnime(data));
  }

  /// The tracks of many anime by their ids on [site], in the order of [ids] (anime AnimeThemes
  /// does not have are left out). Batches of 25 ids, each batch cached a day.
  Future<List<({MusicAnime anime, List<MusicTrack> tracks})>> animeByExternalIds(
      String site, List<int> ids) async {
    final unique = ids.toSet().toList();
    final byId = <int, ({MusicAnime anime, List<MusicTrack> tracks})>{};
    for (var i = 0; i < unique.length; i += 25) {
      final batch = unique.sublist(i, (i + 25).clamp(0, unique.length));
      final key = 'anime-ext-batch:$site:${_hash(batch.map((e) => '$e'))}';
      final data = await _cached(key, const Duration(days: 1), () async {
        final d = await _api.query('animeByExternal', {'site': site, 'id': batch});
        return d['filterAnimeByExternalSite'];
      });
      if (data is! List) continue;
      for (final a in data) {
        final anime = MusicAnime.fromJson(a);
        final id = anime?.idOn(site);
        if (anime == null || id == null) continue;
        byId[id] = (anime: anime, tracks: MusicTrack.ofAnime(a));
      }
    }
    return [for (final id in unique) if (byId[id] case final e?) e];
  }

  /// Songs, anime, artists and franchises matching [query] (kept an hour).
  Future<MusicSearchResult> search(String query, {int first = 15}) async {
    final q = query.trim();
    if (q.length < 2) return const MusicSearchResult();
    final data = await _cached('search:${q.toLowerCase()}:$first', const Duration(hours: 1), () async {
      return (await _api.query('search', {'q': q, 'first': first}))['search'];
    });
    return MusicSearchResult.fromJson(data);
  }

  /// [count] songs at random (never cached), optionally only [types] (`OP`, `ED`), a year range
  /// or a [format] (`TV`, `MOVIE`…).
  Future<List<MusicTrack>> shuffle({
    int count = 20,
    List<String>? types,
    int? yearFrom,
    int? yearTo,
    String? format,
    bool spoilers = false,
  }) async {
    final d = await _api.query('shuffle', {
      'first': count,
      'input': {
        if (types != null && types.isNotEmpty) 'type': types,
        if (yearFrom != null) 'yearGte': yearFrom,
        if (yearTo != null) 'yearLte': yearTo,
        if (format != null) 'format': format,
        'spoiler': spoilers,
      },
    });
    final list = d['themeShuffle'];
    return [
      if (list is List)
        for (final t in list)
          if (MusicTrack.fromTheme(t) case final track?) track,
    ];
  }

  /// Every anime of a season (`FALL` 2022) with its songs. A past season is kept a week, the
  /// current and coming ones a day.
  Future<MusicSeason> season(int year, String season) async {
    final now = _clock();
    final keep = year < now.year - 1 ? const Duration(days: 7) : const Duration(days: 1);
    final data = await _cached('season:$year:$season', keep, () async {
      final nodes = <Object?>[];
      String? after;
      for (var page = 0; page < 6; page++) {
        final d = await _api.query(
            'season', {'year': year, 'season': season, 'first': 100, if (after != null) 'after': after});
        final years = d['animeyears'];
        final y = years is List && years.isNotEmpty ? years.first : null;
        final s = y is Map ? y['season'] : null;
        final seasonObj = s is List ? (s.isNotEmpty ? s.first : null) : s;
        final anime = seasonObj is Map ? seasonObj['anime'] : null;
        if (anime is! Map) break;
        final got = anime['nodes'];
        if (got is List) nodes.addAll(got);
        final info = anime['pageInfo'];
        if (info is! Map || info['hasNextPage'] != true || info['endCursor'] is! String) break;
        after = info['endCursor'] as String;
      }
      return nodes;
    });
    final entries = <({MusicAnime anime, List<MusicTrack> tracks})>[
      if (data is List)
        for (final a in data)
          if (MusicAnime.fromJson(a) case final anime?) (anime: anime, tracks: MusicTrack.ofAnime(a)),
    ];
    entries.removeWhere((e) => e.tracks.isEmpty);
    entries.sort((a, b) => a.anime.title.toLowerCase().compareTo(b.anime.title.toLowerCase()));
    return MusicSeason(year: year, season: season, entries: entries);
  }

  /// An artist and their songs (kept a day); null when AnimeThemes has no such artist.
  Future<MusicArtist?> artist(String slug) async {
    final data = await _cached('artist:$slug', const Duration(days: 1), () async {
      return (await _api.query('artist', {'slug': slug}))['artist'];
    });
    return MusicArtist.fromJson(data);
  }

  /// A franchise and its anime with their songs (kept a day); null when unknown.
  Future<MusicSeries?> series(String slug) async {
    final data = await _cached('series:$slug', const Duration(days: 1), () async {
      return (await _api.query('series', {'slug': slug}))['series'];
    });
    return MusicSeries.fromJson(data);
  }

  /// The most liked songs of AnimeThemes (kept 6 hours).
  Future<List<MusicTrack>> popular({int first = 30}) async {
    final data = await _cached('popular:$first', const Duration(hours: 6), () async {
      final d = await _api.query('popular', {'first': first});
      final e = d['mostPopularEntries'];
      return e is Map ? e['nodes'] : null;
    });
    final seen = <String>{};
    return [
      if (data is List)
        for (final n in data)
          if (n is Map)
            if (MusicTrack.fromTheme(n['theme']) case final track?)
              if (seen.add(track.key)) track,
    ];
  }

  /// Memory, then disk, then [fetch]; a `null` answer is kept too (AnimeThemes has nothing).
  Future<Object?> _cached(String key, Duration keep, Future<Object?> Function() fetch) {
    final now = _clock();
    final mem = _memory[key];
    if (mem != null && now.difference(mem.at) < keep) return Future.value(mem.data);
    return _inFlight[key] ??= () async {
      try {
        final disk = await _qc.readDiskRaw('music:$key').catchError((_) => null);
        if (disk != null && !disk.isStaleAt(now)) {
          final data = _decode(disk.payload);
          _memory[key] = (at: now, data: data);
          return data;
        }
        final data = await fetch();
        _memory[key] = (at: _clock(), data: data);
        unawaited(_qc
            .writeDiskRaw('music:$key', jsonEncode({'v': data}),
                staleAfter: keep, expireAfter: keep * 4, tags: const {'music'})
            .catchError((_) {}));
        return data;
      } finally {
        // A block body: `remove` returns the failed future, which must not become this one's.
        unawaited(Future(() {
          _inFlight.remove(key);
        }));
      }
    }();
  }

  static Object? _decode(String raw) {
    try {
      final m = jsonDecode(raw);
      return m is Map ? m['v'] : null;
    } catch (_) {
      return null;
    }
  }

  /// FNV-1a of [parts]: stable across runs (never `hashCode`).
  static String _hash(Iterable<String> parts) {
    var h = 0x811c9dc5;
    for (final c in parts.join('|').codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16);
  }

  @visibleForTesting
  void clearMemoryForTest() {
    _memory.clear();
    _inFlight.clear();
  }
}
