import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:mywatchlist/ui/core/widgets/common/sheet_top_bounce.dart';

/// Callbacks wired from [showQuickEditModalSheet] into the editor's pinned
/// drag handle, header/footer bars, and dynamic content-height reporter so
/// dragging tracks 1:1 with the finger and the sheet fits its content snugly.
class QuickEditSheetControls {
  final VoidCallback dismiss;
  final VoidCallback toggleSnap;
  final ValueChanged<bool>? setSheetLocked;
  final ValueChanged<bool>? setInputActive;
  final ValueChanged<double?>? reportSubViewHeight;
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
    this.setSheetLocked,
    this.setInputActive,
    this.reportSubViewHeight,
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
    setSheetLocked: _setSheetLocked,
    setInputActive: _setInputActive,
    reportSubViewHeight: _reportSubViewHeight,
    onHeaderDragStart: _onHeaderDragStart,
    onHeaderDragUpdate: _onHeaderDragUpdate,
    onHeaderDragEnd: _onHeaderDragEnd,
    reportHeights: _reportHeights,
    isExpanded: _isExpanded,
  );

  bool _dismissed = false;
  bool _hasAppliedInitialFit = false;
  bool _userDraggingHeader = false;
  bool _pointerDown = false;
  bool _scrolling = false;
  bool _lastScrollAtTop = true;
  bool _scrollLockActive = false;
  double? _lockedExtentDuringScroll;
  bool _lockedToFirstState = false;
  bool _pendingLock = false;
  bool _inputActive = false;
  bool _wasExpandedBeforeLock = false;
  bool _wasKeyboardOpen = false;
  double _lastKeyboardInset = 0.0;
  int _lockGen = 0;
  int _subHeightGen = 0;
  double? _lockedAnimatingCeiling;
  double _dragStartSize = 0.50;
  double _dragAccumulatedDy = 0.0;
  double _viewportHeight = 800.0;

  double _fallbackInitialSize = 0.50;
  double _initialSize = 0.50;
  double _effectiveMaxSize = _maxCap;
  double? _measuredCollapsed;
  double? _measuredExpanded;
  double? _measuredSubViewHeight;
  bool _initialSizeComputed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialSizeComputed) {
      _initialSizeComputed = true;
      final screenHeight = MediaQuery.sizeOf(context).height;
      _fallbackInitialSize = (468.0 / screenHeight).clamp(0.36, 0.72);
      _initialSize = _fallbackInitialSize;
    }
  }

  double _initialFor(double viewportHeight) {
    if (_measuredCollapsed == null || viewportHeight <= 0) {
      return _fallbackInitialSize;
    }
    return (_measuredCollapsed! / viewportHeight).clamp(0.30, 0.72);
  }

  double _expandedFor(double viewportHeight, double initial) {
    if (_measuredExpanded == null || viewportHeight <= 0) {
      return _maxCap;
    }
    return (_measuredExpanded! / viewportHeight).clamp(initial, _maxCap);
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

    final oldInitial = _initialSize;
    final oldMax = _effectiveMaxSize;
    final nextInitial = _initialFor(_viewportHeight);
    final nextMax = _expandedFor(_viewportHeight, nextInitial);
    final wasExpanded = _isExpanded.value;

    setState(() {
      _initialSize = nextInitial;
      _effectiveMaxSize = nextMax;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _dismissed || !_controller.isAttached) return;
      if (_userDraggingHeader || _lockedToFirstState || _pendingLock) return;
      final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
      if (keyboardOpen) return;

      final liveInitial = _initialSize;
      final liveMax = _effectiveMaxSize;

      if (!_hasAppliedInitialFit) {
        _hasAppliedInitialFit = true;
        if ((_controller.size - liveInitial).abs() > 0.005) {
          _controller.jumpTo(liveInitial.clamp(_minSize, liveMax));
          _syncExpanded(_controller.size);
        }
        return;
      }

      final deltaMax = (liveMax - oldMax).abs();
      if (wasExpanded && deltaMax > 0.0005) {
        if (deltaMax <= 0.14) {
          // Track SmoothCollapse frame-by-frame 1:1 with zero double-easing lag.
          _controller.jumpTo(liveMax);
          _syncExpanded(liveMax);
        } else {
          unawaited(
            _controller.animateTo(
              liveMax,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      } else if (_controller.size > liveMax + 0.002) {
        if ((_controller.size - liveMax) <= 0.14) {
          _controller.jumpTo(liveMax);
          _syncExpanded(liveMax);
        } else {
          unawaited(
            _controller.animateTo(
              liveMax,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      } else if (!wasExpanded &&
          (_controller.size - oldInitial).abs() < 0.02 &&
          (liveInitial - oldInitial).abs() > 0.005) {
        unawaited(
          _controller.animateTo(
            liveInitial.clamp(_minSize, liveMax),
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    });
  }

  bool _onNotification(DraggableScrollableNotification notification) {
    _syncExpanded(notification.extent);
    if (notification.extent <= 0.02 && !_scrollLockActive) {
      _dismiss();
    }
    return false;
  }

  void _updateScrollLock(bool locked, double? extent) {
    if (_scrollLockActive == locked && _lockedExtentDuringScroll == extent) {
      return;
    }
    if (mounted) {
      setState(() {
        _scrollLockActive = locked;
        _lockedExtentDuringScroll = extent;
      });
    } else {
      _scrollLockActive = locked;
      _lockedExtentDuringScroll = extent;
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final metrics = notification.metrics;
    final belowTop = metrics.pixels > metrics.minScrollExtent + 0.5;
    if (notification is ScrollStartNotification) {
      _scrolling = true;
    }
    if (belowTop) {
      if (!_scrollLockActive) {
        _updateScrollLock(
          true,
          _controller.isAttached ? _controller.size : null,
        );
      }
    } else if (notification is ScrollEndNotification) {
      _scrolling = false;
      final restoreSize = _lockedExtentDuringScroll;
      final wasLocked = _scrollLockActive;
      if (!_pointerDown) {
        _updateScrollLock(false, null);
      }
      if (wasLocked &&
          restoreSize != null &&
          !_userDraggingHeader &&
          _controller.isAttached &&
          _controller.size < restoreSize - 0.005) {
        unawaited(
          _controller.animateTo(
            restoreSize.clamp(_minSize, _maxCap),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    }
    return false;
  }

  void _setInputActive(bool active) {
    if (_inputActive == active) return;
    if (mounted) {
      setState(() => _inputActive = active);
    } else {
      _inputActive = active;
    }
  }

  bool get _gesturesLocked =>
      _inputActive || ((_lockedToFirstState || _pendingLock) && _lastKeyboardInset > 0);

  void _toggleSnap() {
    if (_gesturesLocked || _lockedToFirstState || _pendingLock || !_controller.isAttached) {
      return;
    }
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

  double _lockedFor(double viewportHeight) {
    final collapsed = _measuredCollapsed;
    final sub = _measuredSubViewHeight;
    final minTarget = collapsed != null
        ? (collapsed - _lastKeyboardInset).clamp(0.0, collapsed)
        : null;
    final h = (minTarget != null && sub != null)
        ? (sub > minTarget ? sub : minTarget)
        : (sub ?? minTarget);
    if (h == null || viewportHeight <= 0) {
      return _initialSize;
    }
    final minFraction = _lastKeyboardInset > 0 ? 0.12 : _initialSize;
    return (h / viewportHeight).clamp(minFraction, _maxCap);
  }

  void _reportSubViewHeight(double? totalHeight) {
    if (!mounted) return;
    if (totalHeight == null) {
      if (_measuredSubViewHeight != null || _lockedAnimatingCeiling != null) {
        setState(() {
          _measuredSubViewHeight = null;
          _lockedAnimatingCeiling = null;
        });
      }
      return;
    }
    final prev = _measuredSubViewHeight;
    if (prev != null && (prev - totalHeight).abs() < 0.5) return;
    _measuredSubViewHeight = totalHeight;
    if (!_lockedToFirstState && !_pendingLock) return;

    final target = _lockedFor(_viewportHeight);
    final current = _controller.isAttached ? _controller.size : target;
    final ceiling = current > target ? current : target;
    final needsGrowOrShrink = (current - target).abs() > 0.004;
    final gen = ++_subHeightGen;

    setState(() {
      if (needsGrowOrShrink) {
        _lockedAnimatingCeiling = ceiling;
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _dismissed || !_controller.isAttached) return;
      if (gen != _subHeightGen || _userDraggingHeader) return;
      if (!_lockedToFirstState && !_pendingLock) return;
      final liveTarget = _lockedFor(_viewportHeight);
      final liveCurrent = _controller.size;
      final delta = (liveCurrent - liveTarget).abs();
      if (delta <= 0.004) {
        if (_lockedAnimatingCeiling != null || _pendingLock) {
          setState(() {
            _lockedAnimatingCeiling = null;
            _pendingLock = false;
            _lockedToFirstState = true;
          });
        }
        return;
      }
      final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
      if (keyboardOpen && delta <= 0.08 && prev != null) {
        _controller.jumpTo(liveTarget);
        setState(() {
          _lockedAnimatingCeiling = null;
          _pendingLock = false;
          _lockedToFirstState = true;
        });
        return;
      }
      final duration = keyboardOpen
          ? const Duration(milliseconds: 180)
          : const Duration(milliseconds: 340);
      unawaited(
        _controller
            .animateTo(
              liveTarget,
              duration: duration,
              curve: Curves.easeInOutCubic,
            )
            .whenComplete(() {
          if (!mounted || _dismissed || gen != _subHeightGen) return;
          if (!_lockedToFirstState && !_pendingLock) return;
          setState(() {
            _lockedAnimatingCeiling = null;
            _pendingLock = false;
            _lockedToFirstState = true;
          });
        }),
      );
    });
  }

  void _setSheetLocked(bool locked) {
    if (locked == (_lockedToFirstState || _pendingLock)) return;
    final gen = ++_lockGen;
    _subHeightGen++;
    if (locked) {
      _wasExpandedBeforeLock = _isExpanded.value;
      _pendingLock = true;
      if (_isExpanded.value) _isExpanded.value = false;
      final current = _controller.isAttached ? _controller.size : _initialSize;
      // Wait for the incoming subview to report its real height via
      // _reportSubViewHeight when none is measured yet, keeping the ceiling
      // unlocked so shrinking from main -> subview animates smoothly instead of
      // clamping rigidly on the first frame.
      if (_measuredSubViewHeight == null) {
        setState(() {
          _lockedAnimatingCeiling = current;
        });
        return;
      }
      final target = _lockedFor(_viewportHeight);
      if (!_controller.isAttached || (current - target).abs() <= 0.005) {
        setState(() {
          _lockedAnimatingCeiling = null;
          _pendingLock = false;
          _lockedToFirstState = true;
        });
        return;
      }
      setState(() {
        _lockedAnimatingCeiling = current > target ? current : target;
      });
      unawaited(
        _controller
            .animateTo(
              target,
              duration: const Duration(milliseconds: 340),
              curve: Curves.easeInOutCubic,
            )
            .whenComplete(() {
          if (!mounted || _dismissed || gen != _lockGen || !_pendingLock) return;
          setState(() {
            _lockedAnimatingCeiling = null;
            _pendingLock = false;
            _lockedToFirstState = true;
          });
        }),
      );
    } else {
      final restoreExpanded = _wasExpandedBeforeLock;
      _pendingLock = false;
      _measuredSubViewHeight = null;
      _lockedAnimatingCeiling = null;
      if (_isExpanded.value != restoreExpanded) {
        _isExpanded.value = restoreExpanded;
      }
      if (_lockedToFirstState) {
        setState(() => _lockedToFirstState = false);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _dismissed || gen != _lockGen || !_controller.isAttached) {
          return;
        }
        final target = (restoreExpanded && _effectiveMaxSize > _initialSize + 0.03)
            ? _effectiveMaxSize
            : _initialSize;
        if ((_controller.size - target).abs() > 0.005) {
          unawaited(
            _controller.animateTo(
              target,
              duration: const Duration(milliseconds: 340),
              curve: Curves.easeInOutCubic,
            ),
          );
        }
      });
    }
  }

  void _onHeaderDragStart() {
    if (_gesturesLocked || !_controller.isAttached) return;
    _updateScrollLock(false, null);
    _userDraggingHeader = true;
    _dragStartSize = _controller.size;
    _dragAccumulatedDy = 0.0;
  }

  void _onHeaderDragUpdate(DragUpdateDetails details) {
    if (_gesturesLocked || !_userDraggingHeader || !_controller.isAttached || _viewportHeight <= 0) {
      return;
    }
    _dragAccumulatedDy += details.delta.dy;
    final ceiling = (_lockedToFirstState || _pendingLock)
        ? _lockedFor(_viewportHeight)
        : _effectiveMaxSize;
    final next = (_dragStartSize - _dragAccumulatedDy / _viewportHeight)
        .clamp(_minSize, ceiling);
    _controller.jumpTo(next);
    _syncExpanded(next);
  }

  void _onHeaderDragEnd(DragEndDetails details) {
    if (!_userDraggingHeader) return;
    _userDraggingHeader = false;
    if (_gesturesLocked || !_controller.isAttached) return;
    final current = _controller.size;
    final vy = details.primaryVelocity ?? 0.0;
    if (_lockedToFirstState || _pendingLock) {
      final lockedTarget = _lockedFor(_viewportHeight);
      final target = (vy > 350 || current < lockedTarget * 0.5)
          ? _minSize
          : lockedTarget;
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
      return;
    }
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
    final keyboardInsetChanged = (viewInsets - _lastKeyboardInset).abs() > 0.5;
    _lastKeyboardInset = viewInsets;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets),
      child: LayoutBuilder(
        builder: (context, outerConstraints) {
          if (outerConstraints.maxHeight.isFinite &&
              outerConstraints.maxHeight > 0) {
            _viewportHeight = outerConstraints.maxHeight;
          }
          // Always derive fractions from the current viewport height so a
          // height report that fired while the keyboard was open never leaves
          // `_initialSize` / `_effectiveMaxSize` stuck at inflated values once
          // the keyboard closes.
          _initialSize = _initialFor(_viewportHeight);
          _effectiveMaxSize = _expandedFor(_viewportHeight, _initialSize);

          final lockedSize = _lockedFor(_viewportHeight);
          final lockedMax = (_lockedAnimatingCeiling != null &&
                  _lockedAnimatingCeiling! > lockedSize)
              ? _lockedAnimatingCeiling!.clamp(lockedSize, _maxCap)
              : lockedSize;
          final gesturesLocked =
              _inputActive || ((_lockedToFirstState || _pendingLock) && keyboardOpen);
          final maxSize = _lockedToFirstState
              ? lockedMax
              : (keyboardOpen ? _maxCap : _effectiveMaxSize);
          final effectiveMinSize = gesturesLocked
              ? lockedSize.clamp(_minSize, maxSize)
              : ((_scrollLockActive &&
                      _lockedExtentDuringScroll != null &&
                      !_userDraggingHeader)
                  ? _lockedExtentDuringScroll!.clamp(_minSize, maxSize)
                  : _minSize);
          final initialSize =
              (_lockedToFirstState ? lockedSize : _initialSize)
                  .clamp(effectiveMinSize, maxSize);
          final snapSizes = (!gesturesLocked &&
                  !_lockedToFirstState &&
                  initialSize > effectiveMinSize + 0.02 &&
                  initialSize < maxSize - 0.02)
              ? <double>[initialSize]
              : const <double>[];

          final keyboardJustClosed = _wasKeyboardOpen && !keyboardOpen;
          _wasKeyboardOpen = keyboardOpen;
          if (keyboardOpen && keyboardInsetChanged && _lockedToFirstState) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || _dismissed || !_controller.isAttached) return;
              if (_userDraggingHeader || !_lockedToFirstState) return;
              final target = _lockedFor(_viewportHeight);
              if ((_controller.size - target).abs() > 0.004) {
                _controller.jumpTo(target.clamp(_minSize, _maxCap));
              }
            });
          } else if (keyboardJustClosed) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || _dismissed || !_controller.isAttached) return;
              if (_userDraggingHeader) return;
              final target = (_lockedToFirstState || _pendingLock)
                  ? _lockedFor(_viewportHeight)
                  : (_isExpanded.value && _effectiveMaxSize > _initialSize + 0.03
                      ? _effectiveMaxSize
                      : _initialSize);
              if ((_controller.size - target).abs() > 0.005) {
                unawaited(
                  _controller.animateTo(
                    target.clamp(_minSize, _maxCap),
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                  ),
                );
              }
            });
          }

          return Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _dismiss,
                ),
              ),
              Listener(
                onPointerDown: (_) => _pointerDown = true,
                onPointerUp: (_) {
                  _pointerDown = false;
                  if (_scrollLockActive && !_scrolling && _lastScrollAtTop) {
                    _updateScrollLock(false, null);
                  }
                },
                onPointerCancel: (_) {
                  _pointerDown = false;
                  if (_scrollLockActive && !_scrolling && _lastScrollAtTop) {
                    _updateScrollLock(false, null);
                  }
                },
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.metrics.axis == Axis.vertical) {
                      _lastScrollAtTop =
                          n.metrics.pixels <= n.metrics.minScrollExtent + 0.5;
                    }
                    return _onScrollNotification(n);
                  },
                  child: NotificationListener<DraggableScrollableNotification>(
                    onNotification: _onNotification,
                    child: DraggableScrollableSheet(
                      controller: _controller,
                      expand: true,
                      initialChildSize: initialSize,
                      minChildSize: effectiveMinSize,
                      maxChildSize: maxSize,
                      snap: !gesturesLocked,
                      snapSizes: snapSizes,
                      snapAnimationDuration: const Duration(milliseconds: 220),
                      shouldCloseOnMinExtent: !_scrollLockActive && !gesturesLocked,
                    builder: (sheetContext, scrollController) {
                      final content = widget.builder(
                        sheetContext,
                        scrollController,
                        _controls,
                      );
                      return SheetTopBounce(
                        enabled: !_userDraggingHeader,
                        child: Material(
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
                        ),
                      );
                    },
                  ),
                ),
              ),
              ),
            ],
          );
        },
      ),
    );
  }
}
