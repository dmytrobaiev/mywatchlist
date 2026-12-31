import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:mywatchlist/domain/models/constants.dart' show DisplaySubType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/ui/core/widgets/common/locked_refresh_indicator.dart';
import 'package:mywatchlist/ui/core/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/ui/core/widgets/loading/shimmercolor.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/bulk/list_bulk.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/cards/entry_cards.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/cards/entry_parts.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/plan_to_watch_picker.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_controller.dart';

/// Gaps of the My List grid, DailyAL's: its grid rows put each card in an
/// equal share of the width with a padding on both sides (5 for the
/// comfortable card, 6 for the compact and cover-only cards) and end on a
/// 7 dp bottom padding, the compact and cover-only cards adding 4 on top.
/// So the gap between columns is twice the side padding, the screen edge
/// keeps one side padding, and the gap between rows is 7 (11 when compact).
/// List displays keep their own spacing and never read these.
typedef ListGridGaps = ({double column, double row, double edge});

ListGridGaps listGridGaps(DisplaySubType subType) => switch (subType) {
      DisplaySubType.compact || DisplaySubType.cover_only_grid => (column: 12, row: 11, edge: 6),
      _ => (column: 10, row: 7, edge: 5),
    };

/// Padding around the grid: DailyAL's edge on both sides, [top] above.
EdgeInsets listGridPadding(DisplaySubType subType, {double top = 0}) {
  final edge = listGridGaps(subType).edge;
  return EdgeInsets.fromLTRB(edge, top, edge, 0);
}

/// Cards from the end at which the next page of a paged tab is asked.
const int _nextPageAhead = 30;

/// Standard MyAnimeList poster height/width ratio (`225 × 318` ≈ `1 : 1.42`).
const double gridPosterAspectRatio = 1.42;

/// Rounded full-poster card height for a grid tile of width [tileWidth].
///
/// `compact` and `cover_only_grid` show the full poster edge-to-edge;
/// `comfortable` adds the fixed score/status bar and title block below it so
/// the poster itself still displays uncropped at any column count.
double dynamicGridCardHeightForWidth({
  required double tileWidth,
  required DisplaySubType subType,
  TextScaler textScaler = TextScaler.noScaling,
  bool? newComfortableGrid,
}) {
  final posterHeight = (tileWidth * gridPosterAspectRatio).roundToDouble();
  if (subType == DisplaySubType.comfortable) {
    final useNew = newComfortableGrid ?? Preferences.list.newComfortableGrid;
    final barHeight = useNew ? 0.0 : gridCardBarHeight;
    final footerHeight = (barHeight +
            gridCardTextBlockHeight(
              textScaler,
              titleMaxLines: useNew ? 2 : 1,
              compactSpacing: useNew,
            ))
        .roundToDouble();
    return posterHeight + footerHeight;
  }
  return posterHeight;
}

/// Dynamic grid delegate that sizes every card from viewport width and column
/// count so posters display at full uncropped proportions (rounded to whole dp)
/// with DailyAL's column and row gaps.
SliverGridDelegate listGridDelegate(
  ListDisplay display, {
  TextScaler textScaler = TextScaler.noScaling,
  bool? newComfortableGrid,
}) {
  return _DynamicPosterGridDelegate(
    crossAxisCount: display.gridColumns.clamp(1, 12),
    subType: display.subType,
    textScaler: textScaler,
    newComfortableGrid: newComfortableGrid ?? Preferences.list.newComfortableGrid,
  );
}

class _DynamicPosterGridDelegate extends SliverGridDelegate {
  final int crossAxisCount;
  final DisplaySubType subType;
  final TextScaler textScaler;
  final bool newComfortableGrid;

  const _DynamicPosterGridDelegate({
    required this.crossAxisCount,
    required this.subType,
    required this.textScaler,
    required this.newComfortableGrid,
  });

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final gaps = listGridGaps(subType);
    final usableWidth =
        (constraints.crossAxisExtent - gaps.column * (crossAxisCount - 1))
            .clamp(0.0, double.infinity);
    final tileWidth = usableWidth / crossAxisCount;
    final tileHeight = dynamicGridCardHeightForWidth(
      tileWidth: tileWidth,
      subType: subType,
      textScaler: textScaler,
      newComfortableGrid: newComfortableGrid,
    );
    return SliverGridRegularTileLayout(
      crossAxisCount: crossAxisCount,
      mainAxisStride: tileHeight + gaps.row,
      crossAxisStride: tileWidth + gaps.column,
      childMainAxisExtent: tileHeight,
      childCrossAxisExtent: tileWidth,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(covariant _DynamicPosterGridDelegate oldDelegate) {
    return oldDelegate.crossAxisCount != crossAxisCount ||
        oldDelegate.subType != subType ||
        oldDelegate.textScaler != textScaler ||
        oldDelegate.newComfortableGrid != newComfortableGrid;
  }
}

/// The scrollable body of one status tab: lazy slivers, pull to refresh,
/// next page near the end, and loading / empty / error states.
class UserListTab extends StatefulWidget {
  final UserListTabController controller;
  final UserListAdapter adapter;
  final ListDisplay display;
  final EntryActions actions;
  final EntryCardStyle style;

  /// Clears the filter and the search (empty state button), null hides it.
  final VoidCallback? onClearFilters;

  /// Selection mode of the list (checks on the cards), null when the list has none.
  final ListSelection? selection;

  /// Top inset reserved for an overlaid collapsing header so content stays fixed
  /// while chrome collapses and expands.
  final double topPadding;

  const UserListTab({
    super.key,
    required this.controller,
    required this.adapter,
    required this.display,
    required this.actions,
    required this.style,
    this.onClearFilters,
    this.selection,
    this.topPadding = 0,
  });

  @override
  State<UserListTab> createState() => _UserListTabState();
}

class _UserListTabState extends State<UserListTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.activate();
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // The cards below word and draw their entries as this tracker does.
    return ListEntryLookScope(
      look: widget.adapter,
      child: ListenableBuilder(
        listenable: widget.selection == null
            ? widget.controller
            : Listenable.merge([widget.controller, widget.selection!]),
        builder: (context, _) => _body(context),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final c = widget.controller;
    final entries = c.entries;
    if (entries.isEmpty) {
      final Widget emptyChild;
      if (!c.isStarted || c.isLoading) {
        emptyChild = _Skeleton(display: widget.display);
      } else if (c.error != null) {
        emptyChild = _MessageView(
          icon: widget.adapter.isSessionExpired(c.error!)
              ? Icons.lock_clock_outlined
              : Icons.cloud_off_rounded,
          title: widget.adapter.isSessionExpired(c.error!)
              ? S.current.UserList_Session_Expired
              : S.current.UserList_Load_Error,
          message: widget.adapter.isSessionExpired(c.error!)
              ? S.current.UserList_Session_Expired_Hint
              : S.current.UserList_Load_Error_Hint,
          action: widget.adapter.isSessionExpired(c.error!)
              ? (S.current.UserList_Sign_In_Again, () => widget.adapter.signInAgain(context))
              : (S.current.UserList_Retry, c.refresh),
          onRefresh: c.refresh,
        );
      } else {
        final filtered = !c.settings.filter.isEmpty || c.query.trim().isNotEmpty;
        if (filtered && c.hasMore) {
          // Whole list still loading for the filter.
          emptyChild = _Skeleton(display: widget.display);
        } else {
          emptyChild = _MessageView(
            icon: filtered ? Icons.filter_alt_off_outlined : Icons.inbox_outlined,
            title: filtered ? S.current.UserList_No_Match : S.current.UserList_Empty,
            message: filtered ? S.current.UserList_No_Match_Hint : S.current.UserList_Empty_Hint,
            action: filtered && widget.onClearFilters != null
                ? (S.current.UserList_Clear_Filters, widget.onClearFilters!)
                : null,
            onRefresh: c.refresh,
          );
        }
      }
      return widget.topPadding > 0
          ? Padding(padding: EdgeInsets.only(top: widget.topPadding), child: emptyChild)
          : emptyChild;
    }
    final now = DateTime.now();
    final locale = Localizations.localeOf(context).toString();
    final display = widget.display;
    final selection = widget.selection;
    Widget pickable(ListEntryView e, Widget card, {bool isList = false}) =>
        selection == null
            ? card
            : SelectableEntry(
                selection: selection,
                id: e.id,
                isList: isList,
                child: card,
              );
    // The next page is asked when the cards near the end are built. The footer cannot ask
    // it: a box sliver is built even far below the screen, which loaded every page at once.
    final askFrom = entries.length - _nextPageAhead;
    var asked = false;
    Widget near(int i, Widget card) {
      if (!asked && i >= askFrom && c.isPaged && c.hasMore && !c.isLoadingMore) {
        asked = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => c.loadMore());
      }
      return card;
    }

    final Widget list;
    if (display.isGrid) {
      list = SliverPadding(
        padding: listGridPadding(display.subType, top: 4),
        sliver: SliverGrid.builder(
          gridDelegate: listGridDelegate(
            display,
            textScaler: MediaQuery.textScalerOf(context),
            newComfortableGrid: widget.style.newComfortableGrid,
          ),
          itemCount: entries.length,
          itemBuilder: (context, i) => near(i, pickable(
            entries[i],
            EntryGridCard(
              key: ValueKey(entries[i].id),
              entry: entries[i],
              subType: display.subType,
              actions: widget.actions,
              style: widget.style,
              now: now,
            ),
          )),
        ),
      );
    } else {
      final subType = display.subType;
      list = SliverFixedExtentList.builder(
        itemExtent: listRowExtent(subType, scale: widget.style.scale),
        itemCount: entries.length,
        itemBuilder: (context, i) => near(
          i,
          pickable(
            entries[i],
            EntryListTile(
              key: ValueKey(entries[i].id),
              entry: entries[i],
              subType: subType,
              actions: widget.actions,
              style: widget.style,
              now: now,
              locale: locale,
            ),
            isList: true,
          ),
        ),
      );
    }
    final pickableEntries = c.status == ListEntryStatus.planned
        ? pickablePlanEntries(entries)
        : const <ListEntryView>[];
    final showPicker = c.status == ListEntryStatus.planned &&
        pickableEntries.isNotEmpty &&
        !(selection?.active ?? false);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return LockedRefreshIndicator(
      onRefresh: c.refresh,
      edgeOffset: widget.topPadding,
      child: CustomScrollView(
        key: PageStorageKey('user-list-${c.category}-${c.status?.name ?? 'all'}'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: SizedBox(height: widget.topPadding + 4)),
          if (showPicker)
            SliverToBoxAdapter(
              child: PlanToWatchBanner(
                entries: pickableEntries,
                isAnime: c.category == 'anime',
                onTap: () => showPickForMeSheet(
                  context,
                  entries: pickableEntries,
                  displayTotal: entries.length,
                  isAnime: c.category == 'anime',
                  onOpen: widget.actions.onOpen,
                ),
              ),
            ),
          list,
          SliverToBoxAdapter(child: _Footer(controller: c)),
          // Room for the selection bar or bottom nav bar over the end of the list.
          if (selection?.active ?? false)
            SliverToBoxAdapter(child: SizedBox(height: 120 + bottomInset))
          else if (bottomInset > 0)
            SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
        ],
      ),
    );
  }
}

/// End of the list: asks the next page when built (i.e. when it nears the
/// viewport), shows a spinner meanwhile and a retry button after an error.
class _Footer extends StatelessWidget {
  final UserListTabController controller;
  const _Footer({required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: TextButton.icon(
            onPressed: c.loadMore,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(S.current.UserList_Load_More_Failed),
          ),
        ),
      );
    }
    if (c.hasMore) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(
          child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
        ),
      );
    }
    return const SizedBox(height: 96);
  }
}

class _MessageView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final (String, VoidCallback)? action;
  final Future<void> Function() onRefresh;

  const _MessageView({
    required this.icon,
    required this.title,
    required this.message,
    required this.action,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LockedRefreshIndicator(
      onRefresh: onRefresh,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight, minWidth: constraints.maxWidth),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 56, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(height: 16),
                  Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(message,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  if (action != null) ...[
                    const SizedBox(height: 20),
                    FilledButton.tonal(onPressed: action!.$2, child: Text(action!.$1)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Grey shapes of the current layout while the first page loads (one shared
/// shimmer ticker).
class _Skeleton extends StatelessWidget {
  final ListDisplay display;
  const _Skeleton({required this.display});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget box(double? w, double h, [double r = 6]) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(r)),
        );
    if (display.isGrid) {
      return ShimmerColor(
        GridView.builder(
          primary: false,
          physics: const NeverScrollableScrollPhysics(),
          padding: listGridPadding(display.subType, top: 8),
          gridDelegate: listGridDelegate(
            display,
            textScaler: MediaQuery.textScalerOf(context),
          ),
          itemCount: display.gridColumns * 4,
          itemBuilder: (_, __) => DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
      );
    }
    final compact = display.subType == DisplaySubType.compact;
    final extent = listRowExtent(display.subType);
    return ShimmerColor(
      ListView.builder(
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        itemExtent: extent,
        itemCount: 10,
        itemBuilder: (_, __) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              box(compact ? 36 : extent * 0.66, compact ? 48 : extent - 16, 8),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    box(120, 12),
                    const SizedBox(height: 8),
                    box(double.infinity, 14),
                    if (!compact) ...[
                      const SizedBox(height: 8),
                      box(160, 12),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
