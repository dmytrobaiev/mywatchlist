import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

/// Callbacks wired from [showQuickEditModalSheet] into the editor's pinned
/// drag handle, header/footer bars, and dynamic content-height reporter so
/// dragging tracks 1:1 with the finger and the sheet fits its content snugly.
class QuickEditSheetControls {
  final VoidCallback dismiss;
  final VoidCallback toggleSnap;
  final VoidCallback onHeaderDragStart;
  final ValueChanged<DragUpdateDetails> onHeaderDragUpdate;
  final ValueChanged<DragEndDetails> onHeaderDragEnd;
  final void Function({
    required double collapsedHeight,
    required double expandedHeight,
  }) reportHeights;
  final ValueListenable<bool> isExpanded;

  const QuickEditSheetControls({
    required this.dismiss,
    required this.toggleSnap,
    required this.onHeaderDragStart,
    required this.onHeaderDragUpdate,
    required this.onHeaderDragEnd,
    required this.reportHeights,
    required this.isExpanded,
  });
}

typedef QuickEditSheetBuilder = Widget Function(
  BuildContext sheetContext,
  ScrollController scrollController,
  QuickEditSheetControls controls,
);

/// Opens Quick Edit inside a native Material 3 [DraggableScrollableSheet]:
/// flush top-28dp rounded surface, tap scrim above to dismiss, and 1:1
/// finger-tracked drag + spring snap between collapsed, expanded, and dismiss
/// from anywhere in the pinned header/footer or scrollable body.
Future<T?> showQuickEditModalSheet<T>({
  required BuildContext context,
  required QuickEditSheetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (sheetContext) => _QuickEditDraggableSheet(builder: builder),
  );
}

class _QuickEditDraggableSheet extends StatefulWidget {
  final QuickEditSheetBuilder builder;

  const _QuickEditDraggableSheet({required this.builder});

  @override
  State<_QuickEditDraggableSheet> createState() =>
      _QuickEditDraggableSheetState();
}

class _QuickEditDraggableSheetState extends State<_QuickEditDraggableSheet> {
  static const double _maxCap = 0.94;
  static const double _minSize = 0.0;
  static const double _minLayoutHeight = 104.0;

  final DraggableScrollableController _controller =
      DraggableScrollableController();
  final ValueNotifier<bool> _isExpanded = ValueNotifier<bool>(false);
  late final QuickEditSheetControls _controls = QuickEditSheetControls(
    dismiss: _dismiss,
    toggleSnap: _toggleSnap,
    onHeaderDragStart: _onHeaderDragStart,
    onHeaderDragUpdate: _onHeaderDragUpdate,
    onHeaderDragEnd: _onHeaderDragEnd,
    reportHeights: _reportHeights,
    isExpanded: _isExpanded,
  );

  bool _dismissed = false;
  bool _hasAppliedInitialFit = false;
  bool _userDraggingHeader = false;
  double _dragStartSize = 0.50;
  double _dragAccumulatedDy = 0.0;
  double _viewportHeight = 800.0;

  double _initialSize = 0.50;
  double _effectiveMaxSize = _maxCap;
  double? _measuredCollapsed;
  double? _measuredExpanded;
  bool _initialSizeComputed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialSizeComputed) {
      _initialSizeComputed = true;
      final screenHeight = MediaQuery.sizeOf(context).height;
      _initialSize = (390.0 / screenHeight).clamp(0.36, 0.68);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _isExpanded.dispose();
    super.dispose();
  }

  void _dismiss() {
    if (_dismissed || !mounted) return;
    _dismissed = true;
    Navigator.of(context).pop();
  }

  void _syncExpanded(double extent) {
    final midpoint = (_initialSize + _effectiveMaxSize) / 2;
    final expanded =
        _effectiveMaxSize > _initialSize + 0.03 && extent >= midpoint;
    if (_isExpanded.value != expanded) {
      _isExpanded.value = expanded;
    }
  }

  void _reportHeights({
    required double collapsedHeight,
    required double expandedHeight,
  }) {
    if (!mounted || _viewportHeight <= 0) return;
    final prevCollapsed = _measuredCollapsed;
    final prevExpanded = _measuredExpanded;
    if (prevCollapsed != null &&
        prevExpanded != null &&
        (prevCollapsed - collapsedHeight).abs() < 0.25 &&
        (prevExpanded - expandedHeight).abs() < 0.25) {
      return;
    }
    _measuredCollapsed = collapsedHeight;
    _measuredExpanded = expandedHeight;

    final nextInitial =
        (collapsedHeight / _viewportHeight).clamp(0.30, 0.72);
    final nextMax =
        (expandedHeight / _viewportHeight).clamp(nextInitial, _maxCap);

    final oldInitial = _initialSize;
    final oldMax = _effectiveMaxSize;
    final wasExpanded = _isExpanded.value;

    setState(() {
      _initialSize = nextInitial;
      _effectiveMaxSize = nextMax;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _dismissed || !_controller.isAttached) return;
      if (_userDraggingHeader) return;
      final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
      if (keyboardOpen) return;

      if (!_hasAppliedInitialFit) {
        _hasAppliedInitialFit = true;
        if ((_controller.size - nextInitial).abs() > 0.005) {
          _controller.jumpTo(nextInitial.clamp(_minSize, nextMax));
          _syncExpanded(_controller.size);
        }
        return;
      }

      final deltaMax = (nextMax - oldMax).abs();
      if (wasExpanded && deltaMax > 0.0005) {
        if (deltaMax <= 0.14) {
          // Track SmoothCollapse frame-by-frame 1:1 with zero double-easing lag.
          _controller.jumpTo(nextMax);
          _syncExpanded(nextMax);
        } else {
          unawaited(
            _controller.animateTo(
              nextMax,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      } else if (_controller.size > nextMax + 0.002) {
        if ((_controller.size - nextMax) <= 0.14) {
          _controller.jumpTo(nextMax);
          _syncExpanded(nextMax);
        } else {
          unawaited(
            _controller.animateTo(
              nextMax,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      } else if (!wasExpanded &&
          (_controller.size - oldInitial).abs() < 0.02 &&
          (nextInitial - oldInitial).abs() > 0.005) {
        unawaited(
          _controller.animateTo(
            nextInitial.clamp(_minSize, nextMax),
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    });
  }

  bool _onNotification(DraggableScrollableNotification notification) {
    _syncExpanded(notification.extent);
    if (notification.extent <= 0.02) {
      _dismiss();
    }
    return false;
  }

  void _toggleSnap() {
    if (!_controller.isAttached) return;
    if (_effectiveMaxSize <= _initialSize + 0.03) return;
    final target = _isExpanded.value ? _initialSize : _effectiveMaxSize;
    unawaited(
      _controller.animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _onHeaderDragStart() {
    if (!_controller.isAttached) return;
    _userDraggingHeader = true;
    _dragStartSize = _controller.size;
    _dragAccumulatedDy = 0.0;
  }

  void _onHeaderDragUpdate(DragUpdateDetails details) {
    if (!_controller.isAttached || _viewportHeight <= 0) return;
    _dragAccumulatedDy += details.delta.dy;
    final next = (_dragStartSize - _dragAccumulatedDy / _viewportHeight)
        .clamp(_minSize, _effectiveMaxSize);
    _controller.jumpTo(next);
    _syncExpanded(next);
  }

  void _onHeaderDragEnd(DragEndDetails details) {
    _userDraggingHeader = false;
    if (!_controller.isAttached) return;
    final current = _controller.size;
    final vy = details.primaryVelocity ?? 0.0;
    final hasMidSnap = _effectiveMaxSize > _initialSize + 0.03;
    final double target;
    if (vy > 350) {
      target = hasMidSnap && current > _initialSize + 0.08
          ? _initialSize
          : _minSize;
    } else if (vy < -350) {
      target = _effectiveMaxSize;
    } else {
      final candidates = [
        _minSize,
        if (hasMidSnap) _initialSize,
        _effectiveMaxSize,
      ];
      target = candidates.reduce(
        (a, b) => (current - a).abs() <= (current - b).abs() ? a : b,
      );
    }
    if (target <= _minSize + 0.01) {
      unawaited(
        _controller
            .animateTo(
              _minSize,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(_dismiss),
      );
    } else {
      unawaited(
        _controller.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    final keyboardOpen = viewInsets > 0;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets),
      child: LayoutBuilder(
        builder: (context, outerConstraints) {
          if (outerConstraints.maxHeight.isFinite &&
              outerConstraints.maxHeight > 0) {
            _viewportHeight = outerConstraints.maxHeight;
          }
          final maxSize = keyboardOpen ? _maxCap : _effectiveMaxSize;
          final initialSize = _initialSize.clamp(_minSize, maxSize);
          final snapSizes = (initialSize > _minSize + 0.02 &&
                  initialSize < maxSize - 0.02)
              ? <double>[initialSize]
              : const <double>[];

          return Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _dismiss,
                ),
              ),
              NotificationListener<DraggableScrollableNotification>(
                onNotification: _onNotification,
                child: DraggableScrollableSheet(
                  controller: _controller,
                  expand: true,
                  initialChildSize: initialSize,
                  minChildSize: _minSize,
                  maxChildSize: maxSize,
                  snap: true,
                  snapSizes: snapSizes,
                  snapAnimationDuration: const Duration(milliseconds: 220),
                  shouldCloseOnMinExtent: true,
                  builder: (sheetContext, scrollController) {
                    final content = widget.builder(
                      sheetContext,
                      scrollController,
                      _controls,
                    );
                    return Material(
                      color: scheme.surfaceContainerHigh,
                      elevation: 6,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(28),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: LayoutBuilder(
                        builder: (context, sheetConstraints) {
                          final h = sheetConstraints.maxHeight;
                          final layoutHeight = h.isFinite
                              ? (h < _minLayoutHeight ? _minLayoutHeight : h)
                              : _minLayoutHeight;
                          return ClipRect(
                            child: OverflowBox(
                              alignment: Alignment.topCenter,
                              minHeight: layoutHeight,
                              maxHeight: layoutHeight,
                              child: content,
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
