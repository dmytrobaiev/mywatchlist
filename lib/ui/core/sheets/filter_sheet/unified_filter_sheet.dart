import 'package:flutter/material.dart';
import 'package:mywatchlist/ui/core/haptics/app_haptics.dart';
import 'package:mywatchlist/ui/core/sheets/filter_sheet/filter_subview_host.dart';
import 'package:mywatchlist/ui/core/widgets/common/list_sort_filter.dart'
    show FilterSheetDragControls, showDraggableFilterModalSheet;

/// One declarative inline sub-view registered in [UnifiedFilterSheet].
@immutable
class UnifiedFilterSubView {
  final String id;
  final String title;
  final WidgetBuilder builder;
  final Widget? trailingAction;

  const UnifiedFilterSubView({
    required this.id,
    required this.title,
    required this.builder,
    this.trailingAction,
  });
}

/// Declarative, slot-based draggable filter sheet shared across pages (My List,
/// Search, Seasonal, Explore, Studios, and the Unified Shell) so screens never
/// rebuild sheet chrome, header drag handling, or sub-view scroll preservation
/// from scratch.
class UnifiedFilterSheet extends StatefulWidget {
  const UnifiedFilterSheet({
    super.key,
    required this.title,
    required this.mainBodyBuilder,
    required this.ctaLabel,
    required this.onApply,
    this.subViews = const <String, UnifiedFilterSubView>{},
    this.activeSubViewId,
    this.onSubViewChanged,
    this.mainTrailingAction,
    this.scrollController,
    this.dragControls,
    this.onClose,
  });

  final String title;
  final Widget Function(
    BuildContext context,
    ValueChanged<String> openSubView,
  ) mainBodyBuilder;
  final String ctaLabel;
  final VoidCallback onApply;
  final Map<String, UnifiedFilterSubView> subViews;
  final String? activeSubViewId;
  final ValueChanged<String?>? onSubViewChanged;
  final Widget? mainTrailingAction;
  final ScrollController? scrollController;
  final FilterSheetDragControls? dragControls;
  final VoidCallback? onClose;

  /// Opens [UnifiedFilterSheet] inside the shared draggable modal sheet host.
  static Future<T?> show<T>({
    required BuildContext context,
    required Widget Function(
      BuildContext sheetContext,
      ScrollController scrollController,
      FilterSheetDragControls dragControls,
    ) builder,
  }) =>
      showDraggableFilterModalSheet<T>(context: context, builder: builder);

  @override
  State<UnifiedFilterSheet> createState() => _UnifiedFilterSheetState();
}

class _UnifiedFilterSheetState extends State<UnifiedFilterSheet> {
  ScrollController? _ownedScrollController;
  String? _internalSubViewId;

  ScrollController get _mainScrollController =>
      widget.scrollController ?? (_ownedScrollController ??= ScrollController());

  String? get _activeSubViewId => widget.activeSubViewId ?? _internalSubViewId;

  void _openSubView(String id) {
    AppHaptics.selection();
    if (widget.onSubViewChanged != null) {
      widget.onSubViewChanged!(id);
    } else {
      setState(() => _internalSubViewId = id);
    }
  }

  void _goBack() {
    AppHaptics.selection();
    if (widget.onSubViewChanged != null) {
      widget.onSubViewChanged!(null);
    } else {
      setState(() => _internalSubViewId = null);
    }
  }

  @override
  void dispose() {
    _ownedScrollController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final drag = widget.dragControls;
    final activeId = _activeSubViewId;
    final activeSub = activeId == null ? null : widget.subViews[activeId];
    final isMain = activeSub == null;

    return PopScope(
      canPop: isMain,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !isMain) _goBack();
      },
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragStart:
                  drag == null ? null : (_) => drag.onDragStart(),
              onVerticalDragUpdate: drag?.onDragUpdate,
              onVerticalDragEnd: drag?.onDragEnd,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: scheme.outlineVariant.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                    child: SizedBox(
                      height: 44,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Material(
                              color: scheme.surfaceContainerHigh,
                              shape: const CircleBorder(),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: isMain
                                    ? (widget.onClose ??
                                        () => Navigator.of(context).pop())
                                    : _goBack,
                                child: SizedBox(
                                  width: 40,
                                  height: 40,
                                  child: Icon(
                                    isMain
                                        ? Icons.close_rounded
                                        : Icons.chevron_left_rounded,
                                    size: isMain ? 20 : 24,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 72),
                            child: Text(
                              isMain ? widget.title : activeSub.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (isMain && widget.mainTrailingAction != null)
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: widget.mainTrailingAction!,
                            )
                          else if (!isMain && activeSub.trailingAction != null)
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: activeSub.trailingAction!,
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: FilterSubViewHost(
                activeSubViewId: activeSub?.id,
                mainScrollController: _mainScrollController,
                physics: drag?.bodyScrollPhysics,
                onActiveScrollControllerChanged: drag?.setActiveScrollController,
                mainChild: widget.mainBodyBuilder(context, _openSubView),
                subViewChild: activeSub?.builder(context),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragStart:
                  drag == null ? null : (_) => drag.onDragStart(),
              onVerticalDragUpdate: drag?.onDragUpdate,
              onVerticalDragEnd: drag?.onDragEnd,
              child: Container(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  border: Border(
                    top: BorderSide(
                      color: scheme.outlineVariant.withValues(alpha: 0.25),
                    ),
                  ),
                ),
                padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottomInset),
                child: SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: scheme.primary,
                      foregroundColor: scheme.onPrimary,
                      shape: const StadiumBorder(),
                      textStyle: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    onPressed: () {
                      AppHaptics.selection();
                      widget.onApply();
                    },
                    child: Text(widget.ctaLabel),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
