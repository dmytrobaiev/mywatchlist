import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/MAL/review/review_item.dart' show recommendationColor;
import 'package:mywatchlist/widgets/MAL/review/review_logic.dart';

/// Filters of a review list: sort and MAL-supported tags/flags.
@immutable
class ReviewFilters {
  final ReviewSort sort;
  final Set<String> tags;

  const ReviewFilters({this.sort = ReviewSort.helpful, this.tags = const {}});

  bool get narrowed => tags.isNotEmpty;

  ReviewFilters copyWith({ReviewSort? sort, Set<String>? tags}) => ReviewFilters(
        sort: sort ?? this.sort,
        tags: tags ?? this.tags,
      );

  /// The same sort without tag filters.
  ReviewFilters cleared() => ReviewFilters(sort: sort);
}

/// Filter row above reviews: grouped Sort dropdown, optional active clear chip,
/// Sentiment pills, and Tag/Flag pills in one sleek horizontal M3 capsule strip.
class ReviewFilterBar extends StatelessWidget {
  final ReviewFilters filters;
  final Map<int, int> distribution;
  final List<String> tags;
  final ValueChanged<ReviewFilters> onChanged;
  final EdgeInsetsGeometry padding;

  const ReviewFilterBar({
    super.key,
    required this.filters,
    required this.distribution,
    required this.tags,
    required this.onChanged,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
  });

  static const Set<String> _sentimentTags = {
    'Recommended',
    'Mixed Feelings',
    'Not Recommended',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sentiments = [for (final t in tags) if (_sentimentTags.contains(t)) t];
    final otherTags = [for (final t in tags) if (!_sentimentTags.contains(t)) t];

    return Padding(
      padding: padding,
      child: SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            _buildSortSelect(theme),
            if (filters.narrowed) _buildClearChip(theme),
            if (sentiments.isNotEmpty || otherTags.isNotEmpty) _buildDivider(theme),
            for (final tag in sentiments) _buildTagButton(context, theme, tag, isSentiment: true),
            if (sentiments.isNotEmpty && otherTags.isNotEmpty) _buildDivider(theme),
            for (final tag in otherTags) _buildTagButton(context, theme, tag, isSentiment: false),
          ],
        ),
      ),
    );
  }

  Widget _buildDivider(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: SizedBox(
        width: 1,
        child: ColoredBox(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
    );
  }

  Widget _buildSortSelect(ThemeData theme) {
    final sort = filters.sort;
    final scheme = theme.colorScheme;
    final isCustomSort = sort != ReviewSort.helpful;
    final bg = isCustomSort ? scheme.secondaryContainer : scheme.surfaceContainerHigh;
    final fg = isCustomSort ? scheme.onSecondaryContainer : scheme.onSurface;
    return Material(
      color: bg,
      shape: StadiumBorder(
        side: BorderSide(
          color: isCustomSort
              ? Colors.transparent
              : scheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: PopupMenuButton<ReviewSort>(
        tooltip: S.current.Social_Reviews_Sort,
        position: PopupMenuPosition.under,
        offset: const Offset(0, 6),
        clipBehavior: Clip.antiAlias,
        onSelected: (value) => onChanged(filters.copyWith(sort: value)),
        itemBuilder: (_) => [
          for (final option in ReviewSort.values)
            PopupMenuItem<ReviewSort>(
              value: option,
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Icon(
                    option.icon,
                    size: 17,
                    color: option == sort ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      option.label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: option == sort ? FontWeight.w600 : FontWeight.w400,
                        color: option == sort ? scheme.primary : scheme.onSurface,
                      ),
                    ),
                  ),
                  if (option == sort) ...[
                    const SizedBox(width: 10),
                    Icon(Icons.check_rounded, size: 17, color: scheme.primary),
                  ],
                ],
              ),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(sort.icon, size: 15, color: fg),
              const SizedBox(width: 5),
              Text(
                sort.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: fg.withValues(alpha: 0.8)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildClearChip(ThemeData theme) {
    final scheme = theme.colorScheme;
    final count = filters.tags.length;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 6),
      child: _Pill(
        color: scheme.errorContainer.withValues(alpha: 0.75),
        onTap: () => onChanged(filters.cleared()),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.close_rounded, size: 14, color: scheme.onErrorContainer),
            const SizedBox(width: 4),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: scheme.onErrorContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTagButton(
    BuildContext context,
    ThemeData theme,
    String tag, {
    required bool isSentiment,
  }) {
    final scheme = theme.colorScheme;
    final selected = filters.tags.contains(tag);
    final Color background;
    final Color foreground;
    final Color? border;
    if (selected && isSentiment) {
      final accent = recommendationColor(context, tag);
      background = accent.withValues(alpha: 0.16);
      foreground = accent;
      border = accent.withValues(alpha: 0.45);
    } else if (selected) {
      background = scheme.primaryContainer;
      foreground = scheme.onPrimaryContainer;
      border = Colors.transparent;
    } else {
      background = scheme.surfaceContainerLow;
      foreground = scheme.onSurfaceVariant;
      border = scheme.outlineVariant.withValues(alpha: 0.5);
    }
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: _Pill(
        color: background,
        borderColor: border,
        onTap: () {
          final next = {...filters.tags};
          selected ? next.remove(tag) : next.add(tag);
          onChanged(filters.copyWith(tags: next));
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(Icons.check_rounded, size: 14, color: foreground),
              const SizedBox(width: 4),
            ],
            Text(
              tag,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Capsule filter button; wraps [child] with the tap area of a Material pill.
class _Pill extends StatelessWidget {
  final Color color;
  final Color? borderColor;
  final Widget child;
  final VoidCallback? onTap;

  const _Pill({required this.color, this.borderColor, required this.child, this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 34,
      child: Material(
        color: color,
        shape: StadiumBorder(
          side: borderColor != null && borderColor != Colors.transparent
              ? BorderSide(color: borderColor!, width: 1)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

/// Bars of the number of reviews per score (1 to 10).
class ReviewDistributionDialog extends StatelessWidget {
  final Map<int, int> distribution;

  const ReviewDistributionDialog({super.key, required this.distribution});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final format = NumberFormat.compact(locale: Localizations.localeOf(context).toString());
    final maxCount = distribution.values.reduce((a, b) => a > b ? a : b);
    final total = distribution.values.fold(0, (a, b) => a + b);

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Icon(Icons.bar_chart, color: theme.colorScheme.primary, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(S.current.Social_Reviews_Score_Distribution, style: const TextStyle(fontSize: 16)),
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        height: 260,
        child: Column(
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var score = 1; score <= 10; score++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if ((distribution[score] ?? 0) > 0)
                              Text(format.format(distribution[score]), style: const TextStyle(fontSize: 9)),
                            const SizedBox(height: 4),
                            Container(
                              height: maxCount > 0 ? (distribution[score] ?? 0) / maxCount * 180 : 0,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '$score',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              S.current.Social_Reviews_Count(total),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(S.current.Social_Close)),
      ],
    );
  }
}
