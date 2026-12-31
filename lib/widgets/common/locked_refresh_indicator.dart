import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared mutable state between [LockedRefreshIndicator] and
/// [RefreshLockScrollPhysics] so pulling past the top edge interactively pulls
/// the content down and reversing upward retracts smoothly without collapsing a
/// floating header or scrolling the underlying vertical page.
class RefreshLockController {
  bool pullLocked = false;

  void resetPull() {
    pullLocked = false;
  }
}

/// Provides a shared [RefreshLockController] to descendant
/// [LockedRefreshIndicator] widgets (for example, inside a [NestedScrollView]
/// whose outer scroll view uses [RefreshLockScrollPhysics]) and ensures
/// [RefreshLockController.pullLocked] resets whenever a vertical drag ends.
class RefreshLockScope extends StatelessWidget {
  const RefreshLockScope({
    super.key,
    required this.controller,
    required this.child,
  });

  final RefreshLockController controller;
  final Widget child;

  static RefreshLockController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_RefreshLockInherited>()
        ?.controller;
  }

  @override
  Widget build(BuildContext context) {
    return _RefreshLockInherited(
      controller: controller,
      child: NotificationListener<ScrollEndNotification>(
        onNotification: (notification) {
          if (notification.metrics.axis == Axis.vertical) {
            controller.resetPull();
          }
          return false;
        },
        child: child,
      ),
    );
  }
}

class _RefreshLockInherited extends InheritedWidget {
  const _RefreshLockInherited({
    required this.controller,
    required super.child,
  });

  final RefreshLockController controller;

  @override
  bool updateShouldNotify(_RefreshLockInherited oldWidget) =>
      controller != oldWidget.controller;
}

/// Vertical scroll physics that routes top overscroll (and upward retraction
/// during the same pull) into [OverscrollNotification]s so the playful refresh
/// header can smoothly displace and retract the content without scrolling or
/// collapsing floating headers. Once released, scrolling works normally even
/// while the refresh callback is still running.
class RefreshLockScrollPhysics extends AlwaysScrollableScrollPhysics {
  const RefreshLockScrollPhysics({
    required this.controller,
    super.parent,
  });

  final RefreshLockController controller;

  @override
  RefreshLockScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return RefreshLockScrollPhysics(
      controller: controller,
      parent: buildParent(ancestor ?? const ClampingScrollPhysics()),
    );
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    if (position.axis == Axis.vertical) {
      if (value < position.minScrollExtent &&
          position.pixels <= position.minScrollExtent) {
        controller.pullLocked = true;
        return value - position.minScrollExtent;
      }
      if (controller.pullLocked &&
          position.pixels <= position.minScrollExtent &&
          value > position.minScrollExtent) {
        return value - position.minScrollExtent;
      }
    }
    return super.applyBoundaryConditions(position, value);
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.axis == Axis.vertical &&
        controller.pullLocked &&
        position.pixels <= position.minScrollExtent) {
      return null;
    }
    return super.createBallisticSimulation(position, velocity);
  }
}

class _PlayfulScrollBehavior extends ScrollBehavior {
  const _PlayfulScrollBehavior({
    required this.base,
    required this.controller,
  });

  final ScrollBehavior base;
  final RefreshLockController controller;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return RefreshLockScrollPhysics(
      controller: controller,
      parent: const ClampingScrollPhysics(),
    );
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    // Suppress the default Android stretch/glow on vertical top overscroll so
    // the playful rubber-band content pull owns the top edge cleanly.
    if (details.direction == AxisDirection.down) {
      return child;
    }
    return base.buildOverscrollIndicator(context, child, details);
  }

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return base.buildScrollbar(context, child, details);
  }
}

/// Ground-zero playful pull-to-refresh container.
///
/// Pulling down at the top edge elastically translates [child] downward while
/// revealing a circular badge with the standard refresh icon that winds up with
/// pull tension, pops with haptic feedback once armed, spins cleanly while
/// [onRefresh] runs, and springs smoothly back when finished or retracted.
class LockedRefreshIndicator extends StatefulWidget {
  const LockedRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.child,
    this.controller,
    this.displacement = 40.0,
    this.edgeOffset = 0.0,
    this.notificationPredicate = defaultScrollNotificationPredicate,
    this.color,
    this.backgroundColor,
    this.triggerMode = RefreshIndicatorTriggerMode.onEdge,
  });

  final RefreshCallback onRefresh;
  final Widget child;
  final RefreshLockController? controller;
  final double displacement;
  final double edgeOffset;
  final ScrollNotificationPredicate notificationPredicate;
  final Color? color;
  final Color? backgroundColor;
  final RefreshIndicatorTriggerMode triggerMode;

  /// Exposed for tests: how far the content must be pulled down to arm refresh.
  static const double triggerExtent = 72.0;

  /// Resting vertical shift of the content while [onRefresh] is running.
  static const double refreshHoldExtent = 60.0;

  /// Maximum elastic displacement during a deep pull.
  static const double maxPullExtent = 124.0;

  @override
  State<LockedRefreshIndicator> createState() => _LockedRefreshIndicatorState();
}

class _LockedRefreshIndicatorState extends State<LockedRefreshIndicator>
    with TickerProviderStateMixin {
  RefreshLockController? _ownedController;

  late final AnimationController _settleController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..addListener(_onSettleTick);

  late final AnimationController _spinController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1333),
  );

  late final AnimationController _armPopController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );

  double _rawPull = 0.0;
  double _pullOffset = 0.0;
  double _settleStart = 0.0;
  double _settleEnd = 0.0;
  bool _armed = false;
  bool _refreshing = false;

  RefreshLockController _resolveController(BuildContext context) {
    return widget.controller ??
        RefreshLockScope.maybeOf(context) ??
        (_ownedController ??= RefreshLockController());
  }

  static double _elasticOffset(double raw) {
    if (raw <= 0.0) return 0.0;
    return LockedRefreshIndicator.maxPullExtent * (1.0 - math.exp(-raw / 150.0));
  }

  void _onSettleTick() {
    final t = Curves.easeOutCubic.transform(_settleController.value);
    final next = _settleStart + (_settleEnd - _settleStart) * t;
    if ((next - _pullOffset).abs() > 0.05 || _settleController.isCompleted) {
      setState(() => _pullOffset = next);
    }
  }

  void _animateOffsetTo(double target) {
    _settleStart = _pullOffset;
    _settleEnd = target;
    if ((_settleStart - _settleEnd).abs() < 0.5) {
      setState(() => _pullOffset = target);
      return;
    }
    _settleController.forward(from: 0.0);
  }

  Future<void> _startRefresh(RefreshLockController controller) async {
    controller.resetPull();
    _rawPull = 0.0;
    setState(() {
      _refreshing = true;
      _armed = false;
    });
    _spinController.repeat();
    _animateOffsetTo(LockedRefreshIndicator.refreshHoldExtent);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        _spinController.stop();
        _spinController.reset();
        setState(() => _refreshing = false);
        _animateOffsetTo(0.0);
      }
    }
  }

  bool _handleScrollNotification(
    ScrollNotification notification,
    RefreshLockController controller,
  ) {
    if (!widget.notificationPredicate(notification)) return false;
    if (notification.metrics.axis != Axis.vertical) return false;

    if (notification is OverscrollNotification) {
      if (_refreshing) return false;
      final delta = -notification.overscroll;
      if (delta > 0) {
        // Pulling down past top edge.
        if (_settleController.isAnimating) _settleController.stop();
        _rawPull += delta;
        final nextOffset = _elasticOffset(_rawPull);
        final nextArmed = nextOffset >= LockedRefreshIndicator.triggerExtent;
        if (nextArmed && !_armed) {
          HapticFeedback.mediumImpact();
          _armPopController.forward(from: 0.0);
        }
        setState(() {
          _pullOffset = nextOffset;
          _armed = nextArmed;
        });
      } else if (delta < 0 && _rawPull > 0) {
        // Reversing upward retracts the pulled content smoothly without scrolling.
        if (_settleController.isAnimating) _settleController.stop();
        _rawPull = (_rawPull + delta).clamp(0.0, double.infinity);
        final nextOffset = _elasticOffset(_rawPull);
        final nextArmed = nextOffset >= LockedRefreshIndicator.triggerExtent;
        if (_rawPull <= 0.0) {
          controller.resetPull();
        }
        setState(() {
          _pullOffset = nextOffset;
          _armed = nextArmed;
        });
      }
      return false;
    }

    if (notification is ScrollEndNotification) {
      controller.resetPull();
      if (_refreshing) return false;
      if (_armed && _pullOffset >= LockedRefreshIndicator.triggerExtent) {
        _startRefresh(controller);
      } else if (_pullOffset > 0.0 || _rawPull > 0.0) {
        _rawPull = 0.0;
        _armed = false;
        _animateOffsetTo(0.0);
      }
      return false;
    }

    return false;
  }

  @override
  void dispose() {
    _settleController.dispose();
    _spinController.dispose();
    _armPopController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _resolveController(context);
    final baseBehavior = ScrollConfiguration.of(context);
    final progress =
        (_pullOffset / LockedRefreshIndicator.triggerExtent).clamp(0.0, 1.4);

    return NotificationListener<ScrollNotification>(
      onNotification: (n) => _handleScrollNotification(n, controller),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Transform.translate(
            offset: Offset(0, _pullOffset),
            child: ScrollConfiguration(
              behavior: _PlayfulScrollBehavior(
                base: baseBehavior,
                controller: controller,
              ),
              child: widget.child,
            ),
          ),
          if (_pullOffset > 0.5 || _refreshing)
            Positioned(
              top: widget.edgeOffset,
              left: 0,
              right: 0,
              height: _pullOffset.clamp(0.0, LockedRefreshIndicator.maxPullExtent),
              child: IgnorePointer(
                child: _PlayfulRefreshHeader(
                  progress: progress,
                  armed: _armed,
                  refreshing: _refreshing,
                  spin: _spinController,
                  armPop: _armPopController,
                  accentColor: widget.color,
                  surfaceColor: widget.backgroundColor,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Circular elastic refresh badge with progressive arc-and-arrow drawing while
/// pulling (matching Android Material SwipeRefreshLayout) transitioning into an
/// indeterminate Material arc spinner while refreshing.
class _PlayfulRefreshHeader extends StatelessWidget {
  const _PlayfulRefreshHeader({
    required this.progress,
    required this.armed,
    required this.refreshing,
    required this.spin,
    required this.armPop,
    this.accentColor,
    this.surfaceColor,
  });

  final double progress;
  final bool armed;
  final bool refreshing;
  final Animation<double> spin;
  final Animation<double> armPop;
  final Color? accentColor;
  final Color? surfaceColor;

  /// Pull fraction (`0..1`) at which the refresh icon animation starts.
  static const double iconStartProgress = 0.5;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fullColor = accentColor ?? scheme.onSurface;
    final mutedColor = scheme.onSurfaceVariant;
    final bg = surfaceColor ??
        (isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLow);
    final iconProgress = refreshing
        ? 1.0
        : ((progress - iconStartProgress) / (1.0 - iconStartProgress))
            .clamp(0.0, 1.0);
    final overPull = (progress - 1.0).clamp(0.0, 0.4);
    final badgeOpacity = refreshing
        ? 1.0
        : Curves.easeOut.transform((iconProgress * 1.6).clamp(0.0, 1.0));
    final painterProgress = refreshing ? progress : (iconProgress + overPull);

    return AnimatedBuilder(
      animation: Listenable.merge([spin, armPop]),
      builder: (context, _) {
        final pop = armPop.value == 0.0
            ? 0.0
            : math.sin(armPop.value * math.pi) * 0.14;
        final scale = (refreshing
                ? 1.0
                : (0.78 + 0.22 * iconProgress + overPull * 0.06)) +
            pop;

        return Center(
          child: Opacity(
            opacity: badgeOpacity,
            child: Transform.scale(
              scale: scale,
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: bg,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.12),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Center(
                  child: CustomPaint(
                    key: const ValueKey('playful-refresh-icon'),
                    size: const Size.square(24),
                    painter: _SwipeRefreshArrowPainter(
                      progress: painterProgress,
                      refreshing: refreshing,
                      spinValue: spin.value,
                      fullColor: fullColor,
                      mutedColor: mutedColor,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SwipeRefreshArrowPainter extends CustomPainter {
  const _SwipeRefreshArrowPainter({
    required this.progress,
    required this.refreshing,
    required this.spinValue,
    required this.fullColor,
    required this.mutedColor,
  });

  final double progress;
  final bool refreshing;
  final double spinValue;
  final Color fullColor;
  final Color mutedColor;

  static const double _strokeWidth = 2.6;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - _strokeWidth * 2.4) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    if (refreshing) {
      final head = const Interval(0.0, 0.5, curve: Curves.fastOutSlowIn)
          .transform(spinValue);
      final tail = const Interval(0.5, 1.0, curve: Curves.fastOutSlowIn)
          .transform(spinValue);
      final baseRotation = spinValue * 2 * math.pi;
      final startAngle = baseRotation + tail * 1.5 * math.pi;
      final sweepAngle =
          math.max(0.16 * math.pi, (head - tail) * 1.5 * math.pi + 0.16 * math.pi);

      final paint = Paint()
        ..color = fullColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = _strokeWidth
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(rect, startAngle, sweepAngle, false, paint);
      return;
    }

    final clamped = progress.clamp(0.0, 1.0);
    if (clamped <= 0.01) return;
    final overPull = (progress - 1.0).clamp(0.0, 0.4);
    final easedOut = Curves.easeOut.transform(clamped);
    final easedIn = Curves.easeIn.transform(clamped);

    final sweepAngle = (0.10 + 1.48 * easedOut) * math.pi;
    final startAngle = (-0.12 + 0.48 * clamped + 0.55 * overPull) * math.pi;
    final alpha = (0.28 + 0.72 * easedIn).clamp(0.0, 1.0);
    final color = Color.lerp(mutedColor, fullColor, easedIn)!.withValues(alpha: alpha);

    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth
      ..strokeCap = StrokeCap.butt;
    canvas.drawArc(rect, startAngle, sweepAngle, false, arcPaint);

    // Draw the progressive triangular arrowhead at the leading clockwise tip.
    final tipAngle = startAngle + sweepAngle;
    final tip = Offset(
      center.dx + radius * math.cos(tipAngle),
      center.dy + radius * math.sin(tipAngle),
    );
    final arrowScale = 0.42 + 0.58 * easedOut;
    final halfBase = _strokeWidth * 1.45 * arrowScale;
    final tipLength = _strokeWidth * 1.65 * arrowScale;

    canvas.save();
    canvas.translate(tip.dx, tip.dy);
    canvas.rotate(tipAngle + math.pi / 2);
    final arrowPath = Path()
      ..moveTo(-tipLength * 0.15, -halfBase)
      ..lineTo(tipLength * 0.85, 0)
      ..lineTo(-tipLength * 0.15, halfBase)
      ..close();
    canvas.drawPath(
      arrowPath,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SwipeRefreshArrowPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.refreshing != refreshing ||
      oldDelegate.spinValue != spinValue ||
      oldDelegate.fullColor != fullColor ||
      oldDelegate.mutedColor != mutedColor;
}
