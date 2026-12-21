import 'package:flutter/material.dart';

/// One choice in [CategoryToggle].
class CategoryToggleItem<T> {
  final T value;
  final String label;

  const CategoryToggleItem({required this.value, required this.label});
}

/// Clean typographic category toggle (e.g. `Anime` | `Manga`): active item in
/// bold high-contrast ink with a short rounded accent underline bar beneath it;
/// inactive items in muted weight without any boxed border.
class CategoryToggle<T> extends StatelessWidget {
  final List<CategoryToggleItem<T>> items;
  final T selected;
  final ValueChanged<T> onSelected;
  final double fontSize;
  final double spacing;

  const CategoryToggle({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.fontSize = 21,
    this.spacing = 22,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) SizedBox(width: spacing),
            _ToggleTab<T>(
              item: items[i],
              isSelected: items[i].value == selected,
              fontSize: fontSize,
              activeColor: scheme.onSurface,
              inactiveColor: scheme.onSurfaceVariant.withValues(alpha: 0.72),
              indicatorColor: scheme.primary,
              onTap: () => onSelected(items[i].value),
            ),
          ],
        ],
      ),
    );
  }
}

class _ToggleTab<T> extends StatelessWidget {
  final CategoryToggleItem<T> item;
  final bool isSelected;
  final double fontSize;
  final Color activeColor;
  final Color inactiveColor;
  final Color indicatorColor;
  final VoidCallback onTap;

  const _ToggleTab({
    required this.item,
    required this.isSelected,
    required this.fontSize,
    required this.activeColor,
    required this.inactiveColor,
    required this.indicatorColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final baseStyle = Theme.of(context).textTheme.titleLarge;
    return Semantics(
      button: true,
      selected: isSelected,
      label: item.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                style: (baseStyle ?? const TextStyle()).copyWith(
                  fontSize: fontSize,
                  height: 1.15,
                  letterSpacing: -0.3,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected ? activeColor : inactiveColor,
                ),
                child: Text(
                  item.label,
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
              const SizedBox(height: 5),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                width: isSelected ? 22 : 0,
                height: 3.5,
                decoration: BoxDecoration(
                  color: isSelected ? indicatorColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
