import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType, DisplayType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/search/search_catalog.dart';
import 'package:mywatchlist/screens/search/search_filters.dart';
import 'package:mywatchlist/screens/search/search_options.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/common/list_sort_filter.dart'
    show
        FilterRangeAccordion,
        FilterSheetDirectionPill,
        FilterSheetDragControls,
        FilterSheetIcon,
        FilterSheetLayoutTile,
        FilterSheetPillChip,
        FilterSingleSliderAccordion,
        FilterSliderPreset,
        ListRangeFilter,
        ListRangePreset,
        ListRangeSpec,
        SortDirection,
        filterSheetActiveColor,
        showDraggableFilterModalSheet;
import 'package:mywatchlist/widgets/common/select/select.dart';

/// How anime and manga results are laid out.
@immutable
class SearchDisplay {
  static const double minGridHeight = 100.0;
  static const double maxGridHeight = 360.0;

  final DisplayType type;
  final DisplaySubType subType;
  final int gridColumns;
  final double gridHeight;
  final bool saveHeightPerLayout;
  final Map<DisplaySubType, double> gridHeights;

  const SearchDisplay({
    this.type = DisplayType.grid,
    this.subType = DisplaySubType.comfortable,
    this.gridColumns = 3,
    this.gridHeight = 200,
    this.saveHeightPerLayout = true,
    this.gridHeights = const {},
  });

  static const defaults = SearchDisplay();

  double effectiveGridHeight([DisplaySubType? forSubType]) {
    final target = forSubType ?? subType;
    final raw = saveHeightPerLayout ? (gridHeights[target] ?? gridHeight) : gridHeight;
    return raw.clamp(minGridHeight, maxGridHeight);
  }

  SearchDisplay withGridHeight(double height) {
    final clamped = height.clamp(minGridHeight, maxGridHeight);
    if (!saveHeightPerLayout) return copyWith(gridHeight: clamped);
    return copyWith(
      gridHeight: clamped,
      gridHeights: {...gridHeights, subType: clamped},
    );
  }

  SearchDisplay withSubType(DisplaySubType next) {
    final nextHeight = saveHeightPerLayout
        ? (gridHeights[next] ?? gridHeight).clamp(minGridHeight, maxGridHeight)
        : gridHeight;
    return copyWith(subType: next, gridHeight: nextHeight);
  }

  SearchDisplay copyWith({
    DisplayType? type,
    DisplaySubType? subType,
    int? gridColumns,
    double? gridHeight,
    bool? saveHeightPerLayout,
    Map<DisplaySubType, double>? gridHeights,
  }) =>
      SearchDisplay(
        type: type ?? this.type,
        subType: subType ?? this.subType,
        gridColumns: gridColumns ?? this.gridColumns,
        gridHeight: gridHeight ?? this.gridHeight,
        saveHeightPerLayout: saveHeightPerLayout ?? this.saveHeightPerLayout,
        gridHeights: gridHeights ?? this.gridHeights,
      );

  bool get isGrid => type == DisplayType.grid;
}

/// What the sheet hands back when the user applies it.
@immutable
class SearchPanelResult {
  final String category;
  final SearchFilters filters;
  final SearchDisplay display;

  const SearchPanelResult(this.category, this.filters, this.display);
}

/// Opens the redesigned single draggable Search filters sheet (matching My
/// List's draggable sheet, combined top island, inline sub-views with zero
/// nested modals, and sticky Apply pill).
Future<SearchPanelResult?> showSearchFilterSheet(
  BuildContext context, {
  required String category,
  required SearchFilters filters,
  required SearchDisplay display,
}) {
  return showDraggableFilterModalSheet<SearchPanelResult>(
    context: context,
    builder: (sheetContext, scrollController, dragControls) => SearchFilterPanel(
      category: category,
      filters: filters,
      display: display,
      scrollController: scrollController,
      dragControls: dragControls,
      onApply: (result) => Navigator.of(sheetContext).pop(result),
      onClose: () => Navigator.of(sheetContext).pop(),
    ),
  );
}

sealed class _SearchSheetView {
  const _SearchSheetView();
}

final class _SearchMainView extends _SearchSheetView {
  const _SearchMainView();
}

final class _SearchCategoryView extends _SearchSheetView {
  const _SearchCategoryView();
}

final class _SearchSortView extends _SearchSheetView {
  const _SearchSortView();
}

final class _SearchDisplayView extends _SearchSheetView {
  const _SearchDisplayView();
}

final class _SearchGenresView extends _SearchSheetView {
  const _SearchGenresView();
}

final class _SearchPickerView<T> extends _SearchSheetView {
  final String filterKey;
  final String? excludeKey;
  final String title;
  final List<SelectOption<T>> options;
  final bool multiSelect;
  final String? hint;

  const _SearchPickerView({
    required this.filterKey,
    this.excludeKey,
    required this.title,
    required this.options,
    this.multiSelect = false,
    this.hint,
  });
}

/// Body of [showSearchFilterSheet]; all sub-views (Category, Sort, Display,
/// Genres, Studio/Magazine/Board/Tag) transition inline inside this single
/// sheet with zero nested modals.
class SearchFilterPanel extends StatefulWidget {
  final String category;
  final SearchFilters filters;
  final SearchDisplay display;
  final ValueChanged<SearchPanelResult> onApply;
  final VoidCallback onClose;
  final ScrollController? scrollController;
  final FilterSheetDragControls? dragControls;

  const SearchFilterPanel({
    super.key,
    required this.category,
    required this.filters,
    required this.display,
    required this.onApply,
    required this.onClose,
    this.scrollController,
    this.dragControls,
  });

  @override
  State<SearchFilterPanel> createState() => _SearchFilterPanelState();
}

class _SearchFilterPanelState extends State<SearchFilterPanel> {
  static final List<SelectOption<int>> _producerOptions = [
    for (final entry in SearchCatalog.producers) SelectOption(entry.key, entry.value),
  ];
  static final List<SelectOption<int>> _magazineOptions = [
    for (final entry in SearchCatalog.magazines) SelectOption(entry.key, entry.value),
  ];

  late String _category =
      widget.category == SearchCategory.all ? SearchCategory.anime : widget.category;
  late SearchFilters _filters = widget.filters.forCategory(
    widget.category == SearchCategory.all ? SearchCategory.anime : widget.category,
  );
  late SearchDisplay _display = widget.display;
  _SearchSheetView _view = const _SearchMainView();
  String? _expandedRow;
  String? _draggingRangeRow;
  final TextEditingController _pickerSearch = TextEditingController();
  String _pickerQuery = '';
  double _mainScrollOffset = 0.0;

  bool get _isMedia => SearchCategory.isMedia(_category);
  bool get _isManga => _category == SearchCategory.manga;
  bool get _canReset => !_filters.isEmpty;

  @override
  void dispose() {
    _pickerSearch.dispose();
    super.dispose();
  }

  void _resetScrollTop() {
    final sc = widget.scrollController;
    if (sc != null && sc.hasClients) {
      sc.jumpTo(0);
    }
  }

  void _openView(_SearchSheetView next) {
    if (_view is _SearchMainView) {
      final sc = widget.scrollController;
      if (sc != null && sc.hasClients) {
        _mainScrollOffset = sc.offset;
      }
    }
    _pickerSearch.clear();
    _pickerQuery = '';
    _draggingRangeRow = null;
    _resetScrollTop();
    setState(() => _view = next);
  }

  void _goBack() {
    _pickerSearch.clear();
    _pickerQuery = '';
    _draggingRangeRow = null;
    final restoreOffset = _mainScrollOffset;
    setState(() => _view = const _SearchMainView());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _view is! _SearchMainView) return;
      final sc = widget.scrollController;
      if (sc != null && sc.hasClients) {
        sc.jumpTo(
          restoreOffset.clamp(
            sc.position.minScrollExtent,
            sc.position.maxScrollExtent,
          ),
        );
      }
    });
  }

  void _setCategory(String category) {
    if (category == _category) return;
    setState(() {
      _category = category;
      _filters = SearchFilters.empty;
      _expandedRow = null;
      _draggingRangeRow = null;
    });
  }

  void _resetAll() {
    setState(() {
      _filters = SearchFilters.empty;
      _expandedRow = null;
      _draggingRangeRow = null;
    });
  }

  SortDirection get _sortDirection =>
      _filters.text(FilterKey.sort) == 'asc' ? SortDirection.ascending : SortDirection.descending;

  void _flipSortDirection() {
    if (!_filters.has(FilterKey.orderBy)) return;
    final next = _sortDirection == SortDirection.ascending ? 'desc' : 'asc';
    setState(() => _filters = _filters.set(FilterKey.sort, next));
  }

  List<SelectOption<String>> get _orderOptions =>
      _isManga ? SearchOptions.mangaOrders() : SearchOptions.animeOrders();

  String _sortDirectionLabel(String? orderKey, SortDirection dir) {
    final asc = dir == SortDirection.ascending;
    return switch (orderKey) {
      'title' => asc ? S.current.Upv2_Filter_A_To_Z : S.current.Upv2_Filter_Z_To_A,
      'start_date' || 'end_date' =>
        asc ? S.current.Upv2_Filter_Oldest : S.current.Upv2_Filter_Newest,
      'members' || 'scored_by' || 'episodes' || 'chapters' || 'volumes' || 'favorites' =>
        asc ? S.current.Upv2_Filter_Fewest : S.current.Upv2_Filter_Most,
      'rank' || 'popularity' =>
        asc ? S.current.Upv2_Filter_Highest : S.current.Upv2_Filter_Lowest,
      _ => asc ? S.current.Upv2_Filter_Lowest : S.current.Upv2_Filter_Highest,
    };
  }

  String _defaultSortDirFor(String orderKey) => switch (orderKey) {
        'title' || 'rank' || 'popularity' => 'asc',
        _ => 'desc',
      };

  IconData _orderIcon(String key) => switch (key) {
        'title' => Icons.title_rounded,
        'start_date' => Icons.calendar_today_outlined,
        'end_date' => Icons.event_available_outlined,
        'episodes' || 'chapters' || 'volumes' => Icons.format_list_numbered_rounded,
        'score' => Icons.star_outline_rounded,
        'scored_by' => Icons.how_to_vote_outlined,
        'rank' => Icons.leaderboard_outlined,
        'popularity' => Icons.trending_up_rounded,
        'members' => Icons.group_outlined,
        'favorites' => Icons.favorite_outline_rounded,
        _ => Icons.sort_rounded,
      };

  String _subTypeLabel(DisplaySubType t) => switch (t) {
        DisplaySubType.comfortable => S.current.Srch_Display_Comfortable,
        DisplaySubType.compact => S.current.Srch_Display_Compact,
        DisplaySubType.spacious => S.current.Srch_Display_Spacious,
        DisplaySubType.cover_only_grid => S.current.Srch_Display_CoverOnly,
      };

  String _displaySummary() {
    final layout = _display.isGrid ? S.current.Srch_Display_Grid : S.current.Srch_Display_List;
    return '$layout · ${_subTypeLabel(_display.subType)}';
  }

  String _genresSummary() {
    final inc = _filters.genresIn;
    final exc = _filters.genresOut;
    final total = inc.length + exc.length;
    if (total == 0) return S.current.Upv2_Filter_Any;
    if (total <= 2) {
      return [
        for (final id in inc) SearchCatalog.genreLabel(id, manga: _isManga),
        for (final id in exc) '−${SearchCatalog.genreLabel(id, manga: _isManga)}',
      ].join(', ');
    }
    if (inc.isNotEmpty && exc.isNotEmpty) {
      return '${inc.length} in, ${exc.length} out';
    }
    if (inc.isNotEmpty) return '${inc.length} in';
    return '${exc.length} out';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final drag = widget.dragControls;

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragStart: drag == null ? null : (_) => drag.onDragStart(),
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
                _buildHeader(context),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              controller: widget.scrollController,
              physics: drag?.bodyScrollPhysics ?? const ClampingScrollPhysics(),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                reverseDuration: const Duration(milliseconds: 240),
                switchInCurve: const Interval(0.45, 1.0, curve: Curves.easeOut),
                switchOutCurve: const Interval(0.6, 1.0, curve: Curves.easeIn),
                layoutBuilder: (currentChild, previousChildren) => Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    ...previousChildren,
                    if (currentChild != null) currentChild,
                  ],
                ),
                child: KeyedSubtree(
                  key: ValueKey(switch (_view) {
                    _SearchMainView() => 'main',
                    _SearchCategoryView() => 'category',
                    _SearchSortView() => 'sort',
                    _SearchDisplayView() => 'display',
                    _SearchGenresView() => 'genres',
                    _SearchPickerView(filterKey: final k) => 'picker:$k',
                  }),
                  child: switch (_view) {
                    _SearchMainView() => _buildMainBody(context),
                    _SearchCategoryView() => _buildCategoryBody(context),
                    _SearchSortView() => _buildSortBody(context),
                    _SearchDisplayView() => _buildDisplayBody(context),
                    _SearchGenresView() => _buildGenresBody(context),
                    final _SearchPickerView<dynamic> p => _buildPickerBody(context, p),
                  },
                ),
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragStart: drag == null ? null : (_) => drag.onDragStart(),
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
                  onPressed: () =>
                      widget.onApply(SearchPanelResult(_category, _filters, _display)),
                  child: Text(
                    _filters.activeCount > 0
                        ? S.current.Srch_Apply_Count(_filters.activeCount)
                        : S.current.Srch_Apply,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isMain = _view is _SearchMainView;

    final String titleText = switch (_view) {
      _SearchMainView() => S.current.Upv2_Filter_Search_Title,
      _SearchCategoryView() => S.current.Srch_Tab_Category,
      _SearchSortView() => S.current.Upv2_Filter_Sort_By,
      _SearchDisplayView() => S.current.Srch_Tab_Display,
      _SearchGenresView() => S.current.Srch_F_Genres,
      _SearchPickerView(title: final t) => t,
    };

    Widget? trailing;
    if (isMain) {
      trailing = TextButton(
        onPressed: _canReset && !_filters.isEmpty ? _resetAll : null,
        child: Text(S.current.Srch_Reset),
      );
    } else if (_view is _SearchSortView) {
      trailing = TextButton(
        onPressed: _filters.has(FilterKey.orderBy)
            ? () => setState(() => _filters = _filters.remove(FilterKey.orderBy))
            : null,
        child: Text(S.current.Srch_Clear),
      );
    } else if (_view is _SearchGenresView) {
      final any = _filters.genresIn.isNotEmpty || _filters.genresOut.isNotEmpty;
      trailing = TextButton(
        onPressed: any
            ? () => setState(() {
                  _filters = _filters.remove(FilterKey.genresIn).remove(FilterKey.genresOut);
                })
            : null,
        child: Text(S.current.Srch_Clear),
      );
    } else if (_view case _SearchPickerView(filterKey: final k, excludeKey: final ex)) {
      final hasAny = _filters.has(k) || (ex != null && _filters.has(ex));
      trailing = TextButton(
        onPressed: hasAny
            ? () => setState(() {
                  var next = _filters.remove(k);
                  if (ex != null) next = next.remove(ex);
                  _filters = next;
                })
            : null,
        child: Text(S.current.Srch_Clear),
      );
    }

    return Padding(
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
                  onTap: isMain ? widget.onClose : _goBack,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(
                      isMain ? Icons.close_rounded : Icons.chevron_left_rounded,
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
                titleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (trailing != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: trailing,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMainBody(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activeColor = filterSheetActiveColor(context);
    final divider = Divider(
      height: 1,
      thickness: 1,
      indent: 14,
      endIndent: 14,
      color: scheme.outlineVariant.withValues(alpha: 0.22),
    );

    final orderKey = _filters.text(FilterKey.orderBy);
    final orderLabel = orderKey == null
        ? S.current.Upv2_Filter_Any
        : (labelOf(_orderOptions, orderKey) ?? orderKey);

    final filterRows = _buildCategoryFilterRows(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () => _openView(const _SearchCategoryView()),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    child: Row(
                      children: [
                        const FilterSheetIcon(icon: Icons.apps_rounded, active: true),
                        const SizedBox(width: 12),
                        Text(
                          S.current.Srch_Tab_Category,
                          style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            SearchOptions.categoryLabel(_category),
                            textAlign: TextAlign.end,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                              color: activeColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(Icons.chevron_right_rounded,
                            size: 20, color: scheme.onSurfaceVariant),
                      ],
                    ),
                  ),
                ),
                if (_isMedia) ...[
                  divider,
                  InkWell(
                    onTap: () => _openView(const _SearchSortView()),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                      child: Row(
                        children: [
                          FilterSheetIcon(
                            icon: Icons.swap_vert_rounded,
                            active: orderKey != null,
                          ),
                          const SizedBox(width: 12),
                          Text(
                            S.current.UserList_Sort,
                            style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              orderLabel,
                              textAlign: TextAlign.end,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: orderKey != null ? FontWeight.w500 : FontWeight.w400,
                                color: orderKey != null
                                    ? activeColor
                                    : scheme.onSurfaceVariant.withValues(alpha: 0.72),
                              ),
                            ),
                          ),
                          if (orderKey != null) ...[
                            const SizedBox(width: 8),
                            FilterSheetDirectionPill(
                              direction: _sortDirection,
                              label: _sortDirectionLabel(orderKey, _sortDirection),
                            ),
                          ],
                          const SizedBox(width: 6),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: orderKey != null
                                ? scheme.onSurfaceVariant
                                : scheme.onSurfaceVariant.withValues(alpha: 0.72),
                          ),
                        ],
                      ),
                    ),
                  ),
                  divider,
                  InkWell(
                    onTap: () => _openView(const _SearchDisplayView()),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      child: Row(
                        children: [
                          FilterSheetIcon(
                            icon: _display.isGrid
                                ? Icons.grid_view_outlined
                                : Icons.view_agenda_outlined,
                            active: true,
                          ),
                          const SizedBox(width: 12),
                          Text(
                            S.current.Srch_Tab_Display,
                            style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _displaySummary(),
                              textAlign: TextAlign.end,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                                color: activeColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(Icons.chevron_right_rounded,
                              size: 20, color: scheme.onSurfaceVariant),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (filterRows.isNotEmpty) ...[
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < filterRows.length; i++) ...[
                      if (i > 0) divider,
                      filterRows[i],
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildCategoryFilterRows(BuildContext context) {
    final f = _filters;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    String formatMultiSummary(List<String> included, [List<String> excluded = const []]) {
      final parts = [
        ...included,
        for (final label in excluded) '−$label',
      ];
      if (parts.isEmpty) return S.current.Upv2_Filter_Any;
      return parts.length <= 2
          ? parts.join(', ')
          : '${parts[0]}, ${parts[1]} +${parts.length - 2}';
    }

    Widget chipRow<T>({
      required String keyName,
      String? excludeKey,
      required String label,
      required IconData icon,
      required List<SelectOption<T>> options,
      bool multiSelect = false,
    }) {
      final isInt = options.isNotEmpty && options.first.value is int;
      if (multiSelect || excludeKey != null) {
        final incValues = isInt
            ? f.intList(keyName).cast<T>()
            : f.textList(keyName).cast<T>();
        final excValues = excludeKey == null
            ? <T>[]
            : (isInt
                ? f.intList(excludeKey).cast<T>()
                : f.textList(excludeKey).cast<T>());
        final incLabels = [
          for (final v in incValues) labelOf(options, v) ?? '$v',
        ];
        final excLabels = [
          for (final v in excValues) labelOf(options, v) ?? '$v',
        ];
        return _buildExpandableRow(
          context,
          rowKey: keyName,
          icon: icon,
          label: label,
          summary: formatMultiSummary(incLabels, excLabels),
          active: incValues.isNotEmpty || excValues.isNotEmpty,
          body: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final o in options)
                FilterSheetPillChip(
                  label: o.label,
                  included: incValues.contains(o.value),
                  excluded: excValues.contains(o.value),
                  onTap: () => setState(() {
                    if (excludeKey != null) {
                      _filters = isInt
                          ? _filters.cycleInt(keyName, excludeKey, o.value as int)
                          : _filters.cycleText(keyName, excludeKey, o.value as String);
                    } else {
                      _filters = isInt
                          ? _filters.toggleInt(keyName, o.value as int)
                          : _filters.toggleText(keyName, o.value as String);
                    }
                  }),
                ),
            ],
          ),
        );
      }
      final Object? raw = isInt ? f.integer(keyName) : f.text(keyName);
      final T? selected = raw as T?;
      final summary =
          selected == null ? S.current.Upv2_Filter_Any : (labelOf(options, selected) ?? '$selected');
      return _buildExpandableRow(
        context,
        rowKey: keyName,
        icon: icon,
        label: label,
        summary: summary,
        active: selected != null,
        body: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final o in options)
              FilterSheetPillChip(
                label: o.label,
                included: selected == o.value,
                excluded: false,
                onTap: () => setState(() {
                  _filters = selected == o.value
                      ? _filters.remove(keyName)
                      : _filters.set(keyName, o.value);
                }),
              ),
          ],
        ),
      );
    }

    Widget pickerRow<T>({
      required String keyName,
      String? excludeKey,
      required String label,
      required IconData icon,
      required List<SelectOption<T>> options,
      String? labelOverride,
      bool multiSelect = false,
      String? hint,
    }) {
      final isInt = options.isNotEmpty && options.first.value is int;
      final String summary;
      final bool active;
      if (multiSelect || excludeKey != null) {
        final incValues = isInt
            ? f.intList(keyName).cast<T>()
            : f.textList(keyName).cast<T>();
        final excValues = excludeKey == null
            ? <T>[]
            : (isInt
                ? f.intList(excludeKey).cast<T>()
                : f.textList(excludeKey).cast<T>());
        active = incValues.isNotEmpty || excValues.isNotEmpty;
        final incLabels = [
          for (final v in incValues)
            labelOf(options, v) ??
                (incValues.length == 1 ? labelOverride : null) ??
                '$v',
        ];
        final excLabels = [
          for (final v in excValues) labelOf(options, v) ?? '$v',
        ];
        summary = formatMultiSummary(incLabels, excLabels);
      } else {
        final Object? raw = isInt ? f.integer(keyName) : f.text(keyName);
        final T? selected = raw as T?;
        active = selected != null;
        summary = selected == null
            ? S.current.Upv2_Filter_Any
            : (labelOf(options, selected) ?? labelOverride ?? '$selected');
      }
      return _buildNavigationRow(
        context,
        icon: icon,
        label: label,
        summary: summary,
        active: active,
        onTap: () => _openView(_SearchPickerView<T>(
          filterKey: keyName,
          excludeKey: excludeKey,
          title: label,
          options: options,
          multiSelect: multiSelect || excludeKey != null,
          hint: hint,
        )),
      );
    }

    double? yearFromApiDate(String? raw) {
      if (raw == null || raw.length < 4) return null;
      return int.tryParse(raw.substring(0, 4))?.toDouble();
    }

    Widget yearRow() {
      final maxYear = (DateTime.now().year + 1).toDouble();
      final spec = ListRangeSpec(
        min: 1940,
        max: maxYear,
        divisions: (maxYear - 1940).round(),
        presets: [
          const ListRangePreset('2020s', min: 2020),
          const ListRangePreset('2010s', min: 2010, max: 2019),
          const ListRangePreset('2000s', min: 2000, max: 2009),
          const ListRangePreset('1990s', min: 1990, max: 1999),
          ListRangePreset(S.current.Upv2_Filter_Before_1990, max: 1989),
        ],
      );
      final lo = yearFromApiDate(f.text(FilterKey.startDate)) ?? f.integer(FilterKey.year)?.toDouble();
      final hi = yearFromApiDate(f.text(FilterKey.endDate)) ?? f.integer(FilterKey.year)?.toDouble();
      final activeRange =
          (lo == null && hi == null) ? null : ListRangeFilter(min: lo, max: hi);
      final summary = activeRange == null || activeRange.isEmpty
          ? S.current.Upv2_Filter_Any
          : spec.formatRange(activeRange, matchPresets: _draggingRangeRow != 'year');
      return _buildExpandableRow(
        context,
        rowKey: 'year',
        icon: Icons.calendar_today_outlined,
        label: S.current.Upv2_Filter_Year,
        summary: summary,
        active: activeRange != null && !activeRange.isEmpty,
        body: FilterRangeAccordion(
          spec: spec,
          active: activeRange,
          onDraggingChanged: (dragging) => setState(() {
            _draggingRangeRow = dragging ? 'year' : null;
          }),
          onChanged: (nextRange) => setState(() {
            var next = _filters.remove(FilterKey.season).remove(FilterKey.year);
            next = next.set(
              FilterKey.startDate,
              nextRange?.min == null ? null : '${nextRange!.min!.round()}-01-01',
            );
            next = next.set(
              FilterKey.endDate,
              nextRange?.max == null ? null : '${nextRange!.max!.round()}-12-31',
            );
            _filters = next;
          }),
        ),
      );
    }

    Widget scoreRow() {
      final score = f.integer(FilterKey.score);
      final summary = score == null ? S.current.Upv2_Filter_Any : '$score+';
      return _buildExpandableRow(
        context,
        rowKey: FilterKey.score,
        icon: Icons.star_outline_rounded,
        label: S.current.Upv2_Filter_Score,
        summary: summary,
        active: score != null,
        body: FilterSingleSliderAccordion(
          min: 0,
          max: 9,
          divisions: 9,
          activeValue: score?.toDouble(),
          minLabel: '0',
          maxLabel: '9+',
          presets: const [
            FilterSliderPreset('6+', 6),
            FilterSliderPreset('7+', 7),
            FilterSliderPreset('8+', 8),
            FilterSliderPreset('9+', 9),
          ],
          onDraggingChanged: (dragging) => setState(() {
            _draggingRangeRow = dragging ? FilterKey.score : null;
          }),
          onChanged: (v) => setState(() {
            _filters = v == null
                ? _filters.remove(FilterKey.score)
                : _filters.set(FilterKey.score, v.round());
          }),
        ),
      );
    }

    Widget ageRow() {
      const spec = ListRangeSpec(
        min: 13,
        max: 80,
        divisions: 67,
        maxOpenEnded: true,
        presets: [
          ListRangePreset('13–17', min: 13, max: 17),
          ListRangePreset('18–24', min: 18, max: 24),
          ListRangePreset('25–34', min: 25, max: 34),
          ListRangePreset('35+', min: 35),
        ],
      );
      final lo = f.integer(FilterKey.ageLow)?.toDouble();
      final hi = f.integer(FilterKey.ageHigh)?.toDouble();
      final activeRange =
          (lo == null && hi == null) ? null : ListRangeFilter(min: lo, max: hi);
      final summary = activeRange == null || activeRange.isEmpty
          ? S.current.Upv2_Filter_Any
          : spec.formatRange(activeRange, matchPresets: _draggingRangeRow != 'age');
      return _buildExpandableRow(
        context,
        rowKey: 'age',
        icon: Icons.cake_outlined,
        label: S.current.Alp_Age,
        summary: summary,
        active: activeRange != null && !activeRange.isEmpty,
        body: FilterRangeAccordion(
          spec: spec,
          active: activeRange,
          onDraggingChanged: (dragging) => setState(() {
            _draggingRangeRow = dragging ? 'age' : null;
          }),
          onChanged: (nextRange) => setState(() {
            var next = _filters.set(FilterKey.ageLow, nextRange?.min?.round());
            next = next.set(FilterKey.ageHigh, nextRange?.max?.round());
            _filters = next;
          }),
        ),
      );
    }

    Widget textRow({
      required String keyName,
      required String label,
      required IconData icon,
      String? hint,
    }) {
      final val = f.text(keyName) ?? '';
      return _buildExpandableRow(
        context,
        rowKey: keyName,
        icon: icon,
        label: label,
        summary: val.isEmpty ? S.current.Upv2_Filter_Any : val,
        active: val.isNotEmpty,
        body: _SearchTextFilter(
          key: ValueKey('text-$_category-$keyName'),
          initial: val,
          hint: hint,
          onChanged: (v) => setState(() {
            _filters = _filters.set(keyName, v.trim());
          }),
        ),
      );
    }

    Widget formatRow({
      required IconData icon,
      required List<SelectOption<String>> options,
    }) {
      final selected = f.types;
      final summary = formatMultiSummary([
        for (final v in selected) labelOf(options, v) ?? v,
      ]);
      return _buildExpandableRow(
        context,
        rowKey: FilterKey.type,
        icon: icon,
        label: S.current.Upv2_Filter_Format,
        summary: summary,
        active: selected.isNotEmpty,
        body: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final o in options)
              FilterSheetPillChip(
                label: o.label,
                included: selected.contains(o.value),
                excluded: false,
                onTap: () => setState(() => _filters = _filters.toggleType(o.value)),
              ),
          ],
        ),
      );
    }

    Widget genresRow() {
      final active = f.genresIn.isNotEmpty || f.genresOut.isNotEmpty;
      return _buildNavigationRow(
        context,
        icon: Icons.category_outlined,
        label: S.current.Srch_F_Genres,
        summary: _genresSummary(),
        active: active,
        onTap: () => _openView(const _SearchGenresView()),
      );
    }

    Widget letterGridRow() {
      final options = SearchOptions.letters();
      final selected = f.letters;
      const columns = 7;
      final rowCount = (options.length / columns).ceil();
      final summary = formatMultiSummary([
        for (final v in selected) labelOf(options, v) ?? v,
      ]);
      return _buildExpandableRow(
        context,
        rowKey: FilterKey.letter,
        icon: Icons.sort_by_alpha_rounded,
        label: S.current.Srch_F_Letter,
        summary: summary,
        active: selected.isNotEmpty,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var r = 0; r < rowCount; r++) ...[
              if (r > 0) const SizedBox(height: 6),
              Row(
                children: [
                  for (var c = 0; c < columns; c++) ...[
                    if (c > 0) const SizedBox(width: 6),
                    Expanded(
                      child: () {
                        final idx = r * columns + c;
                        if (idx >= options.length) {
                          return const SizedBox(height: 36);
                        }
                        final o = options[idx];
                        final isSelected = selected.contains(o.value);
                        return Material(
                          color: isSelected
                              ? scheme.primary.withValues(alpha: 0.16)
                              : scheme.surfaceContainerHigh,
                          shape: StadiumBorder(
                            side: isSelected
                                ? BorderSide(color: scheme.primary, width: 1.4)
                                : BorderSide.none,
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => setState(() {
                              _filters = _filters.toggleLetter(o.value);
                            }),
                            child: SizedBox(
                              height: 36,
                              child: Center(
                                child: Text(
                                  o.label,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: isSelected
                                        ? scheme.primary
                                        : scheme.onSurface,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }(),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      );
    }

    // Match My List filters sheet's exact order and single-container layout:
    // Genres → Format → Status → Year → Score → Studio/Magazine → (Age rating) → Starts with.
    switch (_category) {
      case SearchCategory.anime:
        return [
          genresRow(),
          formatRow(
            icon: Icons.tv_rounded,
            options: SearchOptions.animeTypes(),
          ),
          chipRow<String>(
            keyName: FilterKey.status,
            label: S.current.Upv2_Filter_Status,
            icon: Icons.sensors_rounded,
            options: SearchOptions.animeStatuses(),
            multiSelect: true,
          ),
          yearRow(),
          scoreRow(),
          pickerRow<int>(
            keyName: FilterKey.producer,
            excludeKey: FilterKey.producersOut,
            label: S.current.Srch_F_Studio,
            icon: Icons.movie_creation_outlined,
            options: _producerOptions,
            labelOverride: f.text(FilterKey.producerLabel),
            multiSelect: true,
            hint: S.current.Upv2_Filter_Genres_Hint,
          ),
          chipRow<String>(
            keyName: FilterKey.rating,
            label: S.current.Ltf_Facet_Rating,
            icon: Icons.verified_user_outlined,
            options: SearchOptions.ratings(),
            multiSelect: true,
          ),
          letterGridRow(),
        ];
      case SearchCategory.manga:
        return [
          genresRow(),
          formatRow(
            icon: Icons.menu_book_outlined,
            options: SearchOptions.mangaTypes(),
          ),
          chipRow<String>(
            keyName: FilterKey.status,
            label: S.current.Upv2_Filter_Status,
            icon: Icons.sensors_rounded,
            options: SearchOptions.mangaStatuses(),
            multiSelect: true,
          ),
          yearRow(),
          scoreRow(),
          pickerRow<int>(
            keyName: FilterKey.magazine,
            excludeKey: FilterKey.magazinesOut,
            label: S.current.Srch_F_Magazine,
            icon: Icons.auto_stories_outlined,
            options: _magazineOptions,
            labelOverride: f.text(FilterKey.magazineLabel),
            multiSelect: true,
            hint: S.current.Upv2_Filter_Genres_Hint,
          ),
          letterGridRow(),
        ];
      case SearchCategory.forum:
        return [
          pickerRow<int>(
            keyName: FilterKey.boardId,
            label: S.current.Srch_F_Board,
            icon: Icons.forum_outlined,
            options: SearchOptions.boards(),
          ),
          pickerRow<int>(
            keyName: FilterKey.subboardId,
            label: S.current.Srch_F_SubBoard,
            icon: Icons.subdirectory_arrow_right_rounded,
            options: SearchOptions.subBoards(),
          ),
          textRow(
            keyName: FilterKey.topicUser,
            label: S.current.Srch_F_TopicUser,
            icon: Icons.person_outline_rounded,
          ),
          textRow(
            keyName: FilterKey.user,
            label: S.current.Srch_F_Username,
            icon: Icons.alternate_email_rounded,
          ),
        ];
      case SearchCategory.user:
        final genderOptions = [
          for (final o in SearchOptions.genders())
            if (o.value != 0) o,
        ];
        final rawGender = f.integer(FilterKey.gender);
        final selectedGender = (rawGender == null || rawGender == 0) ? null : rawGender;
        return [
          textRow(
            keyName: FilterKey.location,
            label: S.current.Srch_F_Location,
            icon: Icons.location_on_outlined,
            hint: S.current.Srch_F_Location_Hint,
          ),
          ageRow(),
          _buildExpandableRow(
            context,
            rowKey: FilterKey.gender,
            icon: Icons.wc_rounded,
            label: S.current.Srch_F_Gender,
            summary: selectedGender == null
                ? S.current.Upv2_Filter_Any
                : (labelOf(genderOptions, selectedGender) ?? '$selectedGender'),
            active: selectedGender != null,
            body: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in genderOptions)
                  FilterSheetPillChip(
                    label: o.label,
                    included: selectedGender == o.value,
                    excluded: false,
                    onTap: () => setState(() {
                      _filters = selectedGender == o.value
                          ? _filters.remove(FilterKey.gender)
                          : _filters.set(FilterKey.gender, o.value);
                    }),
                  ),
              ],
            ),
          ),
        ];
      case SearchCategory.featured:
        return [
          pickerRow<String>(
            keyName: FilterKey.tag,
            label: S.current.Srch_F_Tag,
            icon: Icons.label_outline_rounded,
            options: SearchOptions.featuredTags(),
            labelOverride: _tagLabel(f),
          ),
        ];
      case SearchCategory.news:
        return [
          pickerRow<String>(
            keyName: FilterKey.tag,
            label: S.current.Srch_F_Tag,
            icon: Icons.label_outline_rounded,
            options: SearchOptions.newsTags(),
            labelOverride: _tagLabel(f),
          ),
        ];
      case SearchCategory.interestStack:
        return [
          chipRow<String>(
            keyName: FilterKey.stackType,
            label: S.current.Srch_F_StackType,
            icon: Icons.layers_outlined,
            options: SearchOptions.stackTypes(),
          ),
        ];
      default:
        return const [];
    }
  }

  static String? _tagLabel(SearchFilters f) {
    final tag = f.text(FilterKey.tag);
    return tag == null ? null : SearchOptions.tagLabel(tag) ?? tag;
  }

  Widget _buildNavigationRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String summary,
    required bool active,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activeColor = filterSheetActiveColor(context);
    final isActive = active && summary != S.current.Upv2_Filter_Any;
    return InkWell(
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      focusColor: Colors.transparent,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        child: Row(
          children: [
            FilterSheetIcon(icon: icon, active: isActive),
            const SizedBox(width: 12),
            Text(
              label,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w500,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                summary,
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: isActive ? FontWeight.w500 : FontWeight.w400,
                  color: isActive ? activeColor : scheme.onSurfaceVariant.withValues(alpha: 0.72),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: isActive ? activeColor : scheme.onSurfaceVariant.withValues(alpha: 0.72),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExpandableRow(
    BuildContext context, {
    required String rowKey,
    required IconData icon,
    required String label,
    required String summary,
    required bool active,
    required Widget body,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activeColor = filterSheetActiveColor(context);
    final isActive = active && summary != S.current.Upv2_Filter_Any;
    final expanded = _expandedRow == rowKey;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _expandedRow = expanded ? null : rowKey),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
            child: Row(
              children: [
                FilterSheetIcon(icon: icon, active: isActive),
                const SizedBox(width: 12),
                Text(
                  label,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    summary,
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: isActive ? FontWeight.w500 : FontWeight.w400,
                      color:
                          isActive ? activeColor : scheme.onSurfaceVariant.withValues(alpha: 0.72),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: isActive ? activeColor : scheme.onSurfaceVariant.withValues(alpha: 0.72),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: expanded
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                  child: body,
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildCategoryBody(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activeColor = filterSheetActiveColor(context);
    final options = SearchOptions.categories();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(height: 4),
            Builder(builder: (context) {
              final opt = options[i];
              final selected = opt.value == _category;
              return Material(
                color: selected ? scheme.surfaceContainerHigh : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    _setCategory(opt.value);
                    _goBack();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            opt.label,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                              color: selected ? activeColor : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (selected) Icon(Icons.check_rounded, size: 20, color: activeColor),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildSortBody(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activeColor = filterSheetActiveColor(context);
    final options = _orderOptions;
    final currentKey = _filters.text(FilterKey.orderBy);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(height: 4),
            Builder(builder: (context) {
              final opt = options[i];
              final selected = opt.value == currentKey;
              return Material(
                color: selected ? scheme.surfaceContainerHigh : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => setState(() {
                    if (selected) {
                      _flipSortDirection();
                    } else {
                      _filters = _filters
                          .set(FilterKey.orderBy, opt.value)
                          .set(FilterKey.sort, _defaultSortDirFor(opt.value));
                    }
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    child: Row(
                      children: [
                        FilterSheetIcon(icon: _orderIcon(opt.value), active: selected),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            opt.label,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                              color: selected ? activeColor : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (selected)
                          FilterSheetDirectionPill(
                            direction: _sortDirection,
                            label: _sortDirectionLabel(opt.value, _sortDirection),
                            onTap: _flipSortDirection,
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildDisplayBody(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final subTypes = _display.isGrid
        ? const [
            DisplaySubType.comfortable,
            DisplaySubType.compact,
            DisplaySubType.cover_only_grid,
          ]
        : const [
            DisplaySubType.comfortable,
            DisplaySubType.compact,
            DisplaySubType.spacious,
          ];

    PreferencesBloc? prefsBloc;
    bool newComfortable = Preferences.list.newComfortableGrid;
    try {
      prefsBloc = context.read<PreferencesBloc>();
      newComfortable =
          context.select((PreferencesBloc b) => b.state.list.newComfortableGrid);
    } on ProviderNotFoundException {
      prefsBloc = null;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            S.current.Srch_Display_Layout,
            style: theme.textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilterSheetLayoutTile(
                  selected: _display.isGrid,
                  icon: Icons.grid_view_outlined,
                  label: S.current.Srch_Display_Grid,
                  onTap: () => setState(() {
                    _display = _display.copyWith(
                      type: DisplayType.grid,
                      subType: DisplaySubType.comfortable,
                    );
                  }),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilterSheetLayoutTile(
                  selected: !_display.isGrid,
                  icon: Icons.view_agenda_outlined,
                  label: S.current.Srch_Display_List,
                  onTap: () => setState(() {
                    _display = _display.copyWith(
                      type: DisplayType.list_vert,
                      subType: DisplaySubType.comfortable,
                    );
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            S.current.UserList_Card_Style,
            style: theme.textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_display.isGrid)
                FilterSheetPillChip(
                  label: S.current.Upv2_New_Comfortable_Grid,
                  badge: S.current.Upv2_New_Badge,
                  included:
                      _display.subType == DisplaySubType.comfortable && newComfortable,
                  excluded: false,
                  onTap: () {
                    setState(() => _display = _display.withSubType(DisplaySubType.comfortable));
                    prefsBloc?.add(
                      ListPreferencesChanged((p) => p.copyWith(newComfortableGrid: true)),
                    );
                  },
                ),
              for (final t in subTypes)
                if (_display.isGrid && t == DisplaySubType.comfortable)
                  FilterSheetPillChip(
                    label: _subTypeLabel(t),
                    included: _display.subType == t && !newComfortable,
                    excluded: false,
                    onTap: () {
                      setState(() => _display = _display.withSubType(t));
                      prefsBloc?.add(
                        ListPreferencesChanged((p) => p.copyWith(newComfortableGrid: false)),
                      );
                    },
                  )
                else
                  FilterSheetPillChip(
                    label: _subTypeLabel(t),
                    included: _display.subType == t,
                    excluded: false,
                    onTap: () => setState(() => _display = _display.withSubType(t)),
                  ),
            ],
          ),
          if (_display.isGrid) ...[
            const SizedBox(height: 20),
            Text(
              S.current.Srch_Display_Columns(_display.gridColumns),
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
            Slider(
              value: _display.gridColumns.toDouble().clamp(2, 8),
              min: 2,
              max: 8,
              divisions: 6,
              label: '${_display.gridColumns}',
              onChanged: (v) => setState(
                () => _display = _display.copyWith(gridColumns: v.round()),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGenresBody(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rawGroups = SearchCatalog.genreGroups(manga: _isManga);
    // Order: Genres, Themes, Demographics, Explicit.
    final groups = [
      if (rawGroups.isNotEmpty) rawGroups[0],
      if (rawGroups.length > 2) rawGroups[2],
      if (rawGroups.length > 3) rawGroups[3],
      if (rawGroups.length > 1) rawGroups[1],
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, size: 18, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      S.current.Upv2_Filter_Genres_Hint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (var g = 0; g < groups.length; g++) ...[
            if (g > 0) const SizedBox(height: 18),
            Text(
              groups[g].title,
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final id in groups[g].ids)
                  FilterSheetPillChip(
                    label: SearchCatalog.genreLabel(id, manga: _isManga),
                    included: _filters.genreState(id) == GenreState.included,
                    excluded: _filters.genreState(id) == GenreState.excluded,
                    showPressHighlight: false,
                    onTap: () => setState(() => _filters = _filters.cycleGenre(id)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPickerBody<T>(BuildContext context, _SearchPickerView<T> picker) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final folded = foldForSearch(_pickerQuery);
    final showSearch = picker.options.length > 18;
    final isInt = picker.options.isNotEmpty && picker.options.first.value is int;
    final List<T> incList = picker.multiSelect
        ? (isInt
            ? _filters.intList(picker.filterKey).cast<T>()
            : _filters.textList(picker.filterKey).cast<T>())
        : const [];
    final List<T> excList = picker.excludeKey == null
        ? const []
        : (isInt
            ? _filters.intList(picker.excludeKey!).cast<T>()
            : _filters.textList(picker.excludeKey!).cast<T>());
    final Object? raw = !picker.multiSelect
        ? (isInt ? _filters.integer(picker.filterKey) : _filters.text(picker.filterKey))
        : null;
    final T? selected = raw as T?;

    final visible = [
      for (final o in picker.options)
        if (folded.isEmpty || foldForSearch(o.label).contains(folded)) o,
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (picker.hint != null) ...[
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded,
                        size: 18, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        picker.hint!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (showSearch) ...[
            TextField(
              controller: _pickerSearch,
              decoration: InputDecoration(
                hintText: S.current.Upv2_Filter_Search_Placeholder,
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _pickerQuery.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _pickerSearch.clear();
                          setState(() => _pickerQuery = '');
                        },
                      ),
                filled: true,
                fillColor: scheme.surfaceContainer,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _pickerQuery = v),
            ),
            const SizedBox(height: 14),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final o in visible)
                FilterSheetPillChip(
                  label: o.label,
                  included: picker.multiSelect
                      ? incList.contains(o.value)
                      : selected == o.value,
                  excluded: excList.contains(o.value),
                  showPressHighlight: false,
                  onTap: () => setState(() {
                    if (picker.excludeKey != null) {
                      _filters = isInt
                          ? _filters.cycleInt(picker.filterKey, picker.excludeKey!, o.value as int)
                          : _filters.cycleText(picker.filterKey, picker.excludeKey!, o.value as String);
                    } else if (picker.multiSelect) {
                      _filters = isInt
                          ? _filters.toggleInt(picker.filterKey, o.value as int)
                          : _filters.toggleText(picker.filterKey, o.value as String);
                    } else {
                      _filters = selected == o.value
                          ? _filters.remove(picker.filterKey)
                          : _filters.set(picker.filterKey, o.value);
                    }
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SearchTextFilter extends StatefulWidget {
  final String initial;
  final String? hint;
  final ValueChanged<String> onChanged;

  const _SearchTextFilter({
    super.key,
    required this.initial,
    required this.onChanged,
    this.hint,
  });

  @override
  State<_SearchTextFilter> createState() => _SearchTextFilterState();
}

class _SearchTextFilterState extends State<_SearchTextFilter> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      controller: _controller,
      keyboardType: TextInputType.text,
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        hintText: widget.hint,
        isDense: true,
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: S.current.Srch_Clear,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () {
                    _controller.clear();
                    widget.onChanged('');
                  },
                ),
        ),
      ),
    );
  }
}
