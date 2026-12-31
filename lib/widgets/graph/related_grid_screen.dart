import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/graph/related_groups.dart';
import 'package:mywatchlist/widgets/relations/entry_card_row.dart';

const Set<String> _mangaMediaTypes = {
  'manga',
  'light_novel',
  'one_shot',
  'doujinshi',
  'manhwa',
  'manhua',
  'novel'
};

/// `manga` for a manga-like media type, [fallback] otherwise.
String relatedCategoryOf(Anime node, String fallback) {
  final type = node.mediaType;
  if (type == null) return fallback;
  return _mangaMediaTypes.contains(type) ? 'manga' : 'anime';
}

/// Every related title of a page as a grid, one tab per relation (and "All" first). Each card
/// carries the user's list status (from the status cache), so a franchise reads at a glance:
/// what is watched, what is planned, what is not in the list yet.
class RelatedGridScreen extends StatelessWidget {
  final String category;
  final List<RelatedGroup> groups;

  /// Opens the relation graph; the app bar shows the button only when given.
  final VoidCallback? onOpenGraph;

  const RelatedGridScreen(
      {super.key,
      required this.category,
      required this.groups,
      this.onOpenGraph});

  @override
  Widget build(BuildContext context) {
    final all = allRelatedNodes(groups);
    final tabs = <_Tab>[
      if (groups.length > 1) _Tab(S.current.Rg_All, all),
      for (final group in groups) _Tab(group.label, group.nodes),
    ];
    final theme = Theme.of(context);
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(category == 'manga'
                  ? S.current.Rg_Related_Manga
                  : S.current.Rg_Related_Anime),
              Text(
                S.current.Rg_Related_Count(all.length),
                style: theme.textTheme.labelMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          actions: [
            if (onOpenGraph != null)
              IconButton(
                  tooltip: S.current.Rg_Graph,
                  onPressed: onOpenGraph,
                  icon: const Icon(Icons.account_tree_outlined)),
          ],
          bottom: tabs.length > 1
              ? TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    for (final tab in tabs)
                      Tab(text: '${tab.label} (${tab.nodes.length})')
                  ],
                )
              : null,
        ),
        body: TabBarView(
          children: [
            for (final tab in tabs)
              _RelatedGrid(category: category, nodes: tab.nodes),
          ],
        ),
      ),
    );
  }
}

class _Tab {
  final String label;
  final List<Anime> nodes;
  const _Tab(this.label, this.nodes);
}

class _RelatedGrid extends StatelessWidget {
  final String category;
  final List<Anime> nodes;

  const _RelatedGrid({required this.category, required this.nodes});

  @override
  Widget build(BuildContext context) {
    if (nodes.isEmpty) {
      return Center(child: Text(S.current.Rg_Nothing_Here));
    }
    // The cards of the Related row of the anime page (the redesign's), in a grid.
    return AnimeEntryCardGrid(
      items: nodes,
      category: category,
      categoryOf: (node) => relatedCategoryOf(node, category),
    );
  }
}
