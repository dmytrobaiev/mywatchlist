/// Ordered registry of the Kitsu title page sections (the MAL page's registry, Kitsu's own
/// section list and preference).
///
/// One builder per [KitsuSectionType], each in `sections/`. [KitsuDetailSections.build] walks
/// the user's order ([KitsuSectionPrefs], hidden sections dropped) and keeps the sections that
/// have data: no empty shells (a recent title can have no characters or staff yet).
library;

import 'package:flutter/widgets.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_data.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_host.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_section_prefs.dart';
import 'package:mywatchlist/screens/Kitsu/detail/sections/kitsu_community_sections.dart';
import 'package:mywatchlist/screens/Kitsu/detail/sections/kitsu_info_sections.dart';
import 'package:mywatchlist/screens/Kitsu/detail/sections/kitsu_media_section.dart';
import 'package:mywatchlist/screens/Kitsu/detail/sections/kitsu_people_sections.dart';
import 'package:mywatchlist/screens/Kitsu/detail/sections/kitsu_stats_sections.dart';
import 'package:mywatchlist/screens/Kitsu/detail/sections/kitsu_titles_sections.dart';
import 'package:mywatchlist/screens/Kitsu/detail/sections/kitsu_units_sections.dart';

export 'package:mywatchlist/screens/Kitsu/detail/kitsu_section_prefs.dart' show KitsuSectionType;

/// Horizontal padding shared by every section body (the MAL page's).
const double kitsuDetailPadding = 15.0;

/// One visible section of the page.
@immutable
class KitsuDetailSection {
  final KitsuSectionType type;
  final Widget child;

  /// Arrow button of the title row ("view all").
  final void Function(BuildContext context)? onViewAll;

  /// Extra widget of the title row, left of the arrow.
  final Widget? trailing;

  const KitsuDetailSection(this.type, this.child, {this.onViewAll, this.trailing});

  String get title => kitsuSectionLabel(type);
}

typedef KitsuSectionBuilder = KitsuDetailSection? Function(KitsuDetailData data, KitsuDetailHost host);

/// Translated name of a section (tab bar, title row, customizer).
String kitsuSectionLabel(KitsuSectionType type) {
  final s = S.current;
  return switch (type) {
    KitsuSectionType.synopsis => s.Dh_Tab_Synopsis,
    KitsuSectionType.media => s.Dh_Tab_Media,
    KitsuSectionType.related => s.Dh_Tab_Related,
    KitsuSectionType.episodes => s.Ep_Tab_Episodes,
    KitsuSectionType.chapters => s.Kmp_Chapters,
    KitsuSectionType.volumes => s.Kmp_Volumes,
    KitsuSectionType.characters => s.Dh_Tab_Characters,
    KitsuSectionType.staff => s.Dh_Tab_Staff,
    KitsuSectionType.reactions => s.Kmp_Reactions,
    KitsuSectionType.stats => s.Dh_Tab_Stats,
    KitsuSectionType.scoreStats => s.Dh_Tab_Score_Stats,
    KitsuSectionType.posts => s.Kmp_Posts,
    KitsuSectionType.quotes => s.Kmp_Quotes,
    KitsuSectionType.moreInfo => s.Dh_Tab_More_Info,
  };
}

abstract final class KitsuDetailSections {
  static final Map<KitsuSectionType, KitsuSectionBuilder> registry = {
    KitsuSectionType.synopsis: kitsuSynopsisSection,
    KitsuSectionType.media: kitsuMediaSection,
    KitsuSectionType.related: kitsuRelatedSection,
    KitsuSectionType.episodes: kitsuEpisodesSection,
    KitsuSectionType.chapters: kitsuChaptersSection,
    KitsuSectionType.volumes: kitsuVolumesSection,
    KitsuSectionType.characters: kitsuCharactersSection,
    KitsuSectionType.staff: kitsuStaffSection,
    KitsuSectionType.reactions: kitsuReactionsSection,
    KitsuSectionType.stats: kitsuStatsSection,
    KitsuSectionType.scoreStats: kitsuScoreStatsSection,
    KitsuSectionType.posts: kitsuPostsSection,
    KitsuSectionType.quotes: kitsuQuotesSection,
    KitsuSectionType.moreInfo: kitsuMoreInfoSection,
  };

  /// Sections to show, in [order] (the saved preference by default). Nothing before the page.
  static List<KitsuDetailSection> build(KitsuDetailData data, KitsuDetailHost host, {List<KitsuSectionType>? order}) {
    if (!data.hasContent) return const [];
    return [
      for (final type in order ?? KitsuSectionPrefs.instance.visibleOrder)
        if (registry[type]?.call(data, host) case final section?) section,
    ];
  }
}
