import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/ui/core/widgets/common/sheet_top_bounce.dart';

/// Controls exposed by [showDraggableReadingSheet] to wire 1:1 finger-tracked
/// downward drag-to-dismiss onto a pinned header and any number of vertically
/// scrollable child bodies (including pages inside a horizontal [PageView]).
class ReadingSheetControls {
  final VoidCallback dismiss;
  final VoidCallback onHeaderDragStart;
  final ValueChanged<DragUpdateDetails> onHeaderDragUpdate;
  final ValueChanged<DragEndDetails> onHeaderDragEnd;
  final VoidCallback onHeaderDragCancel;

  /// Scroll physics to attach to each vertically scrollable body inside the
  /// sheet (e.g. an episode body or each page of a review [PageView]). Pulling
  /// down while at scroll offset `0` seamlessly translates the sheet 1:1
  /// without competing with horizontal [PageView] swipes.
  final ScrollPhysics bodyScrollPhysics;

  const ReadingSheetControls({
    required this.dismiss,
    required this.onHeaderDragStart,
    required this.onHeaderDragUpdate,
    required this.onHeaderDragEnd,
    required this.onHeaderDragCancel,
    required this.bodyScrollPhysics,
  });
}

typedef ReadingSheetBuilder = Widget Function(
  BuildContext sheetContext,
  ReadingSheetControls controls,
);

/// Convenience wrapper for the pinned top bar / drag handle of a reading sheet
/// so any vertical drag on it tracks 1:1 with the finger.
class ReadingSheetDragHeader extends StatelessWidget {
  final ReadingSheetControls controls;
  final Widget child;

  const ReadingSheetDragHeader({
    super.key,
    required this.controls,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: (_) => controls.onHeaderDragStart(),
      onVerticalDragUpdate: controls.onHeaderDragUpdate,
      onVerticalDragEnd: controls.onHeaderDragEnd,
      onVerticalDragCancel: controls.onHeaderDragCancel,
      child: child,
    );
  }
}

/// Opens a single-snap Material 3 modal bottom sheet (no expand/collapse
/// mid-snap) that tracks downward drags 1:1 from both its pinned header and its
/// scrollable body when at scroll offset `0`, dismissing on fling or drag past
/// the threshold and snapping back cleanly otherwise.
///
/// Set [fitContent] to `true` (e.g. Episodes) for a sheet that sizes to its
/// content up to [heightFraction] of the viewport; leave it `false` (e.g.
/// Reviews pager) for a fixed [heightFraction] height.
Future<T?> showDraggableReadingSheet<T>({
  required BuildContext context,
  required ReadingSheetBuilder builder,
  double heightFraction = 0.88,
  bool fitContent = false,
  Color? backgroundColor,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (sheetContext) => _DraggableReadingSheet(
      builder: builder,
      heightFraction: heightFraction,
      fitContent: fitContent,
      backgroundColor: backgroundColor,
    ),
  );
}

class _DraggableReadingSheet extends StatefulWidget {
  final ReadingSheetBuilder builder;
  final double heightFraction;
  final bool fitContent;
  final Color? backgroundColor;

  const _DraggableReadingSheet({
    required this.builder,
    required this.heightFraction,
    required this.fitContent,
    this.backgroundColor,
  });

  @override
  State<_DraggableReadingSheet> createState() => _DraggableReadingSheetState();
}

class _DraggableReadingSheetState extends State<_DraggableReadingSheet>
    with SingleTickerProviderStateMixin {
  static const double _dismissVelocity = 350.0;
  static const double _dismissFraction = 0.25;

  final GlobalKey _sheetKey = GlobalKey();
  final ValueNotifier<double> _dragOffset = ValueNotifier<double>(0.0);

  late final AnimationController _settleController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Animation<double>? _settleAnimation;

  late final ReadingSheetControls _controls = ReadingSheetControls(
    dismiss: _dismiss,
    onHeaderDragStart: _onHeaderDragStart,
    onHeaderDragUpdate: _onHeaderDragUpdate,
    onHeaderDragEnd: _onHeaderDragEnd,
    onHeaderDragCancel: _onHeaderDragCancel,
    bodyScrollPhysics: _ReadingSheetScrollPhysics(
      getDragOffset: () => _dragOffset.value,
      canPullSheet: () => !_scrollStartedBelowTop,
      onBodyPullDelta: _onBodyPullDelta,
    ),
  );

  bool _dismissed = false;
  bool _headerDragging = false;
  bool _bodyDragging = false;
  bool _scrolling = false;
  bool _scrollStartedBelowTop = false;
  int? _activePointer;
  VelocityTracker? _velocityTracker;

  double get _sheetHeight {
    final box = _sheetKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize && box.size.height > 0) {
      return box.size.height;
    }
    return MediaQuery.sizeOf(context).height * widget.heightFraction;
  }

  @override
  void dispose() {
    _settleController.dispose();
    _dragOffset.dispose();
    super.dispose();
  }

  void _dismiss() {
    if (_dismissed || !mounted) return;
    _dismissed = true;
    Navigator.of(context).pop();
  }

  void _stopSettleAnimation() {
    if (_settleController.isAnimating) {
      _settleController.stop();
    }
    _settleAnimation = null;
  }

  void _onHeaderDragStart() {
    if (_dismissed) return;
    _stopSettleAnimation();
    _headerDragging = true;
  }

  void _onHeaderDragUpdate(DragUpdateDetails details) {
    if (_dismissed || !_headerDragging) return;
    final maxOffset = _sheetHeight;
    _dragOffset.value = (_dragOffset.value + details.delta.dy).clamp(0.0, maxOffset);
  }

  void _onHeaderDragEnd(DragEndDetails details) {
    if (!_headerDragging) return;
    _headerDragging = false;
    _settle(details.primaryVelocity ?? 0.0);
  }

  void _onHeaderDragCancel() {
    if (!_headerDragging) return;
    _headerDragging = false;
    _settle(0.0);
  }

  /// Called from [_ReadingSheetScrollPhysics.applyPhysicsToUserOffset] when
  /// the user pulls down at scroll top (positive [dy]) or pushes the dragged
  /// sheet back up (negative [dy]).
  void _onBodyPullDelta(double dy) {
    if (_dismissed) return;
    _stopSettleAnimation();
    _bodyDragging = true;
    final maxOffset = _sheetHeight;
    final next = (_dragOffset.value + dy).clamp(0.0, maxOffset);
    _dragOffset.value = next;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_activePointer != null) return;
    _activePointer = event.pointer;
    _velocityTracker = VelocityTracker.withKind(event.kind);
    _velocityTracker!.addPosition(event.timeStamp, event.position);
    _scrollStartedBelowTop = _scrolling || !_lastScrollAtTop;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointer) return;
    _velocityTracker?.addPosition(event.timeStamp, event.position);
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _activePointer) return;
    final vy = _velocityTracker?.getVelocity().pixelsPerSecond.dy ?? 0.0;
    _activePointer = null;
    _velocityTracker = null;
    if (!_scrolling && _lastScrollAtTop) {
      _scrollStartedBelowTop = false;
    }
    if (_bodyDragging) {
      _bodyDragging = false;
      _settle(vy);
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    _velocityTracker = null;
    if (!_scrolling && _lastScrollAtTop) {
      _scrollStartedBelowTop = false;
    }
    if (_bodyDragging) {
      _bodyDragging = false;
      _settle(0.0);
    }
  }

  bool _lastScrollAtTop = true;

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final belowTop =
        notification.metrics.pixels > notification.metrics.minScrollExtent + 0.5;
    _lastScrollAtTop = !belowTop;
    if (notification is ScrollStartNotification) {
      _scrolling = true;
      if (belowTop) _scrollStartedBelowTop = true;
    } else if (belowTop) {
      _scrollStartedBelowTop = true;
    } else if (notification is ScrollEndNotification) {
      _scrolling = false;
      if (_activePointer == null) {
        _scrollStartedBelowTop = false;
      }
    }
    return false;
  }

  void _settle(double vy) {
    if (_dismissed || !mounted) return;
    final current = _dragOffset.value;
    if (current <= 0.5 && vy <= _dismissVelocity) {
      _dragOffset.value = 0.0;
      return;
    }
    final height = _sheetHeight;
    final shouldDismiss =
        vy > _dismissVelocity || (vy >= -100 && current > height * _dismissFraction);
    final target = shouldDismiss ? height : 0.0;
    final duration = Duration(milliseconds: shouldDismiss ? 180 : 220);

    _settleController.duration = duration;
    _settleAnimation = Tween<double>(begin: current, end: target).animate(
      CurvedAnimation(parent: _settleController, curve: Curves.easeOutCubic),
    );
    void tick() {
      final anim = _settleAnimation;
      if (anim != null) _dragOffset.value = anim.value;
    }

    _settleController.addListener(tick);
    unawaited(
      _settleController.forward(from: 0.0).whenComplete(() {
        _settleController.removeListener(tick);
        if (shouldDismiss) _dismiss();
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * widget.heightFraction;
    final content = widget.builder(context, _controls);

    final Widget sizedSheet = widget.fitContent
        ? ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: content,
          )
        : SizedBox(
            height: maxHeight,
            child: content,
          );

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _dismiss,
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerCancel,
            child: ValueListenableBuilder<double>(
              valueListenable: _dragOffset,
              builder: (_, offset, child) => Transform.translate(
                offset: Offset(0, offset),
                child: child,
              ),
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScrollNotification,
                child: SheetTopBounce(
                  enabled: !_headerDragging && !_bodyDragging,
                  child: Material(
                    key: _sheetKey,
                    color: widget.backgroundColor ?? scheme.surfaceContainerLow,
                    elevation: 6,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(28),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: sizedSheet,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Custom vertical scroll physics that hands downward pulls at scroll top
/// (`pixels <= minScrollExtent`) directly to the hosting reading sheet, and
/// locks scroll position at `0` while the sheet is partially dragged down so
/// dragging back up pulls the sheet smoothly back to rest without scrolling
/// inner content.
class _ReadingSheetScrollPhysics extends ClampingScrollPhysics {
  final double Function() getDragOffset;
  final bool Function() canPullSheet;
  final ValueChanged<double> onBodyPullDelta;

  const _ReadingSheetScrollPhysics({
    required this.getDragOffset,
    required this.canPullSheet,
    required this.onBodyPullDelta,
    super.parent,
  });

  @override
  _ReadingSheetScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _ReadingSheetScrollPhysics(
      getDragOffset: getDragOffset,
      canPullSheet: canPullSheet,
      onBodyPullDelta: onBodyPullDelta,
      parent: buildParent(ancestor),
    );
  }

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) => true;

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    final currentDrag = getDragOffset();
    if (currentDrag > 0.0) {
      // Sheet is already pulled down: consume both downward (offset > 0) and
      // upward (offset < 0) motion until the sheet returns to 0.
      if (offset < 0 && -offset > currentDrag) {
        onBodyPullDelta(-currentDrag);
        return super.applyPhysicsToUserOffset(position, offset + currentDrag);
      }
      onBodyPullDelta(offset);
      return 0.0;
    }
    if (offset > 0 &&
        position.pixels <= position.minScrollExtent + 0.5 &&
        canPullSheet()) {
      onBodyPullDelta(offset);
      return 0.0;
    }
    return super.applyPhysicsToUserOffset(position, offset);
  }
}
