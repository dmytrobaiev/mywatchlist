import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_data.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_host.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_sections.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_widgets.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';

/// Direct relations in reading order: what to watch before and after first, then the rest
/// (MAL's Related order).
const List<String> _relationOrder = [
  'PREQUEL',
  'SEQUEL',
  'PARENT_STORY',
  'FULL_STORY',
  'SIDE_STORY',
  'SPINOFF',
  'ALTERNATIVE_SETTING',
  'ALTERNATIVE_VERSION',
  'ADAPTATION',
  'CHARACTER',
  'SUMMARY',
  'OTHER',
];

/// [relations] prequels and sequels first, in [_relationOrder] (stable within one relation),
/// each title once.
List<KitsuRelation> kitsuSortedRelations(List<KitsuRelation> relations) {
  int rank(String kind) {
    final i = _relationOrder.indexOf(kind.toUpperCase());
    return i < 0 ? _relationOrder.length : i;
  }

  final seen = <String>{};
  final kept = [
    for (final r in relations)
      if (seen.add('${r.media.kind.path}:${r.media.id}')) r,
  ];
  final indexed = kept.indexed.toList()
    ..sort((a, b) {
      final byKind = rank(a.$2.kind).compareTo(rank(b.$2.kind));
      return byKind != 0 ? byKind : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}

/// The card width of the page's title rows.
const double kitsuDetailCardWidth = 122;
const double kitsuDetailCardGap = 10;

/// The height of a title card of the page's rows (poster, status bar, title and one line).
double kitsuDetailCardHeight(BuildContext context, {double width = kitsuDetailCardWidth}) {
  final scaler = MediaQuery.textScalerOf(context);
  return (width - 10) * 1.5 + 30 + 6 + scaler.scale(20) + scaler.scale(17);
}

/// THE title card of the Kitsu title page (Related and its "View all"): the shared
/// [KitsuTitleCard] with the status / "+" corner, [caption] under the title.
Widget kitsuDetailTitleCard(KitsuMediaRef ref, {Key? key, String? caption, required VoidCallback onOpen}) =>
    KitsuTitleCard.ref(
      ref,
      key: key,
      score: ref.averageRating?.round(),
      popularity: ref.userCount,
      total: ref.total,
      subtitle: caption ?? (ref.subtype == null ? null : KitsuMediaFormat.subtype(ref.subtype)),
      onTap: onOpen,
    );

/// Related (MAL's Related section): the title row carries MAL's text link, "Watch order"
/// ("Reading order" for a manga, "N entries" once the franchise is known), which opens the
/// watch order; the cards list every related title, prequels and sequels first, with their
/// relation, and end on MAL's "View All (N)", which opens every relation grouped by type. The
/// relation graph opens from the watch order.
KitsuDetailSection? kitsuRelatedSection(KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail;
  if (d == null || d.relations.isEmpty) return null;
  final relations = kitsuSortedRelations(d.relations);
  final s = S.current;
  final entries = host.franchiseEntries;
  final label = entries != null
      ? s.Rel_Entries_Count(entries)
      : d.isAnime
          ? s.Rel_Watch_Order
          : s.Rel_Read_Order;
  return KitsuDetailSection(
    KitsuSectionType.related,
    Builder(
      builder: (context) {
        final height = kitsuDetailCardHeight(context);
        return SizedBox(
          height: height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: kitsuDetailPadding),
            itemCount: relations.length + 1,
            separatorBuilder: (_, __) => const SizedBox(width: kitsuDetailCardGap),
            itemBuilder: (context, i) {
              if (i == relations.length) {
                return SizedBox(
                  height: height,
                  child: Center(
                    child: KitsuTextLink(
                      key: const ValueKey('kitsu-related-all'),
                      label: '${s.View_All} (${relations.length})',
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => KitsuRelationsScreen(detail: d, host: host),
                      )),
                    ),
                  ),
                );
              }
              final r = relations[i];
              return SizedBox(
                width: kitsuDetailCardWidth,
                height: height,
                child: kitsuDetailTitleCard(
                  r.media,
                  key: ValueKey('kitsu-related-${r.media.kind.path}-${r.media.id}'),
                  caption: KitsuMediaFormat.relation(r.kind),
                  onOpen: () => host.openTitle(r.media),
                ),
              );
            },
          ),
        );
      },
    ),
    trailing: KitsuTextLink(key: const ValueKey('kitsu-related-order'), label: label, onTap: host.openWatchOrder),
  );
}

/// Every related title of the page grouped by relation (MAL's full related page): a tab for all
/// of them, then one per relation (Prequel, Sequel, Side story, Adaptation…), each a grid of the
/// page's cards.
class KitsuRelationsScreen extends StatelessWidget {
  final KitsuMediaDetail detail;
  final KitsuDetailHost host;

  const KitsuRelationsScreen({super.key, required this.detail, required this.host});

  @override
  Widget build(BuildContext context) {
    final all = kitsuSortedRelations(detail.relations);
    final groups = <String, List<KitsuRelation>>{};
    for (final r in all) {
      groups.putIfAbsent(r.kind.toUpperCase(), () => []).add(r);
    }
    final tabs = <(String, List<KitsuRelation>)>[
      if (groups.length > 1) (S.current.Rg_All, all),
      for (final MapEntry(key: kind, value: items) in groups.entries) (KitsuMediaFormat.relation(kind), items),
    ];
    final theme = Theme.of(context);
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(detail.isAnime ? S.current.Rg_Related_Anime : S.current.Rg_Related_Manga),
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
          children: [for (final (_, items) in tabs) _RelatedGrid(host: host, items: items)],
        ),
      ),
    );
  }
}

class _RelatedGrid extends StatelessWidget {
  final KitsuDetailHost host;
  final List<KitsuRelation> items;

  const _RelatedGrid({required this.host, required this.items});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return Center(child: Text(S.current.Rg_Nothing_Here));
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: kitsuDetailCardWidth + 8,
        mainAxisExtent: kitsuDetailCardHeight(context),
        crossAxisSpacing: kitsuDetailCardGap,
        mainAxisSpacing: 12,
      ),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final r = items[i];
        return kitsuDetailTitleCard(
          r.media,
          key: ValueKey('kitsu-related-grid-${r.media.kind.path}-${r.media.id}'),
          caption: KitsuMediaFormat.relation(r.kind),
          onOpen: () => host.openTitle(r.media),
        );
      },
    );
  }
}
