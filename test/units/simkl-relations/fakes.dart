import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mywatchlist/services/api/SimKl/simkl_client.dart' show SimklRateLimited;
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_relations_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_title_language.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';

Object? relationsFixture(String name) =>
    jsonDecode(File('test/units/simkl-relations/fixtures/$name').readAsStringSync());

/// The Simkl records of the fixtures, by kind and id (real answers of `GET /{kind}/{id}`,
/// trimmed to the fields the walk reads).
Map<String, Object?> simklRecords() {
  final aot = relationsFixture('aot_anime.json')! as Map<String, Object?>;
  return {
    for (final e in aot.entries) 'anime:${e.key}': e.value,
    'movie:55302': relationsFixture('iron_man_movie.json'),
    'tv:11121': relationsFixture('breaking_bad_tv.json'),
  };
}

SimklTitle? parseRecord(Object? raw, SimklKind kind) =>
    SimklTitle.fromJson(raw, kind: kind, language: SimklTitleLanguage.english);

/// Fake Simkl for the walk: answers the fixtures, counts every request and the most running at
/// once, can answer 429 for some ids.
class FakeRelationsSimkl {
  final Map<String, Object?> records = simklRecords();
  final Set<int> rateLimitedIds;
  final List<String> calls = [];
  int running = 0;
  int maxRunning = 0;

  /// Drops the posters (widget tests never load a picture).
  final bool pictures;

  FakeRelationsSimkl({this.rateLimitedIds = const {}, this.pictures = true});

  static Object? _noPosters(Object? json) {
    if (json is Map) {
      return {
        for (final e in json.entries)
          if (e.key != 'poster') e.key: _noPosters(e.value),
      };
    }
    if (json is List) return [for (final e in json) _noPosters(e)];
    return json;
  }

  Future<SimklTitle?> fetch(int id, SimklKind kind) async {
    calls.add('${kind.name}:$id');
    running++;
    if (running > maxRunning) maxRunning = running;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 1));
      if (rateLimitedIds.contains(id)) throw const SimklRateLimited(Duration(seconds: 30));
      final raw = records['${kind.name}:$id'];
      return raw == null ? null : parseRecord(pictures ? raw : _noPosters(raw), kind);
    } finally {
      running--;
    }
  }
}

/// In-memory disk of the franchises.
class MemoryRelationsStore implements SimklRelationsStore {
  final Map<String, Map<String, dynamic>> rows = {};
  int writes = 0;

  @override
  Future<Map<String, dynamic>?> read(String key, Duration maxAge) async {
    final row = rows[key];
    // Through JSON, like the real store.
    return row == null ? null : jsonDecode(jsonEncode(row)) as Map<String, dynamic>;
  }

  @override
  Future<void> write(String key, Map<String, dynamic> json, Duration maxAge) async {
    writes++;
    rows[key] = json;
  }
}

/// The TMDB bundle of Iron Man (its collection), counting the asks.
class FakeTmdb {
  int asks = 0;

  Future<SimklTmdbTitle?> title(SimklTmdbTarget target) async {
    asks++;
    if (target.isTv || target.id != 1726) return null;
    return SimklTmdbTitle.fromJson(
      (relationsFixture('tmdb_movie_1726.json')! as Map).cast<String, Object?>(),
      isTv: false,
    );
  }
}

SimklRelationsService relationsService(
  FakeRelationsSimkl simkl, {
  MemoryRelationsStore? store,
  FakeTmdb? tmdb,
  int maxNodes = 80,
}) =>
    SimklRelationsService(
      fetch: simkl.fetch,
      peek: (_, __) => null,
      tmdbTitle: (tmdb ?? FakeTmdb()).title,
      store: store ?? MemoryRelationsStore(),
      maxNodes: maxNodes,
      language: () => 'en',
    );
