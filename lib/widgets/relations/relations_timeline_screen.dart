import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/search/general_search_screen.dart';
import 'package:mywatchlist/services/api/relations/anilist_relations_service.dart';
import 'package:mywatchlist/services/api/relations/relations_timeline_model.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/smooth_collapse.dart';
import 'package:mywatchlist/widgets/relations/relations_helpers.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

/// Loader signature for [RelationsTimelineScreen]; injectable for tests.
typedef RelationsTimelineLoader = Future<RelationsTimeline?> Function({
  required int malId,
  required String category,
  bool forceRefresh,
});

/// Chronological watch/read order timeline for a franchise's same-media
/// relations (fetched from AniList's GraphQL API).
class RelationsTimelineScreen extends StatefulWidget {
  /// MAL id of the title that opened the timeline (highlighted as current).
  final int id;

  /// `'anime'` or `'manga'`.
  final String category;

  /// Fallback title shown while the timeline is loading.
  final String? title;

  /// Pre-loaded timeline (e.g. already loaded by the Details summary card).
  final RelationsTimeline? initialTimeline;

  /// Injectable loader for tests.
  final RelationsTimelineLoader? loader;

  /// Optional navigation callback (defaults to [AppRoutes.openContent]).
  final void Function(BuildContext context, int malId, String category)?
      onOpenEntry;

  const RelationsTimelineScreen({
    super.key,
    required this.id,
    this.category = 'anime',
    this.title,
    this.initialTimeline,
    this.loader,
    this.onOpenEntry,
  });

  @override
  State<RelationsTimelineScreen> createState() =>
      _RelationsTimelineScreenState();
}

enum _TimelineLoadState { loading, ready, empty, failed }

class _RelationsTimelineScreenState extends State<RelationsTimelineScreen> {
  final AutoScrollController _scrollController = AutoScrollController();
  final GlobalKey _currentEntryKey = GlobalKey();
  final Set<String> _expandedDetours = <String>{};

  RelationsTimeline? _timeline;
  _TimelineLoadState _state = _TimelineLoadState.loading;
  bool _showScrollTop = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    final initial = widget.initialTimeline ??
        (widget.loader == null
            ? AnilistRelationsService.instance.peek(
                malId: widget.id,
                category: widget.category,
              )
            : null);
    if (initial != null && initial.allEntries.isNotEmpty) {
      _timeline = initial;
      _state = _TimelineLoadState.ready;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final show = _scrollController.offset > 220;
    if (show != _showScrollTop) {
      setState(() => _showScrollTop = show);
    }
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() => _state = _TimelineLoadState.loading);
    try {
      final loadFn = widget.loader ?? AnilistRelationsService.instance.load;
      final result = await loadFn(
        malId: widget.id,
        category: widget.category,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      if (result == null || result.allEntries.isEmpty) {
        setState(() {
          _timeline = null;
          _state = _TimelineLoadState.empty;
        });
      } else {
        setState(() {
          _timeline = result;
          _state = _TimelineLoadState.ready;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _state = _TimelineLoadState.failed);
    }
  }

  void _openEntry(RelationEntry entry) {
    final malId = entry.malId;
    if (malId == null || malId <= 0) {
      // Fallback when AniList has no MAL id for a standalone entry: search MAL
      // by its title so every timeline item stays openable.
      if (entry.title.trim().isNotEmpty) {
        AppRoutes.push(
          context,
          GeneralSearchScreen.byQuery(
            entry.title,
            category: widget.category,
          ),
        );
      }
      return;
    }
    if (malId == widget.id) {
      Navigator.of(context).maybePop();
      return;
    }
    if (widget.onOpenEntry != null) {
      widget.onOpenEntry!(context, malId, widget.category);
    } else {
      AppRoutes.openContent(context, id: malId, category: widget.category);
    }
  }

  int? _currentTimelineItemIndex(RelationsTimeline timeline) {
    for (var i = 0; i < timeline.items.length; i++) {
      final item = timeline.items[i];
      if (item is TimelineMainItem && item.entry.malId == widget.id) {
        return i;
      }
      if (item is TimelineDetourItem &&
          item.group.entries.any((e) => e.malId == widget.id)) {
        return i;
      }
    }
    return null;
  }

  Future<void> _scrollToCurrent() async {
    final timeline = _timeline;
    if (timeline == null) return;
    final targetIdx = _currentTimelineItemIndex(timeline);
    if (targetIdx == null) return;

    final targetItem = timeline.items[targetIdx];
    var expandedNow = false;
    if (targetItem is TimelineDetourItem &&
        !_expandedDetours.contains(targetItem.group.id)) {
      setState(() => _expandedDetours.add(targetItem.group.id));
      expandedNow = true;
    }

    if (expandedNow) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!mounted) return;
    }

    // AutoScrollController scrolls to the item even when it is completely
    // off-screen and lazily unmounted by ListView.
    await _scrollController.scrollToIndex(
      targetIdx,
      preferPosition: AutoScrollPosition.middle,
      duration: const Duration(milliseconds: 350),
    );
    if (!mounted) return;
    final ctx = _currentEntryKey.currentContext;
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: 0.4,
      );
    }
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final timeline = _timeline;
    final ready = _state == _TimelineLoadState.ready && timeline != null;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Center(
            child: _CircleActionButton(
              icon: Icons.chevron_left_rounded,
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
        ),
        actions: [
          if (ready && _currentTimelineItemIndex(timeline) != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: _CircleActionButton(
                icon: Icons.my_location_rounded,
                tooltip: S.current.Related,
                onPressed: _scrollToCurrent,
              ),
            ),
        ],
      ),
      body: switch (_state) {
        _TimelineLoadState.loading => const Center(
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        _TimelineLoadState.empty => _EmptyMessage(
            icon: Icons.account_tree_outlined,
            message: S.current.No_results_found,
          ),
        _TimelineLoadState.failed => _EmptyMessage(
            icon: Icons.cloud_off_outlined,
            message: S.current.Couldnt_connect_network,
            onRetry: () => _load(forceRefresh: true),
          ),
        _TimelineLoadState.ready => ListenableBuilder(
            listenable: ListStatusCache.instance,
            builder: (context, _) => _buildBody(context, timeline!),
          ),
      },
      floatingActionButton: _showScrollTop
          ? FloatingActionButton.small(
              shape: const CircleBorder(),
              backgroundColor: cs.surfaceContainerHighest,
              foregroundColor: cs.onSurface,
              elevation: 2,
              onPressed: _scrollToTop,
              child: const Icon(Icons.arrow_upward_rounded, size: 20),
            )
          : null,
    );
  }

  Widget _buildBody(BuildContext context, RelationsTimeline timeline) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight + 4;
    final headerTitle = widget.category == 'manga'
        ? S.current.Rel_Read_Order
        : S.current.Rel_Watch_Order;
    final seriesTitle = timeline.franchiseTitle.isNotEmpty
        ? timeline.franchiseTitle
        : (widget.title ?? '');

    final progress = computeRelationsProgress(
      timeline,
      statusOf: (malId) => ListStatusCache.instance.entryOf(
        malId,
        category: widget.category,
      ),
    );

    final renderedWidgets = <Widget>[
      Padding(
        padding: EdgeInsets.fromLTRB(16, topInset, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              headerTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontSize: 26,
                fontWeight: FontWeight.w400,
                height: 1.2,
              ),
            ),
            if (seriesTitle.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                seriesTitle,
                maxLines: 2,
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
      if (timeline.mainStory.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
          child: _ProgressCard(
            timeline: timeline,
            progress: progress,
            category: widget.category,
            onOpenEntry: _openEntry,
          ),
        ),
    ];

    for (var i = 0; i < timeline.items.length; i++) {
      final item = timeline.items[i];
      // Keep the vertical rail unbroken through the date divider so future
      // releases stay seamlessly connected to the timeline.
      final hasPrev = i > 0;
      final hasNext = i < timeline.items.length - 1;

      final Widget rowWidget;
      switch (item) {
        case TimelineMainItem():
          final entry = item.entry;
          final isCurrent = entry.malId != null && entry.malId == widget.id;
          final status = entry.malId != null
              ? ListStatusCache.instance.entryOf(
                  entry.malId,
                  category: widget.category,
                )
              : null;
          rowWidget = _TimelineMainRow(
            key: isCurrent
                ? _currentEntryKey
                : ValueKey('main-${entry.anilistId}'),
            entry: entry,
            isCurrent: isCurrent,
            drawTop: hasPrev,
            drawBottom: hasNext,
            upcoming: item.upcoming,
            status: status,
            onTap: () => _openEntry(entry),
          );

        case TimelineDetourItem():
          final group = item.group;
          final expanded = _expandedDetours.contains(group.id);
          rowWidget = _TimelineDetourBranch(
            key: ValueKey(group.id),
            group: group,
            expanded: expanded,
            currentMalId: widget.id,
            currentEntryKey: _currentEntryKey,
            drawTop: hasPrev,
            drawBottom: hasNext,
            onToggle: () {
              setState(() {
                if (!_expandedDetours.add(group.id)) {
                  _expandedDetours.remove(group.id);
                }
              });
            },
            onOpenEntry: _openEntry,
          );

        case TimelineTodayDivider():
          rowWidget = _DateDividerRow(
            now: item.now,
            drawTop: hasPrev,
            drawBottom: hasNext,
          );
      }

      renderedWidgets.add(
        AutoScrollTag(
          key: ValueKey('tl-tag-$i'),
          controller: _scrollController,
          index: i,
          child: rowWidget,
        ),
      );
    }

    return ListView(
      controller: _scrollController,
      padding: const EdgeInsets.only(bottom: 72),
      children: renderedWidgets,
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _CircleActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.78),
        shape: CircleBorder(
          side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon, size: 22, color: cs.onSurface),
          ),
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  final RelationsTimeline timeline;
  final RelationsProgress progress;
  final String category;
  final void Function(RelationEntry) onOpenEntry;

  const _ProgressCard({
    required this.timeline,
    required this.progress,
    required this.category,
    required this.onOpenEntry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = AppColors.of(context);
    final isAnime = category == 'anime';
    final upNext = progress.upNext;

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  S.current.Rel_Main_Progress(
                    progress.completedMain,
                    progress.totalMain,
                  ),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (progress.totalUnits > 0)
                Text(
                  isAnime
                      ? S.current.Rel_Eps_Progress(
                          progress.watchedUnits,
                          progress.totalUnits,
                        )
                      : S.current.Rel_Ch_Progress(
                          progress.watchedUnits,
                          progress.totalUnits,
                        ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w400,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < timeline.mainStory.length; i++) ...[
                if (i > 0) const SizedBox(width: 3),
                Expanded(
                  child: _ProgressSegment(
                    entry: timeline.mainStory[i],
                    category: category,
                    completedColor:
                        appColors.status(ListStatusTone.completed).color,
                  ),
                ),
              ],
            ],
          ),
          if (upNext != null) ...[
            const SizedBox(height: 14),
            Divider(
              height: 1,
              thickness: 1,
              color: cs.outlineVariant.withValues(alpha: 0.35),
            ),
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onOpenEntry(upNext),
              child: Row(
                children: [
                  AppImage(
                    url: upNext.coverUrl,
                    width: 32,
                    height: 44,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          S.current.Rel_Up_Next,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          upNext.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ProgressSegment extends StatelessWidget {
  final RelationEntry entry;
  final String category;
  final Color completedColor;

  const _ProgressSegment({
    required this.entry,
    required this.category,
    required this.completedColor,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final status = entry.malId != null
        ? ListStatusCache.instance.entryOf(entry.malId, category: category)
        : null;
    final color = relationStatusColor(context, status);
    final isCompleted = status?.status == 'completed';
    final total = entry.unitCount ?? 0;
    final fraction = isCompleted
        ? 1.0
        : (status != null && total > 0)
            ? (status.progress / total).clamp(0.0, 1.0)
            : (status != null ? 0.25 : 0.0);

    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: Container(
        height: 5,
        color: cs.outlineVariant.withValues(alpha: 0.4),
        child: fraction > 0
            ? FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: fraction,
                child: ColoredBox(color: color ?? completedColor),
              )
            : null,
      ),
    );
  }
}

// Left timeline rail aligns cleanly with the watch progress bar inside
// _ProgressCard (16px card margin + 16px card padding = 32px rail center).
const double _kRailLeftPad = 14;
const double _kRailColWidth = 36; // center at 14 + 18 = 32px

class _TimelineMainRow extends StatelessWidget {
  final RelationEntry entry;
  final bool isCurrent;
  final bool drawTop;
  final bool drawBottom;
  final bool upcoming;
  final CachedListStatus? status;
  final VoidCallback onTap;

  const _TimelineMainRow({
    super.key,
    required this.entry,
    required this.isCurrent,
    required this.drawTop,
    required this.drawBottom,
    required this.upcoming,
    required this.status,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final statusColor = relationStatusColor(context, status);
    final subtitle = relationMetaSubtitle(
      entry,
      includeYear: true,
      includeTba: true,
    );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: _kRailLeftPad),
          SizedBox(
            width: _kRailColWidth,
            child: CustomPaint(
              painter: _BulletRailPainter(
                lineColor: cs.outlineVariant.withValues(alpha: 0.55),
                nodeColor: isCurrent
                    ? cs.primary
                    : (statusColor ?? cs.outlineVariant),
                filled: isCurrent || status?.status == 'completed',
                drawTop: drawTop,
                drawBottom: drawBottom,
                dashed: upcoming,
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 16, 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: isCurrent
                              ? Border.all(color: cs.primary, width: 1.75)
                              : null,
                        ),
                        child: AppImage(
                          url: entry.coverUrl,
                          width: 56,
                          height: 80,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                height: 1.25,
                                color: isCurrent ? cs.primary : cs.onSurface,
                              ),
                            ),
                            if (subtitle.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                  fontWeight: FontWeight.w400,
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
        ],
      ),
    );
  }
}

/// Minimal `+N` toggle right on the timeline rail that expands/collapses the
/// detour entries underneath with horizontal rail ticks.
class _TimelineDetourBranch extends StatelessWidget {
  final DetourGroup group;
  final bool expanded;
  final int currentMalId;
  final GlobalKey currentEntryKey;
  final bool drawTop;
  final bool drawBottom;
  final VoidCallback onToggle;
  final void Function(RelationEntry) onOpenEntry;

  const _TimelineDetourBranch({
    super.key,
    required this.group,
    required this.expanded,
    required this.currentMalId,
    required this.currentEntryKey,
    required this.drawTop,
    required this.drawBottom,
    required this.onToggle,
    required this.onOpenEntry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final lineColor = cs.outlineVariant.withValues(alpha: 0.55);
    final count = group.entries.length;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Ultra-minimal "+N" inline node on the rail + bare "N detours" label.
        IntrinsicHeight(
          child: InkWell(
            onTap: onToggle,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(width: _kRailLeftPad),
                SizedBox(
                  width: _kRailColWidth,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _RailLinePainter(
                            lineColor: lineColor,
                            drawTop: drawTop,
                            drawBottom: expanded || drawBottom,
                            dashed: group.upcoming,
                            gapHalf: 9,
                          ),
                        ),
                      ),
                      Tooltip(
                        message: S.current.Rel_Detours_Count(count),
                        child: Container(
                          color: theme.scaffoldBackgroundColor,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          child: Text(
                            expanded ? '−$count' : '+$count',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: expanded
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 8, 16, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        S.current.Rel_Detours_Count(count),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        // Expandable detour entries with horizontal rail ticks (tree style).
        SmoothCollapse(
          expanded: expanded,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < group.entries.length; i++)
                _DetourEntryRow(
                  key: (group.entries[i].malId != null &&
                          group.entries[i].malId == currentMalId)
                      ? currentEntryKey
                      : ValueKey('detour-${group.entries[i].anilistId}'),
                  entry: group.entries[i],
                  isCurrent: group.entries[i].malId != null &&
                      group.entries[i].malId == currentMalId,
                  drawBottom: i < group.entries.length - 1 || drawBottom,
                  upcoming: group.upcoming,
                  onTap: () => onOpenEntry(group.entries[i]),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DetourEntryRow extends StatelessWidget {
  final RelationEntry entry;
  final bool isCurrent;
  final bool drawBottom;
  final bool upcoming;
  final VoidCallback onTap;

  const _DetourEntryRow({
    super.key,
    required this.entry,
    required this.isCurrent,
    required this.drawBottom,
    required this.upcoming,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final lineColor = cs.outlineVariant.withValues(alpha: 0.55);
    final meta = relationMetaSubtitle(
      entry,
      includeYear: true,
      includeTba: true,
    );
    final kind = detourRelationSentenceLabel(entry.relationType);
    final subtitle = meta.isEmpty ? kind : '$kind · $meta';

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: _kRailLeftPad),
          SizedBox(
            width: _kRailColWidth,
            child: CustomPaint(
              painter: _DetourTickPainter(
                lineColor: lineColor,
                drawTop: true,
                drawBottom: drawBottom,
                dashed: upcoming,
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          border: isCurrent
                              ? Border.all(color: cs.primary, width: 1.75)
                              : null,
                        ),
                        child: AppImage(
                          url: entry.coverUrl,
                          width: 48,
                          height: 68,
                          borderRadius: BorderRadius.circular(7),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                                height: 1.25,
                                color: isCurrent ? cs.primary : cs.onSurface,
                              ),
                            ),
                            if (subtitle.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                  fontWeight: FontWeight.w400,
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
        ],
      ),
    );
  }
}

/// Date divider positioned to the right of the vertical timeline rail so the
/// rail transitions smoothly from solid (released) to dashed (upcoming) without
/// separating the timeline.
class _DateDividerRow extends StatelessWidget {
  final DateTime now;
  final bool drawTop;
  final bool drawBottom;

  const _DateDividerRow({
    required this.now,
    required this.drawTop,
    required this.drawBottom,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dateText = DateFormat('MMM yyyy').format(now);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: _kRailLeftPad),
          SizedBox(
            width: _kRailColWidth,
            child: CustomPaint(
              painter: _DateSplitSpinePainter(
                lineColor: cs.outlineVariant.withValues(alpha: 0.55),
                drawTop: drawTop,
                drawBottom: drawBottom,
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 10, 16, 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: cs.onSurface,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      dateText,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.surface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      height: 1,
                      color: cs.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    S.current.Rel_Coming_Up,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      letterSpacing: 0.7,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BulletRailPainter extends CustomPainter {
  static const double _radius = 5.0;

  final Color lineColor;
  final Color nodeColor;
  final bool filled;
  final bool drawTop;
  final bool drawBottom;
  final bool dashed;

  const _BulletRailPainter({
    required this.lineColor,
    required this.nodeColor,
    required this.filled,
    required this.drawTop,
    required this.drawBottom,
    required this.dashed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    if (drawTop && cy - _radius > 0) {
      _drawVerticalLine(canvas, cx, 0, cy - _radius - 2, linePaint, dashed);
    }
    if (drawBottom && cy + _radius < size.height) {
      _drawVerticalLine(
        canvas,
        cx,
        cy + _radius + 2,
        size.height,
        linePaint,
        dashed,
      );
    }
    // Short horizontal connector from bullet point toward poster.
    if (cx + _radius + 2 < size.width) {
      canvas.drawLine(
        Offset(cx + _radius + 2, cy),
        Offset(size.width - 2, cy),
        linePaint,
      );
    }

    if (filled) {
      canvas.drawCircle(
        Offset(cx, cy),
        _radius,
        Paint()..color = nodeColor,
      );
    } else {
      canvas.drawCircle(
        Offset(cx, cy),
        _radius,
        Paint()
          ..color = nodeColor
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BulletRailPainter old) =>
      old.lineColor != lineColor ||
      old.nodeColor != nodeColor ||
      old.filled != filled ||
      old.drawTop != drawTop ||
      old.drawBottom != drawBottom ||
      old.dashed != dashed;
}

class _DateSplitSpinePainter extends CustomPainter {
  final Color lineColor;
  final bool drawTop;
  final bool drawBottom;

  const _DateSplitSpinePainter({
    required this.lineColor,
    required this.drawTop,
    required this.drawBottom,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final midY = size.height * 0.5;
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    if (drawTop) {
      _drawVerticalLine(canvas, cx, 0, midY, paint, false);
    }
    if (drawBottom) {
      _drawVerticalLine(canvas, cx, midY, size.height, paint, true);
    }
  }

  @override
  bool shouldRepaint(covariant _DateSplitSpinePainter old) =>
      old.lineColor != lineColor ||
      old.drawTop != drawTop ||
      old.drawBottom != drawBottom;
}

class _RailLinePainter extends CustomPainter {
  final Color lineColor;
  final bool drawTop;
  final bool drawBottom;
  final bool dashed;
  final double gapHalf;

  const _RailLinePainter({
    required this.lineColor,
    required this.drawTop,
    required this.drawBottom,
    required this.dashed,
    required this.gapHalf,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    if (drawTop && cy - gapHalf > 0) {
      _drawVerticalLine(canvas, cx, 0, cy - gapHalf, paint, dashed);
    }
    if (drawBottom && cy + gapHalf < size.height) {
      _drawVerticalLine(canvas, cx, cy + gapHalf, size.height, paint, dashed);
    }
  }

  @override
  bool shouldRepaint(covariant _RailLinePainter old) =>
      old.lineColor != lineColor ||
      old.drawTop != drawTop ||
      old.drawBottom != drawBottom ||
      old.dashed != dashed ||
      old.gapHalf != gapHalf;
}

class _DetourTickPainter extends CustomPainter {
  final Color lineColor;
  final bool drawTop;
  final bool drawBottom;
  final bool dashed;

  const _DetourTickPainter({
    required this.lineColor,
    required this.drawTop,
    required this.drawBottom,
    required this.dashed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    if (drawTop) {
      _drawVerticalLine(canvas, cx, 0, cy, paint, dashed);
    }
    if (drawBottom) {
      _drawVerticalLine(canvas, cx, cy, size.height, paint, dashed);
    }
    canvas.drawLine(Offset(cx, cy), Offset(size.width - 2, cy), paint);
  }

  @override
  bool shouldRepaint(covariant _DetourTickPainter old) =>
      old.lineColor != lineColor ||
      old.drawTop != drawTop ||
      old.drawBottom != drawBottom ||
      old.dashed != dashed;
}

void _drawVerticalLine(
  Canvas canvas,
  double x,
  double y1,
  double y2,
  Paint paint,
  bool dashed,
) {
  if (y2 <= y1) return;
  if (!dashed) {
    canvas.drawLine(Offset(x, y1), Offset(x, y2), paint);
    return;
  }
  var y = y1;
  while (y < y2) {
    final end = (y + 4).clamp(y, y2);
    canvas.drawLine(Offset(x, y), Offset(x, end), paint);
    y += 7.5;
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
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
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
    );
  }
}
