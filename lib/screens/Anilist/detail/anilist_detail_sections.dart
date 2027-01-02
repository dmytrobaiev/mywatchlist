/// Ordered registry of the AniList title page sections (the MAL page's registry, AniList's
/// own section list and preference).
///
/// One builder per [AnilistSectionType], each in `sections/`. [AnilistDetailSections.build]
/// walks the user's order ([AnilistSectionPrefs], hidden sections dropped) and keeps the
/// sections that have data: no empty shells.
library;

import 'package:flutter/widgets.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_host.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_section_prefs.dart';
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_community_sections.dart';
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_episodes_section.dart';
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_info_sections.dart';
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_media_section.dart';
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_people_sections.dart';
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_stats_sections.dart';
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_titles_sections.dart';

export 'package:mywatchlist/screens/Anilist/detail/anilist_section_prefs.dart' show AnilistSectionType;

/// Horizontal padding shared by every section body (the MAL page's).
const double anilistDetailPadding = 15.0;

/// One visible section of the page.
@immutable
class AnilistDetailSection {
  final AnilistSectionType type;
  final Widget child;

  /// Arrow button of the title row ("view all").
  final void Function(BuildContext context)? onViewAll;

  /// Extra widget of the title row, left of the arrow.
  final Widget? trailing;

  const AnilistDetailSection(this.type, this.child, {this.onViewAll, this.trailing});

  String get title => anilistSectionLabel(type);
}

typedef AnilistSectionBuilder = AnilistDetailSection? Function(AnilistDetailData data, AnilistDetailHost host);

/// Translated name of a section (tab bar, title row, customizer).
String anilistSectionLabel(AnilistSectionType type) {
  final s = S.current;
  return switch (type) {
    AnilistSectionType.synopsis => s.Dh_Tab_Synopsis,
    AnilistSectionType.media => s.Dh_Tab_Media,
    AnilistSectionType.related => s.Dh_Tab_Related,
    AnilistSectionType.episodes => s.Ep_Tab_Episodes,
    AnilistSectionType.characters => s.Dh_Tab_Characters,
    AnilistSectionType.staff => s.Dh_Tab_Staff,
    AnilistSectionType.reviews => s.Dh_Tab_Reviews,
    AnilistSectionType.recommendations => s.Dh_Tab_Recommendations,
    AnilistSectionType.stats => s.Dh_Tab_Stats,
    AnilistSectionType.scoreStats => s.Dh_Tab_Score_Stats,
    AnilistSectionType.forums => s.Forums,
    AnilistSectionType.following => s.Amp_Following,
    AnilistSectionType.tags => s.Tags,
    AnilistSectionType.moreInfo => s.Dh_Tab_More_Info,
  };
}

abstract final class AnilistDetailSections {
  static final Map<AnilistSectionType, AnilistSectionBuilder> registry = {
    AnilistSectionType.synopsis: anilistSynopsisSection,
    AnilistSectionType.media: anilistMediaSection,
    AnilistSectionType.related: anilistRelatedSection,
    AnilistSectionType.episodes: anilistEpisodesSection,
    AnilistSectionType.characters: anilistCharactersSection,
    AnilistSectionType.staff: anilistStaffSection,
    AnilistSectionType.reviews: anilistReviewsSection,
    AnilistSectionType.recommendations: anilistRecommendationsSection,
    AnilistSectionType.stats: anilistStatsSection,
    AnilistSectionType.scoreStats: anilistScoreStatsSection,
    AnilistSectionType.forums: anilistForumsSection,
    AnilistSectionType.following: anilistFollowingSection,
    AnilistSectionType.tags: anilistTagsSection,
    AnilistSectionType.moreInfo: anilistMoreInfoSection,
  };

  /// Sections to show, in [order] (the saved preference by default). Nothing before the page.
  static List<AnilistDetailSection> build(AnilistDetailData data, AnilistDetailHost host,
      {List<AnilistSectionType>? order}) {
    if (!data.hasContent) return const [];
    return [
      for (final type in order ?? AnilistSectionPrefs.instance.visibleOrder)
        if (registry[type]?.call(data, host) case final section?) section,
    ];
  }
}
