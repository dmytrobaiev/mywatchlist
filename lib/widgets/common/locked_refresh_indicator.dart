import 'package:flutter/material.dart';

/// Shared mutable state between [LockedRefreshIndicator] and
/// [RefreshLockScrollPhysics] so pulling past the top edge and reversing
/// upward retracts the refresh indicator instead of collapsing a floating
/// header or scrolling the underlying vertical page.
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

/// Vertical scroll physics that prevents the page (or a [NestedScrollView]'s
/// outer header) from scrolling while a pull-to-refresh drag is being pulled
/// down or retracted back to the top. Once the gesture ends, scrolling works
/// normally even while the refresh callback is still running.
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
      // Pulling down past the top starts a reload gesture and clamps content at 0.
      if (value < position.minScrollExtent &&
          position.pixels <= position.minScrollExtent) {
        controller.pullLocked = true;
        return value - position.minScrollExtent;
      }
      // Reversing upward during the same reload gesture retracts the indicator
      // via positive overscroll without scrolling the page or collapsing headers.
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

class _RefreshLockScrollBehavior extends ScrollBehavior {
  const _RefreshLockScrollBehavior({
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

/// Drop-in replacement for [RefreshIndicator] that keeps the page from
/// scrolling while a pull-to-refresh gesture is being pulled or retracted.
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

  @override
  State<LockedRefreshIndicator> createState() => _LockedRefreshIndicatorState();
}

class _LockedRefreshIndicatorState extends State<LockedRefreshIndicator> {
  RefreshLockController? _ownedController;

  RefreshLockController _resolveController(BuildContext context) {
    return widget.controller ??
        RefreshLockScope.maybeOf(context) ??
        (_ownedController ??= RefreshLockController());
  }

  Future<void> _handleRefresh(RefreshLockController controller) {
    controller.resetPull();
    return widget.onRefresh();
  }

  bool _onScrollNotification(
    ScrollNotification notification,
    RefreshLockController controller,
  ) {
    if (!widget.notificationPredicate(notification)) return false;
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollEndNotification) {
      controller.resetPull();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final controller = _resolveController(context);
    final baseBehavior = ScrollConfiguration.of(context);
    return RefreshIndicator(
      onRefresh: () => _handleRefresh(controller),
      displacement: widget.displacement,
      edgeOffset: widget.edgeOffset,
      notificationPredicate: widget.notificationPredicate,
      color: widget.color,
      backgroundColor: widget.backgroundColor,
      triggerMode: widget.triggerMode,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) =>
            _onScrollNotification(notification, controller),
        child: ScrollConfiguration(
          behavior: _RefreshLockScrollBehavior(
            base: baseBehavior,
            controller: controller,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
