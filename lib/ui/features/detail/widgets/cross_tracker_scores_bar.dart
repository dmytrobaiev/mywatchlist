import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;

/// Compact horizontal strip of normalized cross-tracker scores produced by
/// `MergeMediaDetail` (`MediaDetailSnapshot.scoresBySource`).
///
/// Renders only when at least one score exists (or two+ sources when
/// [onlyWhenMultiple] is true) and matches surrounding metadata chip styles.
class CrossTrackerScoresBar extends StatelessWidget {
  const CrossTrackerScoresBar({
    super.key,
    required this.scoresBySource,
    this.primarySource,
    this.onlyWhenMultiple = true,
  });

  final Map<AccountType, double> scoresBySource;
  final AccountType? primarySource;
  final bool onlyWhenMultiple;

  static const List<AccountType> _order = [
    AccountType.myanimelist,
    AccountType.anilist,
    AccountType.kitsu,
    AccountType.simkl,
  ];

  static String _shortLabel(AccountType tracker) => switch (tracker) {
        AccountType.myanimelist => 'MAL',
        AccountType.anilist => 'AniList',
        AccountType.kitsu => 'Kitsu',
        AccountType.simkl => 'Simkl',
        _ => tracker.name,
      };

  @override
  Widget build(BuildContext context) {
    final entries = <MapEntry<AccountType, double>>[
      for (final t in _order)
        if (scoresBySource.containsKey(t) && scoresBySource[t]! > 0)
          MapEntry(t, scoresBySource[t]!),
    ];
    if (entries.isEmpty || (onlyWhenMultiple && entries.length < 2)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final entry in entries)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: entry.key == primarySource
                  ? scheme.primaryContainer.withValues(alpha: 0.55)
                  : scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _shortLabel(entry.key),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 5),
                Icon(
                  Icons.star_rounded,
                  size: 13,
                  color: scheme.primary,
                ),
                const SizedBox(width: 2),
                Text(
                  entry.value.toStringAsFixed(2),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
