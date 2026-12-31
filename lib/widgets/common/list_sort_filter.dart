import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show VelocityTracker;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType, DisplayType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/common/select/searchable_select.dart' show foldForSearch;
import 'package:mywatchlist/widgets/common/select/select_option.dart';
import 'package:mywatchlist/widgets/common/sheet_top_bounce.dart';

/// Sort direction of a list.
enum SortDirection {
  ascending,
  descending;

  SortDirection get flipped =>
      this == SortDirection.ascending ? SortDirection.descending : SortDirection.ascending;
}

/// One way to sort a list: [key] is stable (saved), [label] translated.
@immutable
class ListSortOption {
  final String key;
  final String label;

  /// Direction used when the option is picked (titles A→Z, scores high→low).
  final SortDirection defaultDirection;
  final IconData? icon;

  /// Optional concise direction labels shown in the sort direction pill
  /// (e.g. `Recent` / `Oldest`, `A to Z` / `Z to A`, `Highest` / `Lowest`).
  final String? ascendingLabel;
  final String? descendingLabel;

  const ListSortOption(
    this.key,
    this.label, {
    this.defaultDirection = SortDirection.descending,
    this.icon,
    this.ascendingLabel,
    this.descendingLabel,
  });

  String directionLabel(SortDirection direction) => direction == SortDirection.ascending
      ? (ascendingLabel ?? S.current.UserList_Ascending)
      : (descendingLabel ?? S.current.UserList_Descending);
}

/// A named section of options inside a chip sub-view (e.g. Genres, Themes,
/// Demographics, Explicit).
@immutable
class ListFacetGroup {
  final String title;
  final List<SelectOption<String>> options;

  const ListFacetGroup(this.title, this.options);
}

/// A quick-select preset chip under a range slider facet.
@immutable
class ListRangePreset {
  final String label;
  final double? min;
  final double? max;

  const ListRangePreset(this.label, {this.min, this.max});

  ListRangeFilter toFilter() => ListRangeFilter(min: min, max: max);
}

/// Configuration of a range-slider filter facet (Year, Episodes, Episode
/// length, Score).
@immutable
class ListRangeSpec {
  final double min;
  final double max;
  final int? divisions;
  final bool isInteger;

  /// When true, dragging the upper thumb to [max] represents an unbounded
  /// upper limit (`max == null`) so entries exceeding the slider cap still
  /// match (e.g. 500-episode anime or 120-minute movies).
  final bool maxOpenEnded;
  final List<ListRangePreset> presets;
  final String Function(double value)? formatValue;

  const ListRangeSpec({
    required this.min,
    required this.max,
    this.divisions,
    this.isInteger = true,
    this.maxOpenEnded = false,
    this.presets = const [],
    this.formatValue,
  });

  String formatBound(double value, {bool isUpperCap = false}) {
    if (formatValue != null) {
      final base = formatValue!(value);
      return isUpperCap && maxOpenEnded ? '$base+' : base;
    }
    final text = isInteger
        ? value.round().toString()
        : (value == value.roundToDouble()
            ? value.round().toString()
            : value.toStringAsFixed(1));
    return isUpperCap && maxOpenEnded ? '$text+' : text;
  }

  String formatRange(ListRangeFilter filter, {bool matchPresets = true}) {
    if (filter.isEmpty) return S.current.Upv2_Filter_Any;
    if (matchPresets) {
      for (final p in presets) {
        if (filter.matchesPreset(p, this)) return p.label;
      }
    }
    final lo = filter.min;
    final hi = filter.max;
    if (lo != null && hi != null) {
      return S.current.Upv2_Filter_Range_To(formatBound(lo), formatBound(hi));
    }
    if (lo != null) {
      return S.current.Upv2_Filter_Range_From(formatBound(lo));
    }
    return S.current.Upv2_Filter_Range_Up_To(formatBound(hi!));
  }
}

/// Active numeric range for a range facet. `null` bounds mean open-ended.
@immutable
class ListRangeFilter {
  final double? min;
  final double? max;

  const ListRangeFilter({this.min, this.max});

  bool get isEmpty => min == null && max == null;

  bool matches(num? value) {
    if (isEmpty) return true;
    if (value == null) return false;
    final v = value.toDouble();
    if (min != null && v < min! - 1e-6) return false;
    if (max != null && v > max! + 1e-6) return false;
    return true;
  }

  bool matchesPreset(ListRangePreset preset, ListRangeSpec spec) {
    bool same(double? a, double? b) {
      if (a == null && b == null) return true;
      if (a == null || b == null) return false;
      return (a - b).abs() < 1e-6;
    }

    final normMin = (min != null && (min! - spec.min).abs() < 1e-6) ? null : min;
    final normMax = (max != null && !spec.maxOpenEnded && (max! - spec.max).abs() < 1e-6)
        ? null
        : max;
    final pMin = (preset.min != null && (preset.min! - spec.min).abs() < 1e-6)
        ? null
        : preset.min;
    final pMax =
        (preset.max != null && !spec.maxOpenEnded && (preset.max! - spec.max).abs() < 1e-6)
            ? null
            : preset.max;
    return same(normMin, pMin) && same(normMax, pMax);
  }

  Map<String, dynamic> toJson() => {
        if (min != null) 'min': min,
        if (max != null) 'max': max,
      };

  static ListRangeFilter? fromJson(Object? json) {
    if (json is! Map) return null;
    final min = json['min'] is num ? (json['min'] as num).toDouble() : null;
    final max = json['max'] is num ? (json['max'] as num).toDouble() : null;
    if (min == null && max == null) return null;
    return ListRangeFilter(min: min, max: max);
  }

  @override
  bool operator ==(Object other) =>
      other is ListRangeFilter && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(min, max);
}

/// A group of filter values (format, status, genres, year…). Each value can be
/// included and, when [allowExclude], excluded. Range facets provide [range].
@immutable
class ListFilterFacet {
  final String key;
  final String label;
  final List<SelectOption<String>> options;
  final bool allowExclude;

  /// Values of one facet are ORed when false (any of them), ANDed when true
  /// (all of them, e.g. genres).
  final bool matchAll;

  /// Long facets (genres, studios, authors): opens an inline sub-view inside
  /// the same sheet instead of expanding inline as an accordion.
  final bool picker;

  /// Leading icon shown in the grouped filter list.
  final IconData? icon;

  /// Optional range slider specification (Year, Episodes, Episode length, Score).
  final ListRangeSpec? range;

  /// Optional section groupings rendered inside a chip sub-view (Genres,
  /// Themes, Demographics, Explicit).
  final List<ListFacetGroup>? groups;

  /// Optional info banner displayed at the top of the facet sub-view.
  final String? hint;

  const ListFilterFacet({
    required this.key,
    required this.label,
    this.options = const [],
    this.allowExclude = false,
    this.matchAll = false,
    this.picker = false,
    this.icon,
    this.range,
    this.groups,
    this.hint,
  });

  bool get isRange => range != null;
}

/// Filter of a list: per facet key, the included/excluded values and active ranges.
@immutable
class ListFilter {
  final Map<String, Set<String>> included;
  final Map<String, Set<String>> excluded;
  final Map<String, ListRangeFilter> ranges;

  const ListFilter({
    this.included = const {},
    this.excluded = const {},
    this.ranges = const {},
  });

  static const ListFilter none = ListFilter();

  bool get isEmpty => activeCount == 0;

  /// Number of active filter selections (included, excluded, or range).
  int get activeCount =>
      included.values.fold<int>(0, (n, s) => n + s.length) +
      excluded.values.fold<int>(0, (n, s) => n + s.length) +
      ranges.values.where((r) => !r.isEmpty).length;

  Set<String> includedOf(String facet) => included[facet] ?? const {};
  Set<String> excludedOf(String facet) => excluded[facet] ?? const {};
  ListRangeFilter? rangeOf(String facet) => ranges[facet];

  /// Next state of [value] in [facet]: none → included → excluded (when
  /// [allowExclude]) → none.
  ListFilter toggle(String facet, String value, {bool allowExclude = false}) {
    final inc = {for (final e in included.entries) e.key: {...e.value}};
    final exc = {for (final e in excluded.entries) e.key: {...e.value}};
    final i = inc.putIfAbsent(facet, () => {});
    final x = exc.putIfAbsent(facet, () => {});
    if (i.contains(value)) {
      i.remove(value);
      if (allowExclude) x.add(value);
    } else if (x.contains(value)) {
      x.remove(value);
    } else {
      i.add(value);
    }
    inc.removeWhere((_, s) => s.isEmpty);
    exc.removeWhere((_, s) => s.isEmpty);
    return ListFilter(included: inc, excluded: exc, ranges: ranges);
  }

  /// Sets or clears the numeric range for [facet].
  ListFilter setRange(String facet, ListRangeFilter? range) {
    final next = {...ranges};
    if (range == null || range.isEmpty) {
      next.remove(facet);
    } else {
      next[facet] = range;
    }
    return ListFilter(included: included, excluded: excluded, ranges: next);
  }

  /// The filter without [value] in [facet] (neither included nor excluded).
  ListFilter remove(String facet, String value) {
    Map<String, Set<String>> without(Map<String, Set<String>> map) {
      final copy = {for (final e in map.entries) e.key: {...e.value}};
      copy[facet]?.remove(value);
      return copy..removeWhere((_, s) => s.isEmpty);
    }

    return ListFilter(
      included: without(included),
      excluded: without(excluded),
      ranges: ranges,
    );
  }

  /// The filter without [facet].
  ListFilter clearFacet(String facet) => ListFilter(
        included: {...included}..remove(facet),
        excluded: {...excluded}..remove(facet),
        ranges: {...ranges}..remove(facet),
      );

  Map<String, dynamic> toJson() => {
        'in': {for (final e in included.entries) e.key: e.value.toList()},
        'out': {for (final e in excluded.entries) e.key: e.value.toList()},
        if (ranges.isNotEmpty)
          'range': {for (final e in ranges.entries) e.key: e.value.toJson()},
      };

  static ListFilter fromJson(Object? json) {
    if (json is! Map) return none;
    Map<String, Set<String>> readSets(Object? m) {
      if (m is! Map) return const {};
      final result = <String, Set<String>>{};
      m.forEach((k, v) {
        if (k is String && v is List) {
          final values = v.whereType<String>().toSet();
          if (values.isNotEmpty) result[k] = values;
        }
      });
      return result;
    }

    Map<String, ListRangeFilter> readRanges(Object? m) {
      if (m is! Map) return const {};
      final result = <String, ListRangeFilter>{};
      m.forEach((k, v) {
        if (k is String) {
          final r = ListRangeFilter.fromJson(v);
          if (r != null) result[k] = r;
        }
      });
      return result;
    }

    return ListFilter(
      included: readSets(json['in']),
      excluded: readSets(json['out']),
      ranges: readRanges(json['range']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ListFilter &&
      _sameSets(other.included, included) &&
      _sameSets(other.excluded, excluded) &&
      mapEquals(other.ranges, ranges);

  @override
  int get hashCode => Object.hash(
        Object.hashAllUnordered(included.entries
            .map((e) => Object.hash(e.key, Object.hashAllUnordered(e.value)))),
        Object.hashAllUnordered(excluded.entries
            .map((e) => Object.hash(e.key, Object.hashAllUnordered(e.value)))),
        Object.hashAllUnordered(
            ranges.entries.map((e) => Object.hash(e.key, e.value))),
      );

  static bool _sameSets(Map<String, Set<String>> a, Map<String, Set<String>> b) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      final other = b[e.key];
      if (other == null || !setEquals(other, e.value)) return false;
    }
    return true;
  }
}

/// How a list is drawn.
@immutable
class ListDisplay {
  /// [DisplayType.list_vert] or [DisplayType.grid].
  final DisplayType type;

  /// List: compact, comfortable or spacious.
  /// Grid: compact, comfortable or cover_only_grid.
  final DisplaySubType subType;
  final int gridColumns;
  final double gridHeight;

  static const int minColumns = 2;
  static const int maxColumns = 6;
  static const double minGridHeight = 160;
  static const double maxGridHeight = 360;

  const ListDisplay({
    this.type = DisplayType.list_vert,
    this.subType = DisplaySubType.comfortable,
    this.gridColumns = 3,
    this.gridHeight = 250,
  });

  bool get isGrid => type == DisplayType.grid;

  ListDisplay copyWith({
    DisplayType? type,
    DisplaySubType? subType,
    int? gridColumns,
    double? gridHeight,
  }) =>
      ListDisplay(
        type: type ?? this.type,
        subType: subType ?? this.subType,
        gridColumns: gridColumns ?? this.gridColumns,
        gridHeight: gridHeight ?? this.gridHeight,
      );

  /// Same display with a sub type that exists for its type.
  ListDisplay normalized() {
    final allowed = subTypesFor(type);
    final display =
        allowed.contains(subType) ? this : copyWith(subType: DisplaySubType.comfortable);
    return display.copyWith(
      gridColumns: gridColumns.clamp(minColumns, maxColumns),
      gridHeight: gridHeight.clamp(minGridHeight, maxGridHeight),
    );
  }

  static List<DisplaySubType> subTypesFor(DisplayType type) => type == DisplayType.grid
      ? const [DisplaySubType.comfortable, DisplaySubType.compact, DisplaySubType.cover_only_grid]
      : const [
          DisplaySubType.comfortable,
          DisplaySubType.compact,
          DisplaySubType.spacious,
        ];

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'subType': subType.name,
        'gridColumns': gridColumns,
        'gridHeight': gridHeight,
      };

  static ListDisplay fromJson(Object? json, {ListDisplay fallback = const ListDisplay()}) {
    if (json is! Map) return fallback;
    T pick<T extends Enum>(List<T> values, Object? name, T d) {
      for (final v in values) {
        if (v.name == name) return v;
      }
      return d;
    }

    final type = pick(DisplayType.values, json['type'], fallback.type);
    // Legacy stored `'custom'` card profiles coerce once to `comfortable`.
    final rawSub = json['subType'];
    final subType = rawSub == 'custom'
        ? DisplaySubType.comfortable
        : pick(DisplaySubType.values, rawSub, fallback.subType);
    return ListDisplay(
      type: type == DisplayType.list_horiz ? DisplayType.list_vert : type,
      subType: subType,
      gridColumns: json['gridColumns'] is int ? json['gridColumns'] as int : fallback.gridColumns,
      gridHeight: json['gridHeight'] is num
          ? (json['gridHeight'] as num).toDouble()
          : fallback.gridHeight,
    ).normalized();
  }

  @override
  bool operator ==(Object other) =>
      other is ListDisplay &&
      other.type == type &&
      other.subType == subType &&
      other.gridColumns == gridColumns &&
      other.gridHeight == gridHeight;

  @override
  int get hashCode => Object.hash(type, subType, gridColumns, gridHeight);
}

/// Sort, filter and display of one list.
@immutable
class ListViewSettings {
  final String sortKey;
  final SortDirection direction;
  final ListFilter filter;
  final ListDisplay display;

  const ListViewSettings({
    required this.sortKey,
    this.direction = SortDirection.descending,
    this.filter = ListFilter.none,
    this.display = const ListDisplay(),
  });

  ListViewSettings copyWith({
    String? sortKey,
    SortDirection? direction,
    ListFilter? filter,
    ListDisplay? display,
  }) =>
      ListViewSettings(
        sortKey: sortKey ?? this.sortKey,
        direction: direction ?? this.direction,
        filter: filter ?? this.filter,
        display: display ?? this.display,
      );

  /// True when [other] differs only by its display (no reload, no re-sort).
  bool sameQuery(ListViewSettings other) =>
      other.sortKey == sortKey && other.direction == direction && other.filter == filter;

  Map<String, dynamic> toJson() => {
        'sort': sortKey,
        'dir': direction.name,
        'filter': filter.toJson(),
        'display': display.toJson(),
      };

  static ListViewSettings fromJson(Object? json, ListViewSettings fallback) {
    if (json is! Map) return fallback;
    return ListViewSettings(
      sortKey: json['sort'] is String ? json['sort'] as String : fallback.sortKey,
      direction: json['dir'] == SortDirection.ascending.name
          ? SortDirection.ascending
          : json['dir'] == SortDirection.descending.name
              ? SortDirection.descending
              : fallback.direction,
      filter: ListFilter.fromJson(json['filter']),
      display: ListDisplay.fromJson(json['display'], fallback: fallback.display),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ListViewSettings && sameQuery(other) && other.display == display;

  @override
  int get hashCode => Object.hash(sortKey, direction, filter, display);
}

/// What the sheet offers.
class ListSortFilterOptions {
  final List<ListSortOption> sorts;
  final List<ListFilterFacet> facets;

  /// Display types the list supports; empty hides the Display row.
  final List<DisplayType> displayTypes;

  /// Optional header title (defaults to "My List filters" / "Filter").
  final String? title;

  /// Optional live count of titles matching [filter] for the sticky CTA
  /// button ("Show 155 titles").
  final int Function(ListFilter filter)? matchCount;

  /// True when the list is still paged, appending "+" to the live count.
  final bool hasMorePages;

  const ListSortFilterOptions({
    required this.sorts,
    this.facets = const [],
    this.displayTypes = const [DisplayType.list_vert, DisplayType.grid],
    this.title,
    this.matchCount,
    this.hasMorePages = false,
  });
}

/// Initial view the single sheet opens on.
enum ListSortFilterTab { sort, filter, display }

/// Drag callbacks wired from [showDraggableFilterModalSheet] into a sheet's
/// pinned header and footer bars so dragging tracks 1:1 with the finger and
/// shares the same deliberate dismiss threshold as the scrollable body.
class FilterSheetDragControls {
  final VoidCallback onDragStart;
  final ValueChanged<DragUpdateDetails> onDragUpdate;
  final ValueChanged<DragEndDetails> onDragEnd;
  final ScrollPhysics? bodyScrollPhysics;

  const FilterSheetDragControls({
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    this.bodyScrollPhysics,
  });
}

/// Shared modal draggable bottom sheet used by both My List filters and Search
/// filters: `OverflowBox` pins full sheet height to the top so the sticky CTA
/// button slides down with the sheet 1:1, and a deliberate drag threshold
/// prevents accidental dismissal while scrolling.
Future<T?> showDraggableFilterModalSheet<T>({
  required BuildContext context,
  required Widget Function(
    BuildContext sheetContext,
    ScrollController scrollController,
    FilterSheetDragControls dragControls,
  ) builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (sheetContext) => _DraggableFilterSheetHost(builder: builder),
  );
}

/// Opens the redesigned single draggable sort / filter / display sheet on a
/// copy of [settings]; returns the new settings on Apply, null when dismissed.
Future<ListViewSettings?> showListSortFilterSheet(
  BuildContext context, {
  required ListViewSettings settings,
  required ListSortFilterOptions options,
  ListSortFilterTab initialTab = ListSortFilterTab.filter,
}) {
  return showDraggableFilterModalSheet<ListViewSettings>(
    context: context,
    builder: (sheetContext, scrollController, dragControls) => ListSortFilterSheet(
      settings: settings,
      options: options,
      initialTab: initialTab,
      scrollController: scrollController,
      bodyScrollPhysics: dragControls.bodyScrollPhysics,
      onHeaderDragStart: dragControls.onDragStart,
      onHeaderDragUpdate: dragControls.onDragUpdate,
      onHeaderDragEnd: dragControls.onDragEnd,
    ),
  );
}

class _DraggableFilterSheetHost extends StatefulWidget {
  final Widget Function(
    BuildContext sheetContext,
    ScrollController scrollController,
    FilterSheetDragControls dragControls,
  ) builder;

  const _DraggableFilterSheetHost({required this.builder});

  @override
  State<_DraggableFilterSheetHost> createState() => _DraggableFilterSheetHostState();
}

class _DraggableFilterSheetHostState extends State<_DraggableFilterSheetHost>
    with SingleTickerProviderStateMixin {
  static const double _sheetSize = 0.85;
  static const double _dismissFraction = 0.32;
  static const double _dismissVelocity = 950.0;

  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _dragOffset = ValueNotifier<double>(0.0);
  late final AnimationController _settleController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Animation<double>? _settleAnimation;

  late final FilterSheetDragControls _dragControls = FilterSheetDragControls(
    onDragStart: _onHeaderDragStart,
    onDragUpdate: _onHeaderDragUpdate,
    onDragEnd: _onHeaderDragEnd,
    bodyScrollPhysics: _FilterSheetScrollPhysics(
      getDragOffset: () => _dragOffset.value,
      canPullSheet: () => _dragStartedAtTop && !_headerDragging,
      onBodyPullDelta: _onBodyPullDelta,
    ),
  );

  bool _dismissed = false;
  bool _headerDragging = false;
  bool _bodyDragging = false;
  bool _scrolling = false;
  bool _dragStartedAtTop = false;
  int? _activePointer;
  VelocityTracker? _velocityTracker;
  double _sheetHeight = 680.0;

  @override
  void dispose() {
    _settleController.dispose();
    _dragOffset.dispose();
    _scrollController.dispose();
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

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final belowTop =
        notification.metrics.pixels > notification.metrics.minScrollExtent + 0.5;
    if (notification is ScrollStartNotification) {
      _scrolling = true;
      if (belowTop) {
        _dragStartedAtTop = false;
      }
    } else if (notification is ScrollUpdateNotification) {
      if (belowTop) {
        _dragStartedAtTop = false;
      }
    } else if (notification is ScrollEndNotification) {
      _scrolling = false;
    }
    return false;
  }

  void _onHeaderDragStart() {
    if (_dismissed) return;
    _stopSettleAnimation();
    _headerDragging = true;
  }

  void _onHeaderDragUpdate(DragUpdateDetails details) {
    if (_dismissed || !_headerDragging) return;
    _dragOffset.value =
        (_dragOffset.value + details.delta.dy).clamp(0.0, _sheetHeight);
  }

  void _onHeaderDragEnd(DragEndDetails details) {
    if (!_headerDragging) return;
    _headerDragging = false;
    _settle(details.primaryVelocity ?? 0.0);
  }

  void _onBodyPullDelta(double dy) {
    if (_dismissed) return;
    _stopSettleAnimation();
    _bodyDragging = true;
    _dragOffset.value = (_dragOffset.value + dy).clamp(0.0, _sheetHeight);
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_activePointer != null) return;
    _activePointer = event.pointer;
    _velocityTracker = VelocityTracker.withKind(event.kind);
    _velocityTracker!.addPosition(event.timeStamp, event.position);
    final atTop =
        !_scrollController.hasClients || _scrollController.offset <= 0.5;
    _dragStartedAtTop = !_scrolling && atTop;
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
    _dragStartedAtTop = false;
    if (_bodyDragging) {
      _bodyDragging = false;
      _settle(vy);
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    _velocityTracker = null;
    _dragStartedAtTop = false;
    if (_headerDragging) {
      _headerDragging = false;
      _settle(0.0);
    } else if (_bodyDragging) {
      _bodyDragging = false;
      _settle(0.0);
    }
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
        current >= height * _dismissFraction ||
        (vy > _dismissVelocity && current >= height * 0.08);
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
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets),
      child: LayoutBuilder(
        builder: (context, outerConstraints) {
          final viewportHeight = outerConstraints.maxHeight.isFinite &&
                  outerConstraints.maxHeight > 0
              ? outerConstraints.maxHeight
              : 800.0;
          final fullHeight =
              (viewportHeight * _sheetSize).clamp(200.0, viewportHeight);
          _sheetHeight = fullHeight;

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
                          color: scheme.surfaceContainerLow,
                          elevation: 6,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(28),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: SizedBox(
                            height: fullHeight,
                            child: widget.builder(
                              context,
                              _scrollController,
                              _dragControls,
                            ),
                          ),
                        ),
                      ),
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

/// Custom scroll physics for filter sheets: allows pulling the sheet down ONLY
/// when the drag began while resting at scroll top (`canPullSheet`), and never
/// hands scroll-to-top momentum or overscroll to sheet dismissal.
class _FilterSheetScrollPhysics extends ClampingScrollPhysics {
  final double Function() getDragOffset;
  final bool Function() canPullSheet;
  final ValueChanged<double> onBodyPullDelta;

  const _FilterSheetScrollPhysics({
    required this.getDragOffset,
    required this.canPullSheet,
    required this.onBodyPullDelta,
    super.parent,
  });

  @override
  _FilterSheetScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _FilterSheetScrollPhysics(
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

sealed class _SheetView {
  const _SheetView();
}

final class _MainView extends _SheetView {
  const _MainView();
}

final class _SortView extends _SheetView {
  const _SortView();
}

final class _DisplayView extends _SheetView {
  const _DisplayView();
}

final class _FacetView extends _SheetView {
  final ListFilterFacet facet;
  const _FacetView(this.facet);
}

/// Body of [showListSortFilterSheet]; all sub-views (Sort, Display, Genres,
/// Studio/Author) transition inline inside this single sheet with no nested
/// modals.
class ListSortFilterSheet extends StatefulWidget {
  final ListViewSettings settings;
  final ListSortFilterOptions options;
  final ListSortFilterTab initialTab;
  final ScrollController? scrollController;
  final ScrollPhysics? bodyScrollPhysics;
  final VoidCallback? onHeaderDragStart;
  final ValueChanged<DragUpdateDetails>? onHeaderDragUpdate;
  final ValueChanged<DragEndDetails>? onHeaderDragEnd;

  const ListSortFilterSheet({
    super.key,
    required this.settings,
    required this.options,
    this.initialTab = ListSortFilterTab.filter,
    this.scrollController,
    this.bodyScrollPhysics,
    this.onHeaderDragStart,
    this.onHeaderDragUpdate,
    this.onHeaderDragEnd,
  });

  @override
  State<ListSortFilterSheet> createState() => _ListSortFilterSheetState();
}

class _ListSortFilterSheetState extends State<ListSortFilterSheet> {
  late String _sortKey;
  late SortDirection _direction;
  late ListFilter _filter;
  late ListDisplay _display;
  late _SheetView _view;
  String? _expandedFacet;
  String? _draggingRangeFacet;
  final TextEditingController _facetSearch = TextEditingController();
  String _facetQuery = '';
  double _mainScrollOffset = 0.0;

  bool get _hasDisplay => widget.options.displayTypes.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _sortKey = widget.settings.sortKey;
    _direction = widget.settings.direction;
    _filter = widget.settings.filter;
    _display = widget.settings.display.normalized();
    _view = switch (widget.initialTab) {
      ListSortFilterTab.sort => const _SortView(),
      ListSortFilterTab.display when _hasDisplay => const _DisplayView(),
      _ => const _MainView(),
    };
  }

  @override
  void dispose() {
    _facetSearch.dispose();
    super.dispose();
  }

  ListSortOption? get _activeSort {
    for (final s in widget.options.sorts) {
      if (s.key == _sortKey) return s;
    }
    return widget.options.sorts.isEmpty ? null : widget.options.sorts.first;
  }

  bool get _canReset {
    if (!_filter.isEmpty) return true;
    final first = widget.options.sorts.isEmpty ? null : widget.options.sorts.first;
    if (first != null && (_sortKey != first.key || _direction != first.defaultDirection)) {
      return true;
    }
    return false;
  }

  void _resetAll() {
    setState(() {
      _filter = ListFilter.none;
      _expandedFacet = null;
      if (widget.options.sorts.isNotEmpty) {
        final first = widget.options.sorts.first;
        _sortKey = first.key;
        _direction = first.defaultDirection;
      }
    });
  }

  void _apply() {
    Navigator.of(context).pop(ListViewSettings(
      sortKey: _sortKey,
      direction: _direction,
      filter: _filter,
      display: _display.normalized(),
    ));
  }

  void _resetScrollTop() {
    final sc = widget.scrollController;
    if (sc != null && sc.hasClients) {
      sc.jumpTo(0);
    }
  }

  void _openView(_SheetView next) {
    if (_view is _MainView) {
      final sc = widget.scrollController;
      if (sc != null && sc.hasClients) {
        _mainScrollOffset = sc.offset;
      }
    }
    _facetSearch.clear();
    _facetQuery = '';
    _draggingRangeFacet = null;
    _resetScrollTop();
    setState(() => _view = next);
  }

  void _goBack() {
    _facetSearch.clear();
    _facetQuery = '';
    _draggingRangeFacet = null;
    final restoreOffset = _mainScrollOffset;
    setState(() => _view = const _MainView());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _view is! _MainView) return;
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

  String _subTypeLabel(DisplaySubType t) => switch (t) {
        DisplaySubType.comfortable => S.current.UserList_Comfortable,
        DisplaySubType.compact => S.current.UserList_Compact,
        DisplaySubType.spacious => S.current.UserList_Spacious,
        DisplaySubType.cover_only_grid => S.current.UserList_Cover_Only,
      };

  String _displaySummary() {
    final layout = _display.isGrid
        ? S.current.UserList_Layout_Grid
        : S.current.UserList_Layout_List;
    // Grid + comfortable shows as "Natural" when the new comfortable grid is on, as the
    // Display page itself does.
    final natural = _display.isGrid &&
        _display.subType == DisplaySubType.comfortable &&
        Preferences.list.newComfortableGrid;
    final style = natural ? S.current.Upv2_New_Comfortable_Grid : _subTypeLabel(_display.subType);
    return '$layout · $style';
  }

  String _facetSummary(ListFilterFacet facet) {
    if (facet.range != null) {
      final active = _filter.rangeOf(facet.key);
      return active == null || active.isEmpty
          ? S.current.Upv2_Filter_Any
          : facet.range!.formatRange(
              active,
              matchPresets: _draggingRangeFacet != facet.key,
            );
    }
    final inc = _filter.includedOf(facet.key);
    final exc = _filter.excludedOf(facet.key);
    final total = inc.length + exc.length;
    if (total == 0) return S.current.Upv2_Filter_Any;
    final labelMap = {for (final o in facet.options) o.value: o.label};
    final parts = [
      for (final v in inc) labelMap[v] ?? v,
      for (final v in exc) '−${labelMap[v] ?? v}',
    ];
    if (total <= 2) {
      return parts.join(', ');
    }
    if (facet.key == 'genre' || facet.matchAll) {
      if (inc.isNotEmpty && exc.isNotEmpty) {
        return '${inc.length} in, ${exc.length} out';
      }
      if (inc.isNotEmpty) return '${inc.length} in';
      return '${exc.length} out';
    }
    return '${parts[0]}, ${parts[1]} +${total - 2}';
  }

  bool _facetIsActive(ListFilterFacet facet) {
    if (facet.range != null) {
      final r = _filter.rangeOf(facet.key);
      return r != null && !r.isEmpty;
    }
    return _filter.includedOf(facet.key).isNotEmpty ||
        _filter.excludedOf(facet.key).isNotEmpty;
  }

  String _ctaLabel() {
    final counter = widget.options.matchCount;
    if (counter == null) return S.current.UserList_Apply;
    final count = counter(_filter);
    if (widget.options.hasMorePages && count > 0) {
      return S.current.Upv2_Filter_Show_Titles_Plus(count);
    }
    return S.current.Upv2_Filter_Show_Titles(count);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragStart: widget.onHeaderDragStart == null
                ? null
                : (_) => widget.onHeaderDragStart!(),
            onVerticalDragUpdate: widget.onHeaderDragUpdate,
            onVerticalDragEnd: widget.onHeaderDragEnd,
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
              physics: widget.bodyScrollPhysics ?? const ClampingScrollPhysics(),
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
                    _MainView() => 'main',
                    _SortView() => 'sort',
                    _DisplayView() => 'display',
                    _FacetView(facet: final f) => 'facet:${f.key}',
                  }),
                  child: switch (_view) {
                    _MainView() => _buildMainBody(context),
                    _SortView() => _buildSortBody(context),
                    _DisplayView() => _buildDisplayBody(context),
                    _FacetView(facet: final f) => _buildFacetBody(context, f),
                  },
                ),
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragStart: widget.onHeaderDragStart == null
                ? null
                : (_) => widget.onHeaderDragStart!(),
            onVerticalDragUpdate: widget.onHeaderDragUpdate,
            onVerticalDragEnd: widget.onHeaderDragEnd,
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
                  onPressed: _apply,
                  child: Text(_ctaLabel()),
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
    final isMain = _view is _MainView;

    final String titleText = switch (_view) {
      _MainView() => widget.options.title ??
          (_hasDisplay
              ? S.current.Upv2_Filter_My_List_Filters
              : S.current.UserList_Filter),
      _SortView() => S.current.Upv2_Filter_Sort_By,
      _DisplayView() => S.current.UserList_Display,
      _FacetView(facet: final f) => f.label,
    };

    Widget? trailing;
    if (isMain) {
      trailing = TextButton(
        onPressed: _canReset ? _resetAll : null,
        child: Text(S.current.UserList_Reset),
      );
    } else if (_view case _FacetView(facet: final f)) {
      final hasSelection = _facetIsActive(f);
      trailing = TextButton(
        onPressed: hasSelection
            ? () => setState(() => _filter = _filter.clearFacet(f.key))
            : null,
        child: Text(S.current.UserList_Clear),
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
                  onTap: isMain ? () => Navigator.of(context).pop() : _goBack,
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
    final activeSort = _activeSort;
    final showTopIsland = activeSort != null || _hasDisplay;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showTopIsland)
            Material(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (activeSort != null)
                    InkWell(
                      onTap: () => _openView(const _SortView()),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                        child: Row(
                          children: [
                            const FilterSheetIcon(icon: Icons.swap_vert_rounded, active: true),
                            const SizedBox(width: 12),
                            Text(
                              S.current.UserList_Sort,
                              style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                activeSort.label,
                                textAlign: TextAlign.end,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                  color: filterSheetActiveColor(context),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilterSheetDirectionPill(
                              direction: _direction,
                              label: activeSort.directionLabel(_direction),
                            ),
                            const SizedBox(width: 6),
                            Icon(Icons.chevron_right_rounded,
                                size: 20, color: scheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                    ),
                  if (activeSort != null && _hasDisplay)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 14,
                      endIndent: 14,
                      color: scheme.outlineVariant.withValues(alpha: 0.22),
                    ),
                  if (_hasDisplay)
                    InkWell(
                      onTap: () => _openView(const _DisplayView()),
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
                              S.current.UserList_Display,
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
                                  color: filterSheetActiveColor(context),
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
              ),
            ),
          if (widget.options.facets.isNotEmpty) ...[
            if (showTopIsland) const SizedBox(height: 12),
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
                    for (var i = 0; i < widget.options.facets.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          indent: 14,
                          endIndent: 14,
                          color: scheme.outlineVariant.withValues(alpha: 0.22),
                        ),
                      _buildFilterRow(context, widget.options.facets[i]),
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

  Widget _buildFilterRow(BuildContext context, ListFilterFacet facet) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final expanded = !facet.picker && _expandedFacet == facet.key;
    final summary = _facetSummary(facet);
    final active = _facetIsActive(facet) && summary != S.current.Upv2_Filter_Any;
    final baseIcon = facet.icon ?? Icons.filter_alt_outlined;
    final activeColor = filterSheetActiveColor(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          splashFactory: facet.picker ? NoSplash.splashFactory : null,
          splashColor: facet.picker ? Colors.transparent : null,
          highlightColor: facet.picker ? Colors.transparent : null,
          hoverColor: facet.picker ? Colors.transparent : null,
          focusColor: facet.picker ? Colors.transparent : null,
          onTap: () {
            if (facet.picker) {
              _openView(_FacetView(facet));
            } else {
              setState(() {
                _expandedFacet = expanded ? null : facet.key;
              });
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
            child: Row(
              children: [
                FilterSheetIcon(icon: baseIcon, active: active),
                const SizedBox(width: 12),
                Text(
                  facet.label,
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
                      fontWeight: active ? FontWeight.w500 : FontWeight.w400,
                      color: active
                          ? activeColor
                          : scheme.onSurfaceVariant.withValues(alpha: 0.72),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  facet.picker
                      ? Icons.chevron_right_rounded
                      : (expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded),
                  size: 20,
                  color: active
                      ? activeColor
                      : scheme.onSurfaceVariant.withValues(alpha: 0.72),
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
                  child: facet.range != null
                      ? FilterRangeAccordion(
                          spec: facet.range!,
                          active: _filter.rangeOf(facet.key),
                          onDraggingChanged: (dragging) => setState(() {
                            _draggingRangeFacet = dragging ? facet.key : null;
                          }),
                          onChanged: (next) => setState(
                            () => _filter = _filter.setRange(facet.key, next),
                          ),
                        )
                      : Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final o in facet.options)
                              FilterSheetPillChip(
                                label: o.label,
                                included: _filter.includedOf(facet.key).contains(o.value),
                                excluded: _filter.excludedOf(facet.key).contains(o.value),
                                onTap: () => setState(() {
                                  _filter = _filter.toggle(
                                    facet.key,
                                    o.value,
                                    allowExclude: facet.allowExclude,
                                  );
                                }),
                              ),
                          ],
                        ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildSortBody(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activeColor = filterSheetActiveColor(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < widget.options.sorts.length; i++) ...[
            if (i > 0) const SizedBox(height: 4),
            Builder(builder: (context) {
              final option = widget.options.sorts[i];
              final selected = option.key == _sortKey;
              final baseIcon = option.icon ?? Icons.sort_rounded;
              return Material(
                color: selected ? scheme.surfaceContainerHigh : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => setState(() {
                    if (selected) {
                      _direction = _direction.flipped;
                    } else {
                      _sortKey = option.key;
                      _direction = option.defaultDirection;
                    }
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    child: Row(
                      children: [
                        FilterSheetIcon(icon: baseIcon, active: selected),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            option.label,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                              color: selected ? activeColor : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (selected)
                          FilterSheetDirectionPill(
                            direction: _direction,
                            label: option.directionLabel(_direction),
                            onTap: () => setState(() => _direction = _direction.flipped),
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
    final subTypes = ListDisplay.subTypesFor(_display.type);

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
          if (widget.options.displayTypes.length > 1) ...[
            Text(
              S.current.UserList_Layout,
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (var i = 0; i < widget.options.displayTypes.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    child: FilterSheetLayoutTile(
                      selected: _display.type == widget.options.displayTypes[i],
                      icon: widget.options.displayTypes[i] == DisplayType.grid
                          ? Icons.grid_view_outlined
                          : Icons.view_agenda_outlined,
                      label: widget.options.displayTypes[i] == DisplayType.grid
                          ? S.current.UserList_Layout_Grid
                          : S.current.UserList_Layout_List,
                      onTap: () => setState(() {
                        _display = _display
                            .copyWith(type: widget.options.displayTypes[i])
                            .normalized();
                      }),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 20),
          ],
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
                    setState(() {
                      _display = _display
                          .copyWith(subType: DisplaySubType.comfortable)
                          .normalized();
                    });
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
                      setState(() {
                        _display = _display.copyWith(subType: t).normalized();
                      });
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
                    onTap: () => setState(() {
                      _display = _display.copyWith(subType: t).normalized();
                    }),
                  ),
            ],
          ),
          if (_display.isGrid) ...[
            const SizedBox(height: 20),
            Row(
              children: [
                Text(
                  S.current.UserList_Grid_Columns(_display.gridColumns),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            Slider(
              value: _display.gridColumns.toDouble(),
              min: ListDisplay.minColumns.toDouble(),
              max: ListDisplay.maxColumns.toDouble(),
              divisions: ListDisplay.maxColumns - ListDisplay.minColumns,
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

  Widget _buildFacetBody(BuildContext context, ListFilterFacet facet) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final folded = foldForSearch(_facetQuery);
    // Genres (grouped) get the same search bar as Studios.
    final showSearch = facet.options.length > (facet.groups == null ? 18 : 8);

    bool matches(SelectOption<String> o) =>
        folded.isEmpty || foldForSearch(o.label).contains(folded);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (facet.hint != null) ...[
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
                        facet.hint!,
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
              controller: _facetSearch,
              decoration: InputDecoration(
                hintText: S.current.Upv2_Filter_Search_Placeholder,
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _facetQuery.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _facetSearch.clear();
                          setState(() => _facetQuery = '');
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
              onChanged: (v) => setState(() => _facetQuery = v),
            ),
            const SizedBox(height: 14),
          ],
          if (facet.groups != null && facet.groups!.isNotEmpty)
            for (final (g, group) in [
              for (final group in facet.groups!)
                if (group.options.any(matches)) group,
            ].indexed) ...[
              if (g > 0) const SizedBox(height: 18),
              Text(
                group.title,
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
                  for (final o in group.options.where(matches))
                    FilterSheetPillChip(
                      label: o.label,
                      included: _filter.includedOf(facet.key).contains(o.value),
                      excluded: _filter.excludedOf(facet.key).contains(o.value),
                      showPressHighlight: false,
                      onTap: () => setState(() {
                        _filter = _filter.toggle(
                          facet.key,
                          o.value,
                          allowExclude: facet.allowExclude,
                        );
                      }),
                    ),
                ],
              ),
            ]
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in facet.options.where(matches))
                  FilterSheetPillChip(
                    label: o.label,
                    included: _filter.includedOf(facet.key).contains(o.value),
                    excluded: _filter.excludedOf(facet.key).contains(o.value),
                    showPressHighlight: false,
                    onTap: () => setState(() {
                      _filter = _filter.toggle(
                        facet.key,
                        o.value,
                        allowExclude: facet.allowExclude,
                      );
                    }),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Theme primary colour used for active filter icons and selected summary values.
Color filterSheetActiveColor(BuildContext context) =>
    Theme.of(context).colorScheme.primary;

/// Optically balanced, constant-size leading icon for filter/sort rows.
/// Keeps the exact same glyph, stroke weight, and bounding box in both states,
/// switching to pure white/black when [active].
class FilterSheetIcon extends StatelessWidget {
  final IconData icon;
  final bool active;

  const FilterSheetIcon({
    super.key,
    required this.icon,
    required this.active,
  });

  static double _opticalSize(IconData icon) {
    if (icon == Icons.grid_view_outlined ||
        icon == Icons.grid_view_rounded ||
        icon == Icons.view_agenda_outlined) {
      return 19.0;
    }
    if (icon == Icons.tv_rounded ||
        icon == Icons.movie_creation_outlined ||
        icon == Icons.schedule_rounded ||
        icon == Icons.format_list_numbered_rounded ||
        icon == Icons.record_voice_over_outlined) {
      return 19.5;
    }
    if (icon == Icons.star_outline_rounded ||
        icon == Icons.person_outline_rounded ||
        icon == Icons.swap_vert_rounded) {
      return 21.0;
    }
    if (icon == Icons.flag_outlined || icon == Icons.sort_by_alpha_rounded) {
      return 20.5;
    }
    return 20.0;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final activeColor = filterSheetActiveColor(context);
    final color = active
        ? activeColor
        : scheme.onSurfaceVariant.withValues(alpha: 0.68);
    return SizedBox(
      width: 22,
      height: 22,
      child: Center(
        child: Icon(
          icon,
          size: _opticalSize(icon),
          color: color,
        ),
      ),
    );
  }
}

class FilterSheetDirectionPill extends StatelessWidget {
  final SortDirection direction;
  final String label;
  final VoidCallback? onTap;

  const FilterSheetDirectionPill({
    super.key,
    required this.direction,
    required this.label,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            direction == SortDirection.ascending
                ? Icons.arrow_upward_rounded
                : Icons.arrow_downward_rounded,
            size: 14,
            color: scheme.primary,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.primary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
    return Material(
      color: scheme.primary.withValues(alpha: 0.16),
      shape: StadiumBorder(
        side: BorderSide(color: scheme.primary, width: 1.25),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}

class FilterSheetLayoutTile extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const FilterSheetLayoutTile({
    super.key,
    required this.selected,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bg = selected
        ? scheme.primary.withValues(alpha: 0.16)
        : scheme.surfaceContainer;
    final fg = selected ? scheme.primary : scheme.onSurface;
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: selected
            ? BorderSide(color: scheme.primary, width: 1.5)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 8),
              Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class FilterSheetPillChip extends StatelessWidget {
  final String label;
  final String? badge;
  final bool included;
  final bool excluded;
  final bool showPressHighlight;
  final VoidCallback onTap;

  const FilterSheetPillChip({
    super.key,
    required this.label,
    this.badge,
    required this.included,
    required this.excluded,
    this.showPressHighlight = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final Color bg;
    final Color fg;
    final BorderSide side;
    if (excluded) {
      bg = scheme.errorContainer;
      fg = scheme.onErrorContainer;
      side = BorderSide.none;
    } else if (included) {
      bg = scheme.primary.withValues(alpha: 0.16);
      fg = scheme.primary;
      side = BorderSide(color: scheme.primary, width: 1.4);
    } else {
      bg = scheme.surfaceContainerHigh;
      fg = scheme.onSurface;
      side = BorderSide.none;
    }

    return Semantics(
      button: true,
      selected: included || excluded,
      label: excluded
          ? '$label (${S.current.UserList_Excluded})'
          : included
              ? '$label (${S.current.UserList_Included})'
              : label,
      child: Material(
        color: bg,
        shape: StadiumBorder(side: side),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          splashFactory: showPressHighlight ? null : NoSplash.splashFactory,
          splashColor: showPressHighlight ? null : Colors.transparent,
          highlightColor: showPressHighlight ? null : Colors.transparent,
          hoverColor: showPressHighlight ? null : Colors.transparent,
          focusColor: showPressHighlight ? null : Colors.transparent,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (excluded) ...[
                  Icon(Icons.remove_rounded, size: 15, color: fg),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: fg,
                      fontWeight: included || excluded ? FontWeight.w500 : FontWeight.w400,
                      decoration: excluded ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: 6),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: included ? 0.2 : 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                      child: Text(
                        badge!,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                          height: 1.15,
                          letterSpacing: 0.4,
                          fontWeight: FontWeight.w500,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared range slider + preset chips body used in both My List filters and
/// Search filters.
class FilterRangeAccordion extends StatefulWidget {
  final ListRangeSpec spec;
  final ListRangeFilter? active;
  final ValueChanged<ListRangeFilter?> onChanged;
  final ValueChanged<bool>? onDraggingChanged;

  const FilterRangeAccordion({
    super.key,
    required this.spec,
    required this.active,
    required this.onChanged,
    this.onDraggingChanged,
  });

  @override
  State<FilterRangeAccordion> createState() => _FilterRangeAccordionState();
}

class _FilterRangeAccordionState extends State<FilterRangeAccordion> {
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final spec = widget.spec;
    final active = widget.active;
    final start = (active?.min ?? spec.min).clamp(spec.min, spec.max).toDouble();
    final end = (active?.max ?? spec.max).clamp(spec.min, spec.max).toDouble();
    final safeStart = start <= end ? start : end;
    final safeEnd = end >= safeStart ? end : safeStart;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: scheme.primary,
            inactiveTrackColor: scheme.outlineVariant.withValues(alpha: 0.55),
            thumbColor: scheme.surface,
            overlayColor: Colors.transparent,
            overlayShape: SliderComponentShape.noOverlay,
            showValueIndicator: ShowValueIndicator.never,
            trackHeight: 3.5,
            rangeTrackShape: const RoundedRectRangeSliderTrackShape(),
            rangeTickMarkShape: const RoundRangeSliderTickMarkShape(tickMarkRadius: 0),
            rangeThumbShape: _OutlinedCircleRangeThumbShape(
              radius: 12.5,
              fillColor: scheme.surface,
              borderColor: scheme.primary,
            ),
          ),
          child: RangeSlider(
            values: RangeValues(safeStart, safeEnd),
            min: spec.min,
            max: spec.max,
            divisions: spec.divisions,
            onChangeStart: (_) {
              if (!_dragging) {
                setState(() => _dragging = true);
                widget.onDraggingChanged?.call(true);
              }
            },
            onChangeEnd: (_) {
              if (_dragging) {
                setState(() => _dragging = false);
                widget.onDraggingChanged?.call(false);
              }
            },
            onChanged: (values) {
              double snap(double v) =>
                  spec.isInteger ? v.roundToDouble() : (v * 2).round() / 2.0;
              final lo = snap(values.start);
              final hi = snap(values.end);
              final isMinDefault = (lo - spec.min).abs() < 1e-6;
              final isMaxDefault = (hi - spec.max).abs() < 1e-6;
              if (isMinDefault && isMaxDefault) {
                widget.onChanged(null);
              } else {
                widget.onChanged(ListRangeFilter(
                  min: isMinDefault ? null : lo,
                  max: isMaxDefault ? null : hi,
                ));
              }
            },
          ),
        ),
        if (spec.presets.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in spec.presets)
                FilterSheetPillChip(
                  label: preset.label,
                  included: !_dragging && active != null && active.matchesPreset(preset, spec),
                  excluded: false,
                  onTap: () {
                    if (active != null && active.matchesPreset(preset, spec)) {
                      widget.onChanged(null);
                    } else {
                      widget.onChanged(preset.toFilter());
                    }
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _OutlinedCircleRangeThumbShape extends RangeSliderThumbShape {
  final double radius;
  final Color fillColor;
  final Color borderColor;

  const _OutlinedCircleRangeThumbShape({
    required this.radius,
    required this.fillColor,
    required this.borderColor,
  });

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(radius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    bool isDiscrete = false,
    bool isEnabled = false,
    bool? isOnTop,
    required SliderThemeData sliderTheme,
    TextDirection? textDirection,
    Thumb? thumb,
    bool? isPressed,
  }) {
    final canvas = context.canvas;
    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(center, radius, fillPaint);
    canvas.drawCircle(center, radius - 1.0, borderPaint);
  }
}

/// Quick-select preset chip for [FilterSingleSliderAccordion].
@immutable
class FilterSliderPreset {
  final String label;
  final double value;

  const FilterSliderPreset(this.label, this.value);
}

/// Single-thumb slider + preset chips styled identically to
/// [FilterRangeAccordion] (used by Search's minimum score filter).
class FilterSingleSliderAccordion extends StatefulWidget {
  final double min;
  final double max;
  final int divisions;
  final double? activeValue;
  final String minLabel;
  final String maxLabel;
  final List<FilterSliderPreset> presets;
  final ValueChanged<double?> onChanged;
  final ValueChanged<bool>? onDraggingChanged;

  const FilterSingleSliderAccordion({
    super.key,
    required this.min,
    required this.max,
    required this.divisions,
    required this.activeValue,
    required this.minLabel,
    required this.maxLabel,
    this.presets = const [],
    required this.onChanged,
    this.onDraggingChanged,
  });

  @override
  State<FilterSingleSliderAccordion> createState() => _FilterSingleSliderAccordionState();
}

class _FilterSingleSliderAccordionState extends State<FilterSingleSliderAccordion> {
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final current = (widget.activeValue ?? widget.min).clamp(widget.min, widget.max);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: scheme.primary,
            inactiveTrackColor: scheme.outlineVariant.withValues(alpha: 0.55),
            thumbColor: scheme.surface,
            overlayColor: Colors.transparent,
            overlayShape: SliderComponentShape.noOverlay,
            showValueIndicator: ShowValueIndicator.never,
            trackHeight: 3.5,
            trackShape: const RoundedRectSliderTrackShape(),
            tickMarkShape: const RoundSliderTickMarkShape(tickMarkRadius: 0),
            thumbShape: _OutlinedCircleThumbShape(
              radius: 12.5,
              fillColor: scheme.surface,
              borderColor: scheme.primary,
            ),
          ),
          child: Slider(
            value: current,
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            onChangeStart: (_) {
              if (!_dragging) {
                setState(() => _dragging = true);
                widget.onDraggingChanged?.call(true);
              }
            },
            onChangeEnd: (_) {
              if (_dragging) {
                setState(() => _dragging = false);
                widget.onDraggingChanged?.call(false);
              }
            },
            onChanged: (v) {
              final snapped = v.roundToDouble();
              if ((snapped - widget.min).abs() < 1e-6) {
                widget.onChanged(null);
              } else {
                widget.onChanged(snapped);
              }
            },
          ),
        ),
        if (widget.presets.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in widget.presets)
                FilterSheetPillChip(
                  label: preset.label,
                  included: !_dragging &&
                      widget.activeValue != null &&
                      (widget.activeValue! - preset.value).abs() < 1e-6,
                  excluded: false,
                  onTap: () {
                    if (widget.activeValue != null &&
                        (widget.activeValue! - preset.value).abs() < 1e-6) {
                      widget.onChanged(null);
                    } else {
                      widget.onChanged(preset.value);
                    }
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _OutlinedCircleThumbShape extends SliderComponentShape {
  final double radius;
  final Color fillColor;
  final Color borderColor;

  const _OutlinedCircleThumbShape({
    required this.radius,
    required this.fillColor,
    required this.borderColor,
  });

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(radius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(center, radius, fillPaint);
    canvas.drawCircle(center, radius - 1.0, borderPaint);
  }
}
