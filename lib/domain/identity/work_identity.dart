import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;

/// Normalized media category used across the canonical identity graph,
/// provider capabilities, and write outbox.
enum MediaKind {
  anime,
  manga,
  show,
  movie;

  /// Parses legacy string categories (`'anime'`, `'manga'`, `'show'`, `'movie'`).
  static MediaKind fromCategory(String category) => switch (category.toLowerCase()) {
        'manga' => MediaKind.manga,
        'show' || 'shows' || 'tv' => MediaKind.show,
        'movie' || 'movies' => MediaKind.movie,
        _ => MediaKind.anime,
      };

  /// Legacy string category expected by existing MWL sync/list APIs.
  String get categoryName => name;

  bool get isAnime => this == MediaKind.anime;
  bool get isManga => this == MediaKind.manga;
}

/// How a [WorkLink] between a canonical `work_id` and a tracker site ID was established.
enum LinkOrigin {
  migrated,
  autoMal,
  autoMapping,
  manual;

  static LinkOrigin fromStorage(String raw) =>
      values.where((v) => v.name == raw).firstOrNull ?? LinkOrigin.autoMapping;
}

/// One mapping row in `work_links` tying a tracker's native ID to a canonical `work_id`.
@immutable
class WorkLink {
  final int workId;
  final AccountType site;
  final MediaKind kind;
  final String siteId;
  final LinkOrigin origin;
  final bool unlinked;
  final DateTime checkedAt;

  const WorkLink({
    required this.workId,
    required this.site,
    required this.kind,
    required this.siteId,
    required this.origin,
    required this.unlinked,
    required this.checkedAt,
  });

  @override
  bool operator ==(Object other) =>
      other is WorkLink &&
      other.workId == workId &&
      other.site == site &&
      other.kind == kind &&
      other.siteId == siteId &&
      other.origin == origin &&
      other.unlinked == unlinked;

  @override
  int get hashCode => Object.hash(workId, site, kind, siteId, origin, unlinked);
}

/// A canonical work and all known tracker links (plus explicit unlink tombstones).
@immutable
class WorkRecord {
  final int workId;
  final MediaKind kind;
  final List<WorkLink> links;

  const WorkRecord({
    required this.workId,
    required this.kind,
    required this.links,
  });

  /// Active site ID for [site], or null if not linked or explicitly unlinked.
  String? siteIdFor(AccountType site) {
    for (final link in links) {
      if (link.site == site && !link.unlinked) return link.siteId;
    }
    return null;
  }

  /// True when the user explicitly unlinked [site] from this work.
  bool isUnlinked(AccountType site) {
    return links.any((l) => l.site == site && l.unlinked);
  }

  /// Numeric MyAnimeList ID when linked to MAL.
  int? get malId {
    final raw = siteIdFor(AccountType.myanimelist);
    return raw == null ? null : int.tryParse(raw);
  }
}

/// Parses an [AccountType] from its persisted `name`, returning `AccountType.none` on unknown values.
AccountType accountTypeFromName(String name) =>
    AccountType.values.where((t) => t.name == name).firstOrNull ?? AccountType.none;
