import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/relations/anilist_relations_service.dart';
import 'package:mywatchlist/services/api/relations/relations_timeline_model.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/MAL/home/contentlistwidget.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/relations/relations_helpers.dart';
import 'package:mywatchlist/widgets/relations/relations_timeline_screen.dart';

/// Compact "Related" summary card for the anime/manga Detail screen:
/// - Header matching the detail page's section title typography (no icon) with
///   `N entries ›` opening [RelationsTimelineScreen].
/// - Horizontal mini-poster strip of main-story entries with colored per-entry
///   status bars underneath and a highlight border on the current title.
/// - Inner summary card showing `NOW · K OF M` (current title + user status) and
///   `UP NEXT` (first unwatched main-route entry in release order, hidden once
///   all main-route entries are completed).
///
/// Falls back to a simple horizontal row of MAL's direct [fallbackRelated] when
/// AniList does not have a mapping for [id].
class RelationsSummaryCard extends StatefulWidget {
  final int id;
  final String category;
  final String? title;
  final double horizPadding;
  final List<RelatedAnime> fallbackRelated;
  final RelationsTimelineLoader? loader;
  final void Function(BuildContext context, int malId, String category)?
      onOpenEntry;
  final void Function(BuildContext context, RelationsTimeline timeline)?
      onOpenTimeline;

  const RelationsSummaryCard({
    super.key,
    required this.id,
    this.category = 'anime',
    this.title,
    this.horizPadding = 15.0,
    this.fallbackRelated = const [],
    this.loader,
    this.onOpenEntry,
    this.onOpenTimeline,
  });

  @override
  State<RelationsSummaryCard> createState() => _RelationsSummaryCardState();
}

class _RelationsSummaryCardState extends State<RelationsSummaryCard>
    with AutomaticKeepAliveClientMixin {
  RelationsTimeline? _timeline;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _initLoad();
  }

  @override
  void didUpdateWidget(RelationsSummaryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id ||
        oldWidget.category != widget.category ||
        oldWidget.loader != widget.loader) {
      _initLoad();
    }
  }

  void _initLoad() {
    final cached = widget.loader == null
        ? AnilistRelationsService.instance.peek(
            malId: widget.id,
            category: widget.category,
          )
        : null;
    if (cached != null) {
      _timeline = cached;
      _loading = false;
      _failed = false;
      return;
    }
    _timeline = null;
    _loading = true;
    _failed = false;
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final loadFn = widget.loader ?? AnilistRelationsService.instance.load;
      final res = await loadFn(
        malId: widget.id,
        category: widget.category,
        forceRefresh: false,
      );
      if (!mounted) return;
      setState(() {
        _timeline = res;
        _loading = false;
        _failed = res == null || res.allEntries.isEmpty;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _timeline = null;
        _loading = false;
        _failed = true;
      });
    }
  }

  void _openTimeline(RelationsTimeline timeline) {
    if (widget.onOpenTimeline != null) {
      widget.onOpenTimeline!(context, timeline);
      return;
    }
    AppRoutes.push(
      context,
      RelationsTimelineScreen(
        id: widget.id,
        category: widget.category,
        title: widget.title,
        initialTimeline: timeline,
        loader: widget.loader,
        onOpenEntry: widget.onOpenEntry,
      ),
    );
  }

  void _openEntry(int malId) {
    if (malId == widget.id) return;
    if (widget.onOpenEntry != null) {
      widget.onOpenEntry!(context, malId, widget.category);
    } else {
      AppRoutes.openContent(context, id: malId, category: widget.category);
    }
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final timeline = _timeline;

    if (_loading) {
      return _buildLoadingSkeleton(context);
    }

    if (_failed ||
        timeline == null ||
        (timeline.totalCount <= 1 && widget.fallbackRelated.isNotEmpty)) {
      return _buildFallback(context);
    }

    if (timeline.totalCount == 0) {
      return const SizedBox.shrink();
    }

    return ListenableBuilder(
      listenable: ListStatusCache.instance,
      builder: (context, _) => _buildTimelineSummary(context, timeline),
    );
  }

  Widget _buildHeader(
    BuildContext context, {
    int? count,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final sidePad = widget.horizPadding + 10;
    return Padding(
      padding: EdgeInsets.only(left: sidePad, top: 5, right: sidePad),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  S.current.Dh_Tab_Related,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 22),
                ),
              ),
              if (count != null && count > 0) ...[
                Text(
                  S.current.Rel_Entries_Count(count),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTimelineSummary(BuildContext context, RelationsTimeline timeline) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final stripEntries = timeline.mainStory.isNotEmpty
        ? timeline.mainStory
        : timeline.allEntries;
    final currentEntry = timeline.entryForMalId(widget.id) ??
        (stripEntries.isNotEmpty ? stripEntries.first : null);
    final currentMainIdx = timeline.mainIndexOfMalId(widget.id);
    final nextEntry = timeline.upNextMainFor(
      widget.id,
      statusOf: (malId) => ListStatusCache.instance.entryOf(
        malId,
        category: widget.category,
      ),
    );

    final currentStatus = currentEntry?.malId != null
        ? ListStatusCache.instance.entryOf(
            currentEntry!.malId,
            category: widget.category,
          )
        : null;
    final currentStatusColor = relationStatusColor(context, currentStatus);
    final currentStatusLabel = relationStatusLabel(currentStatus);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeader(
          context,
          count: timeline.totalCount,
          onTap: () => _openTimeline(timeline),
        ),
        const SizedBox(height: 14),
        // Horizontal mini-poster strip with status progress bars underneath.
        SizedBox(
          height: 82,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: widget.horizPadding),
            itemCount: stripEntries.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final entry = stripEntries[index];
              final isCurrent =
                  entry.malId != null && entry.malId == widget.id;
              final status = entry.malId != null
                  ? ListStatusCache.instance.entryOf(
                      entry.malId,
                      category: widget.category,
                    )
                  : null;
              final barColor = relationStatusColor(context, status);
              return GestureDetector(
                onTap: () {
                  if (isCurrent || entry.malId == null) {
                    _openTimeline(timeline);
                  } else {
                    _openEntry(entry.malId!);
                  }
                },
                child: SizedBox(
                  width: 48,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          border: isCurrent
                              ? Border.all(
                                  color: currentStatusColor ?? cs.primary,
                                  width: 2,
                                )
                              : null,
                        ),
                        padding: isCurrent ? const EdgeInsets.all(1) : null,
                        child: AppImage(
                          url: entry.coverUrl,
                          width: isCurrent ? 44 : 48,
                          height: isCurrent ? 62 : 66,
                          borderRadius: BorderRadius.circular(7),
                        ),
                      ),
                      const SizedBox(height: 7),
                      Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: barColor ??
                              cs.outlineVariant.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        if (currentEntry != null) ...[
          const SizedBox(height: 12),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: widget.horizPadding),
            child: Container(
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Current entry row: NOW · K OF M
                  InkWell(
                    borderRadius: nextEntry == null
                        ? BorderRadius.circular(16)
                        : const BorderRadius.vertical(
                            top: Radius.circular(16),
                          ),
                    onTap: () => _openTimeline(timeline),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: currentStatusColor ?? cs.primary,
                                width: 1.75,
                              ),
                            ),
                            child: AppImage(
                              url: currentEntry.coverUrl,
                              width: 42,
                              height: 58,
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  currentMainIdx >= 0
                                      ? S.current.Rel_Now_Of(
                                          currentMainIdx + 1,
                                          timeline.mainStory.length,
                                        )
                                      : detourRelationLabel(
                                          currentEntry.relationType,
                                        ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    letterSpacing: 0.6,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  currentEntry.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                    height: 1.25,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                if (currentStatusLabel != null)
                                  Text(
                                    currentStatusLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: currentStatusColor ?? cs.primary,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  )
                                else
                                  Text(
                                    relationMetaSubtitle(
                                      currentEntry,
                                      includeYear: true,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (nextEntry != null) ...[
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 14,
                      endIndent: 14,
                      color: cs.outlineVariant.withValues(alpha: 0.35),
                    ),
                    // Up next row (earliest unwatched main-route entry in release order)
                    InkWell(
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(16),
                      ),
                      onTap: nextEntry.malId != null
                          ? () => _openEntry(nextEntry.malId!)
                          : () => _openTimeline(timeline),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            AppImage(
                              url: nextEntry.coverUrl,
                              width: 42,
                              height: 58,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    S.current.Rel_Up_Next.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                      letterSpacing: 0.6,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    nextEntry.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                      height: 1.25,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    relationMetaSubtitle(
                                      nextEntry,
                                      includeYear: true,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildLoadingSkeleton(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final boxColor = cs.surfaceContainerHigh;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeader(context),
        const SizedBox(height: 14),
        SizedBox(
          height: 76,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.symmetric(horizontal: widget.horizPadding),
            itemCount: 6,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, __) => Container(
              width: 48,
              height: 66,
              decoration: BoxDecoration(
                color: boxColor,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.horizPadding),
          child: Container(
            height: 124,
            decoration: BoxDecoration(
              color: boxColor,
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFallback(BuildContext context) {
    final seen = <int>{};
    final nodes = <Anime>[
      for (final rel in widget.fallbackRelated)
        if (seen.add(rel.animenode.id)) rel.animenode,
    ];
    if (nodes.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeader(context),
        const SizedBox(height: 12),
        ContentListWidget(
          category: widget.category,
          height: 190,
          items: nodes,
          tileWidth: 126,
          tileHeight: 190,
        ),
      ],
    );
  }
}
