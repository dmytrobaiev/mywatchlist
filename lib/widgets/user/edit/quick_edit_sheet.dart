import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

/// Callbacks wired from [showQuickEditModalSheet] into the editor's pinned
/// drag handle and header bar so dragging or tapping the top bar drives the
/// underlying [DraggableScrollableSheet] 1:1 with the finger.
class QuickEditSheetControls {
  final VoidCallback dismiss;
  final VoidCallback toggleSnap;
  final VoidCallback onHeaderDragStart;
  final ValueChanged<DragUpdateDetails> onHeaderDragUpdate;
  final ValueChanged<DragEndDetails> onHeaderDragEnd;
  final ValueListenable<bool> isExpanded;

  const QuickEditSheetControls({
    required this.dismiss,
    required this.toggleSnap,
    required this.onHeaderDragStart,
    required this.onHeaderDragUpdate,
    required this.onHeaderDragEnd,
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
/// from anywhere in the pinned header or scrollable body.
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
  static const double _maxSize = 0.94;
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
    isExpanded: _isExpanded,
  );

  bool _dismissed = false;
  double _dragStartSize = 0.56;
  double _dragAccumulatedDy = 0.0;
  double _viewportHeight = 800.0;
  double _initialSize = 0.56;
  bool _initialSizeComputed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialSizeComputed) {
      _initialSizeComputed = true;
      final screenHeight = MediaQuery.sizeOf(context).height;
      // Show handle + header + Status + Episodes + Score cleanly on open,
      // adapting to compact screens while staying well below _maxSize.
      _initialSize = (460.0 / screenHeight).clamp(0.50, 0.70);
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
    final expanded = extent >= (_initialSize + _maxSize) / 2;
    if (_isExpanded.value != expanded) {
      _isExpanded.value = expanded;
    }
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
    final target = _isExpanded.value ? _initialSize : _maxSize;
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
    _dragStartSize = _controller.size;
    _dragAccumulatedDy = 0.0;
  }

  void _onHeaderDragUpdate(DragUpdateDetails details) {
    if (!_controller.isAttached || _viewportHeight <= 0) return;
    _dragAccumulatedDy += details.delta.dy;
    final next = (_dragStartSize - _dragAccumulatedDy / _viewportHeight)
        .clamp(_minSize, _maxSize);
    _controller.jumpTo(next);
    _syncExpanded(next);
  }

  void _onHeaderDragEnd(DragEndDetails details) {
    if (!_controller.isAttached) return;
    final current = _controller.size;
    final vy = details.primaryVelocity ?? 0.0;
    final double target;
    if (vy > 350) {
      target = current > _initialSize + 0.08 ? _initialSize : _minSize;
    } else if (vy < -350) {
      target = _maxSize;
    } else {
      const candidatesBase = [_minSize, _maxSize];
      final candidates = [...candidatesBase, _initialSize];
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

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets),
      child: LayoutBuilder(
        builder: (context, outerConstraints) {
          if (outerConstraints.maxHeight.isFinite &&
              outerConstraints.maxHeight > 0) {
            _viewportHeight = outerConstraints.maxHeight;
          }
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
                  initialChildSize: _initialSize,
                  minChildSize: _minSize,
                  maxChildSize: _maxSize,
                  snap: true,
                  snapSizes: [_initialSize],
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
