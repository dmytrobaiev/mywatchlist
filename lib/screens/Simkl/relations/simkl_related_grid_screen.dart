import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/preferences/preferences_bloc.dart';
import 'package:mywatchlist/widgets/Simkl/edit/simkl_entry_actions.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart' show EntryGridCard;
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart' show EntryActions, EntryCardStyle;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart' show ListEditRemoved, ListEditUpdated;
import 'package:mywatchlist/widgets/user/list/user_list_tab.dart' show dynamicGridCardHeightForWidth;

/// One related title of the grid: its relation (the tab it goes in), its card, and what a tap
/// and a long press do.
@immutable
class SimklRelatedGridItem {
  /// The relation word (`sequel`, `side_story`…): the tab key.
  final String relation;

  /// The translated relation (the tab label).
  final String label;
  final ListEntryView view;
  final VoidCallback onOpen;

  /// The list editor. When it returns (or completes with) a `ListEditResult`, the card shows
  /// the saved entry; any other result (void) leaves the card as it is.
  final dynamic Function()? onEdit;

  /// The "+" of a title off the list (Simkl's "Add to list action"); [onEdit] when null.
  /// Its result is read like [onEdit]'s.
  final dynamic Function()? onQuickAdd;

  const SimklRelatedGridItem({
    required this.relation,
    required this.label,
    required this.view,
    required this.onOpen,
    this.onEdit,
    this.onQuickAdd,
  });
}

/// Every related title of a Simkl page as a grid (MAL's `RelatedGridScreen`): "All" then one
/// tab per relation, the cards with the user's list status; the app bar opens the relation
/// graph.
class SimklRelatedGridScreen extends StatefulWidget {
  final List<SimklRelatedGridItem> items;
  final VoidCallback? onOpenGraph;

  const SimklRelatedGridScreen({super.key, required this.items, this.onOpenGraph});

  @override
  State<SimklRelatedGridScreen> createState() => _SimklRelatedGridScreenState();

  /// The relations in the order they first appear, each title once per relation.
  static List<(String, List<SimklRelatedGridItem>)> groupsOf(List<SimklRelatedGridItem> items) {
    final order = <String>[];
    final byRelation = <String, List<SimklRelatedGridItem>>{};
    final seen = <String, Set<String>>{};
    for (final item in items) {
      final list = byRelation.putIfAbsent(item.relation, () {
        order.add(item.relation);
        return [];
      });
      if (seen.putIfAbsent(item.relation, () => {}).add('${item.view.category}:${item.view.id}')) list.add(item);
    }
    return [for (final r in order) (r, byRelation[r]!)];
  }
}

class _SimklRelatedGridScreenState extends State<SimklRelatedGridScreen> {
  /// The cards edited here, by `category:id`: the saved entry (null status when removed).
  final Map<String, ListEntryView> _edited = {};

  static String _keyOf(ListEntryView v) => '${v.category}:${v.id}';

  /// [item] with the card it shows now, and its edits routed through [_run].
  SimklRelatedGridItem _current(SimklRelatedGridItem item) {
    final edited = _edited[_keyOf(item.view)];
    final edit = item.onEdit;
    final quickAdd = item.onQuickAdd;
    return SimklRelatedGridItem(
      relation: item.relation,
      label: item.label,
      view: edited ?? item.view,
      onOpen: item.onOpen,
      onEdit: edit == null ? null : () => _run(item.view, edit),
      onQuickAdd: quickAdd == null ? null : () => _run(item.view, quickAdd),
    );
  }

  Future<void> _run(ListEntryView original, dynamic Function() action) async {
    Object? result = action();
    if (result is Future) result = await result;
    if (!mounted) return;
    final base = _edited[_keyOf(original)] ?? original;
    final ListEntryView next;
    switch (result) {
      case ListEditUpdated(entry: final saved):
        next = saved;
      case ListEditRemoved():
        next = base.copyWith(clearStatus: true, score: 0, progress: 0);
      default:
        return;
    }
    setState(() => _edited[_keyOf(original)] = next);
  }

  @override
  Widget build(BuildContext context) {
    final items = [for (final item in widget.items) _current(item)];
    final onOpenGraph = widget.onOpenGraph;
    final groups = SimklRelatedGridScreen.groupsOf(items);
    final seen = <String>{};
    final all = [
      for (final item in items)
        if (seen.add('${item.view.category}:${item.view.id}')) item,
    ];
    final tabs = <(String, List<SimklRelatedGridItem>)>[
      if (groups.length > 1) (S.current.Rg_All, all),
      for (final g in groups) (g.$2.first.label, g.$2),
    ];
    final theme = Theme.of(context);
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(S.current.Skr_Related_Titles),
              Text(
                S.current.Rg_Related_Count(all.length),
                style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          actions: [
            if (onOpenGraph != null)
              IconButton(
                tooltip: S.current.Rg_Graph,
                onPressed: onOpenGraph,
                icon: const Icon(Icons.account_tree_outlined),
              ),
          ],
          bottom: tabs.length > 1
              ? TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [for (final tab in tabs) Tab(text: '${tab.$1} (${tab.$2.length})')],
                )
              : null,
        ),
        body: TabBarView(
          children: [for (final tab in tabs) _RelatedGrid(items: tab.$2)],
        ),
      ),
    );
  }
}

class _RelatedGrid extends StatelessWidget {
  final List<SimklRelatedGridItem> items;

  const _RelatedGrid({required this.items});

  static const double _cardWidth = 122;
  static const double _gap = 10;
  static const EdgeInsets _padding = EdgeInsets.fromLTRB(12, 12, 12, 40);

  static bool _newGrid(BuildContext context) {
    try {
      return context.select((PreferencesBloc b) => b.state.list.newComfortableGrid);
    } on Object {
      return Preferences.list.newComfortableGrid;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return Center(child: Text(S.current.Rg_Nothing_Here));
    final newGrid = _newGrid(context);
    final style = EntryCardStyle(
      showStatus: true,
      showAiringInfo: false,
      newComfortableGrid: newGrid,
      gridShowsGenres: true,
      hideUserScoreAndProgress: true,
    );
    final now = DateTime.now();
    return LayoutBuilder(
      builder: (context, constraints) {
        final inner = constraints.maxWidth - _padding.horizontal;
        // As many Related-sized cards as fit, three at least.
        final columns = ((inner + _gap) / (_cardWidth + _gap)).floor().clamp(3, 8);
        final width = (inner - _gap * (columns - 1)) / columns;
        final height = dynamicGridCardHeightForWidth(
          tileWidth: width,
          subType: DisplaySubType.comfortable,
          textScaler: MediaQuery.textScalerOf(context),
          newComfortableGrid: newGrid,
        );
        return GridView.builder(
          padding: _padding,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: height,
            crossAxisSpacing: _gap,
            mainAxisSpacing: 14,
          ),
          itemCount: items.length,
          itemBuilder: (context, i) {
            final item = items[i];
            return EntryGridCard(
              key: ValueKey('simkl-related-${item.view.category}-${item.view.id}-$i'),
              entry: item.view,
              subType: DisplaySubType.comfortable,
              style: style,
              now: now,
              actions: SimklEntryActions(
                onOpen: (_) => item.onOpen(),
                onQuickAdd: item.onQuickAdd == null ? null : (_) => item.onQuickAdd!(),
                onEdit: item.onEdit == null
                    ? null
                    : (_) {
                        HapticFeedback.selectionClick();
                        item.onEdit!();
                      },
                onStep: null,
                canStep: (_) => false,
                busy: EntryActions.idleBusy,
              ),
            );
          },
        );
      },
    );
  }
}
