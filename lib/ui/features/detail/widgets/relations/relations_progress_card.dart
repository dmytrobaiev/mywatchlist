import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/api/relations/relations_timeline_model.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';
import 'package:mywatchlist/ui/features/detail/widgets/relations/relations_helpers.dart';

/// Franchise progress dashboard card shown at the top of Watch Order:
/// - Main-story completion count and episode/chapter counter
/// - Adaptive segmented progress bar (switches to a smooth stacked bar for 15+
///   entries)
/// - Minimal contextual footer (`Continue watching`, `Up next`, `Coming next`,
///   or `All main entries completed`)
class RelationsProgressCard extends StatelessWidget {
  final RelationsTimeline timeline;
  final RelationsProgress progress;
  final String category;
  final void Function(RelationEntry entry) onOpenEntry;

  const RelationsProgressCard({
    super.key,
    required this.timeline,
    required this.progress,
    required this.category,
    required this.onOpenEntry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isAnime = category == 'anime';
    final s = S.current;

    final mainLabel = s.Rel_Main_Progress(
      progress.completedMain,
      progress.totalMain,
    );
    final unitsLabel = _formatUnitsLabel(s, isAnime);
    final barSemantics = unitsLabel != null
        ? '$mainLabel, $unitsLabel'
        : mainLabel;

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Wrap keeps header readable at 200% text scale without crushing.
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      Text(
                        mainLabel,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                      if (unitsLabel != null)
                        Text(
                          unitsLabel,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w400,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Semantics(
                  excludeSemantics: true,
                  label: barSemantics,
                  child: _FranchiseProgressBar(
                    entries: timeline.mainStory,
                    category: category,
                  ),
                ),
              ],
            ),
          ),
          _buildFooter(context, isAnime),
        ],
      ),
    );
  }

  String? _formatUnitsLabel(S s, bool isAnime) {
    if (progress.totalUnits <= 0) {
      if (progress.watchedUnits > 0) {
        return isAnime
            ? s.Rel_Eps_Watched(progress.watchedUnits)
            : s.Rel_Ch_Read(progress.watchedUnits);
      }
      return null;
    }
    // Avoid misleading `38 / 38 eps` when an unreleased season has unknown eps.
    if (progress.hasUnknownUnits &&
        progress.watchedUnits >= progress.totalUnits &&
        !progress.isFullyCompleted) {
      return isAnime
          ? s.Rel_Eps_Watched(progress.watchedUnits)
          : s.Rel_Ch_Read(progress.watchedUnits);
    }
    return isAnime
        ? s.Rel_Eps_Progress(progress.watchedUnits, progress.totalUnits)
        : s.Rel_Ch_Progress(progress.watchedUnits, progress.totalUnits);
  }

  Widget _buildFooter(BuildContext context, bool isAnime) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final s = S.current;
    final upNext = progress.upNext;

    if (upNext != null) {
      final String statusLabel;
      if (progress.upNextIsWatching) {
        statusLabel =
            isAnime ? s.Rel_Continue_Watching : s.Rel_Continue_Reading;
      } else if (progress.upNextIsUpcoming) {
        statusLabel = s.Rel_Coming_Next;
      } else {
        statusLabel = s.Rel_Up_Next;
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Divider(
            height: 1,
            thickness: 1,
            color: cs.outlineVariant.withValues(alpha: 0.3),
          ),
          MergeSemantics(
            child: InkWell(
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(18),
              ),
              onTap: () => onOpenEntry(upNext),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 12),
                  child: Row(
                    children: [
                      AppImage(
                        url: upNext.coverUrl,
                        width: 34,
                        height: 48,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              statusLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              relationDisplayTitle(upNext),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w400,
                                height: 1.25,
                              ),
                            ),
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
      );
    }

    // All main entries completed: simple single line without icons or subline.
    if (!progress.isFullyCompleted) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(
          height: 1,
          thickness: 1,
          color: cs.outlineVariant.withValues(alpha: 0.3),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 12),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              s.Rel_All_Completed,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Renders either per-entry pill segments (up to 14 main entries) or a smooth
/// proportional multi-status stacked bar (15+ main entries).
class _FranchiseProgressBar extends StatelessWidget {
  static const int _maxDiscreteSegments = 14;

  final List<RelationEntry> entries;
  final String category;

  const _FranchiseProgressBar({
    required this.entries,
    required this.category,
  });

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final appColors = AppColors.of(context);

    if (entries.length <= _maxDiscreteSegments) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) const SizedBox(width: 3.5),
            Expanded(
              child: _ProgressSegment(
                entry: entries[i],
                category: category,
                completedColor: appColors.status(ListStatusTone.completed).color,
              ),
            ),
          ],
        ],
      );
    }

    // Stacked proportional bar for large franchises (15+ main entries).
    var completed = 0;
    var watching = 0;
    var onHold = 0;
    var dropped = 0;
    var planned = 0;
    var remaining = 0;
    for (final e in entries) {
      final st = e.malId != null
          ? ListStatusCache.instance.entryOf(e.malId, category: category)
          : null;
      switch (st?.status.toLowerCase()) {
        case 'completed':
          completed++;
        case 'watching' || 'reading':
          watching++;
        case 'on_hold':
          onHold++;
        case 'dropped':
          dropped++;
        case 'plan_to_watch' || 'plan_to_read':
          planned++;
        default:
          remaining++;
      }
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 7,
        child: Row(
          children: [
            if (completed > 0)
              Expanded(
                flex: completed,
                child: ColoredBox(
                  color: appColors.status(ListStatusTone.completed).color,
                ),
              ),
            if (watching > 0)
              Expanded(
                flex: watching,
                child: ColoredBox(
                  color: appColors.status(ListStatusTone.watching).color,
                ),
              ),
            if (onHold > 0)
              Expanded(
                flex: onHold,
                child: ColoredBox(
                  color: appColors.status(ListStatusTone.onHold).color,
                ),
              ),
            if (dropped > 0)
              Expanded(
                flex: dropped,
                child: ColoredBox(
                  color: appColors.status(ListStatusTone.dropped).color,
                ),
              ),
            if (planned > 0)
              Expanded(
                flex: planned,
                child: ColoredBox(
                  color: appColors
                      .status(ListStatusTone.planned)
                      .color
                      .withValues(alpha: 0.4),
                ),
              ),
            if (remaining > 0)
              Expanded(
                flex: remaining,
                child: ColoredBox(
                  color: cs.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
          ],
        ),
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
    final st = status?.status.toLowerCase();
    final color = relationStatusColor(context, status);
    final isCompleted = st == 'completed';
    final isPlanned = st == 'plan_to_watch' || st == 'plan_to_read';
    final isActive =
        st == 'watching' || st == 'reading' || (status?.repeating ?? false);
    final total = entry.unitCount ?? 0;

    // Planned entries must never fake watched progress.
    double fraction;
    if (isCompleted) {
      fraction = 1.0;
    } else if (isPlanned || status == null) {
      fraction = 0.0;
    } else if (total > 0) {
      final raw = (status.progress / total).clamp(0.0, 1.0);
      fraction = raw > 0 ? raw.clamp(0.10, 1.0) : (isActive ? 0.12 : 0.0);
    } else {
      fraction = status.progress > 0 ? 0.35 : (isActive ? 0.14 : 0.0);
    }

    const double barHeight = 6.0;
    final trackColor = isPlanned && color != null
        ? color.withValues(alpha: 0.32)
        : cs.outlineVariant.withValues(alpha: 0.35);

    return Container(
      width: double.infinity,
      height: barHeight,
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(barHeight / 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: fraction > 0
          ? FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: fraction,
              child: ColoredBox(color: color ?? completedColor),
            )
          : null,
    );
  }
}
