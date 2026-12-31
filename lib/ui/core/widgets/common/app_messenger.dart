import 'package:flutter/material.dart';

/// The app's [ScaffoldMessenger] (#518): every `showSnackBar` of the app, whatever it built,
/// shows as one floating pill (dark, centred, as wide as its text, a close ×, the action
/// left of it). Placed above the navigator by `MaterialApp.builder`, so every page's
/// `ScaffoldMessenger.of(context)` finds it.
class AppMessenger extends ScaffoldMessenger {
  const AppMessenger({super.key, required super.child});

  @override
  ScaffoldMessengerState createState() => _AppMessengerState();
}

class _AppMessengerState extends ScaffoldMessengerState {
  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) =>
      super.showSnackBar(
          asPill(snackBar, hide: () => hideCurrentSnackBar(), width: pillWidth(context, snackBar)),
          snackBarAnimationStyle: snackBarAnimationStyle);
}

/// The width of [snackBar]'s pill when its message is plain text (the bar is then exactly
/// the pill, so taps beside it reach the page), else null (full width, inset).
double? pillWidth(BuildContext context, SnackBar snackBar) {
  final content = snackBar.content;
  final text = content is Text ? (content.data ?? content.textSpan?.toPlainText()) : null;
  if (text == null) return null;
  final theme = Theme.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  double measure(String value, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: value, style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  var width = MessagePill.startPadding +
      measure(text, MessagePill.textStyle(theme)) +
      MessagePill.closeWidth +
      MessagePill.endPadding;
  final action = snackBar.action;
  width += action == null
      ? 4
      : 8 + 2 * 12 + measure(action.label, theme.textTheme.labelLarge);
  final room = MediaQuery.sizeOf(context).width - 32;
  return width.ceilToDouble().clamp(0, room).toDouble();
}

const ValueKey<String> _pillKey = ValueKey('mwl-message-pill');

/// [snackBar] drawn as the app's pill: a transparent floating bar holding the pill, so taps
/// beside it reach the page. [hide] closes it (the × and the action).
SnackBar asPill(SnackBar snackBar, {required VoidCallback hide, double? width}) {
  if (snackBar.key == _pillKey) return snackBar;
  return SnackBar(
    key: _pillKey,
    content: MessagePill(content: snackBar.content, action: snackBar.action, onClose: hide),
    backgroundColor: Colors.transparent,
    elevation: 0,
    behavior: SnackBarBehavior.floating,
    padding: EdgeInsets.zero,
    width: width,
    margin: width == null ? const EdgeInsets.fromLTRB(16, 0, 16, 20) : null,
    hitTestBehavior: HitTestBehavior.deferToChild,
    duration: snackBar.duration,
    onVisible: snackBar.onVisible,
    dismissDirection: snackBar.dismissDirection ?? DismissDirection.down,
    animation: snackBar.animation,
    clipBehavior: Clip.none,
  );
}

/// The pill itself: the message, the action (if any) and a close ×.
class MessagePill extends StatelessWidget {
  const MessagePill({super.key, required this.content, this.action, required this.onClose});

  final Widget content;
  final SnackBarAction? action;
  final VoidCallback onClose;

  static const Color background = Color(0xF2222428);
  static const Color foreground = Color(0xFFF1F3F4);
  static const double startPadding = 22;
  static const double endPadding = 6;

  /// The × button (compact density, 18 px icon).
  static const double closeWidth = 40;

  static TextStyle? textStyle(ThemeData theme) =>
      theme.textTheme.bodyMedium?.copyWith(color: foreground, fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // A light accent on the dark pill, in light and dark themes.
    final accent = theme.brightness == Brightness.dark ? colors.primary : colors.inversePrimary;
    final action = this.action;
    return Center(
      child: Material(
        color: background,
        elevation: 6,
        shadowColor: Colors.black54,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(startPadding, 4, endPadding, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: DefaultTextStyle.merge(
                    style: textStyle(theme) ?? const TextStyle(color: foreground),
                    child: IconTheme.merge(
                      data: const IconThemeData(color: foreground),
                      child: content,
                    ),
                  ),
                ),
              ),
              if (action != null) ...[
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: action.textColor ?? accent,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    action.onPressed();
                    onClose();
                  },
                  child: Text(action.label),
                ),
              ] else
                const SizedBox(width: 4),
              IconButton(
                constraints: const BoxConstraints.tightFor(width: closeWidth, height: closeWidth),
                padding: EdgeInsets.zero,
                onPressed: onClose,
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: foreground.withValues(alpha: .8),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
