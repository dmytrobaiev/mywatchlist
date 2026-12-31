import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';

/// Serializable cached row representing one user library item across trackers.
@immutable
class CachedLibraryItem {
  const CachedLibraryItem({
    required this.siteId,
    required this.title,
    required this.kind,
    this.status,
    this.score = 0,
    this.progress = 0,
    this.volumes = 0,
    this.isRewatching = false,
    this.posterUrl,
    this.totalUnits,
    this.updatedAt,
  });

  final String siteId;
  final String title;
  final MediaKind kind;
  final String? status;
  final double score;
  final int progress;
  final int volumes;
  final bool isRewatching;
  final String? posterUrl;
  final int? totalUnits;
  final DateTime? updatedAt;

  CachedLibraryItem copyWith({
    String? status,
    double? score,
    int? progress,
    int? volumes,
    bool? isRewatching,
    DateTime? updatedAt,
  }) =>
      CachedLibraryItem(
        siteId: siteId,
        title: title,
        kind: kind,
        status: status ?? this.status,
        score: score ?? this.score,
        progress: progress ?? this.progress,
        volumes: volumes ?? this.volumes,
        isRewatching: isRewatching ?? this.isRewatching,
        posterUrl: posterUrl,
        totalUnits: totalUnits,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'siteId': siteId,
        'title': title,
        'kind': kind.name,
        'status': status,
        'score': score,
        'progress': progress,
        'volumes': volumes,
        'isRewatching': isRewatching,
        'posterUrl': posterUrl,
        'totalUnits': totalUnits,
        'updatedAt': updatedAt?.toUtc().toIso8601String(),
      };

  factory CachedLibraryItem.fromJson(Map<String, dynamic> json) =>
      CachedLibraryItem(
        siteId: '${json['siteId'] ?? ''}',
        title: '${json['title'] ?? ''}',
        kind: MediaKind.fromCategory('${json['kind'] ?? 'anime'}'),
        status: json['status'] as String?,
        score: (json['score'] as num?)?.toDouble() ?? 0,
        progress: (json['progress'] as num?)?.toInt() ?? 0,
        volumes: (json['volumes'] as num?)?.toInt() ?? 0,
        isRewatching: json['isRewatching'] == true,
        posterUrl: json['posterUrl'] as String?,
        totalUnits: (json['totalUnits'] as num?)?.toInt(),
        updatedAt: json['updatedAt'] is String
            ? DateTime.tryParse(json['updatedAt'] as String)
            : null,
      );
}

/// Persistent SWR Data Layer repository for user lists that merges uncommitted
/// [PendingWrite] rows from [EntryWriteQueueRepository] onto cached snapshots so
/// offline or in-flight edits remain visible across cold starts.
class UserListRepository {
  UserListRepository({
    QueryCache? cache,
    EntryWriteQueueRepository? writeQueue,
  })  : _cache = cache,
        _writeQueue = writeQueue;

  final QueryCache? _cache;
  final EntryWriteQueueRepository? _writeQueue;

  QueryCache get cache => _cache ?? QueryCache.instance;
  EntryWriteQueueRepository? get writeQueue =>
      _writeQueue ?? EntryWriteQueueRepository.instanceOrNull;

  static const Duration defaultStaleAfter = Duration(minutes: 5);
  static const Duration defaultExpireAfter = Duration(days: 7);

  static String cacheKey({
    required AccountType tracker,
    required MediaKind kind,
    String statusBucket = 'all',
    String? userScope,
  }) =>
      userScope == null || userScope.isEmpty
          ? 'userlist:${tracker.name}:${kind.name}:$statusBucket'
          : 'userlist:${tracker.name}:$userScope:${kind.name}:$statusBucket';

  static String encodeList(List<CachedLibraryItem> items) =>
      jsonEncode(<Map<String, Object?>>[for (final i in items) i.toJson()]);

  static List<CachedLibraryItem> decodeList(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const <CachedLibraryItem>[];
    return <CachedLibraryItem>[
      for (final item in decoded)
        if (item is Map)
          CachedLibraryItem.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  /// Applies uncommitted [pendingWrites] for `(tracker, kind)` on top of [rows],
  /// removing deleted entries and overlaying queued progress/score/status diffs.
  static List<CachedLibraryItem> applyPendingOverlays({
    required List<CachedLibraryItem> rows,
    required List<PendingWrite> pendingWrites,
    required AccountType tracker,
    required MediaKind kind,
  }) {
    final relevant = <String, PendingWrite>{};
    for (final w in pendingWrites) {
      if (w.provider != tracker || w.kind != kind) continue;
      final id = w.externalId;
      if (id == null || id.isEmpty) continue;
      relevant[id] = w;
    }
    if (relevant.isEmpty) return rows;

    final out = <CachedLibraryItem>[];
    for (final row in rows) {
      final pending = relevant[row.siteId];
      if (pending == null) {
        out.add(row);
        continue;
      }
      if (pending.isDelete) continue;
      final patch = pending.patch;
      out.add(row.copyWith(
        status: patch.status ?? row.status,
        score: patch.score ?? row.score,
        progress: patch.progress ?? row.progress,
        volumes: patch.volumes ?? row.volumes,
        isRewatching: patch.isRewatching ?? row.isRewatching,
        updatedAt: pending.updatedAt,
      ));
    }
    return out;
  }

  /// Watches a user's list with tiered SWR (`RAM -> SQLite -> network`) and
  /// automatically overlays live outbox mutations on every emitted snapshot.
  Stream<QuerySnapshot<List<CachedLibraryItem>>> watchList({
    required AccountType tracker,
    required MediaKind kind,
    required Future<List<CachedLibraryItem>> Function() fetcher,
    String statusBucket = 'all',
    String? userScope,
    Duration staleAfter = defaultStaleAfter,
    Duration expireAfter = defaultExpireAfter,
    bool forceRefresh = false,
  }) async* {
    final key = cacheKey(
      tracker: tracker,
      kind: kind,
      statusBucket: statusBucket,
      userScope: userScope,
    );
    final stream = cache.watch<List<CachedLibraryItem>>(
      key: key,
      fetcher: fetcher,
      encode: encodeList,
      decode: decodeList,
      staleAfter: staleAfter,
      expireAfter: expireAfter,
      tags: <String>{
        'userlist',
        'userlist:${tracker.name}',
        'userlist:${tracker.name}:${kind.name}',
      },
      tracker: tracker,
      forceRefresh: forceRefresh,
    );

    await for (final snap in stream) {
      final queue = writeQueue;
      if (queue == null) {
        yield snap;
        continue;
      }
      final pending = await queue.listAll();
      final overlaid = applyPendingOverlays(
        rows: snap.data,
        pendingWrites: pending,
        tracker: tracker,
        kind: kind,
      );
      yield QuerySnapshot<List<CachedLibraryItem>>(
        data: overlaid,
        source: snap.source,
        fetchedAt: snap.fetchedAt,
        isStale: snap.isStale,
      );
    }
  }

  Future<void> invalidateTracker(AccountType tracker) =>
      cache.invalidateByTag('userlist:${tracker.name}');

  Future<void> invalidateKind(AccountType tracker, MediaKind kind) =>
      cache.invalidateByTag('userlist:${tracker.name}:${kind.name}');
}
