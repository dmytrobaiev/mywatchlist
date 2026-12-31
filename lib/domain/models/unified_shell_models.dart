import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/identity/work_identity.dart';

/// Canonical tracker-agnostic media card item used by unified shell views
/// (`UnifiedHomeScreen`, `UnifiedExploreScreen`, `UnifiedSearchScreen`,
/// `UnifiedProfileScreen`) and adapter tests.
@immutable
class UnifiedMediaItem {
  const UnifiedMediaItem({
    required this.tracker,
    required this.kind,
    required this.siteId,
    required this.title,
    this.posterUrl,
    this.score,
    this.subtitle,
    this.badge,
    this.listStatus,
    this.progress,
    this.totalUnits,
  });

  final AccountType tracker;
  final MediaKind kind;
  final String siteId;
  final String title;
  final String? posterUrl;

  /// Normalized 0..10 community score when known.
  final double? score;
  final String? subtitle;
  final String? badge;
  final String? listStatus;
  final int? progress;
  final int? totalUnits;
}

/// A named horizontal carousel / section inside [UnifiedHomeScreen] or
/// [UnifiedExploreScreen].
@immutable
class UnifiedMediaSection {
  const UnifiedMediaSection({
    required this.id,
    required this.title,
    required this.items,
    this.subtitle,
  });

  final String id;
  final String title;
  final String? subtitle;
  final List<UnifiedMediaItem> items;
}

/// Capability descriptors controlling which capability-gated sub-tabs and
/// controls appear inside the unified shell screens for a given [AccountType].
@immutable
class UnifiedTrackerCapabilities {
  const UnifiedTrackerCapabilities({
    required this.tracker,
    required this.hasManga,
    required this.hasActivitySubTab,
    required this.hasCommunitySubTab,
    required this.hasSimklCatalogues,
    required this.hasNotificationsBell,
    required this.hasQuickUpdate,
  });

  final AccountType tracker;
  final bool hasManga;
  final bool hasActivitySubTab;
  final bool hasCommunitySubTab;
  final bool hasSimklCatalogues;
  final bool hasNotificationsBell;
  final bool hasQuickUpdate;

  factory UnifiedTrackerCapabilities.of(AccountType tracker) => switch (tracker) {
        AccountType.anilist => const UnifiedTrackerCapabilities(
            tracker: AccountType.anilist,
            hasManga: true,
            hasActivitySubTab: true,
            hasCommunitySubTab: true,
            hasSimklCatalogues: false,
            hasNotificationsBell: true,
            hasQuickUpdate: false,
          ),
        AccountType.kitsu => const UnifiedTrackerCapabilities(
            tracker: AccountType.kitsu,
            hasManga: true,
            hasActivitySubTab: false,
            hasCommunitySubTab: true,
            hasSimklCatalogues: false,
            hasNotificationsBell: false,
            hasQuickUpdate: true,
          ),
        AccountType.simkl => const UnifiedTrackerCapabilities(
            tracker: AccountType.simkl,
            hasManga: false,
            hasActivitySubTab: false,
            hasCommunitySubTab: false,
            hasSimklCatalogues: true,
            hasNotificationsBell: false,
            hasQuickUpdate: false,
          ),
        _ => const UnifiedTrackerCapabilities(
            tracker: AccountType.myanimelist,
            hasManga: true,
            hasActivitySubTab: false,
            hasCommunitySubTab: false,
            hasSimklCatalogues: false,
            hasNotificationsBell: true,
            hasQuickUpdate: false,
          ),
      };
}
