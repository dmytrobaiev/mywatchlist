import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_json.dart'
    show formatJikanDisplayDate, jikanBestImage, jikanInt, jikanMap, jikanStr;
import 'package:mywatchlist/data/services/api/MAL/scrapper/anime_detailed_html.dart';
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_api.dart';
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_response.dart';

/// Extracts the numeric stack id from a MAL stack URL or path (`/stacks/123`).
int? extractStackIdFromUrl(String? url) {
  if (url == null || url.isEmpty) return null;
  final m = RegExp(r'/stacks/(\d+)').firstMatch(url);
  return m != null ? int.tryParse(m.group(1)!) : null;
}

/// Converts Tenrai's `/stacks`, `/anime/{id}/stacks`, or `/manga/{id}/stacks`
/// list response into [InterestStack] models, pre-populating covers already
/// cached in [TenraiStackCoverHydrator] for instant renders on revisits.
List<InterestStack> interestStacksFromTenrai(
  TenraiResponse response, {
  TenraiStackCoverHydrator? hydrator,
}) {
  final store = hydrator ?? TenraiStackCoverHydrator.instance;
  return [
    for (final m in response.items)
      () {
        final id = jikanInt(m['mal_id']);
        final url = jikanStr(m['url']) ?? (id != null ? '/stacks/$id' : null);
        final cachedCovers = id != null ? store.peekCovers(id) : null;
        final createdAt = jikanStr(m['created_at']);
        return InterestStack(
          url: url,
          title: jikanStr(m['title']),
          imageUrls: cachedCovers ?? const <String>[],
          username: jikanStr(m['author_username']),
          entries: jikanInt(m['entry_count']),
          reStacks: jikanInt(m['restack_count']),
          description: jikanStr(m['description']),
          updatedAt: createdAt != null ? formatJikanDisplayDate(createdAt) : null,
        );
      }(),
  ];
}

/// Extracts up to [limit] distinct entry cover URLs from a Tenrai
/// `GET /v1/stacks/{id}` `data` object.
List<String> extractStackCoversFromTenraiDetail(
  Map<String, dynamic> detail, {
  int limit = 3,
}) {
  final rawEntries = detail['entries'];
  if (rawEntries is! List) return const <String>[];
  final seen = <String>{};
  final covers = <String>[];
  for (final item in rawEntries) {
    final map = jikanMap(item);
    if (map == null) continue;
    var img = jikanBestImage(map, preferLarge: true)?.trim();
    if (img == null || img.isEmpty) {
      final images = jikanMap(map['images']);
      final webp = jikanMap(images?['webp']);
      img = (jikanStr(webp?['large_image_url']) ??
              jikanStr(webp?['image_url']) ??
              jikanStr(webp?['small_image_url']))
          ?.trim();
    }
    if (img == null || img.isEmpty) continue;
    if (seen.add(img)) {
      covers.add(img);
      if (covers.length >= limit) break;
    }
  }
  return covers;
}

/// Lazily hydrates real entry cover posters for Tenrai Interest Stack cards via
/// `GET /v1/stacks/{id}` as cards mount / scroll into view, keeping a session
/// cache of both cover URLs and the raw Tenrai detail payload (so opening a
/// hydrated stack in `InterestStackDetailScreen` is instant).
class TenraiStackCoverHydrator {
  TenraiStackCoverHydrator({
    Future<Map<String, dynamic>?> Function(int stackId)? loader,
    this.maxConcurrent = 3,
  }) : _loader = loader;

  static TenraiStackCoverHydrator instance = TenraiStackCoverHydrator();

  final Future<Map<String, dynamic>?> Function(int stackId)? _loader;
  final int maxConcurrent;

  final Map<int, List<String>> _covers = {};
  final Map<int, Map<String, dynamic>> _rawDetails = {};
  final Map<int, Future<List<String>>> _inFlight = {};
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  int _active = 0;

  /// Returns already-hydrated cover URLs for [stackId], or null if not fetched.
  List<String>? peekCovers(int stackId) => _covers[stackId];

  /// Returns the cached raw Tenrai `/stacks/{id}` `data` object, if hydrated.
  Map<String, dynamic>? peekDetail(int stackId) => _rawDetails[stackId];

  /// Hydrates cover URLs (up to 3) for [stackId], deduplicating concurrent
  /// callers and bounding concurrency to stay friendly to Tenrai's 4 req/s cap.
  Future<List<String>> hydrate(int stackId) {
    final cached = _covers[stackId];
    if (cached != null) return Future.value(cached);
    final pending = _inFlight[stackId];
    if (pending != null) return pending;

    final future = _runHydrate(stackId);
    _inFlight[stackId] = future;
    future.whenComplete(() {
      if (identical(_inFlight[stackId], future)) {
        _inFlight.remove(stackId);
      }
    });
    return future;
  }

  Future<List<String>> _runHydrate(int stackId) async {
    await _acquireSlot();
    try {
      final cached = _covers[stackId];
      if (cached != null) return cached;
      final detail = await _fetchDetail(stackId);
      if (detail == null || detail.isEmpty) {
        return const <String>[];
      }
      _rawDetails[stackId] = detail;
      final covers = extractStackCoversFromTenraiDetail(detail, limit: 3);
      _covers[stackId] = covers;
      return covers;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('TenraiStackCoverHydrator($stackId) failed: $e');
      }
      return const <String>[];
    } finally {
      _releaseSlot();
    }
  }

  Future<Map<String, dynamic>?> _fetchDetail(int stackId) async {
    final custom = _loader;
    if (custom != null) return custom(stackId);
    final res = await TenraiApi().getStackById(stackId);
    return res.entry;
  }

  Future<void> _acquireSlot() {
    if (_active < maxConcurrent) {
      _active++;
      return Future.value();
    }
    final c = Completer<void>();
    _waiters.addLast(c);
    return c.future;
  }

  void _releaseSlot() {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete();
    } else if (_active > 0) {
      _active--;
    }
  }

  /// Clears all cached covers and raw stack details (tests).
  @visibleForTesting
  void clear() {
    _covers.clear();
    _rawDetails.clear();
    _inFlight.clear();
  }
}
