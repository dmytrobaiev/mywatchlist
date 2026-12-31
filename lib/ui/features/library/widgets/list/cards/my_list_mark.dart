import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/animegridcard.dart' show NodeStatusValue;
import 'package:mywatchlist/ui/features/library/widgets/list/cards/entry_parts.dart' show listStatusIcon;
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart' show ListEntryStatus;

/// The signed-in user's own entry for a title on another user's list: a pill
/// with a warm status accent colour showing the status icon + star & score
/// (or the status icon + shortened status label when unscored).
class MyListMark extends StatelessWidget {
  const MyListMark({
    super.key,
    required this.id,
    required this.category,
    this.dense = false,
    this.onImage = false,
    this.cache,
    this.emptyFallback,
  });

  final int id;

  /// `anime` or `manga`.
  final String category;

  /// The tighter form for small cards and covers.
  final bool dense;

  /// Drawn over a cover: a thin outline keeps it apart from the picture.
  final bool onImage;

  /// The user's statuses (tests give their own).
  final ListStatusCache? cache;

  /// Optional widget shown when the title is not on the signed-in user's list.
  final Widget? emptyFallback;

  static ListEntryStatus? _parseStatus(String? raw) => switch (raw) {
        'watching' || 'reading' => ListEntryStatus.current,
        'completed' => ListEntryStatus.completed,
        'on_hold' => ListEntryStatus.onHold,
        'dropped' => ListEntryStatus.dropped,
        'plan_to_watch' || 'plan_to_read' => ListEntryStatus.planned,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final source = cache ?? ListStatusCache.instance;
    return ValueListenableBuilder<CachedListStatus?>(
      valueListenable: source.watch(id, category: category),
      builder: (context, entry, _) {
        if (entry == null) return emptyFallback ?? const SizedBox.shrink();
        final value = NodeStatusValue.fromString(entry.status);
        final role = value.role(context);
        final label = value.status;
        if (role == null || label == null) return emptyFallback ?? const SizedBox.shrink();
        final statusEnum = _parseStatus(entry.status);
        final s = S.current;
        final full = value.fullLabel ?? label;
        final theme = Theme.of(context);
        final warmBg = Color.alphaBlend(
          const Color(0xFFFFB300).withValues(alpha: 0.14),
          role.container,
        );
        final style = theme.textTheme.labelSmall?.copyWith(
          color: role.onContainer,
          fontWeight: FontWeight.w700,
          fontSize: dense ? 10 : 11,
          height: 1.1,
        );
        final iconSize = dense ? 12.0 : 13.0;
        final hasScore = entry.score > 0;
        return Semantics(
          label: hasScore ? s.Mlp_Mine_Score(full, entry.score) : s.Mlp_Mine(full),
          excludeSemantics: true,
          child: Container(
            key: ValueKey('my-list-$category-$id'),
            padding: EdgeInsets.symmetric(horizontal: dense ? 6 : 8, vertical: dense ? 2.5 : 3.5),
            decoration: BoxDecoration(
              color: warmBg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: role.onContainer.withValues(alpha: onImage ? 0.35 : 0.16),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(listStatusIcon(statusEnum), size: iconSize, color: role.onContainer),
                if (hasScore) ...[
                  SizedBox(width: dense ? 3 : 4),
                  Icon(Icons.star_rounded, size: iconSize, color: role.onContainer),
                  const SizedBox(width: 2),
                  Text('${entry.score}', style: style),
                ] else ...[
                  const SizedBox(width: 3),
                  Text(label, style: style),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
