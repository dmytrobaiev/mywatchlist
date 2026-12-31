import 'package:flutter/material.dart';

/// Hosts a filter sheet's main scroll view alongside inline sub-views (e.g.
/// Genres, Studio, Sort, Display) with **zero scroll-position flicker**.
///
/// The main view stays mounted inside [Offstage] with its own [ScrollController]
/// untouched, so opening a sub-view never jumps the main list to `0` and
/// returning back never flashes the top of the sheet before restoring offset.
class FilterSubViewHost extends StatefulWidget {
  const FilterSubViewHost({
    super.key,
    required this.activeSubViewId,
    required this.mainScrollController,
    required this.mainChild,
    this.subViewChild,
    this.physics,
    this.onActiveScrollControllerChanged,
  });

  /// `null` when showing the main filter list; otherwise a stable ID for the
  /// active sub-view (e.g. `'genres'`, `'picker:producer'`).
  final String? activeSubViewId;

  /// ScrollController owned by the main filter list (preserved across sub-view
  /// navigation).
  final ScrollController mainScrollController;

  /// Body of the main filter list.
  final Widget mainChild;

  /// Body of the currently open sub-view when [activeSubViewId] is non-null.
  final Widget? subViewChild;

  /// Scroll physics applied to both main and sub-view scroll containers.
  final ScrollPhysics? physics;

  /// Called whenever the visible scroll controller switches between the main
  /// view and a sub-view so outer drag-to-dismiss hosts check the active view's
  /// scroll offset.
  final ValueChanged<ScrollController>? onActiveScrollControllerChanged;

  @override
  State<FilterSubViewHost> createState() => _FilterSubViewHostState();
}

class _FilterSubViewHostState extends State<FilterSubViewHost> {
  ScrollController _subController = ScrollController();

  bool get _isMain => widget.activeSubViewId == null;

  @override
  void initState() {
    super.initState();
    _notifyActiveController();
  }

  @override
  void didUpdateWidget(covariant FilterSubViewHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeSubViewId != widget.activeSubViewId) {
      if (widget.activeSubViewId != null) {
        // Recreate a fresh controller starting at offset 0 for the incoming
        // sub-view so there is never a stale offset from a prior sub-view.
        final previous = _subController;
        _subController = ScrollController();
        WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
      }
      _notifyActiveController();
    }
  }

  void _notifyActiveController() {
    widget.onActiveScrollControllerChanged?.call(
      _isMain ? widget.mainScrollController : _subController,
    );
  }

  @override
  void dispose() {
    _subController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final physics = widget.physics ?? const ClampingScrollPhysics();
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: !_isMain,
          child: TickerMode(
            enabled: _isMain,
            child: SingleChildScrollView(
              controller: widget.mainScrollController,
              physics: physics,
              child: widget.mainChild,
            ),
          ),
        ),
        if (!_isMain && widget.subViewChild != null)
          Positioned.fill(
            child: SingleChildScrollView(
              key: ValueKey<String>('filter-subview:${widget.activeSubViewId}'),
              controller: _subController,
              physics: physics,
              child: widget.subViewChild!,
            ),
          ),
      ],
    );
  }
}
