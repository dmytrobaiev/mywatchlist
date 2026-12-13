import 'package:flutter/material.dart';

/// Shared mutable state between [LockedRefreshIndicator] and
/// [RefreshLockScrollPhysics] so a pull-to-refresh gesture never scrolls the
/// underlying vertical page.
class RefreshLockController {
  bool pullLocked = false;
  bool refreshing = false;

  bool get isLocked => pullLocked || refreshing;

  void resetPull() {
    pullLocked = false;
  }
}

/// Vertical scroll physics that prevents the page from scrolling while a
/// pull-to-refresh gesture is active (both while dragging/retracting the
/// indicator and while the refresh callback is running).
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
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (position.axis == Axis.vertical && controller.refreshing) return 0.0;
    return super.applyPhysicsToUserOffset(position, offset);
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    if (position.axis == Axis.vertical) {
      if (controller.refreshing) {
        return value - position.pixels;
      }
      // Pulling down past the top starts a reload gesture and clamps content at 0.
      if (value < position.minScrollExtent &&
          position.pixels <= position.minScrollExtent) {
        controller.pullLocked = true;
        return value - position.minScrollExtent;
      }
      // Reversing upward during the same reload gesture retracts the indicator
      // via positive overscroll without scrolling the page.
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
        controller.isLocked &&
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
/// scrolling while a pull-to-refresh gesture or reload is active.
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

  RefreshLockController get _controller =>
      widget.controller ?? (_ownedController ??= RefreshLockController());

  Future<void> _handleRefresh() async {
    _controller.refreshing = true;
    try {
      await widget.onRefresh();
    } finally {
      _controller.refreshing = false;
      _controller.resetPull();
    }
  }

  void _handleStatusChange(RefreshIndicatorStatus? status) {
    switch (status) {
      case RefreshIndicatorStatus.snap:
      case RefreshIndicatorStatus.refresh:
        _controller.refreshing = true;
      case RefreshIndicatorStatus.done:
      case RefreshIndicatorStatus.canceled:
      case null:
        _controller.refreshing = false;
        _controller.resetPull();
      case RefreshIndicatorStatus.drag:
      case RefreshIndicatorStatus.armed:
        break;
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (!widget.notificationPredicate(notification)) return false;
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollEndNotification) {
      _controller.resetPull();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final baseBehavior = ScrollConfiguration.of(context);
    return RefreshIndicator(
      onRefresh: _handleRefresh,
      onStatusChange: _handleStatusChange,
      displacement: widget.displacement,
      edgeOffset: widget.edgeOffset,
      notificationPredicate: widget.notificationPredicate,
      color: widget.color,
      backgroundColor: widget.backgroundColor,
      triggerMode: widget.triggerMode,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: ScrollConfiguration(
          behavior: _RefreshLockScrollBehavior(
            base: baseBehavior,
            controller: _controller,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
