import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/widgets/graph/anime_graph_screen.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/search/general_search_screen.dart';
import 'package:mywatchlist/services/api/relations/mal_relations_service.dart';
import 'package:mywatchlist/services/api/relations/relations_timeline_model.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/MAL/home/animegridcard.dart'
    show quickAddToDefaultList, showContentEditSheet;
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/relations/relations_helpers.dart';
import 'package:mywatchlist/widgets/relations/relations_painters.dart';
import 'package:mywatchlist/widgets/relations/relations_progress_card.dart';

/// Loader signature for [RelationsTimelineScreen]; injectable for tests.
typedef RelationsTimelineLoader = Future<RelationsTimeline?> Function({
  required int malId,
  required String category,
  bool forceRefresh,
});

/// Chronological watch/read order timeline for a franchise's relations
/// (fetched from MyAnimeList via [MalRelationsService]) with live tracking status,
/// collapsible detour branches, quick list editing, and top-level Anime/Manga
/// media tab pills when cross-media links exist.
class RelationsTimelineScreen extends StatefulWidget {
  /// MAL id of the title that opened the timeline.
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

  /// Optional quick-edit callback (defaults to [showContentEditSheet]).
  final void Function(BuildContext context, RelationEntry entry)? onEditEntry;

  const RelationsTimelineScreen({
    super.key,
    required this.id,
    this.category = 'anime',
    this.title,
    this.initialTimeline,
    this.loader,
    this.onOpenEntry,
    this.onEditEntry,
  });

  @override
  State<RelationsTimelineScreen> createState() =>
      _RelationsTimelineScreenState();
}

enum _TimelineLoadState { loading, ready, empty, failed }

enum _SecondaryLoadState { idle, loading, ready, failed }

class _RelationsTimelineScreenState extends State<RelationsTimelineScreen> {
  static const double _kMaxContentWidth = 720.0;

  final ScrollController _scrollController = ScrollController();
  final FocusNode _topFocusNode = FocusNode(debugLabel: 'watch_order_top');
  final Map<String, Set<String>> _expandedDetoursByCategory =
      <String, Set<String>>{};
  final ValueNotifier<bool> _showScrollTop = ValueNotifier<bool>(false);
  late final ListStatusCache _statusCache;

  RelationsTimeline? _timeline;
  RelationsTimeline? _secondaryTimeline;
  _TimelineLoadState _state = _TimelineLoadState.loading;
  _SecondaryLoadState _secondaryState = _SecondaryLoadState.idle;
  int _loadingFoundCount = 0;
  int _secondaryFoundCount = 0;
  int _secondaryLoadSeq = 0;
  late String _activeCategory = widget.category;
  final Map<String, RelationsProgress> _cachedProgressByCategory = {};
  double _lastHeaderSnapExtent = 0.0;
  List<(int, String)> _watchedStatusKeys = const [];
  List<CachedListStatus?> _watchedStatuses = const [];

  String get _secondaryCategory =>
      widget.category == 'manga' ? 'anime' : 'manga';

  Set<String> _expandedSetFor(String category) =>
      _expandedDetoursByCategory.putIfAbsent(category, () => <String>{});

  @override
  void initState() {
    super.initState();
    _statusCache = ListStatusCache.instance;
    _statusCache.addListener(_onListStatusChanged);
    _scrollController.addListener(_onScroll);
    final initial = widget.initialTimeline ??
        (widget.loader == null
            ? MalRelationsService.instance.peek(
                malId: widget.id,
                category: widget.category,
              )
            : null);
    if (initial != null && initial.allEntries.isNotEmpty) {
      _timeline = initial;
      _state = _TimelineLoadState.ready;
      _autoExpandCurrentDetour(initial);
      _syncTimelineDerivedState();
    } else {
      _load();
    }
  }

  @override
  void didUpdateWidget(RelationsTimelineScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category != widget.category || oldWidget.id != widget.id) {
      _activeCategory = widget.category;
      _secondaryTimeline = null;
      _secondaryState = _SecondaryLoadState.idle;
      _secondaryLoadSeq++;
    }
    if (oldWidget.initialTimeline != widget.initialTimeline &&
        widget.initialTimeline != null &&
        widget.initialTimeline!.allEntries.isNotEmpty) {
      _timeline = widget.initialTimeline;
      _secondaryTimeline = null;
      _secondaryState = _SecondaryLoadState.idle;
      _secondaryLoadSeq++;
      _state = _TimelineLoadState.ready;
      _autoExpandCurrentDetour(widget.initialTimeline!);
      _syncTimelineDerivedState();
    } else if (oldWidget.id != widget.id ||
        oldWidget.category != widget.category) {
      if (_timeline != null) {
        if (oldWidget.id != widget.id) {
          _autoExpandCurrentDetour(_timeline!);
        }
        _syncTimelineDerivedState();
      }
    }
  }

  @override
  void dispose() {
    _statusCache.removeListener(_onListStatusChanged);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _showScrollTop.dispose();
    _topFocusNode.dispose();
    super.dispose();
  }

  /// If the user opened Watch Order from a detour entry, expand its branch
  /// automatically so the current title is immediately visible.
  void _autoExpandCurrentDetour(RelationsTimeline timeline) {
    final expanded = _expandedSetFor(widget.category);
    for (final group in timeline.detourGroups) {
      if (group.entries.any((e) => e.malId == widget.id)) {
        expanded.add(group.id);
      }
    }
  }

  void _syncTimelineDerivedState() {
    final timeline = _timeline;
    _cachedProgressByCategory.clear();
    if (timeline == null || timeline.allEntries.isEmpty) {
      _watchedStatusKeys = const [];
      _watchedStatuses = const [];
      return;
    }

    final seen = <(int, String)>{};
    final keys = <(int, String)>[];
    final statuses = <CachedListStatus?>[];

    void watch(int? malId, String category) {
      if (malId == null || malId <= 0) return;
      final key = (malId, category);
      if (!seen.add(key)) return;
      keys.add(key);
      statuses.add(_statusCache.entryOf(malId, category: category));
    }

    for (final entry in timeline.allEntries) {
      watch(entry.malId, widget.category);
    }
    for (final entry in timeline.crossMedia) {
      watch(entry.malId, entry.category);
    }
    final secondary = _secondaryTimeline;
    if (secondary != null) {
      for (final entry in secondary.allEntries) {
        watch(entry.malId, secondary.category);
      }
    }

    _watchedStatusKeys = keys;
    _watchedStatuses = statuses;
  }

  void _onListStatusChanged() {
    if (!mounted || _watchedStatusKeys.isEmpty) return;
    var changed = false;
    for (var i = 0; i < _watchedStatusKeys.length; i++) {
      final (malId, category) = _watchedStatusKeys[i];
      final latest = _statusCache.entryOf(malId, category: category);
      if (latest != _watchedStatuses[i]) {
        _watchedStatuses[i] = latest;
        changed = true;
      }
    }
    if (changed) {
      _cachedProgressByCategory.clear();
      setState(() {});
    }
  }

  RelationsProgress _progressFor(RelationsTimeline timeline) {
    return _cachedProgressByCategory[timeline.category] ??=
        computeRelationsProgress(
      timeline,
      statusOf: (malId) => _statusOf(malId, category: timeline.category),
    );
  }

  void _syncScrollTopVisibility() {
    final showTop =
        _scrollController.hasClients && _scrollController.offset > 260;
    if (showTop != _showScrollTop.value) {
      _showScrollTop.value = showTop;
    }
  }

  void _onScroll() => _syncScrollTopVisibility();

  Future<void> _load({bool forceRefresh = false}) async {
    if (!forceRefresh) {
      setState(() {
        _state = _TimelineLoadState.loading;
        _loadingFoundCount = 0;
      });
    }
    try {
      final result = widget.loader != null
          ? await widget.loader!(
              malId: widget.id,
              category: widget.category,
              forceRefresh: forceRefresh,
            )
          : await MalRelationsService.instance.load(
              malId: widget.id,
              category: widget.category,
              forceRefresh: forceRefresh,
              onProgress: (count) {
                if (mounted && count != _loadingFoundCount) {
                  setState(() => _loadingFoundCount = count);
                }
              },
            );
      if (!mounted) return;
      if (result == null || result.allEntries.isEmpty) {
        setState(() {
          _timeline = null;
          _state = _TimelineLoadState.empty;
          _syncTimelineDerivedState();
        });
      } else {
        setState(() {
          _timeline = result;
          _state = _TimelineLoadState.ready;
          _autoExpandCurrentDetour(result);
          _syncTimelineDerivedState();
        });
      }
    } catch (_) {
      if (!mounted) return;
      if (_timeline == null) {
        setState(() => _state = _TimelineLoadState.failed);
      }
    }
  }

  void _openEntry(RelationEntry entry) {
    final malId = entry.malId;
    if (malId == null || malId <= 0) {
      final title = relationDisplayTitle(entry).trim();
      if (title.isNotEmpty) {
        AppRoutes.push(
          context,
          GeneralSearchScreen.byQuery(title, category: entry.category),
        );
      }
      return;
    }
    if (malId == widget.id && entry.category == widget.category) {
      Navigator.of(context).maybePop();
      return;
    }
    if (widget.onOpenEntry != null) {
      widget.onOpenEntry!(context, malId, entry.category);
    } else {
      AppRoutes.openContent(context, id: malId, category: entry.category);
    }
  }

  void _editEntry(RelationEntry entry) {
    final malId = entry.malId;
    if (malId == null || malId <= 0) return;
    if (widget.onEditEntry != null) {
      HapticFeedback.selectionClick();
      widget.onEditEntry!(context, entry);
      return;
    }
    final cached = ListStatusCache.instance.entryOf(
      malId,
      category: entry.category,
    );
    if (cached == null &&
        Preferences.content.quickAddAction == QuickAddAction.addToList) {
      unawaited(
        quickAddToDefaultList(
          context,
          entry.category,
          relationEntryToAnime(entry),
        ),
      );
      return;
    }
    HapticFeedback.selectionClick();
    showContentEditSheet(
      context,
      entry.category,
      relationEntryToAnime(entry),
    );
  }

  void _toggleAllDetours(RelationsTimeline timeline) {
    final groups = timeline.detourGroups;
    if (groups.isEmpty) return;
    HapticFeedback.selectionClick();
    final expandedSet = _expandedSetFor(timeline.category);
    final allExpanded = groups.every((g) => expandedSet.contains(g.id));
    setState(() {
      if (allExpanded) {
        expandedSet.clear();
      } else {
        for (final g in groups) {
          expandedSet.add(g.id);
        }
      }
    });
  }

  Future<void> _ensureSecondaryLoaded() async {
    final primary = _timeline;
    if (primary == null || primary.crossMedia.isEmpty) return;
    if (_secondaryState == _SecondaryLoadState.ready ||
        _secondaryState == _SecondaryLoadState.loading) {
      return;
    }
    final otherCategory = _secondaryCategory;
    final seed = primary.crossMedia.first;
    final seedMalId = seed.malId;

    // Fast path: reuse session-cached graph synchronously with zero loading flash.
    if (widget.loader == null) {
      final cached = (seedMalId != null && seedMalId > 0)
          ? MalRelationsService.instance.peek(
              malId: seedMalId,
              category: otherCategory,
            )
          : MalRelationsService.instance.peekByAnilistId(
              anilistId: seed.anilistId,
              category: otherCategory,
            );
      if (cached != null && cached.allEntries.isNotEmpty) {
        setState(() {
          _secondaryTimeline = cached;
          _secondaryState = _SecondaryLoadState.ready;
          _syncTimelineDerivedState();
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _syncScrollTopVisibility();
        });
        return;
      }
    }

    final seq = ++_secondaryLoadSeq;
    setState(() {
      _secondaryState = _SecondaryLoadState.loading;
      _secondaryFoundCount = 0;
    });
    void onSecondaryProgress(int count) {
      if (mounted && seq == _secondaryLoadSeq && count != _secondaryFoundCount) {
        setState(() => _secondaryFoundCount = count);
      }
    }
    try {
      final RelationsTimeline? result;
      if (widget.loader != null) {
        result = (seedMalId != null && seedMalId > 0)
            ? await widget.loader!(
                malId: seedMalId,
                category: otherCategory,
              )
            : null;
      } else if (seedMalId != null && seedMalId > 0) {
        result = await MalRelationsService.instance.load(
          malId: seedMalId,
          category: otherCategory,
          onProgress: onSecondaryProgress,
        );
      } else {
        result = await MalRelationsService.instance.loadByAnilistId(
          anilistId: seed.anilistId,
          category: otherCategory,
          onProgress: onSecondaryProgress,
        );
      }
      if (!mounted || seq != _secondaryLoadSeq) return;
      if (result != null && result.allEntries.isNotEmpty) {
        setState(() {
          _secondaryTimeline = result;
          _secondaryState = _SecondaryLoadState.ready;
          _syncTimelineDerivedState();
        });
      } else {
        setState(() {
          _secondaryTimeline = null;
          _secondaryState = _SecondaryLoadState.failed;
        });
      }
    } catch (_) {
      if (!mounted || seq != _secondaryLoadSeq) return;
      setState(() {
        _secondaryTimeline = null;
        _secondaryState = _SecondaryLoadState.failed;
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncScrollTopVisibility();
    });
  }

  void _selectCategory(String category) {
    if (_activeCategory == category) return;
    HapticFeedback.selectionClick();
    setState(() => _activeCategory = category);
    if (category != widget.category) {
      _ensureSecondaryLoaded();
    }
    if (_scrollController.hasClients) {
      final current = _scrollController.offset;
      final snap = _lastHeaderSnapExtent;
      final target = (snap > 0 && current >= snap) ? snap : 0.0;
      if ((current - target).abs() > 0.5) {
        _scrollController.jumpTo(target);
      }
    }
    _syncScrollTopVisibility();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncScrollTopVisibility();
    });
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    if (_topFocusNode.canRequestFocus) {
      _topFocusNode.requestFocus();
    }
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  CachedListStatus? _statusOf(int? malId, {String? category}) {
    if (malId == null || malId <= 0) return null;
    return _statusCache.entryOf(
      malId,
      category: category ?? widget.category,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final timeline = _timeline;
    final ready = _state == _TimelineLoadState.ready && timeline != null;
    final s = S.current;
    final defaultHeaderTitle =
        widget.category == 'manga' ? s.Rel_Read_Order : s.Rel_Watch_Order;

    if (!ready) {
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
            _TimelineLoadState.loading => _TimelineLoadingView(
                title: defaultHeaderTitle,
                subtitle: widget.title,
                foundCount: _loadingFoundCount,
              ),
            _TimelineLoadState.empty => _EmptyMessage(
                icon: Icons.account_tree_outlined,
                message: s.No_results_found,
              ),
            _TimelineLoadState.failed => _EmptyMessage(
                icon: Icons.cloud_off_outlined,
                message: s.Couldnt_connect_network,
                onRetry: () => _load(forceRefresh: true),
              ),
            _TimelineLoadState.ready => const SizedBox.shrink(),
          },
        ),
      );
    }

    final hasCrossMedia = timeline.crossMedia.isNotEmpty;
    final showingPrimary = !hasCrossMedia || _activeCategory == widget.category;
    final activeTimeline = showingPrimary ? timeline : _secondaryTimeline;
    final secondaryLoading =
        !showingPrimary && _secondaryState == _SecondaryLoadState.loading;

    final rawFranchiseTitle = activeTimeline != null
        ? relationFranchiseDisplayTitle(activeTimeline)
        : relationFranchiseDisplayTitle(timeline);
    final seriesTitle = rawFranchiseTitle.isNotEmpty
        ? rawFranchiseTitle
        : (widget.title ?? '');
    final headerTitle =
        _activeCategory == 'manga' ? s.Rel_Read_Order : s.Rel_Watch_Order;
    final pinnedTitle = seriesTitle.isNotEmpty ? seriesTitle : headerTitle;

    final activeExpandedSet = activeTimeline != null
        ? _expandedSetFor(activeTimeline.category)
        : const <String>{};
    final activeDetourGroups =
        activeTimeline?.detourGroups ?? const <DetourGroup>[];
    final canToggleDetours =
        activeTimeline != null && activeDetourGroups.isNotEmpty;
    final allDetoursExpanded = canToggleDetours &&
        activeDetourGroups.every((g) => activeExpandedSet.contains(g.id));

    final yearSpan =
        activeTimeline != null ? relationYearSpan(activeTimeline) : null;
    final headerMetaParts = activeTimeline != null
        ? <String>[
            if (yearSpan != null) yearSpan,
            s.Rel_Entries_Count(activeTimeline.totalCount),
          ]
        : <String>[
            if (!secondaryLoading) s.Rel_Entries_Count(timeline.crossMedia.length),
          ];

    final textScaler = MediaQuery.textScalerOf(context);
    final textScale14 = textScaler.scale(14.0);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compactWidth =
        screenWidth < 360 || (screenWidth < 400 && textScale14 > 20.0);

    final titleH = textScaler.scale(24.0) * 1.25;
    final seriesH =
        seriesTitle.isNotEmpty ? (4.0 + textScaler.scale(14.0) * 1.35) : 0.0;
    final metaH = headerMetaParts.isNotEmpty
        ? (2.0 + textScaler.scale(12.0) * 1.35)
        : 0.0;
    final headerContentH = 4.0 + titleH + seriesH + metaH + 14.0;
    final pillVisualH = textScaler.scale(14.0) * 1.45 + 14.0;
    final mediaTabsHeight = (pillVisualH > 48.0 ? pillVisualH : 48.0) + 5.0;
    final bottomHeight = hasCrossMedia ? mediaTabsHeight : 1.0;
    final expandedHeight = kToolbarHeight + headerContentH + bottomHeight;
    _lastHeaderSnapExtent = headerContentH;

    final progress =
        activeTimeline != null ? _progressFor(activeTimeline) : null;
    final neutralLine = cs.outlineVariant.withValues(alpha: 0.5);
    final completedLine = cs.onSurface.withValues(alpha: 0.55);

    final timelineRows = activeTimeline != null
        ? _buildTimelineDescriptors(
            activeTimeline,
            neutralLine: neutralLine,
            completedLine: completedLine,
          )
        : const <_TimelineRowDescriptor>[];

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
                          tooltip: MaterialLocalizations.of(context)
                              .backButtonTooltip,
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ),
                    ),
                    title: _CollapsedSliverTitle(title: pinnedTitle),
                    actions: [
                      // The same titles as a relation graph (the view before Watch order).
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: _CircleActionButton(
                          icon: Icons.account_tree_outlined,
                          tooltip: s.Rg_Graph,
                          onPressed: () => AppRoutes.push<void>(
                            context,
                            AnimeGraphScreen(
                              id: widget.id,
                              title: widget.title,
                              category: activeTimeline?.category ?? widget.category,
                            ),
                          ),
                        ),
                      ),
                      if (canToggleDetours)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: _CircleActionButton(
                            icon: allDetoursExpanded
                                ? Icons.unfold_less_rounded
                                : Icons.unfold_more_rounded,
                            tooltip: allDetoursExpanded
                                ? s.Rel_Collapse_Detours
                                : s.Rel_Expand_Detours,
                            onPressed: () => _toggleAllDetours(activeTimeline),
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
                    bottom: hasCrossMedia
                        ? PreferredSize(
                            preferredSize: Size.fromHeight(mediaTabsHeight),
                            child: _MediaTabPillsBar(
                              activeCategory: _activeCategory,
                              horizontalMargin: horizontalMargin,
                              onSelected: _selectCategory,
                            ),
                          )
                        : const PreferredSize(
                            preferredSize: Size.fromHeight(1),
                            child: _CollapsedHairlineDivider(),
                          ),
                  ),
                  if (activeTimeline != null && progress != null) ...[
                    if (activeTimeline.mainStory.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            16 + horizontalMargin,
                            8,
                            16 + horizontalMargin,
                            10,
                          ),
                          child: RelationsProgressCard(
                            timeline: activeTimeline,
                            progress: progress,
                            category: activeTimeline.category,
                            onOpenEntry: _openEntry,
                          ),
                        ),
                      ),
                    SliverPadding(
                      padding: EdgeInsets.symmetric(
                        horizontal: horizontalMargin,
                      ),
                      sliver: SliverList.builder(
                        itemCount: timelineRows.length,
                        itemBuilder: (context, index) => _buildTimelineRow(
                          context,
                          timelineRows[index],
                          category: activeTimeline.category,
                          compactWidth: compactWidth,
                        ),
                      ),
                    ),
                  ] else if (secondaryLoading)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          16 + horizontalMargin,
                          8,
                          16 + horizontalMargin,
                          0,
                        ),
                        child: _InlineTimelineLoading(
                          foundCount: _secondaryFoundCount,
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        12 + horizontalMargin,
                        6,
                        12 + horizontalMargin,
                        0,
                      ),
                      sliver: SliverList.builder(
                        itemCount: timeline.crossMedia.length,
                        itemBuilder: (context, index) {
                          final entry = timeline.crossMedia[index];
                          return _CrossMediaEntryRow(
                            key: ValueKey('cross-${entry.anilistId}'),
                            entry: entry,
                            compactWidth: compactWidth,
                            status: _statusOf(
                              entry.malId,
                              category: entry.category,
                            ),
                            onTap: () => _openEntry(entry),
                            onEdit: entry.malId != null && entry.malId! > 0
                                ? () => _editEntry(entry)
                                : null,
                          );
                        },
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
    RelationsTimeline timeline, {
    required Color neutralLine,
    required Color completedLine,
  }) {
    final rows = <_TimelineRowDescriptor>[];
    final items = timeline.items;
    final n = items.length;
    if (n == 0) return rows;

    final expandedSet = _expandedSetFor(timeline.category);

    // Single reverse pass: look up each main entry's status once and precompute
    // whether the nearest following main entry is completed.
    final statuses = List<CachedListStatus?>.filled(n, null);
    final nextMainDone = List<bool>.filled(n, false);
    var runningNextDone = false;
    for (var i = n - 1; i >= 0; i--) {
      nextMainDone[i] = runningNextDone;
      final item = items[i];
      if (item is TimelineMainItem) {
        final st = _statusOf(item.entry.malId, category: timeline.category);
        statuses[i] = st;
        runningNextDone = st?.status == 'completed' && !(st?.repeating ?? false);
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
        case TimelineMainItem():
          final entry = item.entry;
          final status = statuses[i];
          final isDone =
              status?.status == 'completed' && !(status?.repeating ?? false);

          rows.add(
            _MainRowDescriptor(
              entry: entry,
              orderNumber: item.mainIndex + 1,
              drawTop: hasPrev,
              drawBottom: hasNext,
              topDashed: item.upcoming,
              bottomDashed: item.upcoming,
              topLineColor: (prevDone && isDone) ? completedLine : neutralLine,
              bottomLineColor:
                  (isDone && nextDone) ? completedLine : neutralLine,
              status: status,
            ),
          );
          prevMainDone = isDone;

        case TimelineDetourItem():
          final group = item.group;
          final expanded = expandedSet.contains(group.id);
          final spineColor =
              (prevDone && nextDone) ? completedLine : neutralLine;

          rows.add(
            _DetourBranchRowDescriptor(
              group: group,
              expanded: expanded,
              spineColor: spineColor,
              drawTop: hasPrev,
              drawBottom: hasNext,
            ),
          );

        case TimelineTodayDivider():
          rows.add(
            _DateDividerRowDescriptor(
              now: item.now,
              topLineColor: neutralLine,
              bottomLineColor: neutralLine,
              drawTop: hasPrev,
              drawBottom: hasNext,
            ),
          );
      }
    }
    return rows;
  }

  Widget _buildTimelineRow(
    BuildContext context,
    _TimelineRowDescriptor row, {
    required String category,
    required bool compactWidth,
  }) {
    switch (row) {
      case _MainRowDescriptor():
        final entry = row.entry;
        return _TimelineMainRow(
          key: ValueKey('main-$category-${entry.anilistId}'),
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
          onTap: () => _openEntry(entry),
          onEdit: entry.malId != null && entry.malId! > 0
              ? () => _editEntry(entry)
              : null,
        );

      case _DetourBranchRowDescriptor():
        final group = row.group;
        final expandedSet = _expandedSetFor(category);
        return _TimelineDetourBranch(
          key: ValueKey('detour-branch-$category-${group.id}'),
          group: group,
          category: category,
          compactWidth: compactWidth,
          expanded: row.expanded,
          spineColor: row.spineColor,
          drawTop: row.drawTop,
          drawBottom: row.drawBottom,
          statusOf: (malId) => _statusOf(malId, category: category),
          onToggle: () {
            HapticFeedback.selectionClick();
            setState(() {
              if (!expandedSet.add(group.id)) {
                expandedSet.remove(group.id);
              }
            });
          },
          onOpenEntry: _openEntry,
          onEditEntry: _editEntry,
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

/// Pinned borderless Anime / Manga tab pills bar shown under the SliverAppBar
/// when cross-media entries exist.
class _MediaTabPillsBar extends StatelessWidget {
  final String activeCategory;
  final double horizontalMargin;
  final ValueChanged<String> onSelected;

  const _MediaTabPillsBar({
    required this.activeCategory,
    required this.horizontalMargin,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.current;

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
              _MediaTabPill(
                label: s.Anime_Caps,
                selected: activeCategory == 'anime',
                onTap: () => onSelected('anime'),
              ),
              const SizedBox(width: 8),
              _MediaTabPill(
                label: s.Manga_Caps,
                selected: activeCategory == 'manga',
                onTap: () => onSelected('manga'),
              ),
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
  final RelationEntry entry;
  final int orderNumber;
  final bool drawTop;
  final bool drawBottom;
  final bool topDashed;
  final bool bottomDashed;
  final Color topLineColor;
  final Color bottomLineColor;
  final CachedListStatus? status;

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
  final DetourGroup group;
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
  final RelationEntry entry;
  final int orderNumber;
  final bool compactWidth;
  final bool drawTop;
  final bool drawBottom;
  final bool topDashed;
  final bool bottomDashed;
  final Color topLineColor;
  final Color bottomLineColor;
  final CachedListStatus? status;
  final VoidCallback onTap;
  final VoidCallback? onEdit;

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
    required this.onTap,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final textDirection = Directionality.of(context);
    final coverW = compactWidth ? 46.0 : 54.0;
    final coverH = compactWidth ? 66.0 : 76.0;

    final st = status?.status.toLowerCase();
    final isWatching =
        st == 'watching' || st == 'reading' || (status?.repeating ?? false);
    final isCompleted = st == 'completed' && !isWatching;
    final isPlanned = st == 'plan_to_watch' || st == 'plan_to_read';
    final isOnHold = st == 'on_hold';
    final isDropped = st == 'dropped';
    final isFilled = isCompleted;

    final nodeColor =
        isFilled ? cs.onSurface : cs.onSurfaceVariant.withValues(alpha: 0.72);
    final nodeGlyphColor = isFilled ? cs.surface : cs.onSurfaceVariant;
    final displayTitle = relationDisplayTitle(entry);
    final subtitle = relationMetaSubtitle(
      entry,
      includeYear: true,
      includeDuration: true,
      includeTba: true,
    );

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
                isCurrent: false,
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
                          url: entry.coverUrl,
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
                            onPressed: onEdit!,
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
  final DetourGroup group;
  final String category;
  final bool compactWidth;
  final bool expanded;
  final Color spineColor;
  final bool drawTop;
  final bool drawBottom;
  final CachedListStatus? Function(int malId) statusOf;
  final VoidCallback onToggle;
  final void Function(RelationEntry) onOpenEntry;
  final void Function(RelationEntry) onEditEntry;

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
      for (var i = 0; i < count; i++) widget.group.entries[i].coverUrl,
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
              contentOpacity: 1.0,
              extraRowsOpacity: 1.0,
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
    final collapsedOpacity = (1.0 - (t / 0.35)).clamp(0.0, 1.0);
    final expandedContentOpacity = ((t - 0.25) / 0.75).clamp(0.0, 1.0);
    final extraRowsOpacity = ((t - 0.35) / 0.65).clamp(0.0, 1.0);

    final targetTickYs = List<double>.generate(
      entries.length,
      (i) => (i < _capturedTickYs.length ? _capturedTickYs[i] : null) ??
          (_estimatedRowH * i + _estimatedRowH * 0.5),
    );
    final collapsedTickColor = relationDetourGroupTickColor(
      context,
      widget.group,
      statusOf: widget.statusOf,
    );
    final targetTickColors = [
      for (final entry in entries)
        relationDetourTickColor(
          context,
          entry.malId != null ? widget.statusOf(entry.malId!) : null,
        ),
    ];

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
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: _buildExpandedGroup(
                        context,
                        hideFlyingPosters: true,
                        contentOpacity: expandedContentOpacity,
                        extraRowsOpacity: extraRowsOpacity,
                        showSpine: false,
                      ),
                    ),
                  ),
                ),
                // Collapsed branch text fading out/in; preview covers & spine hidden.
                if (collapsedOpacity > 0.0)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: Opacity(
                          opacity: collapsedOpacity,
                          child: _buildCollapsedRow(
                            context,
                            hideCovers: true,
                            showSpine: false,
                          ),
                        ),
                      ),
                    ),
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
    required RelationEntry entry,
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
      url: entry.coverUrl,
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
    final summary = relationDetourSummary(
      widget.group,
      category: widget.category,
      statusOf: widget.statusOf,
    );
    final semanticLabel =
        summary.isNotEmpty ? '$countLabel, $summary' : countLabel;

    final collapsedTickColor = relationDetourGroupTickColor(
      context,
      widget.group,
      statusOf: widget.statusOf,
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
    required double contentOpacity,
    required double extraRowsOpacity,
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
              key: ValueKey('detour-${entries[i].anilistId}'),
              posterKey: i < 3 ? _expandedPosterKeys[i] : null,
              posterProvider:
                  i < _posterProviders.length ? _posterProviders[i] : null,
              entry: entries[i],
              coverWidth: _coverW,
              coverHeight: _coverH,
              hidePoster: hideFlyingPosters && i < 3,
              contentOpacity: i < 3 ? contentOpacity : extraRowsOpacity,
              showSpine: showSpine,
              status: entries[i].malId != null
                  ? widget.statusOf(entries[i].malId!)
                  : null,
              spineColor: widget.spineColor,
              drawTop: i > 0 || widget.drawTop,
              drawBottom: i < entries.length - 1 || widget.drawBottom,
              upcoming: widget.group.upcoming,
              onTap: () => widget.onOpenEntry(entries[i]),
              onEdit: entries[i].malId != null && entries[i].malId! > 0
                  ? () => widget.onEditEntry(entries[i])
                  : null,
            ),
          ),
        _DetourCollapseFooterRow(
          groupId: widget.group.id,
          count: entries.length,
          spineColor: widget.spineColor,
          drawSpine: showSpine && widget.drawBottom,
          upcoming: widget.group.upcoming,
          opacity: contentOpacity,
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
  final double opacity;
  final VoidCallback onCollapse;

  const _DetourCollapseFooterRow({
    required this.groupId,
    required this.count,
    required this.spineColor,
    required this.drawSpine,
    required this.upcoming,
    required this.opacity,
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
            child: opacity < 1.0
                ? Opacity(opacity: opacity, child: footerAction)
                : footerAction,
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
  final List<RelationEntry> entries;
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
                    url: visible[i].coverUrl,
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
  final RelationEntry entry;
  final double coverWidth;
  final double coverHeight;
  final bool hidePoster;
  final double contentOpacity;
  final bool showSpine;
  final CachedListStatus? status;
  final Color spineColor;
  final bool drawTop;
  final bool drawBottom;
  final bool upcoming;
  final VoidCallback onTap;
  final VoidCallback? onEdit;

  const _DetourEntryRow({
    super.key,
    this.posterKey,
    this.posterProvider,
    required this.entry,
    required this.coverWidth,
    required this.coverHeight,
    this.hidePoster = false,
    this.contentOpacity = 1.0,
    this.showSpine = true,
    required this.status,
    required this.spineColor,
    this.drawTop = true,
    required this.drawBottom,
    required this.upcoming,
    required this.onTap,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final displayTitle = relationDisplayTitle(entry);
    final meta = relationMetaSubtitle(
      entry,
      includeRelationType: true,
      includeYear: true,
      includeDuration: true,
      includeTba: true,
    );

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
                      tickColor: relationDetourTickColor(context, status),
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
                          child: Opacity(
                            opacity: hidePoster ? 0.0 : contentOpacity,
                            child: KeyedSubtree(
                              key: posterKey,
                              child: _DetourCoverImage(
                                provider: posterProvider,
                                url: entry.coverUrl,
                                width: coverWidth,
                                height: coverHeight,
                                borderRadius: 7,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: contentOpacity < 1.0
                              ? Opacity(
                                  opacity: contentOpacity,
                                  child: textColumn,
                                )
                              : textColumn,
                        ),
                        if (onEdit != null) ...[
                          const SizedBox(width: 6),
                          contentOpacity < 1.0
                              ? Opacity(
                                  opacity: contentOpacity,
                                  child: _ComfortableStatusButton(
                                    status: status,
                                    entryTitle: displayTitle,
                                    onPressed: onEdit!,
                                  ),
                                )
                              : _ComfortableStatusButton(
                                  status: status,
                                  entryTitle: displayTitle,
                                  onPressed: onEdit!,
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

/// Clean borderless row for cross-media entries shown under the opposite media
/// tab pill (Anime or Manga).
class _CrossMediaEntryRow extends StatelessWidget {
  final RelationEntry entry;
  final bool compactWidth;
  final CachedListStatus? status;
  final VoidCallback onTap;
  final VoidCallback? onEdit;

  const _CrossMediaEntryRow({
    super.key,
    required this.entry,
    required this.compactWidth,
    required this.status,
    required this.onTap,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final coverW = compactWidth ? 46.0 : 54.0;
    final coverH = compactWidth ? 66.0 : 76.0;
    final title = relationDisplayTitle(entry);
    final meta = relationMetaSubtitle(
      entry,
      includeRelationType: true,
      includeYear: true,
      includeDuration: true,
      includeTba: true,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          onLongPress: onEdit,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 4, 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                AppImage(
                  url: entry.coverUrl,
                  width: coverW,
                  height: coverH,
                  borderRadius: BorderRadius.circular(8),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w400,
                          height: 1.25,
                          color: cs.onSurface,
                        ),
                      ),
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w400,
                            fontFeatures: const [FontFeature.tabularFigures()],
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
                    entryTitle: title,
                    onPressed: onEdit!,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Circular status-colored quick-edit button matching Comfortable List's
/// `EntryStatusButton`, backed by a full 48×48 touch target.
class _ComfortableStatusButton extends StatelessWidget {
  final CachedListStatus? status;
  final String entryTitle;
  final VoidCallback onPressed;

  const _ComfortableStatusButton({
    required this.status,
    required this.entryTitle,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = relationStatusActionColors(context, status);
    final isListed = status != null;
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
            relationStatusIcon(status),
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

/// Inline loading progress indicator shown below the pinned Anime/Manga tabs
/// while lazy-loading the opposite media's full timeline.
class _InlineTimelineLoading extends StatelessWidget {
  final int foundCount;

  const _InlineTimelineLoading({required this.foundCount});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final label = foundCount > 0
        ? S.current.Rel_Found_Titles(foundCount)
        : S.current.Rel_Loading_Order;
    return Semantics(
      container: true,
      liveRegion: true,
      label: label,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 64),
        child: Center(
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
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean header + live progress indicator displayed while MAL relations are
/// walked in batches.
class _TimelineLoadingView extends StatelessWidget {
  final String title;
  final String? subtitle;
  final int foundCount;

  const _TimelineLoadingView({
    required this.title,
    this.subtitle,
    required this.foundCount,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final statusLabel = foundCount > 0
        ? S.current.Rel_Found_Titles(foundCount)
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
