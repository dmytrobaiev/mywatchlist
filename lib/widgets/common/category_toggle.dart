import 'package:flutter/material.dart';

/// Visual style of [CategoryToggle].
enum CategoryToggleStyle {
  /// Default style used on Explore and Profile: uniform font size with a short
  /// accent underline beneath the selected tab.
  underlined,

  /// Editorial My List header style: large bold active label paired with
  /// smaller muted inactive labels, baseline-aligned without an underline bar.
  editorial,
}

/// One choice in [CategoryToggle].
class CategoryToggleItem<T> {
  final T value;
  final String label;

  const CategoryToggleItem({required this.value, required this.label});
}

/// Clean typographic category toggle (e.g. `Anime` | `Manga`).
class CategoryToggle<T> extends StatelessWidget {
  final List<CategoryToggleItem<T>> items;
  final T selected;
  final ValueChanged<T> onSelected;
  final double fontSize;
  final double spacing;
  final CategoryToggleStyle style;

  const CategoryToggle({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.fontSize = 21,
    this.spacing = 22,
    this.style = CategoryToggleStyle.underlined,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isEditorial = style == CategoryToggleStyle.editorial;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: isEditorial
            ? CrossAxisAlignment.baseline
            : CrossAxisAlignment.center,
        textBaseline: isEditorial ? TextBaseline.alphabetic : null,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) SizedBox(width: isEditorial ? 16 : spacing),
            isEditorial
                ? _EditorialToggleTab<T>(
                    item: items[i],
                    isSelected: items[i].value == selected,
                    activeColor: scheme.onSurface,
                    inactiveColor:
                        scheme.onSurfaceVariant.withValues(alpha: 0.65),
                    onTap: () => onSelected(items[i].value),
                  )
                : _ToggleTab<T>(
                    item: items[i],
                    isSelected: items[i].value == selected,
                    fontSize: fontSize,
                    activeColor: scheme.onSurface,
                    inactiveColor:
                        scheme.onSurfaceVariant.withValues(alpha: 0.72),
                    indicatorColor: scheme.primary,
                    onTap: () => onSelected(items[i].value),
                  ),
          ],
        ],
      ),
    );
  }
}

class _EditorialToggleTab<T> extends StatelessWidget {
  final CategoryToggleItem<T> item;
  final bool isSelected;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  const _EditorialToggleTab({
    required this.item,
    required this.isSelected,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final baseStyle = Theme.of(context).textTheme.headlineMedium ??
        Theme.of(context).textTheme.titleLarge;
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
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 190),
            curve: Curves.easeOutCubic,
            style: (baseStyle ?? const TextStyle()).copyWith(
              fontSize: isSelected ? 28 : 20,
              height: 1.1,
              letterSpacing: isSelected ? -0.6 : -0.2,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              color: isSelected ? activeColor : inactiveColor,
            ),
            child: Text(
              item.label,
              maxLines: 1,
              softWrap: false,
            ),
          ),
        ),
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
