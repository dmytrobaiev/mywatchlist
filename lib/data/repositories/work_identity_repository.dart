import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:sqflite/sqflite.dart';

/// Callback that attempts to find [target]'s native ID for [work] over the network.
typedef SiteIdLookup = Future<String?> Function(WorkRecord work);

/// Single Source of Truth for canonical cross-tracker media identity (`works`,
/// `work_links`, `link_misses`).
///
/// Unlike flat MAL-anchored preferences, any tracker (`MAL`, `AniList`, `Kitsu`,
/// `Simkl`) can allocate a canonical `work_id`, link to any other tracker, merge
/// previously separate works, explicitly block auto-relinking (`unlinked = 1`),
/// and negatively cache failed lookups (`link_misses`) to avoid repeated API spam.
class WorkIdentityRepository {
  WorkIdentityRepository({
    required this.database,
    DateTime Function()? clock,
    this.defaultMissBackoff = const Duration(days: 7),
  }) : _clock = clock ?? DateTime.now;

  static WorkIdentityRepository? _instance;

  /// App-wide repository instance once initialized, or null before startup/in tests.
  static WorkIdentityRepository? get instanceOrNull => _instance;

  /// App-wide repository instance; throws [StateError] if not yet initialized.
  static WorkIdentityRepository get instance {
    final repo = _instance;
    if (repo == null) {
      throw StateError('WorkIdentityRepository has not been initialized.');
    }
    return repo;
  }

  static void setInstance(WorkIdentityRepository? repo) {
    _instance = repo;
  }

  static const String _unlinkedPrefix = '__unlinked__:';

  final AppDatabase database;
  final DateTime Function() _clock;
  final Duration defaultMissBackoff;

  /// Finds the canonical `work_id` for `(site, kind, siteId)`, or null when unknown.
  Future<int?> findWorkId(
    AccountType site,
    MediaKind kind,
    String siteId,
  ) async {
    if (site == AccountType.none || siteId.isEmpty) return null;
    final rows = await database.raw.query(
      'work_links',
      columns: const ['work_id'],
      where: 'site = ? AND kind = ? AND site_id = ? AND unlinked = 0',
      whereArgs: <Object>[site.name, kind.name, siteId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['work_id'] as int;
  }

  /// Returns the existing `work_id` for `(site, kind, siteId)` or creates a new work atomically.
  Future<int> ensureWork(
    AccountType site,
    MediaKind kind,
    String siteId, {
    LinkOrigin origin = LinkOrigin.autoMal,
  }) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    return database.raw.transaction((txn) async {
      final existing = await txn.query(
        'work_links',
        columns: const ['work_id'],
        where: 'site = ? AND kind = ? AND site_id = ? AND unlinked = 0',
        whereArgs: <Object>[site.name, kind.name, siteId],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        return existing.first['work_id'] as int;
      }

      final workId = await txn.insert('works', <String, Object?>{
        'kind': kind.name,
        'created_at': nowMs,
      });
      await txn.insert(
        'work_links',
        <String, Object?>{
          'site': site.name,
          'kind': kind.name,
          'site_id': siteId,
          'work_id': workId,
          'how': origin.name,
          'unlinked': 0,
          'checked_at': nowMs,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return workId;
    });
  }

  /// Loads a [WorkRecord] with all its active links and explicit unlink markers.
  Future<WorkRecord?> getWork(int workId) async {
    final works = await database.raw.query(
      'works',
      where: 'work_id = ?',
      whereArgs: <Object>[workId],
      limit: 1,
    );
    if (works.isEmpty) return null;
    final kind = MediaKind.fromCategory(works.first['kind'] as String);
    final linkRows = await database.raw.query(
      'work_links',
      where: 'work_id = ?',
      whereArgs: <Object>[workId],
    );
    final links = <WorkLink>[
      for (final r in linkRows)
        WorkLink(
          workId: r['work_id'] as int,
          site: accountTypeFromName(r['site'] as String),
          kind: MediaKind.fromCategory(r['kind'] as String),
          siteId: r['site_id'] as String,
          origin: LinkOrigin.fromStorage(r['how'] as String),
          unlinked: (r['unlinked'] as int) != 0,
          checkedAt: DateTime.fromMillisecondsSinceEpoch(r['checked_at'] as int),
        ),
    ];
    return WorkRecord(workId: workId, kind: kind, links: links);
  }

  /// Returns the active site ID linked to [workId] for [site], or null.
  Future<String?> getSiteId(
    int workId,
    AccountType site,
    MediaKind kind,
  ) async {
    final rows = await database.raw.query(
      'work_links',
      columns: const ['site_id', 'unlinked'],
      where: 'work_id = ? AND site = ? AND kind = ?',
      whereArgs: <Object>[workId, site.name, kind.name],
    );
    for (final row in rows) {
      if ((row['unlinked'] as int) == 0) {
        return row['site_id'] as String;
      }
    }
    return null;
  }

  /// Returns true if the user explicitly unlinked [site] from [workId].
  Future<bool> isUnlinked(
    int workId,
    AccountType site,
    MediaKind kind,
  ) async {
    final rows = await database.raw.query(
      'work_links',
      columns: const ['unlinked'],
      where: 'work_id = ? AND site = ? AND kind = ? AND unlinked = 1',
      whereArgs: <Object>[workId, site.name, kind.name],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Links `(site, kind, siteId)` to [workId].
  ///
  /// If `(site, kind, siteId)` was previously attached to another `work_id`,
  /// both works are merged atomically into [workId] (re-pointing links, pending
  /// writes, and miss records). Clears any prior unlink tombstone or miss entry.
  Future<int> link({
    required int workId,
    required AccountType site,
    required MediaKind kind,
    required String siteId,
    LinkOrigin origin = LinkOrigin.manual,
  }) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    return database.raw.transaction((txn) async {
      // Remove any existing link or unlink marker on this work for (site, kind).
      await txn.delete(
        'work_links',
        where: 'work_id = ? AND site = ? AND kind = ?',
        whereArgs: <Object>[workId, site.name, kind.name],
      );

      // Clear any negative cache miss for this target.
      await txn.delete(
        'link_misses',
        where: 'site = ? AND kind = ? AND work_id = ?',
        whereArgs: <Object>[site.name, kind.name, workId],
      );

      // Check if (site, kind, siteId) already belongs to another work.
      final existing = await txn.query(
        'work_links',
        columns: const ['work_id'],
        where: 'site = ? AND kind = ? AND site_id = ?',
        whereArgs: <Object>[site.name, kind.name, siteId],
        limit: 1,
      );

      if (existing.isNotEmpty) {
        final otherWorkId = existing.first['work_id'] as int;
        if (otherWorkId != workId) {
          await _mergeWorksInTxn(txn, survivorWorkId: workId, absorbedWorkId: otherWorkId);
        }
      }

      await txn.insert(
        'work_links',
        <String, Object?>{
          'site': site.name,
          'kind': kind.name,
          'site_id': siteId,
          'work_id': workId,
          'how': origin.name,
          'unlinked': 0,
          'checked_at': nowMs,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return workId;
    });
  }

  Future<void> _mergeWorksInTxn(
    Transaction txn, {
    required int survivorWorkId,
    required int absorbedWorkId,
  }) async {
    // Sites already present on survivor (so we don't clobber survivor's explicit choices).
    final survivorLinks = await txn.query(
      'work_links',
      columns: const ['site', 'kind'],
      where: 'work_id = ?',
      whereArgs: <Object>[survivorWorkId],
    );
    final survivorSites = <String>{
      for (final r in survivorLinks) '${r['site']}:${r['kind']}',
    };

    final absorbedLinks = await txn.query(
      'work_links',
      where: 'work_id = ?',
      whereArgs: <Object>[absorbedWorkId],
    );
    for (final row in absorbedLinks) {
      final key = '${row['site']}:${row['kind']}';
      if (survivorSites.contains(key)) {
        await txn.delete(
          'work_links',
          where: 'site = ? AND kind = ? AND site_id = ?',
          whereArgs: <Object>[row['site']!, row['kind']!, row['site_id']!],
        );
      } else {
        await txn.update(
          'work_links',
          <String, Object?>{'work_id': survivorWorkId},
          where: 'site = ? AND kind = ? AND site_id = ?',
          whereArgs: <Object>[row['site']!, row['kind']!, row['site_id']!],
        );
      }
    }

    // Re-point pending_writes where survivor has no conflicting write for the same provider.
    final absorbedWrites = await txn.query(
      'pending_writes',
      where: 'work_id = ?',
      whereArgs: <Object>[absorbedWorkId],
    );
    for (final w in absorbedWrites) {
      final provider = w['provider'] as String;
      final conflict = await txn.query(
        'pending_writes',
        columns: const ['work_id'],
        where: 'provider = ? AND work_id = ?',
        whereArgs: <Object>[provider, survivorWorkId],
        limit: 1,
      );
      if (conflict.isEmpty) {
        await txn.update(
          'pending_writes',
          <String, Object?>{'work_id': survivorWorkId},
          where: 'provider = ? AND work_id = ?',
          whereArgs: <Object>[provider, absorbedWorkId],
        );
      }
    }

    // Re-point non-conflicting link_misses.
    final absorbedMisses = await txn.query(
      'link_misses',
      where: 'work_id = ?',
      whereArgs: <Object>[absorbedWorkId],
    );
    for (final m in absorbedMisses) {
      await txn.insert(
        'link_misses',
        <String, Object?>{
          'site': m['site'],
          'kind': m['kind'],
          'work_id': survivorWorkId,
          'checked_at': m['checked_at'],
          'retry_after': m['retry_after'],
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    // Deleting absorbed work cascades any remaining redundant rows.
    await txn.delete(
      'works',
      where: 'work_id = ?',
      whereArgs: <Object>[absorbedWorkId],
    );
  }

  /// Explicitly unlinks [site] from [workId], inserting an `unlinked = 1`
  /// tombstone so automatic lookup will not re-link it later.
  Future<void> unlink({
    required int workId,
    required AccountType site,
    required MediaKind kind,
  }) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    await database.raw.transaction((txn) async {
      await txn.delete(
        'work_links',
        where: 'work_id = ? AND site = ? AND kind = ?',
        whereArgs: <Object>[workId, site.name, kind.name],
      );
      await txn.delete(
        'link_misses',
        where: 'site = ? AND kind = ? AND work_id = ?',
        whereArgs: <Object>[site.name, kind.name, workId],
      );
      await txn.insert(
        'work_links',
        <String, Object?>{
          'site': site.name,
          'kind': kind.name,
          'site_id': '$_unlinkedPrefix$workId',
          'work_id': workId,
          'how': LinkOrigin.manual.name,
          'unlinked': 1,
          'checked_at': nowMs,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  /// True when a previous lookup miss for `(workId, site, kind)` is still within backoff.
  Future<bool> isMissCached(
    int workId,
    AccountType site,
    MediaKind kind,
  ) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    final rows = await database.raw.query(
      'link_misses',
      columns: const ['retry_after'],
      where: 'site = ? AND kind = ? AND work_id = ?',
      whereArgs: <Object>[site.name, kind.name, workId],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    final retryAfter = rows.first['retry_after'] as int;
    return retryAfter > nowMs;
  }

  /// Records a failed lookup in `link_misses` so repeated requests are suppressed until backoff expires.
  Future<void> recordMiss(
    int workId,
    AccountType site,
    MediaKind kind, {
    Duration? backoff,
  }) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    final wait = backoff ?? defaultMissBackoff;
    await database.raw.insert(
      'link_misses',
      <String, Object?>{
        'site': site.name,
        'kind': kind.name,
        'work_id': workId,
        'checked_at': nowMs,
        'retry_after': nowMs + wait.inMilliseconds,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Clears a recorded lookup miss so the next resolution retries immediately.
  Future<void> clearMiss(
    int workId,
    AccountType site,
    MediaKind kind,
  ) async {
    await database.raw.delete(
      'link_misses',
      where: 'site = ? AND kind = ? AND work_id = ?',
      whereArgs: <Object>[site.name, kind.name, workId],
    );
  }

  /// Resolves [target]'s native ID for [workId]:
  /// 1. Returns an existing active link from `work_links`.
  /// 2. Returns null immediately if explicitly unlinked (`unlinked = 1`).
  /// 3. Returns null immediately if [allowNetwork] is false or `link_misses` backoff is active.
  /// 4. Invokes [lookup], storing either the discovered link or a `link_misses` backoff row.
  Future<String?> resolveSiteId({
    required int workId,
    required AccountType target,
    required MediaKind kind,
    SiteIdLookup? lookup,
    bool allowNetwork = true,
    Duration? missBackoff,
  }) async {
    final work = await getWork(workId);
    if (work == null) return null;

    final existing = work.siteIdFor(target);
    if (existing != null) return existing;
    if (work.isUnlinked(target)) return null;

    if (!allowNetwork || lookup == null) return null;
    if (await isMissCached(workId, target, kind)) return null;

    final found = await lookup(work);
    if (found != null && found.isNotEmpty) {
      await link(
        workId: workId,
        site: target,
        kind: kind,
        siteId: found,
        origin: LinkOrigin.autoMapping,
      );
      return found;
    }

    await recordMiss(workId, target, kind, backoff: missBackoff);
    return null;
  }

  /// Convenience helper for MAL-anchored callers (keeps `TrackerSyncService` ergonomic):
  /// resolves [target]'s ID given a `(malId, kind)` pair.
  Future<String?> resolveForMal({
    required int malId,
    required MediaKind kind,
    required AccountType target,
    Future<String?> Function()? lookupByMalId,
    bool allowNetwork = true,
  }) async {
    final workId = await ensureWork(
      AccountType.myanimelist,
      kind,
      '$malId',
      origin: LinkOrigin.autoMal,
    );
    return resolveSiteId(
      workId: workId,
      target: target,
      kind: kind,
      allowNetwork: allowNetwork,
      lookup: lookupByMalId == null ? null : (_) => lookupByMalId(),
    );
  }

  /// Exports user-curated (`manual`) links & explicit unlinks for `BackupService`.
  Future<List<Map<String, Object?>>> exportManualLinks() async {
    final works = await database.raw.rawQuery('''
      SELECT DISTINCT w.work_id, w.kind
      FROM works w
      JOIN work_links l ON l.work_id = w.work_id
      WHERE l.how = ? OR l.unlinked = 1
    ''', <Object>[LinkOrigin.manual.name]);

    final exported = <Map<String, Object?>>[];
    for (final w in works) {
      final workId = w['work_id'] as int;
      final links = await database.raw.query(
        'work_links',
        where: 'work_id = ?',
        whereArgs: <Object>[workId],
      );
      exported.add(<String, Object?>{
        'kind': w['kind'],
        'links': <Map<String, Object?>>[
          for (final l in links)
            <String, Object?>{
              'site': l['site'],
              'siteId': l['site_id'],
              'how': l['how'],
              'unlinked': (l['unlinked'] as int) != 0,
            },
        ],
      });
    }
    return exported;
  }

  /// Imports links exported by [exportManualLinks] (used by `BackupService`).
  Future<int> importManualLinks(
    List<Object?> rawWorks, {
    bool replace = false,
  }) async {
    if (replace) {
      await database.raw.delete(
        'work_links',
        where: 'how = ? OR unlinked = 1',
        whereArgs: <Object>[LinkOrigin.manual.name],
      );
    }
    var count = 0;
    for (final item in rawWorks) {
      if (item is! Map) continue;
      final kindStr = item['kind'];
      final rawLinks = item['links'];
      if (kindStr is! String || rawLinks is! List || rawLinks.isEmpty) continue;
      final kind = MediaKind.fromCategory(kindStr);

      int? anchorWorkId;
      // First pass: find or create work from the first non-unlinked link.
      for (final rawLink in rawLinks) {
        if (rawLink is! Map) continue;
        if (rawLink['unlinked'] == true) continue;
        final site = accountTypeFromName('${rawLink['site']}');
        final siteId = rawLink['siteId'];
        if (site == AccountType.none || siteId is! String || siteId.isEmpty) {
          continue;
        }
        anchorWorkId ??= await ensureWork(
          site,
          kind,
          siteId,
          origin: LinkOrigin.fromStorage('${rawLink['how']}'),
        );
        await link(
          workId: anchorWorkId,
          site: site,
          kind: kind,
          siteId: siteId,
          origin: LinkOrigin.fromStorage('${rawLink['how']}'),
        );
        count++;
      }

      // Second pass: apply explicit unlinks against the resolved anchor work.
      if (anchorWorkId != null) {
        for (final rawLink in rawLinks) {
          if (rawLink is! Map || rawLink['unlinked'] != true) continue;
          final site = accountTypeFromName('${rawLink['site']}');
          if (site == AccountType.none) continue;
          await unlink(workId: anchorWorkId, site: site, kind: kind);
          count++;
        }
      }
    }
    return count;
  }

  @visibleForTesting
  Future<int> linkMissCount() async {
    final rows = await database.raw.rawQuery('SELECT COUNT(*) FROM link_misses');
    return Sqflite.firstIntValue(rows) ?? 0;
  }
}
