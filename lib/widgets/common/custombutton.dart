import 'package:flutter/material.dart';

class PlainButton extends StatelessWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPressed;
  final Color? overlayColor;
  final Color? buttonColor;
  final EdgeInsets? padding;
  final OutlinedBorder? shape;
  final AlignmentGeometry? alignment;

  const PlainButton({
    super.key,
    this.onPressed,
    this.overlayColor,
    this.buttonColor,
    this.padding,
    this.shape,
    this.onLongPressed,
    required this.child,
    this.alignment,
  });
  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      onLongPress: onLongPressed,
      style: ButtonStyle(
        alignment: alignment,
        padding: WidgetStateProperty.all(
          padding ?? EdgeInsets.symmetric(horizontal: 30, vertical: 4),
        ),
        backgroundColor: WidgetStateProperty.all(
          (onPressed == null && buttonColor != null)
              ? buttonColor?.withValues(alpha: .5)
              : buttonColor,
        ),
        overlayColor: WidgetStateProperty.all(overlayColor),
        shape: WidgetStateProperty.all(shape),
      ),
      child: child,
    );
  }
}

class BorderButton extends StatelessWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final Color? overlayColor;
  final Color? borderColor;
  final Color? buttonColor;
  final BorderSide? borderSide;
  final EdgeInsets? padding;
  final double borderRadius;
  final double borderWidth;

  const BorderButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.overlayColor,
    this.borderSide,
    this.buttonColor,
    this.padding,
    this.borderWidth = 2.0,
    this.borderRadius = 12,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final side = borderSide ??
        (borderColor != null ? BorderSide(color: borderColor!, width: borderWidth) : BorderSide.none);
    return PlainButton(
      buttonColor: buttonColor,
      onPressed: onPressed,
      overlayColor: overlayColor,
      padding: padding,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(borderRadius),
        side: side,
      ),
      child: child,
    );
  }
}

class ShadowButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final FocusNode? focusNode;
  final bool autofocus;
  final Clip? clipBehavior;
  final Widget child;
  final OutlinedBorder? shape;
  final Color? backgroundColor;
  final Color? overlayColor;
  final EdgeInsets? padding;
  final double? elevation;

  const ShadowButton(
      {super.key,
      required this.onPressed,
      this.onLongPress,
      this.focusNode,
      this.autofocus = false,
      this.shape,
      this.elevation,
      this.backgroundColor,
      this.overlayColor,
      this.clipBehavior = Clip.none,
      this.padding,
      required this.child});

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onPressed,
      onLongPress: onLongPress,
      clipBehavior: clipBehavior ?? Clip.none,
      autofocus: autofocus,
      focusNode: focusNode,
      style: ButtonStyle(
        elevation: WidgetStateProperty.all(elevation),
        padding: WidgetStateProperty.all(padding),
        backgroundColor: WidgetStateProperty.all(backgroundColor),
        overlayColor: WidgetStateProperty.all(overlayColor),
        shape: WidgetStateProperty.all(shape),
      ),
      child: child,
    );
  }
}

class ToolTipButton extends StatelessWidget {
  final Widget child;
  final String message;
  final EdgeInsets? padding;
  final VoidCallback? onTap;
  final bool useInkWell;
  final bool usePadding;
  final GlobalKey toolTipKey = GlobalKey(debugLabel: 'tooltip');
  ToolTipButton({
    super.key,
    required this.child,
    required this.message,
    this.padding,
    this.onTap,
    this.useInkWell = true,
    this.usePadding = false,
  });

  showToolTip() {
    final dynamic tooltip = toolTipKey.currentState;
    tooltip.ensureTooltipVisible();
  }

  @override
  Widget build(BuildContext context) {
    final buttonChild = usePadding
        ? Padding(
            padding:
                padding ?? EdgeInsets.symmetric(horizontal: 15, vertical: 5),
            child: child)
        : child;
    onLongPress() {
      if (onTap != null) {
        showToolTip();
      }
    }

    onButtonTap() {
      if (onTap != null) {
        onTap!();
      } else {
        showToolTip();
      }
    }

    return Tooltip(
      message: message,
      key: toolTipKey,
      child: useInkWell
          ? InkWell(
              onLongPress: onLongPress,
              onTap: onButtonTap,
              borderRadius: BorderRadius.circular(12),
              child: buttonChild,
            )
          : GestureDetector(
              onLongPress: onLongPress,
              onTap: onButtonTap,
              child: buttonChild,
            ),
    );
  }
}
