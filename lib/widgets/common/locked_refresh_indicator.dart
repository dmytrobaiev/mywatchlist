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
/// revealing an animated three-dot spring pill that stretches with tension,
/// pops with haptic feedback once armed, dances playfully while [onRefresh]
/// runs, and springs smoothly back when finished or retracted.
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

  late final AnimationController _waveController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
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
    _waveController.repeat();
    _animateOffsetTo(LockedRefreshIndicator.refreshHoldExtent);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        _waveController.stop();
        _waveController.reset();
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
    _waveController.dispose();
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
                  wave: _waveController,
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

/// Three-dot elastic pill indicator that spreads, stretches, pops when armed,
/// and performs a staggered bounce wave while refreshing.
class _PlayfulRefreshHeader extends StatelessWidget {
  const _PlayfulRefreshHeader({
    required this.progress,
    required this.armed,
    required this.refreshing,
    required this.wave,
    required this.armPop,
    this.accentColor,
    this.surfaceColor,
  });

  final double progress;
  final bool armed;
  final bool refreshing;
  final Animation<double> wave;
  final Animation<double> armPop;
  final Color? accentColor;
  final Color? surfaceColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primary = accentColor ?? scheme.primary;
    final dotColors = [
      primary,
      scheme.tertiary,
      scheme.secondary,
    ];
    final pillBg = surfaceColor ?? scheme.surfaceContainerHigh;
    final clamped = progress.clamp(0.0, 1.0);
    final overPull = (progress - 1.0).clamp(0.0, 0.4);
    final opacity = Curves.easeOut.transform((progress * 1.4).clamp(0.0, 1.0));

    return AnimatedBuilder(
      animation: Listenable.merge([wave, armPop]),
      builder: (context, _) {
        final pop = armPop.value == 0.0
            ? 0.0
            : math.sin(armPop.value * math.pi) * 0.16;
        final scaleX = (0.72 + 0.28 * clamped + overPull * 0.22) + pop;
        final scaleY = (0.72 + 0.28 * clamped - overPull * 0.10) + pop;
        final spread = 4.0 + 4.0 * clamped + overPull * 4.0;

        return Center(
          child: Opacity(
            opacity: opacity,
            child: Transform.scale(
              scaleX: scaleX,
              scaleY: scaleY,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: armed || refreshing
                      ? scheme.primaryContainer.withValues(alpha: 0.9)
                      : pillBg.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: (armed || refreshing ? primary : scheme.outlineVariant)
                        .withValues(alpha: 0.35),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0) SizedBox(width: spread),
                        _dot(
                          index: i,
                          color: dotColors[i],
                          clamped: clamped,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _dot({
    required int index,
    required Color color,
    required double clamped,
  }) {
    final double dy;
    final double dotScale;
    if (refreshing) {
      final phase = (wave.value * 2 * math.pi) - index * 0.85;
      final s = math.sin(phase);
      dy = -s * 5.0;
      dotScale = 0.88 + 0.24 * ((s + 1) / 2);
    } else {
      // Staggered playful anticipation rise as the user pulls down.
      final phase = clamped * math.pi + index * 0.6;
      dy = -math.sin(phase).abs() * (armed ? 3.5 : 2.0) * clamped;
      dotScale = 0.65 + 0.35 * clamped;
    }
    return Transform.translate(
      offset: Offset(0, dy),
      child: Transform.scale(
        scale: dotScale,
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}
