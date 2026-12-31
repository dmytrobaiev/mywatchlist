import 'package:flutter/widgets.dart';

/// Zero-`setState` scroll-linked chrome visibility controller (adapted from
/// Niro's `useScrollToHideTabBar` / `useHeaderHideOnScroll`, following
/// `docs/PERFORMANCE.md`: no `setState` in scroll listeners).
///
/// Exposes [visibility] (`1.0` = visible, `0.0` = hidden) as a [ValueNotifier]
/// driven with directional hysteresis ([threshold] px) so micro-jitters never
/// flicker the bottom bar or header.
class ScrollChromeController {
  ScrollChromeController({
    this.threshold = 30.0,
    this.enabled = true,
  });

  final double threshold;
  bool enabled;

  final ValueNotifier<double> visibility = ValueNotifier<double>(1.0);

  double _lastPixels = 0.0;
  double _accumulator = 0.0;

  bool get isVisible => visibility.value >= 0.5;

  /// Explicitly reveals chrome (e.g. on tab switch or route change).
  void show() {
    _accumulator = 0.0;
    if (visibility.value != 1.0) {
      visibility.value = 1.0;
    }
  }

  /// Feed from a `NotificationListener<ScrollNotification>`. Always returns
  /// `false` so scroll notifications bubble normally.
  bool handleScrollNotification(ScrollNotification notification) {
    if (!enabled) {
      show();
      return false;
    }
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final pixels = notification.metrics.pixels;
    if (pixels <= 0) {
      _lastPixels = 0.0;
      show();
      return false;
    }
    if (notification is! ScrollUpdateNotification) return false;

    final delta = notification.scrollDelta ?? (pixels - _lastPixels);
    _lastPixels = pixels;
    if (delta == 0.0) return false;

    if (delta > 0) {
      // Scrolling down -> hide after passing directional threshold.
      _accumulator = _accumulator > 0 ? _accumulator + delta : delta;
      if (_accumulator >= threshold && visibility.value != 0.0) {
        visibility.value = 0.0;
      }
    } else if (delta < 0) {
      // Scrolling up -> show after passing directional threshold.
      _accumulator = _accumulator < 0 ? _accumulator + delta : delta;
      if (_accumulator <= -threshold && visibility.value != 1.0) {
        visibility.value = 1.0;
      }
    }
    return false;
  }

  void dispose() {
    visibility.dispose();
  }
}
