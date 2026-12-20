import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

/// Tracks vertical scroll direction with upward hysteresis so chrome (collapsible
/// top bars + bottom navigation bar) hides when scrolling down and only comes
/// back after a deliberate slight upward scroll (or reaching the top), instead
/// of flickering on the first pixel of upward movement.
class ScrollChromeController extends ChangeNotifier {
  ScrollChromeController({
    this.hideThreshold = 28.0,
    this.revealThreshold = 56.0,
    this.topRevealOffset = 8.0,
  });

  /// Cumulative downward scroll distance (in logical pixels) before collapsing.
  final double hideThreshold;

  /// Cumulative upward scroll distance before revealing chrome again.
  final double revealThreshold;

  /// Scroll offset at or below which chrome is always revealed.
  final double topRevealOffset;

  bool _visible = true;
  double _accumulatedDown = 0.0;
  double _accumulatedUp = 0.0;

  bool get visible => _visible;

  void _setVisible(bool next) {
    if (_visible == next) return;
    _visible = next;
    _accumulatedDown = 0.0;
    _accumulatedUp = 0.0;
    notifyListeners();
  }

  /// Forces chrome visible and resets drag accumulators (e.g. on tab switch,
  /// filter open, or search activation).
  void show() {
    _accumulatedDown = 0.0;
    _accumulatedUp = 0.0;
    if (!_visible) {
      _visible = true;
      notifyListeners();
    }
  }

  /// Processes a [ScrollNotification] from a vertical scrollable. Always returns
  /// `false` so notifications continue bubbling to refresh indicators and other
  /// listeners.
  bool handleNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final metrics = notification.metrics;

    // Non-scrollable or near-top content always keeps chrome revealed.
    if (metrics.maxScrollExtent <= 24.0 || metrics.pixels <= topRevealOffset) {
      show();
      return false;
    }

    if (notification is! ScrollUpdateNotification) return false;
    final delta = notification.scrollDelta;
    if (delta == null || delta == 0.0) return false;

    // Ignore overscroll bounce outside scroll bounds.
    if (metrics.pixels < metrics.minScrollExtent ||
        metrics.pixels > metrics.maxScrollExtent) {
      return false;
    }

    if (delta > 0) {
      // Scrolling down (content moves up).
      _accumulatedUp = 0.0;
      _accumulatedDown += delta;
      if (_visible &&
          metrics.pixels > 16.0 &&
          _accumulatedDown >= hideThreshold) {
        _setVisible(false);
      }
    } else {
      // Scrolling up (content moves down).
      _accumulatedDown = 0.0;
      _accumulatedUp += -delta;
      if (!_visible && _accumulatedUp >= revealThreshold) {
        _setVisible(true);
      }
    }
    return false;
  }
}

/// Exposes the app shell's bottom navigation bar visibility notifier so tabs
/// with scroll-collapsing chrome (My List, Search) can collapse and reveal the
/// bottom navbar in lockstep with their collapsible header rows.
class ShellNavVisibilityScope extends InheritedWidget {
  final ValueNotifier<bool> visible;

  const ShellNavVisibilityScope({
    super.key,
    required this.visible,
    required super.child,
  });

  static ValueNotifier<bool>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ShellNavVisibilityScope>()?.visible;

  @override
  bool updateShouldNotify(ShellNavVisibilityScope oldWidget) =>
      visible != oldWidget.visible;
}

/// Smoothly slides a bottom navigation bar off-screen in response to [visible]
/// without changing its layout height, so content inside an `extendBody: true`
/// [Scaffold] never jumps up or down when navigation collapses or reveals.
class CollapsibleNavBar extends StatelessWidget {
  final ValueListenable<bool> visible;
  final Widget child;

  const CollapsibleNavBar({
    super.key,
    required this.visible,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: visible,
      child: child,
      builder: (context, show, nav) => ClipRect(
        child: AnimatedSlide(
          offset: show ? Offset.zero : const Offset(0, 1),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: IgnorePointer(
            ignoring: !show,
            child: nav,
          ),
        ),
      ),
    );
  }
}
