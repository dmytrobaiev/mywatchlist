import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Base entry for [AppPopupMenu] and [showAppMenu].
sealed class AppMenuEntry<T> {
  const AppMenuEntry();
}

/// A selectable action or choice inside [AppPopupMenu] / [showAppMenu].
class AppMenuItem<T> extends AppMenuEntry<T> {
  const AppMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.selected = false,
    this.destructive = false,
    this.enabled = true,
    this.onTap,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool selected;
  final bool destructive;
  final bool enabled;

  /// Optional callback invoked when this entry is tapped (useful when `T` is `void`).
  final VoidCallback? onTap;
}

/// A thin horizontal divider between groups of [AppMenuItem]s.
class AppMenuDivider<T> extends AppMenuEntry<T> {
  const AppMenuDivider({this.height = 12});

  final double height;
}

/// A non-interactive header or hint row inside an [AppPopupMenu].
class AppMenuHeader<T> extends AppMenuEntry<T> {
  const AppMenuHeader(this.label);

  final String label;
}

/// Opens a Material 3 popup menu anchored cleanly to [anchorContext]'s render
/// box: opens below with a 6 px gap when room allows, or flips cleanly above
/// when near the bottom of the screen so it never collides with its trigger.
///
/// Uses `Theme.of(context).popupMenuTheme` (`18 px` rounded border, subtle
/// outline, no `surfaceTint`), `Clip.antiAlias` so ink splashes stay inside the
/// corners, and no `initialValue` grey highlight artifact.
Future<T?> showAppMenu<T>({
  required BuildContext context,
  required List<AppMenuEntry<T>> entries,
  BuildContext? anchorContext,
  BoxConstraints? constraints,
  double itemHeight = 44.0,
  double gap = 6.0,
  bool matchAnchorWidth = false,
}) async {
  if (entries.isEmpty) return null;
  final targetCtx = anchorContext ?? context;
  final box = targetCtx.findRenderObject() as RenderBox?;
  final overlay =
      Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
  if (box == null || overlay == null || !box.hasSize) return null;

  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final isDark = theme.brightness == Brightness.dark;
  final menuTheme = theme.popupMenuTheme;
  final viewPadding = MediaQuery.paddingOf(context);

  const verticalMenuPadding = 12.0;
  var estimatedHeight = verticalMenuPadding;
  for (final e in entries) {
    estimatedHeight += switch (e) {
      AppMenuItem<T>() => itemHeight,
      AppMenuDivider<T>(:final height) => height,
      AppMenuHeader<T>() => 32.0,
    };
  }
  final maxHeightCap = constraints?.maxHeight;
  final effectiveHeight = maxHeightCap != null && maxHeightCap.isFinite
      ? math.min(estimatedHeight, maxHeightCap)
      : math.min(estimatedHeight, overlay.size.height * 0.65);

  final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
  final bottomRight =
      box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay);
  final spaceBelow = overlay.size.height - bottomRight.dy - viewPadding.bottom;
  final spaceAbove = topLeft.dy - viewPadding.top;
  final openBelow =
      spaceBelow >= effectiveHeight + gap + 8 || spaceBelow >= spaceAbove;

  final double menuTop = openBelow
      ? bottomRight.dy + gap
      : (topLeft.dy - gap - effectiveHeight).clamp(
          viewPadding.top + 8,
          (overlay.size.height - effectiveHeight - 8)
              .clamp(viewPadding.top + 8, overlay.size.height),
        );

  // Align to the trigger's right edge when the trigger sits on the right half
  // of the screen, or to its left edge when on the left half.
  final anchorCenterX = (topLeft.dx + bottomRight.dx) / 2;
  final alignRight = anchorCenterX > overlay.size.width / 2;
  final double leftPos;
  final double rightPos;
  if (alignRight) {
    rightPos =
        (overlay.size.width - bottomRight.dx).clamp(8.0, overlay.size.width);
    leftPos = math.max(rightPos + 1, topLeft.dx);
  } else {
    leftPos = topLeft.dx.clamp(8.0, overlay.size.width);
    rightPos = math.max(leftPos + 1, overlay.size.width - bottomRight.dx);
  }

  final effectiveConstraints = constraints ??
      BoxConstraints(
        minWidth: matchAnchorWidth ? math.max(168.0, box.size.width) : 168.0,
        maxWidth: math.max(280.0, box.size.width),
        maxHeight: overlay.size.height * 0.65,
      );

  final popupEntries = <PopupMenuEntry<T>>[
    for (final entry in entries)
      switch (entry) {
        AppMenuDivider<T>(:final height) => PopupMenuDivider(height: height),
        AppMenuHeader<T>(:final label) => PopupMenuItem<T>(
            enabled: false,
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        AppMenuItem<T>(
          :final value,
          :final label,
          :final icon,
          :final selected,
          :final destructive,
          :final enabled,
          :final onTap,
        ) =>
          PopupMenuItem<T>(
            value: value,
            enabled: enabled,
            onTap: onTap,
            height: itemHeight,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 18,
                    color: destructive
                        ? scheme.error
                        : (selected ? scheme.primary : scheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: destructive
                          ? scheme.error
                          : (selected ? scheme.primary : scheme.onSurface),
                    ),
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 10),
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: scheme.primary,
                  ),
                ],
              ],
            ),
          ),
      },
  ];

  return showMenu<T>(
    context: context,
    clipBehavior: Clip.antiAlias,
    constraints: effectiveConstraints,
    color: menuTheme.color ??
        (isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest),
    surfaceTintColor: menuTheme.surfaceTintColor ?? Colors.transparent,
    elevation: menuTheme.elevation ?? 6,
    shadowColor: menuTheme.shadowColor,
    menuPadding: menuTheme.menuPadding ?? const EdgeInsets.symmetric(vertical: 6),
    shape: menuTheme.shape ??
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: isDark ? 0.35 : 0.45),
          ),
        ),
    position: RelativeRect.fromLTRB(
      leftPos,
      menuTop,
      rightPos,
      (overlay.size.height - menuTop).clamp(0.0, overlay.size.height),
    ),
    items: popupEntries,
  );
}

/// Shared declarative popup menu / dropdown component used across the app.
///
/// Unifies menu behavior (smart above/below anchoring, `Clip.antiAlias`, M3
/// menu surface & selected-checkmark styling, no `initialValue` grey bar) while
/// letting every caller supply its own distinct trigger style via [builder],
/// [child], or [icon].
class AppPopupMenu<T> extends StatelessWidget {
  const AppPopupMenu({
    super.key,
    required this.itemBuilder,
    this.onSelected,
    this.builder,
    this.child,
    this.icon,
    this.iconSize,
    this.iconColor,
    this.iconStyle,
    this.iconPadding,
    this.iconConstraints,
    this.tooltip,
    this.enabled = true,
    this.constraints,
    this.itemHeight = 44.0,
    this.gap = 6.0,
    this.matchAnchorWidth = false,
    this.borderRadius,
    this.shape,
  });

  final List<AppMenuEntry<T>> Function(BuildContext context) itemBuilder;
  final ValueChanged<T>? onSelected;

  /// Custom trigger builder receiving an `openMenu` callback (for triggers
  /// that own their own tap handling, such as `FilledButton` or `ActionChip`).
  final Widget Function(BuildContext context, VoidCallback? openMenu)? builder;

  /// Custom trigger face wrapped in an [InkWell].
  final Widget? child;

  /// Icon trigger rendered as a standard [IconButton] when [builder] and
  /// [child] are omitted (defaults to `Icons.more_vert`).
  final Widget? icon;
  final double? iconSize;
  final Color? iconColor;
  final ButtonStyle? iconStyle;
  final EdgeInsetsGeometry? iconPadding;
  final BoxConstraints? iconConstraints;
  final String? tooltip;
  final bool enabled;
  final BoxConstraints? constraints;
  final double itemHeight;
  final double gap;
  final bool matchAnchorWidth;
  final BorderRadius? borderRadius;
  final ShapeBorder? shape;

  Future<void> _open(BuildContext anchorContext) async {
    final entries = itemBuilder(anchorContext);
    if (entries.isEmpty) return;
    final picked = await showAppMenu<T>(
      context: anchorContext,
      anchorContext: anchorContext,
      entries: entries,
      constraints: constraints,
      itemHeight: itemHeight,
      gap: gap,
      matchAnchorWidth: matchAnchorWidth,
    );
    if (picked != null) onSelected?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (anchorContext) {
        final VoidCallback? trigger = enabled ? () => _open(anchorContext) : null;
        if (builder != null) {
          return builder!(anchorContext, trigger);
        }
        if (child != null) {
          Widget ink = InkWell(
            onTap: trigger,
            borderRadius: borderRadius,
            customBorder: shape,
            child: child,
          );
          if (tooltip != null && tooltip!.isNotEmpty) {
            ink = Tooltip(message: tooltip!, child: ink);
          }
          return ink;
        }
        return IconButton(
          tooltip: tooltip,
          icon: icon ?? const Icon(Icons.more_vert),
          iconSize: iconSize,
          color: iconColor,
          style: iconStyle,
          padding: iconPadding,
          constraints: iconConstraints,
          onPressed: trigger,
        );
      },
    );
  }
}
