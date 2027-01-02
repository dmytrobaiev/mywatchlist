import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_filters.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_feeds.dart' show SimklFeedLabels;
import 'package:mywatchlist/widgets/common/list_sort_filter.dart'
    show FilterSheetDragControls, FilterSheetIcon, FilterSheetPillChip, filterSheetActiveColor, showDraggableFilterModalSheet;

/// What the sheet hands back when the user applies it.
@immutable
class SimklSearchPanelResult {
  final SimklSearchFilters filters;
  final bool grid;

  const SimklSearchPanelResult(this.filters, {required this.grid});
}

/// Opens the Simkl search filters on the shared draggable sheet of MyAnimeList's search (same
/// top islands, expandable rows of pills, sticky Apply pill). [searching]: a text is typed, so
/// the rows of the browse (order, genre, show filters) give way to the status.
Future<SimklSearchPanelResult?> showSimklSearchFilterSheet(
  BuildContext context, {
  required SimklSearchFilters filters,
  required bool grid,
  required bool searching,
}) {
  return showDraggableFilterModalSheet<SimklSearchPanelResult>(
    context: context,
    builder: (sheetContext, scrollController, dragControls) => SimklSearchFilterPanel(
      filters: filters,
      grid: grid,
      searching: searching,
      scrollController: scrollController,
      dragControls: dragControls,
      onApply: (result) => Navigator.of(sheetContext).pop(result),
      onClose: () => Navigator.of(sheetContext).pop(),
    ),
  );
}

/// Body of [showSimklSearchFilterSheet].
class SimklSearchFilterPanel extends StatefulWidget {
  final SimklSearchFilters filters;
  final bool grid;
  final bool searching;
  final ValueChanged<SimklSearchPanelResult> onApply;
  final VoidCallback onClose;
  final ScrollController? scrollController;
  final FilterSheetDragControls? dragControls;

  const SimklSearchFilterPanel({
    super.key,
    required this.filters,
    required this.grid,
    required this.searching,
    required this.onApply,
    required this.onClose,
    this.scrollController,
    this.dragControls,
  });

  @override
  State<SimklSearchFilterPanel> createState() => _SimklSearchFilterPanelState();
}

class _SimklSearchFilterPanelState extends State<SimklSearchFilterPanel> {
  late SimklSearchFilters _filters = widget.filters;
  late bool _grid = widget.grid;
  String? _expanded;

  int get _count => _filters.activeCount(searching: widget.searching);

  void _set(SimklSearchFilters next) => setState(() => _filters = next);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final drag = widget.dragControls;
    Widget dragArea(Widget child) => GestureDetector(
          behavior: HitTestBehavior.translucent,
          onVerticalDragStart: drag == null ? null : (_) => drag.onDragStart(),
          onVerticalDragUpdate: drag?.onDragUpdate,
          onVerticalDragEnd: drag?.onDragEnd,
          child: child,
        );
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          dragArea(Column(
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
              _header(context),
            ],
          )),
          Expanded(
            child: SingleChildScrollView(
              controller: widget.scrollController,
              physics: drag?.bodyScrollPhysics ?? const ClampingScrollPhysics(),
              child: _body(context),
            ),
          ),
          dragArea(Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.25))),
            ),
            padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottomInset),
            child: SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton(
                key: const ValueKey('simkl-search-apply'),
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.primary,
                  foregroundColor: scheme.onPrimary,
                  shape: const StadiumBorder(),
                  textStyle: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500),
                ),
                onPressed: () => widget.onApply(SimklSearchPanelResult(_filters, grid: _grid)),
                child: Text(_count > 0 ? S.current.Srch_Apply_Count(_count) : S.current.Srch_Apply),
              ),
            ),
          )),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
                  onTap: widget.onClose,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(Icons.close_rounded, size: 20, color: scheme.onSurface,
                        semanticLabel: S.current.Srch_Close),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 72),
              child: Text(
                S.current.Upv2_Filter_Search_Title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: _filters.isEmpty ? null : () => _set(_filters.reset),
                child: Text(S.current.Srch_Reset),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final divider = Divider(
      height: 1,
      thickness: 1,
      indent: 14,
      endIndent: 14,
      color: scheme.outlineVariant.withValues(alpha: 0.22),
    );
    Widget island(List<Widget> rows) => Material(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < rows.length; i++) ...[if (i > 0) divider, rows[i]],
            ],
          ),
        );

    final top = [
      _row<SimklKind?>(
        key: 'category',
        icon: Icons.apps_rounded,
        label: S.current.Srch_Tab_Category,
        summary: SimklFilterLabels.category(_filters.kind),
        active: true,
        options: [null, ...simklToggleOrder],
        selected: _filters.kind,
        labelOf: SimklFilterLabels.category,
        onPick: (k) => _set(_filters.forKind(k)),
        clearable: false,
      ),
      _row<bool>(
        key: 'display',
        icon: _grid ? Icons.grid_view_outlined : Icons.view_agenda_outlined,
        label: S.current.Srch_Tab_Display,
        summary: _grid ? S.current.Srch_Display_Grid : S.current.Srch_Display_List,
        active: true,
        options: const [false, true],
        selected: _grid,
        labelOf: (g) => g ? S.current.Srch_Display_Grid : S.current.Srch_Display_List,
        onPick: (g) => setState(() => _grid = g),
        clearable: false,
      ),
    ];
    final rows = [
      for (final field in SimklFilterField.values)
        if (_filters.applies(field, searching: widget.searching)) _fieldRow(field),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          island(top),
          if (rows.isNotEmpty) ...[const SizedBox(height: 12), island(rows)],
        ],
      ),
    );
  }

  Widget _fieldRow(SimklFilterField field) {
    final f = _filters;
    final label = SimklFilterLabels.field(field);
    final summary = SimklFilterLabels.value(f, field);
    final active = f.isSet(field);
    final kind = f.kind;
    switch (field) {
      case SimklFilterField.sort:
        return _row<SimklGenreSort>(
          key: field.name,
          icon: Icons.swap_vert_rounded,
          label: label,
          summary: summary,
          active: active,
          options: SimklGenreSort.values,
          selected: f.sort,
          labelOf: SimklFeedLabels.sort,
          onPick: (v) => _set(f.copyWith(sort: v)),
          onClear: () => _set(f.clear(field)),
        );
      case SimklFilterField.genre:
        return _row<String>(
          key: field.name,
          icon: Icons.category_outlined,
          label: label,
          summary: summary,
          active: active,
          options: [for (final g in simklGenresOf(kind!)) if (g != 'all') g],
          selected: f.genre,
          labelOf: SimklFeedLabels.genre,
          onPick: (v) => _set(f.copyWith(genre: v)),
          onClear: () => _set(f.clear(field)),
        );
      case SimklFilterField.format:
        return _row<SimklFormat>(
          key: field.name,
          icon: Icons.movie_creation_outlined,
          label: label,
          summary: summary,
          active: active,
          options: const [SimklFormat.tv, SimklFormat.movies, SimklFormat.ovas, SimklFormat.onas],
          selected: f.format,
          labelOf: SimklFeedLabels.format,
          onPick: (v) => _set(f.copyWith(format: v)),
          onClear: () => _set(f.clear(field)),
        );
      case SimklFilterField.tvType:
        return _row<String>(
          key: field.name,
          icon: Icons.tv_rounded,
          label: label,
          summary: summary,
          active: active,
          options: simklTvTypes.where((t) => t != 'all').toList(),
          selected: f.tvType,
          labelOf: SimklFilterLabels.tvType,
          onPick: (v) => _set(f.copyWith(tvType: v)),
          onClear: () => _set(f.clear(field)),
        );
      case SimklFilterField.country:
        return _row<String>(
          key: field.name,
          icon: Icons.flag_outlined,
          label: label,
          summary: summary,
          active: active,
          options: simklTvCountries.where((c) => c != 'all').toList(),
          selected: f.country,
          labelOf: SimklFilterLabels.country,
          onPick: (v) => _set(f.copyWith(country: v)),
          onClear: () => _set(f.clear(field)),
        );
      case SimklFilterField.network:
        return _row<String>(
          key: field.name,
          icon: Icons.live_tv_outlined,
          label: label,
          summary: summary,
          active: active,
          options: simklTvNetworks.keys.toList(),
          selected: f.network,
          labelOf: (n) => simklTvNetworks[n] ?? n,
          onPick: (v) => _set(f.copyWith(network: v)),
          onClear: () => _set(f.clear(field)),
        );
      case SimklFilterField.year:
        return _row<String>(
          key: field.name,
          icon: Icons.calendar_today_outlined,
          label: label,
          summary: summary,
          active: active,
          options: simklYearOptions().where((y) => y != 'all').toList(),
          selected: f.year,
          labelOf: SimklFilterLabels.year,
          onPick: (v) => _set(f.copyWith(year: v)),
          onClear: () => _set(f.clear(field)),
        );
      case SimklFilterField.status:
        return _row<SimklSearchStatus>(
          key: field.name,
          icon: Icons.schedule_rounded,
          label: label,
          summary: summary,
          active: active,
          options: SimklSearchStatus.values,
          selected: f.status,
          labelOf: (s) => s.label,
          onPick: (v) => _set(f.copyWith(status: v)),
          onClear: () => _set(f.clear(field)),
        );
      case SimklFilterField.minScore:
        return _row<double>(
          key: field.name,
          icon: Icons.star_outline_rounded,
          label: label,
          summary: summary,
          active: active,
          options: simklMinScores,
          selected: f.minScore,
          labelOf: SimklFilterLabels.score,
          onPick: (v) => _set(f.copyWith(minScore: v)),
          onClear: () => _set(f.clear(field)),
        );
    }
  }

  /// A row of the sheet: icon, label and value; a tap unfolds its pills (one value at a time,
  /// tapping the picked one again clears it).
  Widget _row<T>({
    required String key,
    required IconData icon,
    required String label,
    required String summary,
    required bool active,
    required List<T> options,
    required T? selected,
    required String Function(T value) labelOf,
    required ValueChanged<T> onPick,
    VoidCallback? onClear,
    bool clearable = true,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activeColor = filterSheetActiveColor(context);
    final expanded = _expanded == key;
    final muted = scheme.onSurfaceVariant.withValues(alpha: 0.72);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: ValueKey('simkl-filter-row-$key'),
          onTap: () => setState(() => _expanded = expanded ? null : key),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
            child: Row(
              children: [
                FilterSheetIcon(icon: icon, active: active),
                const SizedBox(width: 12),
                Text(label, style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    summary,
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: active ? FontWeight.w500 : FontWeight.w400,
                      color: active ? activeColor : muted,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: active ? activeColor : muted,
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
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final option in options)
                        FilterSheetPillChip(
                          label: labelOf(option),
                          included: option == selected,
                          excluded: false,
                          onTap: () {
                            if (option == selected && clearable) {
                              onClear?.call();
                            } else {
                              onPick(option);
                            }
                          },
                        ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
