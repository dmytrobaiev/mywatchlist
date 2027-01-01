/// Ordered registry of the Simkl title page sections (the MAL page's registry, Simkl's own
/// section list and preference).
///
/// One builder per [SimklSectionType], each in `sections/`. [SimklDetailSections.build] walks
/// the user's order ([SimklSectionPrefs], hidden sections dropped) and keeps the sections that
/// have data: no empty shells.
library;

import 'package:flutter/widgets.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_host.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_section_prefs.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_community_sections.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_episodes_sections.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_info_sections.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_media_section.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_people_sections.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_titles_sections.dart';

export 'package:mywatchlist/screens/Simkl/detail/simkl_section_prefs.dart' show SimklSectionType;

/// Horizontal padding shared by every section body (the MAL page's).
const double simklDetailPadding = 15.0;

/// One visible section of the page.
@immutable
class SimklDetailSection {
  final SimklSectionType type;
  final Widget child;

  /// Hides the title row above [child].
  final bool skipTitle;

  /// Arrow button of the title row ("view all").
  final void Function(BuildContext context)? onViewAll;

  /// Extra widget of the title row, left of the arrow.
  final Widget? trailing;

  const SimklDetailSection(this.type, this.child, {this.skipTitle = false, this.onViewAll, this.trailing});

  String get title => simklSectionLabel(type);
}

typedef SimklSectionBuilder = SimklDetailSection? Function(SimklDetailData data, SimklDetailHost host);

/// Translated name of a section (tab bar, title row, customizer).
String simklSectionLabel(SimklSectionType type) {
  final s = S.current;
  return switch (type) {
    SimklSectionType.synopsis => s.Dh_Tab_Synopsis,
    SimklSectionType.media => s.Dh_Tab_Media,
    SimklSectionType.related => s.Dh_Tab_Related,
    SimklSectionType.seasons => s.Skd_Tab_Seasons,
    SimklSectionType.episodes => s.Ep_Tab_Episodes,
    SimklSectionType.reviews => s.Dh_Tab_Reviews,
    SimklSectionType.recommendations => s.Dh_Tab_Recommendations,
    SimklSectionType.lists => s.Skd_Tab_Lists,
    SimklSectionType.cast => s.Skpe_Cast,
    SimklSectionType.crew => s.Skpe_Crew,
    SimklSectionType.forums => s.Forums,
    SimklSectionType.pictures => s.Dh_Tab_Pictures,
    SimklSectionType.stats => s.Dh_Tab_Stats,
    SimklSectionType.scoreStats => s.Dh_Tab_Score_Stats,
    SimklSectionType.moreInfo => s.Dh_Tab_More_Info,
  };
}

abstract final class SimklDetailSections {
  static final Map<SimklSectionType, SimklSectionBuilder> registry = {
    SimklSectionType.synopsis: simklSynopsisSection,
    SimklSectionType.media: simklMediaSection,
    SimklSectionType.related: simklRelatedSection,
    SimklSectionType.seasons: simklSeasonsSection,
    SimklSectionType.episodes: simklEpisodesSection,
    SimklSectionType.reviews: simklReviewsSection,
    SimklSectionType.recommendations: simklRecommendationsSection,
    SimklSectionType.lists: simklListsSection,
    SimklSectionType.cast: simklCastSection,
    SimklSectionType.crew: simklCrewSection,
    SimklSectionType.forums: simklForumsSection,
    SimklSectionType.pictures: simklPicturesSection,
    SimklSectionType.stats: simklStatsSection,
    SimklSectionType.scoreStats: simklScoreStatsSection,
    SimklSectionType.moreInfo: simklMoreInfoSection,
  };

  /// Sections to show, in [order] (the saved preference by default). Nothing before the record.
  static List<SimklDetailSection> build(SimklDetailData data, SimklDetailHost host, {List<SimklSectionType>? order}) {
    if (!data.hasContent) return const [];
    return [
      for (final type in order ?? SimklSectionPrefs.instance.visibleOrder)
        if (registry[type]?.call(data, host) case final section?) section,
    ];
  }
}
