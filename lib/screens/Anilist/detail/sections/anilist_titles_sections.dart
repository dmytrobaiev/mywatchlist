import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_host.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_sections.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_widgets.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart' show anilistMediaType, anilistStatus;
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_format.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The card view of a title AniList links to, with the user's list status (as this page left
/// it) and [caption] under the title (relation, rating), else its format.
ListEntryView anilistLinkedEntry(AnilistDetailData data, AnilistTitleRef ref, {String? caption}) => ListEntryView(
      id: ref.id,
      category: ref.category,
      title: ref.title,
      imageUrl: ref.coverUrl,
      largeImageUrl: ref.coverUrl,
      mediaType: anilistMediaType(ref.format),
      genres: [
        if (caption != null && caption.isNotEmpty)
          caption
        else if (ref.format != null)
          AnilistLabels.format(ref.format!)
        else if (ref.year != null)
          '${ref.year}',
      ],
      status: anilistStatus(data.statusOf(ref)),
    );

/// Related (MAL's Related section): the title row carries MAL's text link, "Watch order" ("Reading
/// order" for a manga, "N entries" once the franchise is known), which opens the watch order;
/// the cards list every related title, prequels and sequels first, with their relation, and
/// end on MAL's "View All (N)", which opens every relation grouped by type. The relation
/// graph opens from the watch order's app bar.
AnilistDetailSection? anilistRelatedSection(AnilistDetailData data, AnilistDetailHost host) {
  final d = data.detail;
  if (d == null || d.relations.isEmpty) return null;
  final relations = d.sortedRelations;
  final s = S.current;
  final entries = host.franchiseEntries;
  final label = entries != null
      ? s.Rel_Entries_Count(entries)
      : d.isAnime
          ? s.Rel_Watch_Order
          : s.Rel_Read_Order;
  void openAll(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => AnilistRelationsScreen(data: data, host: host),
      ));
  return AnilistDetailSection(
    AnilistSectionType.related,
    Builder(
      builder: (context) => AnilistEntryCardRow(
        entries: [
          for (final r in relations) anilistLinkedEntry(data, r.media, caption: AnilistMediaFormat.relation(r.type)),
        ],
        onOpen: (i) => host.openTitle(relations[i].media),
        onEdit: data.signedIn ? (i) => host.editLinked(relations[i].media) : null,
        onSeeAll: () => openAll(context),
      ),
    ),
    trailing: AnilistTextLink(
      key: const ValueKey('anilist-related-order'),
      label: label,
      onTap: host.openWatchOrder,
    ),
  );
}

/// Every related title of the page grouped by relation (MAL's full related page): a tab for
/// all of them, then one per relation (Prequel, Sequel, Side story, Adaptation…), each a grid
/// of the page's cards.
class AnilistRelationsScreen extends StatelessWidget {
  final AnilistDetailData data;
  final AnilistDetailHost host;

  const AnilistRelationsScreen({super.key, required this.data, required this.host});

  @override
  Widget build(BuildContext context) {
    final d = data.detail!;
    final all = d.sortedRelations;
    final groups = <String, List<AnilistRelation>>{};
    for (final r in all) {
      groups.putIfAbsent(r.type, () => []).add(r);
    }
    final tabs = <(String, List<AnilistRelation>)>[
      if (groups.length > 1) (S.current.Rg_All, all),
      for (final MapEntry(key: type, value: items) in groups.entries) (AnilistMediaFormat.relation(type), items),
    ];
    final theme = Theme.of(context);
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(d.isAnime ? S.current.Rg_Related_Anime : S.current.Rg_Related_Manga),
              Text(
                S.current.Rg_Related_Count(all.length),
                style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          bottom: tabs.length > 1
              ? TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [for (final (label, items) in tabs) Tab(text: '$label (${items.length})')],
                )
              : null,
        ),
        body: TabBarView(
          children: [
            for (final (_, items) in tabs) _RelatedGrid(data: data, host: host, items: items),
          ],
        ),
      ),
    );
  }
}

class _RelatedGrid extends StatelessWidget {
  final AnilistDetailData data;
  final AnilistDetailHost host;
  final List<AnilistRelation> items;

  const _RelatedGrid({required this.data, required this.host, required this.items});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return Center(child: Text(S.current.Rg_Nothing_Here));
    final height = AnilistEntryCardRow.cardHeight(context);
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: AnilistEntryCardRow.cardWidth + 8,
        mainAxisExtent: height,
        crossAxisSpacing: AnilistEntryCardRow.cardGap,
        mainAxisSpacing: 12,
      ),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final r = items[i];
        return anilistDetailTitleCard(
          context,
          key: ValueKey('anilist-related-${r.media.id}'),
          entry: anilistLinkedEntry(data, r.media, caption: AnilistMediaFormat.relation(r.type)),
          onOpen: () => host.openTitle(r.media),
          onEdit: data.signedIn ? () => host.editLinked(r.media) : null,
        );
      },
    );
  }
}

/// Recommendations: AniList users' picks for the title with their rating; the arrow opens
/// all of them, with the votes and "Recommend a title".
AnilistDetailSection? anilistRecommendationsSection(AnilistDetailData data, AnilistDetailHost host) {
  final d = data.detail;
  if (d == null || d.recommendations.isEmpty) return null;
  final recs = d.recommendations;
  return AnilistDetailSection(
    AnilistSectionType.recommendations,
    AnilistEntryCardRow(
      entries: [for (final r in recs) anilistLinkedEntry(data, r.media, caption: anilistRatingCaption(r))],
      onOpen: (i) => host.openTitle(recs[i].media),
      onEdit: data.signedIn ? (i) => host.editLinked(recs[i].media) : null,
    ),
    onViewAll: (_) => host.openAllRecommendations(),
  );
}

/// "▲ 1,208": the community rating of a recommendation.
String anilistRatingCaption(AnilistRecommendation r) =>
    '${r.rating >= 0 ? '▲' : '▼'} ${AnilistMediaFormat.compact(r.rating.abs())}';
