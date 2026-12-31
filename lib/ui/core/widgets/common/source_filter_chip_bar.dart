import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;

/// Compact source filter chip bar (Catalogue.moe style) used inside unified
/// Community, Reviews, and Activity sections to blend MAL, AniList, and Kitsu
/// content within a single unified screen rather than switching apps.
class SourceFilterChipBar extends StatelessWidget {
  const SourceFilterChipBar({
    super.key,
    required this.sources,
    required this.selected,
    required this.onSelected,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
  });

  final List<AccountType> sources;
  final AccountType selected;
  final ValueChanged<AccountType> onSelected;
  final EdgeInsetsGeometry padding;

  static String labelFor(AccountType tracker) => switch (tracker) {
        AccountType.myanimelist => 'MAL',
        AccountType.anilist => 'AniList',
        AccountType.kitsu => 'Kitsu',
        AccountType.simkl => 'Simkl',
        AccountType.none => 'All',
      };

  @override
  Widget build(BuildContext context) {
    if (sources.length <= 1) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        children: [
          for (var i = 0; i < sources.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            ChoiceChip(
              label: Text(labelFor(sources[i])),
              selected: sources[i] == selected,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onSelected(sources[i]),
            ),
          ],
        ],
      ),
    );
  }
}
