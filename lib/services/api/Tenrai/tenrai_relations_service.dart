import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart'
    show jikanBestImage, jikanInt, jikanMap, jikanStr;
import 'package:mywatchlist/services/api/Tenrai/tenrai_api.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_response.dart';

/// One direct relation entry returned by Tenrai's
/// `GET /v1/{anime|manga}/{id}/relations` endpoint.
@immutable
class TenraiRelatedItem {
  final int malId;

  /// `'anime'` or `'manga'`.
  final String category;
  final String title;
  final String relation;
  final String? mediaType;
  final String? imageUrl;
  final String? largeImageUrl;

  const TenraiRelatedItem({
    required this.malId,
    required this.category,
    required this.title,
    required this.relation,
    this.mediaType,
    this.imageUrl,
    this.largeImageUrl,
  });
}

/// Loader signature for Tenrai-backed direct relations; injectable for tests.
typedef TenraiRelationsLoader = Future<List<TenraiRelatedItem>?> Function({
  required int malId,
  required String category,
  bool forceRefresh,
});

/// Parses Tenrai's `/{anime|manga}/{id}/relations` response into a deduplicated,
/// ordered list of [TenraiRelatedItem]s.
List<TenraiRelatedItem> parseTenraiRelations(TenraiResponse response) {
  final out = <TenraiRelatedItem>[];
  final seen = <(String, int)>{};

  for (final group in response.items) {
    final relation = jikanStr(group['relation']) ?? '';
    final rawEntries = group['entry'];
    if (rawEntries is! List) continue;

    for (final raw in rawEntries) {
      final map = jikanMap(raw);
      if (map == null) continue;
      final malId = jikanInt(map['mal_id'] ?? map['malId']);
      if (malId == null || malId <= 0) continue;
      final name = jikanStr(map['name'] ?? map['title']);
      if (name == null || name.isEmpty) continue;

      final rawType = (jikanStr(map['type']) ?? 'anime').toLowerCase();
      final category = rawType == 'manga' ? 'manga' : 'anime';
      if (!seen.add((category, malId))) continue;

      final mediaType = jikanStr(map['media_type'] ?? map['mediaType']);
      final normalImg = _extractImage(map, preferLarge: false);
      final largeImg = _extractImage(map, preferLarge: true) ?? normalImg;

      out.add(TenraiRelatedItem(
        malId: malId,
        category: category,
        title: name,
        relation: relation,
        mediaType: mediaType,
        imageUrl: normalImg ?? largeImg,
        largeImageUrl: largeImg,
      ));
    }
  }

  return List<TenraiRelatedItem>.unmodifiable(out);
}

String? _extractImage(
  Map<String, dynamic> map, {
  required bool preferLarge,
}) {
  final direct = jikanBestImage(map, preferLarge: preferLarge)?.trim();
  if (direct != null && direct.isNotEmpty) return direct;
  final images = jikanMap(map['images']);
  final webp = jikanMap(images?['webp']);
  if (webp == null) return null;
  final candidates = preferLarge
      ? [
          jikanStr(webp['large_image_url']),
          jikanStr(webp['image_url']),
          jikanStr(webp['small_image_url']),
        ]
      : [
          jikanStr(webp['image_url']),
          jikanStr(webp['large_image_url']),
          jikanStr(webp['small_image_url']),
        ];
  for (final c in candidates) {
    final trimmed = c?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
  }
  return null;
}

/// Session-cached fetcher for direct anime/manga relations from `api.tenrai.org`
/// (`GET /v1/{anime|manga}/{id}/relations`).
class TenraiRelationsService {
  TenraiRelationsService({
    Future<TenraiResponse> Function(int id, {required String category})?
        fetcher,
  }) : _fetcher = fetcher;

  static TenraiRelationsService instance = TenraiRelationsService();

  final Future<TenraiResponse> Function(int id, {required String category})?
      _fetcher;

  final Map<String, List<TenraiRelatedItem>> _cache = {};
  final Map<String, Future<List<TenraiRelatedItem>?>> _inFlight = {};
  int _generation = 0;

  static String _normCat(String category) =>
      category.toLowerCase() == 'manga' ? 'manga' : 'anime';

  /// Returns already-loaded Tenrai relations synchronously, or `null`.
  List<TenraiRelatedItem>? peek({
    required int malId,
    required String category,
  }) {
    return _cache['${_normCat(category)}:$malId'];
  }

  /// Loads direct related entries for MAL [malId] and [category] from
  /// `api.tenrai.org`. Returns `null` when the request fails.
  Future<List<TenraiRelatedItem>?> load({
    required int malId,
    required String category,
    bool forceRefresh = false,
  }) {
    final normCat = _normCat(category);
    final key = '$normCat:$malId';
    if (!forceRefresh) {
      final hit = _cache[key];
      if (hit != null) return Future.value(hit);
      final pending = _inFlight[key];
      if (pending != null) return pending;
    }

    final gen = _generation;
    final future = _fetch(malId: malId, category: normCat, key: key, gen: gen);
    _inFlight[key] = future;
    future.whenComplete(() {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    });
    return future;
  }

  Future<List<TenraiRelatedItem>?> _fetch({
    required int malId,
    required String category,
    required String key,
    required int gen,
  }) async {
    try {
      final response = _fetcher != null
          ? await _fetcher(malId, category: category)
          : (category == 'manga'
              ? await TenraiApi().getMangaRelations(malId)
              : await TenraiApi().getAnimeRelations(malId));
      final items = parseTenraiRelations(response);
      if (_generation == gen) {
        _cache[key] = items;
      }
      return items;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('TenraiRelationsService($category:$malId) failed: $e');
      }
      return null;
    }
  }

  void clearCache() {
    _generation++;
    _cache.clear();
    _inFlight.clear();
  }
}
