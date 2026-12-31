import 'dart:convert';

import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/models/media_detail_snapshot.dart';
import 'package:mywatchlist/domain/use_cases/merge_media_detail.dart';

/// Persistent SWR Data Layer repository for media detail pages, supporting
/// Catalogue-style multi-source composition across [WorkIdentityRepository]
/// links using [MergeMediaDetail].
class MediaDetailRepository {
  MediaDetailRepository({
    QueryCache? cache,
    WorkIdentityRepository? identity,
    this.merger = const MergeMediaDetail(),
  })  : _cache = cache,
        _identity = identity;

  final QueryCache? _cache;
  final WorkIdentityRepository? _identity;
  final MergeMediaDetail merger;

  QueryCache get cache => _cache ?? QueryCache.instance;
  WorkIdentityRepository? get identity =>
      _identity ?? WorkIdentityRepository.instanceOrNull;

  static const Duration defaultStaleAfter = Duration(minutes: 30);
  static const Duration defaultExpireAfter = Duration(days: 14);

  static String cacheKey({
    required AccountType tracker,
    required MediaKind kind,
    required String siteId,
  }) =>
      'detail:${tracker.name}:${kind.name}:$siteId';

  static String _encode(MediaDetailSnapshot snap) => jsonEncode(snap.toJson());
  static MediaDetailSnapshot _decode(String raw) =>
      MediaDetailSnapshot.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );

  /// Watches a single tracker's detail payload through tiered SWR.
  Stream<QuerySnapshot<MediaDetailSnapshot>> watchSingle({
    required AccountType tracker,
    required MediaKind kind,
    required String siteId,
    required Future<MediaDetailSnapshot> Function() fetcher,
    Duration staleAfter = defaultStaleAfter,
    Duration expireAfter = defaultExpireAfter,
    bool forceRefresh = false,
  }) {
    final key = cacheKey(tracker: tracker, kind: kind, siteId: siteId);
    return cache.watch<MediaDetailSnapshot>(
      key: key,
      fetcher: fetcher,
      encode: _encode,
      decode: _decode,
      staleAfter: staleAfter,
      expireAfter: expireAfter,
      tags: <String>{'detail', 'detail:${tracker.name}', key},
      tracker: tracker,
      forceRefresh: forceRefresh,
    );
  }

  /// Watches the Main Tracker's detail payload and composes it with any linked
  /// secondary source snapshots resolved through [WorkIdentityRepository] and
  /// supplied [secondaryFetchers].
  Stream<QuerySnapshot<MediaDetailSnapshot>> watchComposed({
    required AccountType primaryTracker,
    required MediaKind kind,
    required String primarySiteId,
    required Future<MediaDetailSnapshot> Function() primaryFetcher,
    Map<AccountType, Future<MediaDetailSnapshot?> Function(String siteId)>
        secondaryFetchers =
        const <AccountType, Future<MediaDetailSnapshot?> Function(String)>{},
    Duration staleAfter = defaultStaleAfter,
    Duration expireAfter = defaultExpireAfter,
    bool forceRefresh = false,
  }) async* {
    final primaryStream = watchSingle(
      tracker: primaryTracker,
      kind: kind,
      siteId: primarySiteId,
      fetcher: primaryFetcher,
      staleAfter: staleAfter,
      expireAfter: expireAfter,
      forceRefresh: forceRefresh,
    );

    await for (final snap in primaryStream) {
      final enrichments = await _loadEnrichments(
        primaryTracker: primaryTracker,
        kind: kind,
        primarySiteId: primarySiteId,
        secondaryFetchers: secondaryFetchers,
        staleAfter: staleAfter,
        expireAfter: expireAfter,
        forceRefresh: forceRefresh,
      );
      final composed = enrichments.isEmpty
          ? snap.data
          : merger(primary: snap.data, enrichments: enrichments);
      yield QuerySnapshot<MediaDetailSnapshot>(
        data: composed,
        source: snap.source,
        fetchedAt: snap.fetchedAt,
        isStale: snap.isStale,
      );
    }
  }

  Future<List<MediaDetailSnapshot>> _loadEnrichments({
    required AccountType primaryTracker,
    required MediaKind kind,
    required String primarySiteId,
    required Map<AccountType,
            Future<MediaDetailSnapshot?> Function(String siteId)>
        secondaryFetchers,
    required Duration staleAfter,
    required Duration expireAfter,
    required bool forceRefresh,
  }) async {
    final idRepo = identity;
    if (idRepo == null || secondaryFetchers.isEmpty) {
      return const <MediaDetailSnapshot>[];
    }

    final workId = await idRepo.findWorkId(primaryTracker, kind, primarySiteId);
    if (workId == null) return const <MediaDetailSnapshot>[];
    final work = await idRepo.getWork(workId);
    if (work == null) return const <MediaDetailSnapshot>[];

    final results = <MediaDetailSnapshot>[];
    for (final entry in secondaryFetchers.entries) {
      final target = entry.key;
      if (target == primaryTracker) continue;
      final targetId = work.siteIdFor(target);
      if (targetId == null || targetId.isEmpty) continue;
      try {
        final key = cacheKey(tracker: target, kind: kind, siteId: targetId);
        final fetched = await cache.fetch<MediaDetailSnapshot?>(
          key: key,
          fetcher: () => entry.value(targetId),
          encode: (v) => v == null ? '' : _encode(v),
          decode: (raw) => raw.isEmpty ? null : _decode(raw),
          staleAfter: staleAfter,
          expireAfter: expireAfter,
          tags: <String>{'detail', 'detail:${target.name}', key},
          tracker: target,
          forceRefresh: forceRefresh,
          shouldCache: (v) => v != null,
        );
        if (fetched != null) results.add(fetched);
      } catch (_) {
        // Secondary enrichment failures never break the primary detail view.
      }
    }
    return results;
  }

  Future<void> invalidateDetail(
    AccountType tracker,
    MediaKind kind,
    String siteId,
  ) =>
      cache.invalidateKey(
        cacheKey(tracker: tracker, kind: kind, siteId: siteId),
      );
}
