import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mwl_commons/mwl_commons.dart' show LiveChartEpisode;
import 'package:mywatchlist/data/services/api/Anilist/anilist_graphql.dart';

/// Next airing episode resolved from AniList GraphQL by MAL ID.
@immutable
class AnilistNextEpisode {
  final int malId;
  final int? anilistId;
  final int episode;
  final DateTime airingAt;
  final String? title;

  const AnilistNextEpisode({
    required this.malId,
    this.anilistId,
    required this.episode,
    required this.airingAt,
    this.title,
  });

  LiveChartEpisode toLiveChartEpisode() => LiveChartEpisode(
        timestamp: airingAt.toUtc().millisecondsSinceEpoch ~/ 1000,
        episode: episode,
        title: title,
        malId: malId,
        relatedLinks: {
          'mal': 'https://myanimelist.net/anime/$malId',
          if (anilistId != null && anilistId! > 0)
            'anilist': 'https://anilist.co/anime/$anilistId',
        },
      );
}

class _CacheEntry {
  final AnilistNextEpisode? value;
  final DateTime expiresAt;

  const _CacheEntry(this.value, this.expiresAt);
}

/// Batched AniList GraphQL resolver for next airing episodes keyed by MAL ID.
///
/// Groups lookups into chunks of at most [chunkSize] (50) IDs per GraphQL
/// request using `Page(perPage: 50) { media(idMal_in: $ids, type: ANIME) }`,
/// caches results for [ttl], and coalesces concurrent single-ID requests within
/// the same microtask window.
class AnilistAiringBatch {
  AnilistAiringBatch({
    AnilistGraphql? graphql,
    DateTime Function()? clock,
    this.ttl = const Duration(minutes: 15),
    this.chunkSize = 50,
  })  : _graphql = graphql,
        _clock = clock ?? DateTime.now;

  static AnilistAiringBatch instance = AnilistAiringBatch();

  final AnilistGraphql? _graphql;
  final DateTime Function() _clock;
  final Duration ttl;
  final int chunkSize;

  final Map<int, _CacheEntry> _cache = {};
  final Map<int, Completer<AnilistNextEpisode?>> _pending = {};
  bool _flushScheduled = false;

  AnilistGraphql get _client => _graphql ?? AnilistGraphql.instance;

  static const String _batchQuery = r'''
query ($ids: [Int]) {
  Page(perPage: 50) {
    media(idMal_in: $ids, type: ANIME) {
      id
      idMal
      title { romaji english }
      nextAiringEpisode {
        episode
        airingAt
      }
    }
  }
}
''';

  static const String _weeklyQuery = r'''
query ($page: Int, $start: Int, $end: Int) {
  Page(page: $page, perPage: 50) {
    pageInfo { hasNextPage }
    airingSchedules(airingAt_greater: $start, airingAt_lesser: $end, sort: TIME) {
      airingAt
      episode
      media {
        id
        idMal
        title { romaji english }
      }
    }
  }
}
''';

  /// Returns a fresh cached entry for [malId], or null when absent/expired.
  AnilistNextEpisode? cached(int malId, {DateTime? now}) {
    final entry = _cache[malId];
    if (entry == null) return null;
    if ((now ?? _clock()).isAfter(entry.expiresAt)) {
      _cache.remove(malId);
      return null;
    }
    return entry.value;
  }

  /// Resolves the next airing episode for a single [malId].
  ///
  /// Concurrent calls in the same event turn are automatically coalesced into
  /// a single batched GraphQL query.
  Future<AnilistNextEpisode?> forMalId(int malId, {bool force = false}) async {
    if (malId <= 0) return null;
    if (!force) {
      final hit = _cache[malId];
      if (hit != null && _clock().isBefore(hit.expiresAt)) {
        return hit.value;
      }
    }
    final existing = _pending[malId];
    if (existing != null) return existing.future;

    final completer = Completer<AnilistNextEpisode?>();
    _pending[malId] = completer;
    if (!_flushScheduled) {
      _flushScheduled = true;
      scheduleMicrotask(_flushPending);
    }
    return completer.future;
  }

  Future<void> _flushPending() async {
    _flushScheduled = false;
    if (_pending.isEmpty) return;
    final batch = Map<int, Completer<AnilistNextEpisode?>>.of(_pending);
    _pending.clear();
    try {
      final resolved = await forMalIds(batch.keys, force: true);
      for (final entry in batch.entries) {
        if (!entry.value.isCompleted) {
          entry.value.complete(resolved[entry.key]);
        }
      }
    } catch (e) {
      for (final completer in batch.values) {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      }
    }
  }

  /// Resolves next airing episodes for all [malIds] in chunks of [chunkSize].
  Future<Map<int, AnilistNextEpisode>> forMalIds(
    Iterable<int> malIds, {
    bool force = false,
  }) async {
    final now = _clock();
    final result = <int, AnilistNextEpisode>{};
    final missing = <int>[];
    final seen = <int>{};

    for (final id in malIds) {
      if (id <= 0 || !seen.add(id)) continue;
      if (!force) {
        final hit = _cache[id];
        if (hit != null && now.isBefore(hit.expiresAt)) {
          if (hit.value != null) result[id] = hit.value!;
          continue;
        }
      }
      missing.add(id);
    }

    if (missing.isEmpty) return result;

    final expiresAt = now.add(ttl);
    for (var i = 0; i < missing.length; i += chunkSize) {
      final chunk = missing.sublist(
        i,
        i + chunkSize > missing.length ? missing.length : i + chunkSize,
      );
      final foundInChunk = await _fetchChunk(chunk);
      for (final id in chunk) {
        final ep = foundInChunk[id];
        _cache[id] = _CacheEntry(ep, expiresAt);
        if (ep != null) result[id] = ep;
      }
    }
    return result;
  }

  Future<Map<int, AnilistNextEpisode>> _fetchChunk(List<int> ids) async {
    final data = await _client.query(
      _batchQuery,
      variables: {'ids': ids},
      auth: false,
    );
    final page = data['Page'] as Map<String, dynamic>?;
    final mediaList = page?['media'] as List<dynamic>? ?? const [];
    final out = <int, AnilistNextEpisode>{};
    for (final raw in mediaList) {
      if (raw is! Map) continue;
      final malId = (raw['idMal'] as num?)?.toInt();
      if (malId == null || malId <= 0) continue;
      final next = raw['nextAiringEpisode'];
      if (next is! Map) continue;
      final epNum = (next['episode'] as num?)?.toInt();
      final airingSec = (next['airingAt'] as num?)?.toInt();
      if (epNum == null || epNum <= 0 || airingSec == null || airingSec <= 0) {
        continue;
      }
      final titleMap = raw['title'] as Map?;
      final title = (titleMap?['romaji'] as String?) ??
          (titleMap?['english'] as String?);
      out[malId] = AnilistNextEpisode(
        malId: malId,
        anilistId: (raw['id'] as num?)?.toInt(),
        episode: epNum,
        airingAt: DateTime.fromMillisecondsSinceEpoch(airingSec * 1000, isUtc: true),
        title: title,
      );
    }
    return out;
  }

  /// Fetches the weekly airing schedule from AniList GraphQL (`[now - 1d, now + 7d]`)
  /// in [LiveChartEpisode] shape as a client-side fallback.
  Future<List<LiveChartEpisode>> fetchWeeklyAiringSchedule({
    DateTime? now,
    int maxPages = 6,
  }) async {
    final ref = (now ?? _clock()).toUtc();
    final startSec =
        ref.subtract(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
    final endSec =
        ref.add(const Duration(days: 7)).millisecondsSinceEpoch ~/ 1000;
    final out = <LiveChartEpisode>[];

    for (var page = 1; page <= maxPages; page++) {
      final data = await _client.query(
        _weeklyQuery,
        variables: {'page': page, 'start': startSec, 'end': endSec},
        auth: false,
      );
      final pageObj = data['Page'] as Map<String, dynamic>?;
      final list = pageObj?['airingSchedules'] as List<dynamic>? ?? const [];
      if (list.isEmpty) break;
      for (final raw in list) {
        if (raw is! Map) continue;
        final media = raw['media'] as Map?;
        if (media == null) continue;
        final malId = (media['idMal'] as num?)?.toInt();
        final aniId = (media['id'] as num?)?.toInt();
        final ts = (raw['airingAt'] as num?)?.toInt() ?? 0;
        final ep = (raw['episode'] as num?)?.toInt() ?? 0;
        if (ts <= 0 || ep <= 0) continue;
        final titleMap = media['title'] as Map?;
        final title = (titleMap?['romaji'] as String?) ??
            (titleMap?['english'] as String?);
        out.add(LiveChartEpisode(
          timestamp: ts,
          episode: ep,
          title: title,
          malId: malId,
          relatedLinks: {
            if (malId != null && malId > 0)
              'mal': 'https://myanimelist.net/anime/$malId',
            if (aniId != null && aniId > 0)
              'anilist': 'https://anilist.co/anime/$aniId',
          },
        ));
      }
      final hasNext = (pageObj?['pageInfo'] as Map?)?['hasNextPage'] == true;
      if (!hasNext) break;
    }
    return out;
  }

  @visibleForTesting
  void reset() {
    _cache.clear();
    _pending.clear();
    _flushScheduled = false;
  }
}
