import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/relations/kitsu_relations_routes.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_relations_service.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';
import 'package:mywatchlist/widgets/Kitsu/relations/kitsu_relations_helpers.dart';
import 'package:mywatchlist/widgets/Kitsu/relations/kitsu_relations_progress_card.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/relations/relations_painters.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:share_plus/share_plus.dart';

/// "Watch order", or "Reading order" for the manga and novels.
String kitsuOrderTitle(KitsuRelationKind kind) =>
    kind == KitsuRelationKind.manga ? S.current.Rel_Read_Order : S.current.Rel_Watch_Order;

/// The watch order as shareable text: its name, then each main entry numbered with its
/// format and year, then [url].
String kitsuWatchOrderText(KitsuWatchOrder order, {required String url}) {
  final lines = <String>[
    '${kitsuOrderTitle(order.kind)} · ${order.franchiseTitle}',
    '',
    for (var i = 0; i < order.mainStory.length; i++)
      '${i + 1}. ${order.mainStory[i].title} (${kitsuMetaSubtitle(order.mainStory[i])})',
    '',
    url,
  ];
  return lines.join('\n');
}

/// The watch order of a Kitsu franchise (the layout of `RelationsTimelineScreen`):
/// the main story in release order with its detours (side stories, spin-offs, recaps…) folded
/// between the entries, the franchise's progress from the user's Kitsu library, a status button
/// per title (the Kitsu edit sheet), and tab pills when the franchise has several media types (anime,
/// then manga and novels as adaptations). The app bar opens the relation graph, built from the same titles.
class KitsuWatchOrderScreen extends StatefulWidget {
  /// The opened title ([kitsuRelationUid]: Kitsu id and media type).
  final int mediaId;

  /// Shown while the franchise loads.
  final String? title;

  final KitsuRelationsLinks links;

  /// The opened title is a manga (the words while the franchise loads).
  final bool manga;

  const KitsuWatchOrderScreen({
    super.key,
    required this.mediaId,
    this.title,
    this.links = const KitsuRelationsLinks(),
    this.manga = false,
  });

  @override
  State<KitsuWatchOrderScreen> createState() => _KitsuWatchOrderScreenState();
}

enum _LoadState { loading, ready, empty, failed, rateLimited }

class _KitsuWatchOrderScreenState extends State<KitsuWatchOrderScreen> {
  static const double _kMaxContentWidth = 720.0;

  final ScrollController _scrollController = ScrollController();
  final FocusNode _topFocusNode = FocusNode(debugLabel: 'kitsu_watch_order_top');
  final Map<KitsuRelationKind, Set<String>> _expanded = {};
  final ValueNotifier<bool> _showScrollTop = ValueNotifier<bool>(false);

  KitsuFranchiseGraph? _graph;
  _LoadState _state = _LoadState.loading;
  KitsuRelationKind _active = KitsuRelationKind.anime;
  final Map<KitsuRelationKind, KitsuWatchProgress> _progress = {};
  double _lastHeaderSnapExtent = 0.0;
  KitsuRelationStatuses _lists = KitsuRelationStatuses.empty;

  /// The user's lists were read (the graph reads them itself until then).
  bool _listsLoaded = false;

  /// A forced walk is running over the franchise shown (the notice's Retry waits on it).
  bool _reloading = false;

  KitsuRelationsService get _service => widget.links.service;

  /// The running walk of the opened title: what it knows so far shows after each answer.
  ValueListenable<KitsuFranchiseGraph?>? _live;

  /// The titles the user's statuses were read for (again when the walk brings new ones).
  Set<int>? _listIds;

  Set<String> _expandedFor(KitsuRelationKind kind) => _expanded.putIfAbsent(kind, () => <String>{});

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_syncScrollTopVisibility);
    final cached = _service.peek(widget.mediaId);
    if (cached != null) {
      _show(cached, notify: false);
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _live?.removeListener(_onLive);
    _scrollController.removeListener(_syncScrollTopVisibility);
    _scrollController.dispose();
    _showScrollTop.dispose();
    _topFocusNode.dispose();
    super.dispose();
  }

  void _show(KitsuFranchiseGraph graph, {bool notify = true}) {
    void apply() {
      final first = _graph == null;
      _graph = graph;
      _state = graph.nodes.isEmpty ? _LoadState.empty : _LoadState.ready;
      final kinds = graph.kinds;
      if (first || !kinds.contains(_active)) {
        // First show: the tab of the opened title (the walked media type).
        _active = graph.nodes[widget.mediaId]?.kind ?? graph.rootKind;
        if (!kinds.contains(_active) && kinds.isNotEmpty) _active = kinds.first;
      }
      _progress.clear();
      final order = graph.orderFor(_active, focusId: widget.mediaId);
      _autoExpandCurrentDetour(order);
    }

    notify ? setState(apply) : apply();
    // A running walk shows again after each answer: the statuses are read once it is over
    // (the list status cache answers without a request; only the titles it does not know are
    // asked), and again when a later graph brings titles not read yet.
    if (graph.inProgress) return;
    final ids = graph.nodes.keys.toSet();
    if (_listIds == null || !_listIds!.containsAll(ids)) {
      _listIds = ids;
      unawaited(_loadLists(graph));
    }
  }

  /// A new answer of the running walk (shown until the whole franchise is there).
  void _onLive() {
    final partial = _live?.value;
    if (!mounted || partial == null || partial.nodes.isEmpty) return;
    if (_graph != null && !_graph!.inProgress) return;
    _show(partial);
  }

  Future<void> _loadLists(KitsuFranchiseGraph graph) async {
    final lists = await widget.links.statuses(graph);
    if (!mounted || _listIds == null || !_listIds!.containsAll(graph.nodes.keys)) return;
    setState(() {
      _lists = lists;
      _listsLoaded = true;
      _progress.clear();
    });
  }

  /// Opened from a detour: its branch starts expanded so the title shows at once.
  void _autoExpandCurrentDetour(KitsuWatchOrder order) {
    final expanded = _expandedFor(order.kind);
    for (final group in order.detourGroups) {
      if (group.entries.any((e) => e.id == widget.mediaId)) expanded.add(group.id);
    }
  }

  ListEntryView? _statusOf(KitsuRelationEntry entry) => _lists.of(entry);

  KitsuWatchProgress _progressFor(KitsuWatchOrder order) =>
      _progress[order.kind] ??= computeKitsuProgress(order, statusOf: _statusOf);

  void _syncScrollTopVisibility() {
    final showTop = _scrollController.hasClients && _scrollController.offset > 260;
    if (showTop != _showScrollTop.value) _showScrollTop.value = showTop;
  }

  Future<void> _load({bool force = false}) async {
    if (_reloading) return;
    if (_graph == null) {
      setState(() => _state = _LoadState.loading);
    } else {
      setState(() => _reloading = true);
    }
    final live = _service.liveOf(widget.mediaId);
    if (!identical(live, _live)) {
      _live?.removeListener(_onLive);
      _live = live..addListener(_onLive);
    }
    // Another screen's walk of the same title may be running already.
    if (_graph == null) _onLive();
    try {
      final graph = await _service.load(widget.mediaId, force: force);
      if (!mounted) return;
      if (graph == null || graph.nodes.isEmpty) {
        setState(() {
          _graph = null;
          _state = _LoadState.empty;
        });
      } else {
        _show(graph);
      }
    } on KitsuRelationsRateLimited {
      if (mounted && (_graph == null || _graph!.inProgress)) {
        setState(() {
          _graph = null;
          _state = _LoadState.rateLimited;
        });
      }
    } catch (_) {
      if (mounted && (_graph == null || _graph!.inProgress)) {
        setState(() {
          _graph = null;
          _state = _LoadState.failed;
        });
      }
    } finally {
      _live?.removeListener(_onLive);
      _live = null;
      if (mounted && _reloading) setState(() => _reloading = false);
    }
  }

  void _openEntry(KitsuRelationEntry entry) {
    if (entry.id == widget.mediaId) {
      Navigator.of(context).maybePop();
      return;
    }
    widget.links.open(context, entry);
  }

  /// The status button: the Kitsu edit sheet of the title (in the library or not); it reads
  /// the user's entry first, and nothing is written before the user saves in it.
  Future<void> _statusTap(KitsuRelationEntry entry) => _editEntry(entry);

  Future<void> _editEntry(KitsuRelationEntry entry) async {
    HapticFeedback.selectionClick();
    final saved = await widget.links.edit(context, entry);
    if (!mounted || saved == null) return;
    setState(() {
      _lists = _lists.withResult(saved);
      _progress.clear();
    });
  }

  void _toggleAllDetours(KitsuWatchOrder order) {
    final groups = order.detourGroups;
    if (groups.isEmpty) return;
    HapticFeedback.selectionClick();
    final expandedSet = _expandedFor(order.kind);
    final allExpanded = groups.every((g) => expandedSet.contains(g.id));
    setState(() {
      if (allExpanded) {
        expandedSet.clear();
      } else {
        expandedSet.addAll(groups.map((g) => g.id));
      }
    });
  }

  void _selectKind(KitsuRelationKind kind) {
    if (_active == kind) return;
    HapticFeedback.selectionClick();
    setState(() => _active = kind);
    if (_scrollController.hasClients) {
      final current = _scrollController.offset;
      final snap = _lastHeaderSnapExtent;
      final target = (snap > 0 && current >= snap) ? snap : 0.0;
      if ((current - target).abs() > 0.5) _scrollController.jumpTo(target);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncScrollTopVisibility();
    });
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    if (_topFocusNode.canRequestFocus) _topFocusNode.requestFocus();
    _scrollController.animateTo(0, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  /// Shares the main story of [order] as text, with the Kitsu page of the opened title.
  void _share(KitsuWatchOrder order) {
    final url = KitsuMediaFormat.pageUrl(
        kitsuRelationKindOf(widget.mediaId).media, '${kitsuRelationIdOf(widget.mediaId)}');
    unawaited(Share.share(kitsuWatchOrderText(order, url: url)));
  }

  void _openGraph() => openKitsuRelationGraph(
        context,
        mediaId: widget.mediaId,
        title: widget.title,
        statuses: _listsLoaded ? _lists : null,
        links: widget.links,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final graph = _graph;
    final s = S.current;

    if (_state != _LoadState.ready || graph == null) {
      return FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: cs.surface,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            automaticallyImplyLeading: false,
            leadingWidth: 56,
            leading: Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: Center(
                child: _CircleActionButton(
                  focusNode: _topFocusNode,
                  icon: Icons.chevron_left_rounded,
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
          ),
          body: switch (_state) {
            _LoadState.loading => ValueListenableBuilder<int>(
                valueListenable: _service.progressOf(widget.mediaId),
                builder: (context, found, _) => _TimelineLoadingView(
                  title: kitsuOrderTitle(widget.manga ? KitsuRelationKind.manga : KitsuRelationKind.anime),
                  manga: widget.manga,
                  subtitle: widget.title,
                  foundCount: found,
                ),
              ),
            _LoadState.empty => _EmptyMessage(icon: Icons.account_tree_outlined, message: s.No_results_found),
            _LoadState.rateLimited => _EmptyMessage(
                icon: Icons.hourglass_empty,
                message: s.Kre_Rate_Limited_Root,
                onRetry: () => _load(force: true),
              ),
            _ => _EmptyMessage(
                icon: Icons.cloud_off_outlined,
                message: s.Couldnt_connect_network,
                onRetry: () => _load(force: true),
              ),
          },
        ),
      );
    }

    final kinds = graph.kinds;
    final hasTabs = kinds.length > 1;
    final order = graph.orderFor(_active, focusId: widget.mediaId);
    final seriesTitle = order.franchiseTitle.isNotEmpty ? order.franchiseTitle : (widget.title ?? '');
    final headerTitle = kitsuOrderTitle(order.kind);
    final pinnedTitle = seriesTitle.isNotEmpty ? seriesTitle : headerTitle;

    final expandedSet = _expandedFor(order.kind);
    final detourGroups = order.detourGroups;
    final canToggleDetours = detourGroups.isNotEmpty;
    final allDetoursExpanded = canToggleDetours && detourGroups.every((g) => expandedSet.contains(g.id));

    final yearSpan = kitsuYearSpan(order);
    final headerMetaParts = <String>[
      if (yearSpan != null) yearSpan,
      s.Rel_Entries_Count(order.totalCount),
    ];

    final textScaler = MediaQuery.textScalerOf(context);
    final textScale14 = textScaler.scale(14.0);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compactWidth = screenWidth < 360 || (screenWidth < 400 && textScale14 > 20.0);

    final titleH = textScaler.scale(24.0) * 1.25;
    final seriesH = seriesTitle.isNotEmpty ? (4.0 + textScaler.scale(14.0) * 1.35) : 0.0;
    final metaH = 2.0 + textScaler.scale(12.0) * 1.35;
    final headerContentH = 4.0 + titleH + seriesH + metaH + 14.0;
    final pillVisualH = textScaler.scale(14.0) * 1.45 + 14.0;
    final mediaTabsHeight = (pillVisualH > 48.0 ? pillVisualH : 48.0) + 5.0;
    final bottomHeight = hasTabs ? mediaTabsHeight : 1.0;
    final expandedHeight = kToolbarHeight + headerContentH + bottomHeight;
    _lastHeaderSnapExtent = headerContentH;

    final progress = _progressFor(order);
    final neutralLine = cs.outlineVariant.withValues(alpha: 0.5);
    final completedLine = cs.onSurface.withValues(alpha: 0.55);
    final rows = _buildTimelineDescriptors(order, neutralLine: neutralLine, completedLine: completedLine);
    final notice = graph.inProgress
        ? s.Rel_Found_Titles(graph.nodes.length)
        : graph.rateLimited
        ? s.Kre_Rate_Limited
        : graph.failed
            ? s.Kre_Partial_Failed
            : graph.bounded
                ? s.Kre_Bounded(graph.nodes.length)
                : null;
    final canRetry = graph.rateLimited || graph.failed;

    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Scaffold(
        body: FocusTraversalOrder(
          order: const NumericFocusOrder(1),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final horizontalMargin = constraints.maxWidth > _kMaxContentWidth
                  ? (constraints.maxWidth - _kMaxContentWidth) / 2
                  : 0.0;

              return CustomScrollView(
                controller: _scrollController,
                slivers: [
                  SliverAppBar(
                    pinned: true,
                    elevation: 0,
                    scrolledUnderElevation: 0,
                    backgroundColor: cs.surface,
                    surfaceTintColor: Colors.transparent,
                    automaticallyImplyLeading: false,
                    centerTitle: true,
                    leadingWidth: 56,
                    titleSpacing: 16,
                    expandedHeight: expandedHeight,
                    leading: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 8),
                      child: Center(
                        child: _CircleActionButton(
                          focusNode: _topFocusNode,
                          icon: Icons.chevron_left_rounded,
                          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ),
                    ),
                    title: _CollapsedSliverTitle(title: pinnedTitle),
                    actions: [
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: _CircleActionButton(
                          icon: Icons.share_outlined,
                          tooltip: order.kind == KitsuRelationKind.manga ? s.Kre_Share_Read_Order : s.Kre_Share_Order,
                          onPressed: () => _share(order),
                        ),
                      ),
                      if (graph.edges.isNotEmpty)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: _CircleActionButton(
                            icon: Icons.account_tree_outlined,
                            tooltip: s.Rg_Graph,
                            onPressed: _openGraph,
                          ),
                        ),
                      if (canToggleDetours)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: _CircleActionButton(
                            icon: allDetoursExpanded ? Icons.unfold_less_rounded : Icons.unfold_more_rounded,
                            tooltip: allDetoursExpanded ? s.Rel_Collapse_Detours : s.Rel_Expand_Detours,
                            onPressed: () => _toggleAllDetours(order),
                          ),
                        ),
                    ],
                    flexibleSpace: FlexibleSpaceBar(
                      collapseMode: CollapseMode.pin,
                      background: _ExpandedOrderHeader(
                        headerTitle: headerTitle,
                        seriesTitle: seriesTitle,
                        metaText: headerMetaParts.join(' · '),
                        horizontalMargin: horizontalMargin,
                        bottomReserved: bottomHeight,
                      ),
                    ),
                    bottom: hasTabs
                        ? PreferredSize(
                            preferredSize: Size.fromHeight(mediaTabsHeight),
                            child: _MediaTabPillsBar(
                              kinds: kinds,
                              active: _active,
                              horizontalMargin: horizontalMargin,
                              onSelected: _selectKind,
                            ),
                          )
                        : const PreferredSize(
                            preferredSize: Size.fromHeight(1),
                            child: _CollapsedHairlineDivider(),
                          ),
                  ),
                  if (notice != null)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16 + horizontalMargin, 8, 16 + horizontalMargin, 0),
                        child: _PartialNotice(
                          text: notice,
                          onRetry: !canRetry || _reloading ? null : () => _load(force: true),
                          busy: _reloading || graph.inProgress,
                          neutral: graph.inProgress,
                        ),
                      ),
                    ),
                  if (order.mainStory.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16 + horizontalMargin, 8, 16 + horizontalMargin, 10),
                        child: KitsuRelationsProgressCard(
                          order: order,
                          progress: progress,
                          statusOf: _statusOf,
                          onOpenEntry: _openEntry,
                        ),
                      ),
                    ),
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: horizontalMargin),
                    sliver: SliverList.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, index) => _buildTimelineRow(
                        context,
                        rows[index],
                        kind: order.kind,
                        compactWidth: compactWidth,
                      ),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 84)),
                ],
              );
            },
          ),
        ),
        floatingActionButton: ValueListenableBuilder<bool>(
          valueListenable: _showScrollTop,
          builder: (context, showTop, _) {
            if (!showTop) return const SizedBox.shrink();
            return FocusTraversalOrder(
              order: const NumericFocusOrder(2),
              child: FloatingActionButton.small(
                shape: const CircleBorder(),
                backgroundColor: cs.surfaceContainerHighest,
                foregroundColor: cs.onSurface,
                elevation: 2,
                tooltip: s.Rel_Scroll_Top,
                onPressed: _scrollToTop,
                child: const Icon(Icons.arrow_upward_rounded, size: 20),
              ),
            );
          },
        ),
      ),
    );
  }

  List<_TimelineRowDescriptor> _buildTimelineDescriptors(
    KitsuWatchOrder order, {
    required Color neutralLine,
    required Color completedLine,
  }) {
    final rows = <_TimelineRowDescriptor>[];
    final items = order.items;
    final n = items.length;
    if (n == 0) return rows;
    final expandedSet = _expandedFor(order.kind);

    // One reverse pass: each main entry's status, and whether the next main entry is done.
    final statuses = List<ListEntryView?>.filled(n, null);
    final nextMainDone = List<bool>.filled(n, false);
    var runningNextDone = false;
    for (var i = n - 1; i >= 0; i--) {
      nextMainDone[i] = runningNextDone;
      final item = items[i];
      if (item is KitsuTimelineMain) {
        final st = _statusOf(item.entry);
        statuses[i] = st;
        runningNextDone = kitsuIsCompleted(st);
      }
    }

    var prevMainDone = false;
    for (var i = 0; i < n; i++) {
      final item = items[i];
      final hasPrev = i > 0;
      final hasNext = i < n - 1;
      final prevDone = prevMainDone;
      final nextDone = nextMainDone[i];
      switch (item) {
        case KitsuTimelineMain():
          final status = statuses[i];
          final isDone = kitsuIsCompleted(status);
          rows.add(_MainRowDescriptor(
            entry: item.entry,
            orderNumber: item.mainIndex + 1,
            drawTop: hasPrev,
            drawBottom: hasNext,
            topDashed: item.upcoming,
            bottomDashed: item.upcoming,
            topLineColor: (prevDone && isDone) ? completedLine : neutralLine,
            bottomLineColor: (isDone && nextDone) ? completedLine : neutralLine,
            status: status,
          ));
          prevMainDone = isDone;
        case KitsuTimelineDetour():
          rows.add(_DetourBranchRowDescriptor(
            group: item.group,
            expanded: expandedSet.contains(item.group.id),
            spineColor: (prevDone && nextDone) ? completedLine : neutralLine,
            drawTop: hasPrev,
            drawBottom: hasNext,
          ));
        case KitsuTimelineToday():
          rows.add(_DateDividerRowDescriptor(
            now: item.now,
            topLineColor: neutralLine,
            bottomLineColor: neutralLine,
            drawTop: hasPrev,
            drawBottom: hasNext,
          ));
      }
    }
    return rows;
  }

  Widget _buildTimelineRow(
    BuildContext context,
    _TimelineRowDescriptor row, {
    required KitsuRelationKind kind,
    required bool compactWidth,
  }) {
    final canEdit = widget.links.canEdit;
    switch (row) {
      case _MainRowDescriptor():
        final entry = row.entry;
        return _TimelineMainRow(
          key: ValueKey('main-${kind.name}-${entry.id}'),
          entry: entry,
          orderNumber: row.orderNumber,
          compactWidth: compactWidth,
          drawTop: row.drawTop,
          drawBottom: row.drawBottom,
          topDashed: row.topDashed,
          bottomDashed: row.bottomDashed,
          topLineColor: row.topLineColor,
          bottomLineColor: row.bottomLineColor,
          status: row.status,
          isCurrent: entry.id == widget.mediaId,
          onTap: () => _openEntry(entry),
          onEdit: canEdit ? () => _editEntry(entry) : null,
          onStatusTap: canEdit ? () => _statusTap(entry) : null,
        );
      case _DetourBranchRowDescriptor():
        final group = row.group;
        final expandedSet = _expandedFor(kind);
        return _TimelineDetourBranch(
          key: ValueKey('detour-branch-${kind.name}-${group.id}'),
          group: group,
          category: kind.category,
          compactWidth: compactWidth,
          expanded: row.expanded,
          spineColor: row.spineColor,
          drawTop: row.drawTop,
          drawBottom: row.drawBottom,
          statusOf: _statusOf,
          canEdit: canEdit,
          onToggle: () {
            HapticFeedback.selectionClick();
            setState(() {
              if (!expandedSet.add(group.id)) expandedSet.remove(group.id);
            });
          },
          onOpenEntry: _openEntry,
          onEditEntry: _editEntry,
          onStatusEntry: _statusTap,
        );
      case _DateDividerRowDescriptor():
        return _DateDividerRow(
          now: row.now,
          topLineColor: row.topLineColor,
          bottomLineColor: row.bottomLineColor,
          drawTop: row.drawTop,
          drawBottom: row.drawBottom,
        );
    }
  }
}

/// A strip above a franchise that loaded only in part.
class _PartialNotice extends StatelessWidget {
  final String text;
  final VoidCallback? onRetry;

  /// A retry is running.
  final bool busy;

  /// The walk is still running (progress, not a warning).
  final bool neutral;

  const _PartialNotice({required this.text, this.onRetry, this.busy = false, this.neutral = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final warning = AppColors.of(context).warning;
    final background = neutral ? cs.surfaceContainerHigh : warning.container;
    final foreground = neutral ? cs.onSurfaceVariant : warning.onContainer;
    return Semantics(
      liveRegion: neutral,
      child: DecoratedBox(
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              Icon(neutral ? Icons.travel_explore_outlined : Icons.info_outline, size: 20, color: foreground),
              const SizedBox(width: 12),
              Expanded(
                child: Text(text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: foreground)),
              ),
              if (busy)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 12),
                  child: SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: foreground),
                  ),
                )
              else if (onRetry != null)
                TextButton(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(foregroundColor: foreground),
                  child: Text(S.current.Rg_Retry),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fades the single-line franchise title into the pinned `SliverAppBar` right
/// as the expanded header collapses and the tab pills snap into place.
class _CollapsedSliverTitle extends StatelessWidget {
  final String title;

  const _CollapsedSliverTitle({required this.title});

  @override
  Widget build(BuildContext context) {
    final settings =
        context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final collapsed =
        settings != null && settings.currentExtent <= settings.minExtent + 12.0;
    final theme = Theme.of(context);

    return ExcludeSemantics(
      excluding: !collapsed,
      child: AnimatedOpacity(
        opacity: collapsed ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: 19,
            fontWeight: FontWeight.w400,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}

/// Un-sandwiched expanded Watch/Reading Order header rendered inside
/// `SliverAppBar.flexibleSpace`. Fades out smoothly as it collapses.
class _ExpandedOrderHeader extends StatelessWidget {
  final String headerTitle;
  final String seriesTitle;
  final String metaText;
  final double horizontalMargin;
  final double bottomReserved;

  const _ExpandedOrderHeader({
    required this.headerTitle,
    required this.seriesTitle,
    required this.metaText,
    required this.horizontalMargin,
    required this.bottomReserved,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final topInset = MediaQuery.paddingOf(context).top;
    final settings =
        context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    double opacity = 1.0;
    if (settings != null && settings.maxExtent > settings.minExtent) {
      final t = (settings.currentExtent - settings.minExtent) /
          (settings.maxExtent - settings.minExtent);
      opacity = ((t - 0.15) / 0.85).clamp(0.0, 1.0);
    }

    return ColoredBox(
      color: cs.surface,
      child: ClipRect(
        child: Align(
          alignment: AlignmentDirectional.bottomStart,
          child: Opacity(
            opacity: opacity,
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                16 + horizontalMargin,
                topInset + kToolbarHeight + 4,
                16 + horizontalMargin,
                bottomReserved + 12,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      headerTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontSize: 24,
                        fontWeight: FontWeight.w400,
                        height: 1.2,
                      ),
                    ),
                  ),
                  if (seriesTitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      seriesTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w400,
                        height: 1.3,
                      ),
                    ),
                  ],
                  if (metaText.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      metaText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w400,
                        height: 1.3,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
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

/// Pinned borderless tab pills (Anime / Manga) under the app bar when the
/// franchise has several kinds.
class _MediaTabPillsBar extends StatelessWidget {
  final List<KitsuRelationKind> kinds;
  final KitsuRelationKind active;
  final double horizontalMargin;
  final ValueChanged<KitsuRelationKind> onSelected;

  const _MediaTabPillsBar({
    required this.kinds,
    required this.active,
    required this.horizontalMargin,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.fromLTRB(
            16 + horizontalMargin,
            2,
            16 + horizontalMargin,
            2,
          ),
          child: Row(
            children: [
              for (var i = 0; i < kinds.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                _MediaTabPill(
                  label: kitsuKindLabel(kinds[i]),
                  selected: active == kinds[i],
                  onTap: () => onSelected(kinds[i]),
                ),
              ],
            ],
          ),
        ),
        const _CollapsedHairlineDivider(),
      ],
    );
  }
}

class _MediaTabPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _MediaTabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        containedInkWell: true,
        highlightShape: BoxShape.rectangle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 64),
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
              decoration: ShapeDecoration(
                color: selected
                    ? cs.secondaryContainer
                    : cs.surfaceContainerHigh,
                shape: const StadiumBorder(),
              ),
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: selected
                      ? cs.onSecondaryContainer
                      : cs.onSurfaceVariant,
                  fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CollapsedHairlineDivider extends StatelessWidget {
  const _CollapsedHairlineDivider();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final settings =
        context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final collapsed =
        settings != null && settings.currentExtent <= settings.minExtent + 12.0;

    return AnimatedOpacity(
      opacity: collapsed ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 180),
      child: Divider(
        height: 1,
        thickness: 1,
        color: cs.outlineVariant.withValues(alpha: 0.3),
      ),
    );
  }
}

sealed class _TimelineRowDescriptor {
  const _TimelineRowDescriptor();
}

final class _MainRowDescriptor extends _TimelineRowDescriptor {
  final KitsuRelationEntry entry;
  final int orderNumber;
  final bool drawTop;
  final bool drawBottom;
  final bool topDashed;
  final bool bottomDashed;
  final Color topLineColor;
  final Color bottomLineColor;
  final ListEntryView? status;

  const _MainRowDescriptor({
    required this.entry,
    required this.orderNumber,
    required this.drawTop,
    required this.drawBottom,
    required this.topDashed,
    required this.bottomDashed,
    required this.topLineColor,
    required this.bottomLineColor,
    required this.status,
  });
}

final class _DetourBranchRowDescriptor extends _TimelineRowDescriptor {
  final KitsuDetourGroup group;
  final bool expanded;
  final Color spineColor;
  final bool drawTop;
  final bool drawBottom;

  const _DetourBranchRowDescriptor({
    required this.group,
    required this.expanded,
    required this.spineColor,
    required this.drawTop,
    required this.drawBottom,
  });
}

final class _DateDividerRowDescriptor extends _TimelineRowDescriptor {
  final DateTime now;
  final Color topLineColor;
  final Color bottomLineColor;
  final bool drawTop;
  final bool drawBottom;

  const _DateDividerRowDescriptor({
    required this.now,
    required this.topLineColor,
    required this.bottomLineColor,
    required this.drawTop,
    required this.drawBottom,
  });
}

/// Borderless circular 40×40 tonal icon button backed by a full 48×48 touch
/// target and single non-duplicated accessibility label.
class _CircleActionButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  const _CircleActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.focusNode,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return IconButton(
      focusNode: focusNode,
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: cs.surfaceContainerHigh.withValues(alpha: 0.85),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 21, color: cs.onSurface),
      ),
    );
  }
}

/// Main timeline row featuring a status-aware spine node, clean borderless
/// poster, normal-weight title, metadata with release year, and Comfortable
/// List circular status button wrapped inside the card's tap highlight.
class _TimelineMainRow extends StatelessWidget {
  final KitsuRelationEntry entry;
  final int orderNumber;
  final bool compactWidth;
  final bool drawTop;
  final bool drawBottom;
  final bool topDashed;
  final bool bottomDashed;
  final Color topLineColor;
  final Color bottomLineColor;
  final ListEntryView? status;
  final bool isCurrent;
  final VoidCallback onTap;
  final VoidCallback? onEdit;

  /// The status button ([onEdit] when null).
  final VoidCallback? onStatusTap;

  const _TimelineMainRow({
    super.key,
    required this.entry,
    required this.orderNumber,
    required this.compactWidth,
    required this.drawTop,
    required this.drawBottom,
    required this.topDashed,
    required this.bottomDashed,
    required this.topLineColor,
    required this.bottomLineColor,
    required this.status,
    this.isCurrent = false,
    required this.onTap,
    this.onEdit,
    this.onStatusTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final textDirection = Directionality.of(context);
    final coverW = compactWidth ? 46.0 : 54.0;
    final coverH = compactWidth ? 66.0 : 76.0;

    final st = status?.status;
    final isWatching = kitsuIsWatching(status);
    final isCompleted = st == ListEntryStatus.completed && !isWatching;
    final isPlanned = st == ListEntryStatus.planned;
    final isOnHold = st == ListEntryStatus.onHold;
    final isDropped = st == ListEntryStatus.dropped;
    final isFilled = isCompleted;

    final nodeColor =
        isFilled ? cs.onSurface : cs.onSurfaceVariant.withValues(alpha: 0.72);
    final nodeGlyphColor = isFilled ? cs.surface : cs.onSurfaceVariant;
    final displayTitle = entry.title;
    final subtitle = kitsuMetaSubtitle(entry, includeRelationType: entry.relationType != null);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: kRelationsRailOuterPad),
          SizedBox(
            width: kRelationsSpineWidth,
            child: CustomPaint(
              painter: TimelineMainNodePainter(
                orderNumber: orderNumber,
                textDirection: textDirection,
                topLineColor: topLineColor,
                bottomLineColor: bottomLineColor,
                nodeColor: nodeColor,
                glyphColor: nodeGlyphColor,
                currentRingColor: cs.onSurface,
                isCurrent: isCurrent,
                isCompleted: isCompleted,
                isWatching: isWatching,
                isPlanned: isPlanned,
                isOnHold: isOnHold,
                isDropped: isDropped,
                drawTop: drawTop,
                drawBottom: drawBottom,
                topDashed: topDashed,
                bottomDashed: bottomDashed,
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(2, 4, 12, 4),
              child: Material(
                type: MaterialType.transparency,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onTap,
                  onLongPress: onEdit,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 4, 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        AppImage(
                          url: entry.posterUrl,
                          width: coverW,
                          height: coverH,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                displayTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w400,
                                  height: 1.25,
                                  color: cs.onSurface,
                                ),
                              ),
                              if (subtitle.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    fontWeight: FontWeight.w400,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (onEdit != null) ...[
                          const SizedBox(width: 6),
                          _ComfortableStatusButton(
                            status: status,
                            entryTitle: displayTitle,
                            onPressed: onStatusTap ?? onEdit!,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Collapsible detour group with stacked mini-poster previews when collapsed
/// (straight spine tick mark, no chevron), zero header chrome when expanded
/// (smaller detour posters, straight spine ticks, minimal "Hide detours"
/// footer), and a coordinated 2D poster flight transition between the stacked
/// previews and the first up-to-3 expanded row posters.
class _TimelineDetourBranch extends StatefulWidget {
  final KitsuDetourGroup group;
  final String category;
  final bool compactWidth;
  final bool expanded;
  final Color spineColor;
  final bool drawTop;
  final bool drawBottom;
  final KitsuStatusOf statusOf;
  final VoidCallback onToggle;
  final void Function(KitsuRelationEntry) onOpenEntry;
  final void Function(KitsuRelationEntry) onEditEntry;

  /// The status button of an entry ([onEditEntry] when null).
  final void Function(KitsuRelationEntry)? onStatusEntry;

  /// The list editor opens on a long press (signed in).
  final bool canEdit;

  const _TimelineDetourBranch({
    super.key,
    required this.group,
    required this.category,
    required this.compactWidth,
    required this.expanded,
    required this.spineColor,
    required this.drawTop,
    required this.drawBottom,
    required this.statusOf,
    required this.onToggle,
    required this.onOpenEntry,
    required this.onEditEntry,
    this.onStatusEntry,
    required this.canEdit,
  });

  @override
  State<_TimelineDetourBranch> createState() => _TimelineDetourBranchState();
}

class _TimelineDetourBranchState extends State<_TimelineDetourBranch>
    with SingleTickerProviderStateMixin {
  static const Duration _kFlightDuration = Duration(milliseconds: 320);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _kFlightDuration,
    value: widget.expanded ? 1.0 : 0.0,
  );

  // The fades of the flight, driven by the controller: the rows under the flying posters are
  // built once per flight and only repainted, never rebuilt, on each frame.
  late final Animation<double> _contentFade =
      CurvedAnimation(parent: _controller, curve: const Interval(0.25, 1.0));
  late final Animation<double> _extraRowsFade =
      CurvedAnimation(parent: _controller, curve: const Interval(0.35, 1.0));
  late final Animation<double> _collapsedFade =
      ReverseAnimation(CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.35)));

  /// Built on the first frame of a flight, reused by the next ones (reset by [build]).
  Widget? _flightExpanded;
  Widget? _flightCollapsed;
  Color? _flightGroupTick;
  List<Color>? _flightTickColors;

  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _expandedColumnKey = GlobalKey();
  final List<GlobalKey> _expandedPosterKeys =
      List<GlobalKey>.generate(3, (_) => GlobalKey());
  late List<GlobalKey> _expandedRowKeys = List<GlobalKey>.generate(
    widget.group.entries.length,
    (_) => GlobalKey(),
  );

  double? _capturedCollapsedHeight;
  double? _capturedExpandedHeight;
  List<Rect?> _capturedEndRects = List<Rect?>.filled(3, null);
  List<double?> _capturedTickYs = const [];
  bool _captureScheduled = false;

  // Shared ImageProviders decoded once at expanded poster size (`_coverW × _coverH`)
  // and reused across collapsed previews, flying posters, and expanded rows so
  // the 2D flight never triggers mid-animation decode bucket cache misses.
  List<ImageProvider?> _posterProviders = const [];
  double? _providerDpr;
  double? _providerCoverW;
  double? _providerCoverH;
  List<String?> _providerUrls = const [];

  double get _coverW => widget.compactWidth ? 38.0 : 44.0;
  double get _coverH => widget.compactWidth ? 54.0 : 62.0;
  double get _thumbW => (_coverW * 0.55).roundToDouble();
  double get _thumbH => (_thumbW * 1.4).roundToDouble();

  int get _previewCount => widget.group.entries.length.clamp(0, 3);

  double get _fanStep => _previewCount > 1
      ? ((_coverW - _thumbW) / (_previewCount - 1)).clamp(0.0, 12.0)
      : 0.0;

  double get _fanTotalW =>
      _previewCount > 0 ? _thumbW + (_previewCount - 1) * _fanStep : _coverW;

  double get _fanOffset => ((_coverW - _fanTotalW) / 2.0).clamp(0.0, _coverW);

  double get _estimatedRowH => _coverH + 20.0;
  double get _estimatedFooterH => 50.0;
  double get _estimatedCollapsedH => 56.0;

  void _syncPosterProviders(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final w = _coverW;
    final h = _coverH;
    final count = _previewCount;
    final urls = [
      for (var i = 0; i < count; i++) widget.group.entries[i].posterUrl,
    ];
    if (_providerDpr == dpr &&
        _providerCoverW == w &&
        _providerCoverH == h &&
        _providerUrls.length == urls.length) {
      var same = true;
      for (var i = 0; i < urls.length; i++) {
        if (_providerUrls[i] != urls[i]) {
          same = false;
          break;
        }
      }
      if (same) return;
    }
    _providerDpr = dpr;
    _providerCoverW = w;
    _providerCoverH = h;
    _providerUrls = urls;
    _posterProviders = [
      for (final url in urls)
        (url != null && url.isNotEmpty)
            ? AppImage.provider(
                url,
                logicalWidth: w,
                logicalHeight: h,
                devicePixelRatio: dpr,
                fit: BoxFit.cover,
              )
            : null,
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPosterProviders(context);
  }

  @override
  void didUpdateWidget(covariant _TimelineDetourBranch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.group.entries.length != widget.group.entries.length) {
      _expandedRowKeys = List<GlobalKey>.generate(
        widget.group.entries.length,
        (_) => GlobalKey(),
      );
    }
    if (oldWidget.compactWidth != widget.compactWidth ||
        oldWidget.group.entries.length != widget.group.entries.length) {
      _capturedCollapsedHeight = null;
      _capturedExpandedHeight = null;
      _capturedEndRects = List<Rect?>.filled(3, null);
      _capturedTickYs = const [];
    }
    _syncPosterProviders(context);
    if (oldWidget.expanded != widget.expanded) {
      _captureCurrentGeometry();
      final disableAnimations =
          MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (disableAnimations) {
        _controller.value = widget.expanded ? 1.0 : 0.0;
      } else if (widget.expanded) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  void _captureCurrentGeometry() {
    final stackBox =
        _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || !stackBox.hasSize) return;

    if (_controller.isDismissed) {
      _capturedCollapsedHeight = stackBox.size.height;
      return;
    }

    final colBox =
        _expandedColumnKey.currentContext?.findRenderObject() as RenderBox?;
    if (colBox != null && colBox.hasSize) {
      _capturedExpandedHeight = colBox.size.height;
    } else if (_controller.isCompleted) {
      _capturedExpandedHeight = stackBox.size.height;
    }

    final count = _previewCount;
    final rects = List<Rect?>.filled(3, null);
    for (var i = 0; i < count; i++) {
      final posterBox = _expandedPosterKeys[i].currentContext?.findRenderObject()
          as RenderBox?;
      if (posterBox != null && posterBox.hasSize) {
        final offset = posterBox.localToGlobal(Offset.zero, ancestor: stackBox);
        rects[i] = offset & posterBox.size;
      }
    }
    _capturedEndRects = rects;

    final rowCount = _expandedRowKeys.length;
    final tickYs = List<double?>.filled(rowCount, null);
    for (var i = 0; i < rowCount; i++) {
      final rowBox =
          _expandedRowKeys[i].currentContext?.findRenderObject() as RenderBox?;
      if (rowBox != null && rowBox.hasSize) {
        final offset = rowBox.localToGlobal(Offset.zero, ancestor: stackBox);
        tickYs[i] = offset.dy + rowBox.size.height * 0.5;
      }
    }
    _capturedTickYs = tickYs;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _syncPosterProviders(context);
    // New data or a new theme: the next flight frame builds its rows again.
    _flightExpanded = null;
    _flightCollapsed = null;
    _flightGroupTick = null;
    _flightTickColors = null;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        if (t <= 0.0) {
          return KeyedSubtree(
            key: _stackKey,
            child: _buildCollapsedRow(
              context,
              hideCovers: false,
              showSpine: true,
            ),
          );
        }
        if (t >= 1.0) {
          return KeyedSubtree(
            key: _stackKey,
            child: _buildExpandedGroup(
              context,
              hideFlyingPosters: false,
              showSpine: true,
            ),
          );
        }
        return _buildTransitioning(context, t);
      },
    );
  }

  Widget _buildTransitioning(BuildContext context, double t) {
    if (!_captureScheduled && _capturedExpandedHeight == null) {
      _captureScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _captureScheduled = false;
        if (mounted && _controller.value > 0.0) {
          _captureCurrentGeometry();
        }
      });
    }
    final cs = Theme.of(context).colorScheme;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final entries = widget.group.entries;
    final previewCount = _previewCount;
    final collapsedH = _capturedCollapsedHeight ?? _estimatedCollapsedH;
    final expandedH = _capturedExpandedHeight ??
        (_estimatedRowH * entries.length + _estimatedFooterH);
    final heightT = Curves.easeInOutCubic.transform(t);
    final currentH = lerpDouble(collapsedH, expandedH, heightT)!;

    final targetTickYs = List<double>.generate(
      entries.length,
      (i) => (i < _capturedTickYs.length ? _capturedTickYs[i] : null) ??
          (_estimatedRowH * i + _estimatedRowH * 0.5),
    );
    final collapsedTickColor = _flightGroupTick ??= kitsuDetourGroupTickColor(
      context,
      widget.group,
      widget.statusOf,
    );
    final targetTickColors = _flightTickColors ??= [
      for (final entry in entries)
        kitsuDetourTickColor(context, widget.statusOf(entry)),
    ];
    final expandedRows = _flightExpanded ??= IgnorePointer(
      child: ExcludeSemantics(
        child: _buildExpandedGroup(
          context,
          hideFlyingPosters: true,
          contentFade: _contentFade,
          extraRowsFade: _extraRowsFade,
          showSpine: false,
        ),
      ),
    );
    final collapsedRow = _flightCollapsed ??= IgnorePointer(
      child: ExcludeSemantics(
        child: FadeTransition(
          opacity: _collapsedFade,
          child: _buildCollapsedRow(
            context,
            hideCovers: true,
            showSpine: false,
          ),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        const double posterStartX = kRelationsRailOuterPad +
            kRelationsSpineWidth +
            2.0 +
            8.0; // 48.0

        return ClipRect(
          child: SizedBox(
            height: currentH,
            child: Stack(
              key: _stackKey,
              clipBehavior: Clip.none,
              children: [
                // Expanded detour rows underneath; posters 0..2 hidden while flying
                // and static spine suppressed in favor of the animated spine overlay.
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: expandedRows,
                ),
                // Collapsed branch text fading out/in; preview covers & spine hidden.
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: collapsedRow,
                ),
                // Single unbroken vertical spine + cascading status-colored ticks.
                PositionedDirectional(
                  start: kRelationsRailOuterPad,
                  top: 0,
                  bottom: 0,
                  width: kRelationsSpineWidth,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: CustomPaint(
                        painter: TimelineDetourTransitionSpinePainter(
                          spineColor: widget.spineColor,
                          collapsedTickColor: collapsedTickColor,
                          targetTickColors: targetTickColors,
                          progress: t,
                          collapsedCenterY: collapsedH * 0.5,
                          targetTickYs: targetTickYs,
                          drawTop: widget.drawTop,
                          drawBottom: widget.drawBottom,
                          dashed: widget.group.upcoming,
                          isRtl: isRtl,
                        ),
                      ),
                    ),
                  ),
                ),
                // Coordinated 2D flying posters (painted back-to-front so index 0 stays on top).
                for (var i = previewCount - 1; i >= 0; i--)
                  _buildFlyingPoster(
                    cs: cs,
                    entry: entries[i],
                    provider: i < _posterProviders.length
                        ? _posterProviders[i]
                        : null,
                    index: i,
                    previewCount: previewCount,
                    t: t,
                    isRtl: isRtl,
                    maxWidth: maxWidth,
                    posterStartX: posterStartX,
                    collapsedH: collapsedH,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildFlyingPoster({
    required ColorScheme cs,
    required KitsuRelationEntry entry,
    required ImageProvider? provider,
    required int index,
    required int previewCount,
    required double t,
    required bool isRtl,
    required double maxWidth,
    required double posterStartX,
    required double collapsedH,
  }) {
    final maxStagger = (previewCount - 1) * 0.045;
    final stagger = index * 0.045;
    final rawP = maxStagger > 0
        ? ((t - stagger) / (1.0 - maxStagger)).clamp(0.0, 1.0)
        : t;
    final p = Curves.easeInOutCubic.transform(rawP);

    final startLeft = isRtl
        ? (maxWidth - posterStartX - _fanOffset - index * _fanStep - _thumbW)
        : (posterStartX + _fanOffset + index * _fanStep);
    final startTop = (collapsedH - _thumbH) / 2.0;
    final startRect = Rect.fromLTWH(startLeft, startTop, _thumbW, _thumbH);

    final fallbackLeft =
        isRtl ? (maxWidth - posterStartX - _coverW) : posterStartX;
    final fallbackTop = 10.0 + index * _estimatedRowH;
    final endRect = _capturedEndRects[index] ??
        Rect.fromLTWH(fallbackLeft, fallbackTop, _coverW, _coverH);

    final rect = Rect.lerp(startRect, endRect, p)!;
    final radius = lerpDouble(5.0, 7.0, p)!;
    final ringWidth = lerpDouble(1.5, 0.0, p)!;
    final ringAlpha = (1.0 - p).clamp(0.0, 1.0);

    Widget child = _DetourCoverImage(
      provider: provider,
      url: entry.posterUrl,
      width: rect.width,
      height: rect.height,
      borderRadius: radius,
    );
    if (ringWidth > 0.05 && ringAlpha > 0.02) {
      child = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: cs.surface.withValues(alpha: ringAlpha),
            width: ringWidth,
          ),
        ),
        child: child,
      );
    }

    return Positioned(
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      child: IgnorePointer(child: ExcludeSemantics(child: child)),
    );
  }

  Widget _buildCollapsedRow(
    BuildContext context, {
    required bool hideCovers,
    required bool showSpine,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final count = widget.group.entries.length;
    final countLabel = S.current.Rel_Detours_Count(count);
    final summary = kitsuDetourSummary(widget.group, widget.statusOf);
    final semanticLabel =
        summary.isNotEmpty ? '$countLabel, $summary' : countLabel;

    final collapsedTickColor = kitsuDetourGroupTickColor(
      context,
      widget.group,
      widget.statusOf,
    );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: kRelationsRailOuterPad),
          SizedBox(
            width: kRelationsSpineWidth,
            child: showSpine
                ? CustomPaint(
                    painter: TimelineDetourTickPainter(
                      spineColor: widget.spineColor,
                      tickColor: collapsedTickColor,
                      tickOpacity: 1.0,
                      drawTop: widget.drawTop,
                      drawBottom: widget.drawBottom,
                      dashed: widget.group.upcoming,
                      isRtl: isRtl,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(2, 4, 12, 4),
              child: Semantics(
                button: true,
                expanded: false,
                excludeSemantics: true,
                label: semanticLabel,
                child: Material(
                  type: MaterialType.transparency,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: widget.onToggle,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          8,
                          6,
                          4,
                          6,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Visibility(
                              visible: !hideCovers,
                              maintainSize: true,
                              maintainAnimation: true,
                              maintainState: true,
                              child: _StackedDetourCovers(
                                entries: widget.group.entries,
                                providers: _posterProviders,
                                slotWidth: _coverW,
                                thumbWidth: _thumbW,
                                thumbHeight: _thumbH,
                                step: _fanStep,
                                startOffset: _fanOffset,
                                ringColor: cs.surface,
                              ),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    countLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w400,
                                      height: 1.25,
                                      color: cs.onSurface,
                                    ),
                                  ),
                                  if (summary.isNotEmpty) ...[
                                    const SizedBox(height: 1),
                                    Text(
                                      summary,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        fontSize: 11.5,
                                        color: cs.onSurfaceVariant,
                                        fontWeight: FontWeight.w400,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExpandedGroup(
    BuildContext context, {
    required bool hideFlyingPosters,
    Animation<double>? contentFade,
    Animation<double>? extraRowsFade,
    required bool showSpine,
  }) {
    final entries = widget.group.entries;

    return Column(
      key: _expandedColumnKey,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < entries.length; i++)
          KeyedSubtree(
            key: _expandedRowKeys[i],
            child: _DetourEntryRow(
              key: ValueKey('detour-${entries[i].id}'),
              posterKey: i < 3 ? _expandedPosterKeys[i] : null,
              posterProvider:
                  i < _posterProviders.length ? _posterProviders[i] : null,
              entry: entries[i],
              coverWidth: _coverW,
              coverHeight: _coverH,
              hidePoster: hideFlyingPosters && i < 3,
              contentFade: i < 3 ? contentFade : extraRowsFade,
              showSpine: showSpine,
              status: widget.statusOf(entries[i]),
              spineColor: widget.spineColor,
              drawTop: i > 0 || widget.drawTop,
              drawBottom: i < entries.length - 1 || widget.drawBottom,
              upcoming: widget.group.upcoming,
              onTap: () => widget.onOpenEntry(entries[i]),
              onEdit: widget.canEdit ? () => widget.onEditEntry(entries[i]) : null,
              onStatusTap: widget.canEdit && widget.onStatusEntry != null
                  ? () => widget.onStatusEntry!(entries[i])
                  : null,
            ),
          ),
        _DetourCollapseFooterRow(
          groupId: widget.group.id,
          count: entries.length,
          spineColor: widget.spineColor,
          drawSpine: showSpine && widget.drawBottom,
          upcoming: widget.group.upcoming,
          fade: contentFade,
          onCollapse: widget.onToggle,
        ),
      ],
    );
  }
}

/// Minimal borderless collapse footer shown at the bottom of an expanded
/// detour group (plain vertical spine, no tick mark).
class _DetourCollapseFooterRow extends StatelessWidget {
  final String groupId;
  final int count;
  final Color spineColor;
  final bool drawSpine;
  final bool upcoming;
  /// The fade of a flight (null: shown).
  final Animation<double>? fade;
  final VoidCallback onCollapse;

  const _DetourCollapseFooterRow({
    required this.groupId,
    required this.count,
    required this.spineColor,
    required this.drawSpine,
    required this.upcoming,
    this.fade,
    required this.onCollapse,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final label = S.current.Rel_Hide_Detours(count);

    final footerAction = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(2, 0, 12, 2),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('detour-collapse-$groupId'),
          borderRadius: BorderRadius.circular(12),
          onTap: onCollapse,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 8, 0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: kRelationsRailOuterPad),
          SizedBox(
            width: kRelationsSpineWidth,
            child: drawSpine
                ? CustomPaint(
                    painter: TimelineDetourTickPainter(
                      spineColor: spineColor,
                      tickOpacity: 0.0,
                      drawTop: true,
                      drawBottom: true,
                      dashed: upcoming,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          Expanded(
            child: fade == null ? footerAction : FadeTransition(opacity: fade!, child: footerAction),
          ),
        ],
      ),
    );
  }
}

/// Renders a detour poster backed by a shared pre-decoded [ImageProvider] (when
/// available) with `gaplessPlayback: true` so 2D flight transitions never flash
/// placeholder boxes on decode bucket changes.
class _DetourCoverImage extends StatelessWidget {
  final ImageProvider? provider;
  final String? url;
  final double width;
  final double height;
  final double borderRadius;

  const _DetourCoverImage({
    this.provider,
    required this.url,
    required this.width,
    required this.height,
    required this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final imgProvider = provider;
    if (imgProvider == null) {
      return AppImage(
        url: url,
        width: width,
        height: height,
        borderRadius: radius,
      );
    }
    final placeholderColor =
        Theme.of(context).colorScheme.surfaceContainerHighest;
    return ClipRRect(
      borderRadius: radius,
      child: Image(
        image: imgProvider,
        width: width,
        height: height,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) return child;
          return SizedBox(
            width: width,
            height: height,
            child: ColoredBox(color: placeholderColor),
          );
        },
        errorBuilder: (_, __, ___) => SizedBox(
          width: width,
          height: height,
          child: ColoredBox(color: placeholderColor),
        ),
      ),
    );
  }
}

/// Overlapping mini-poster preview stack (up to 3 covers) aligned to the detour
/// poster column width, reusing the expanded rows' pre-decoded [ImageProvider]s.
class _StackedDetourCovers extends StatelessWidget {
  final List<KitsuRelationEntry> entries;
  final List<ImageProvider?> providers;
  final double slotWidth;
  final double thumbWidth;
  final double thumbHeight;
  final double step;
  final double startOffset;
  final Color ringColor;

  const _StackedDetourCovers({
    required this.entries,
    required this.providers,
    required this.slotWidth,
    required this.thumbWidth,
    required this.thumbHeight,
    required this.step,
    required this.startOffset,
    required this.ringColor,
  });

  @override
  Widget build(BuildContext context) {
    final visible = entries.take(3).toList();
    return ExcludeSemantics(
      child: SizedBox(
        width: slotWidth,
        height: thumbHeight,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = visible.length - 1; i >= 0; i--)
              PositionedDirectional(
                start: startOffset + i * step,
                top: 0,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: ringColor, width: 1.5),
                  ),
                  child: _DetourCoverImage(
                    provider: i < providers.length ? providers[i] : null,
                    url: visible[i].posterUrl,
                    width: thumbWidth,
                    height: thumbHeight,
                    borderRadius: 5,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DetourEntryRow extends StatelessWidget {
  final GlobalKey? posterKey;
  final ImageProvider? posterProvider;
  final KitsuRelationEntry entry;
  final double coverWidth;
  final double coverHeight;
  final bool hidePoster;
  /// The fade of a flight (null: shown).
  final Animation<double>? contentFade;
  final bool showSpine;
  final ListEntryView? status;
  final Color spineColor;
  final bool drawTop;
  final bool drawBottom;
  final bool upcoming;
  final VoidCallback onTap;
  final VoidCallback? onEdit;

  /// The status button ([onEdit] when null).
  final VoidCallback? onStatusTap;

  const _DetourEntryRow({
    super.key,
    this.posterKey,
    this.posterProvider,
    required this.entry,
    required this.coverWidth,
    required this.coverHeight,
    this.hidePoster = false,
    this.contentFade,
    this.showSpine = true,
    required this.status,
    required this.spineColor,
    this.drawTop = true,
    required this.drawBottom,
    required this.upcoming,
    required this.onTap,
    this.onEdit,
    this.onStatusTap,
  });

  static Widget _fade(Animation<double>? fade, Widget child) =>
      fade == null ? child : FadeTransition(opacity: fade, child: child);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final displayTitle = entry.title;
    final meta = kitsuMetaSubtitle(entry, includeRelationType: true);

    final textColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          displayTitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 13.8,
            fontWeight: FontWeight.w400,
            height: 1.24,
            color: cs.onSurface,
          ),
        ),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: 2.5),
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12,
              color: cs.onSurfaceVariant,
              fontWeight: FontWeight.w400,
              fontFeatures: const [
                FontFeature.tabularFigures(),
              ],
            ),
          ),
        ],
      ],
    );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: kRelationsRailOuterPad),
          SizedBox(
            width: kRelationsSpineWidth,
            child: showSpine
                ? CustomPaint(
                    painter: TimelineDetourTickPainter(
                      spineColor: spineColor,
                      tickColor: kitsuDetourTickColor(context, status),
                      tickOpacity: 1.0,
                      drawTop: drawTop,
                      drawBottom: drawBottom,
                      dashed: upcoming,
                      isRtl: isRtl,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(2, 4, 12, 4),
              child: Material(
                type: MaterialType.transparency,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onTap,
                  onLongPress: onEdit,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 4, 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Visibility(
                          visible: !hidePoster,
                          maintainSize: true,
                          maintainAnimation: true,
                          maintainState: true,
                          child: _fade(
                            hidePoster ? null : contentFade,
                            KeyedSubtree(
                              key: posterKey,
                              child: _DetourCoverImage(
                                provider: posterProvider,
                                url: entry.posterUrl,
                                width: coverWidth,
                                height: coverHeight,
                                borderRadius: 7,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: _fade(contentFade, textColumn),
                        ),
                        if (onEdit != null) ...[
                          const SizedBox(width: 6),
                          _fade(
                            contentFade,
                            _ComfortableStatusButton(
                              status: status,
                              entryTitle: displayTitle,
                              onPressed: onStatusTap ?? onEdit!,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Circular status-colored quick-edit button matching Comfortable List's
/// `EntryStatusButton`, backed by a full 48×48 touch target.
class _ComfortableStatusButton extends StatelessWidget {
  final ListEntryView? status;
  final String entryTitle;
  final VoidCallback onPressed;

  const _ComfortableStatusButton({
    required this.status,
    required this.entryTitle,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = kitsuStatusActionColors(context, status);
    final isListed = status?.status != null;
    final tooltip = isListed
        ? '${S.current.Edit} $entryTitle'
        : '${S.current.Add_to_List}: $entryTitle';
    const double visualSize = 42.0;

    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Container(
        width: visualSize,
        height: visualSize,
        decoration: BoxDecoration(
          color: colors.bg,
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Icon(
            kitsuStatusIcon(status),
            size: visualSize * 0.54,
            color: colors.fg,
          ),
        ),
      ),
    );
  }
}

/// Date divider marking the transition from released history (solid spine) to
/// upcoming announcements (dashed spine) using a neutral rail tick aligned
/// directly with `COMING UP` above the upcoming posters.
class _DateDividerRow extends StatelessWidget {
  final DateTime now;
  final Color topLineColor;
  final Color bottomLineColor;
  final bool drawTop;
  final bool drawBottom;

  const _DateDividerRow({
    required this.now,
    required this.topLineColor,
    required this.bottomLineColor,
    required this.drawTop,
    required this.drawBottom,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
      fontWeight: FontWeight.w400,
      fontSize: 12,
      height: 1.25,
      letterSpacing: 0.6,
    );

    return MergeSemantics(
      child: Semantics(
        header: true,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(width: kRelationsRailOuterPad),
              SizedBox(
                width: kRelationsSpineWidth,
                child: CustomPaint(
                  painter: TimelineTodaySpinePainter(
                    topLineColor: topLineColor,
                    bottomLineColor: bottomLineColor,
                    tickColor: cs.onSurfaceVariant.withValues(alpha: 0.72),
                    drawTop: drawTop,
                    drawBottom: drawBottom,
                    isRtl: isRtl,
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(10, 10, 16, 10),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      S.current.Rel_Coming_Up,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: labelStyle,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean header + live progress indicator displayed while the Kitsu relations are
/// walked in batches.
class _TimelineLoadingView extends StatelessWidget {
  final String title;
  final String? subtitle;
  final int foundCount;
  final bool manga;

  const _TimelineLoadingView({
    required this.title,
    this.subtitle,
    required this.foundCount,
    this.manga = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final statusLabel = foundCount > 0
        ? S.current.Rel_Found_Titles(foundCount)
        : manga
            ? S.current.Kre_Loading_Read_Order
            : S.current.Rel_Loading_Order;

    return Semantics(
      container: true,
      liveRegion: true,
      label: statusLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontSize: 24,
                      fontWeight: FontWeight.w400,
                      height: 1.2,
                    ),
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(strokeWidth: 2.6),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      statusLabel,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyMessage extends StatelessWidget {
  final IconData icon;
  final String message;
  final VoidCallback? onRetry;

  const _EmptyMessage({
    required this.icon,
    required this.message,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(
                  icon,
                  size: 48,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 16),
                FilledButton.tonal(
                  onPressed: onRetry,
                  child: Text(S.current.Detail_Retry),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
