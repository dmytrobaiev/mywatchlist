import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_explore_feed.dart';
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_categories.dart'
    show KitsuCategoryGroup, kKitsuAnimeSubtypes, kKitsuMangaSubtypes, kKitsuSeasons, kitsuSeasonLabel;
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_ui.dart' show KitsuSectionNote;
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_labels.dart';
import 'package:mywatchlist/widgets/common/list_sort_filter.dart'
    show FilterSheetDragControls, FilterSheetIcon, FilterSheetPillChip, filterSheetActiveColor, showDraggableFilterModalSheet;

/// Kitsu's filter sheet, on MyAnimeList's search sheet (the shared draggable sheet: top bar with
/// close and reset, islands of rows that unfold their pills, sticky Apply pill): the order, the
/// format, the status, the season and the years, Kitsu's categories, the streaming services,
/// the age rating, the length ranges and the score. Answers the edited query, null when
/// dismissed. [tree] names the categories (read once a week).
Future<KitsuMediaQuery?> showKitsuFilterSheet(
  BuildContext context, {
  required KitsuMediaQuery query,
  required Future<KitsuCategoryTree> Function() tree,
}) {
  return showDraggableFilterModalSheet<KitsuMediaQuery>(
    context: context,
    builder: (sheetContext, scrollController, dragControls) => KitsuFilterSheet(
      query: query,
      tree: tree,
      scrollController: scrollController,
      dragControls: dragControls,
      onApply: (q) => Navigator.of(sheetContext).pop(q),
      onClose: () => Navigator.of(sheetContext).pop(),
    ),
  );
}

class KitsuFilterSheet extends StatefulWidget {
  final KitsuMediaQuery query;
  final Future<KitsuCategoryTree> Function() tree;
  final ValueChanged<KitsuMediaQuery>? onApply;
  final VoidCallback? onClose;
  final ScrollController? scrollController;
  final FilterSheetDragControls? dragControls;

  const KitsuFilterSheet({
    super.key,
    required this.query,
    required this.tree,
    this.onApply,
    this.onClose,
    this.scrollController,
    this.dragControls,
  });

  @override
  State<KitsuFilterSheet> createState() => _KitsuFilterSheetState();
}

class _KitsuFilterSheetState extends State<KitsuFilterSheet> {
  late KitsuMediaQuery _q = widget.query;
  String? _expanded;
  KitsuCategoryTree? _tree;

  bool get _anime => _q.isAnime;

  @override
  void initState() {
    super.initState();
    // The names of the picked categories; the tree is kept a week, so this is usually no request.
    if (_q.filterList('categories').isNotEmpty) _loadTree();
  }

  Future<KitsuCategoryTree?> _loadTree() async {
    try {
      final tree = await widget.tree();
      if (mounted && !identical(tree, _tree)) setState(() => _tree = tree);
      return tree;
    } catch (_) {
      return null;
    }
  }

  void _set(KitsuMediaQuery q) => setState(() => _q = q);

  List<String> _toggle(List<String> list, String v) => list.contains(v) ? ([...list]..remove(v)) : [...list, v];

  void _apply() => widget.onApply != null ? widget.onApply!(_q) : Navigator.of(context).pop(_q);
  void _close() => widget.onClose != null ? widget.onClose!() : Navigator.of(context).pop();

  /// The query without its filters, in the same order (a text search back to its relevance).
  KitsuMediaQuery _cleared() => KitsuMediaQuery(isAnime: _q.isAnime, sort: _q.sort, text: _q.text);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final drag = widget.dragControls;
    final count = _q.filterCount;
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
                key: const ValueKey('kse-filter-apply'),
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.primary,
                  foregroundColor: scheme.onPrimary,
                  shape: const StadiumBorder(),
                  textStyle: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500),
                ),
                onPressed: _apply,
                child: Text(count > 0 ? s.Srch_Apply_Count(count) : s.Srch_Apply),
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
                  onTap: _close,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(Icons.close_rounded, size: 20, color: scheme.onSurface, semanticLabel: S.current.Srch_Close),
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
                key: const ValueKey('kse-filter-reset'),
                onPressed: _q.hasFilters ? () => _set(_cleared()) : null,
                child: Text(S.current.Srch_Reset),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _list(Iterable<String> values) => values.isEmpty ? S.current.Als_Any : values.join(', ');

  String _rangeSummary(String name, {bool group = true, String suffix = ''}) {
    final r = _q.range(name);
    return r.isOpen ? S.current.Als_Any : KitsuLabels.range(r, group: group, suffix: suffix);
  }

  Widget _body(BuildContext context) {
    final s = S.of(context);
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

    // --- Order
    final sortKey = KitsuSorts.keyOf(_q.sort);
    final descending = KitsuSorts.isDescending(_q.sort);
    final hasText = _q.text != null;
    final sortKeys = [
      ...KitsuSorts.keys(hasText: hasText || sortKey == KitsuSortKey.relevance),
    ];
    String sortLabel(KitsuSortKey k) => KitsuSorts.label(k, isAnime: _anime);
    final order = _row(
      key: 'sort',
      icon: Icons.swap_vert_rounded,
      label: s.Upv2_Filter_Sort_By,
      summary: sortKey == KitsuSortKey.relevance
          ? sortLabel(sortKey)
          : '${sortLabel(sortKey)} · ${descending ? s.Srch_Sort_Desc : s.Srch_Sort_Asc}',
      active: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _pills<KitsuSortKey>(
            values: sortKeys,
            label: sortLabel,
            included: (k) => k == sortKey,
            onTap: (k) => _set(_q.copyWith(sort: KitsuSorts.of(k, descending: descending, isAnime: _anime))),
          ),
          if (sortKey != KitsuSortKey.relevance) ...[
            const SizedBox(height: 12),
            _pills<bool>(
              values: const [true, false],
              label: (d) => d ? s.Srch_Sort_Desc : s.Srch_Sort_Asc,
              included: (d) => d == descending,
              onTap: (d) => _set(_q.copyWith(sort: KitsuSorts.of(sortKey, descending: d, isAnime: _anime))),
            ),
          ],
        ],
      ),
    );

    // --- Title filters
    final subtypes = _q.filterList('subtype');
    final statuses = _q.filterList('status');
    final categories = _q.filterList('categories');
    final season = _q.filter('season');
    final seasonYear = int.tryParse(_q.filter('seasonYear') ?? '');
    final main = <Widget>[
      _row(
        key: 'subtype',
        icon: Icons.movie_creation_outlined,
        label: s.Als_Sec_Format,
        summary: _list(subtypes.map(KitsuLabels.subtype)),
        active: subtypes.isNotEmpty,
        child: _pills<String>(
          values: _anime ? kKitsuAnimeSubtypes : kKitsuMangaSubtypes,
          label: KitsuLabels.subtype,
          included: subtypes.contains,
          onTap: (v) => _set(_q.withList('subtype', _toggle(subtypes, v))),
        ),
      ),
      _row(
        key: 'status',
        icon: Icons.schedule_rounded,
        label: s.Als_Sec_Status,
        summary: _list(statuses.map((v) => KitsuLabels.status(v, isAnime: _anime))),
        active: statuses.isNotEmpty,
        child: _pills<String>(
          values: KitsuFilterValues.statuses,
          label: (v) => KitsuLabels.status(v, isAnime: _anime),
          included: statuses.contains,
          onTap: (v) => _set(_q.withList('status', _toggle(statuses, v))),
        ),
      ),
      if (_anime)
        _row(
          key: 'season',
          icon: Icons.wb_sunny_outlined,
          label: s.Als_Sec_Season,
          summary: season == null ? s.Als_Any : '${kitsuSeasonLabel(season)}${seasonYear == null ? '' : ' $seasonYear'}',
          active: season != null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _pills<String>(
                values: kKitsuSeasons,
                label: kitsuSeasonLabel,
                included: (v) => season == v,
                onTap: (v) => _set(season == v
                    ? _q.withFilter('season', null).withFilter('seasonYear', null)
                    : _q.withFilter('season', v).withFilter('seasonYear', '${seasonYear ?? DateTime.now().year}')),
              ),
              if (season != null) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (var y = KitsuFilterValues.lastYear; y >= KitsuFilterValues.firstYear; y--)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: FilterSheetPillChip(
                            label: '$y',
                            included: seasonYear == y,
                            excluded: false,
                            onTap: () => _set(_q.withFilter('seasonYear', '$y')),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      _row(
        key: 'year',
        icon: Icons.calendar_today_outlined,
        label: s.Als_Sec_Year,
        summary: _rangeSummary('year', group: false),
        active: !_q.range('year').isOpen,
        child: _RangeSlider(
          min: KitsuFilterValues.firstYear,
          max: KitsuFilterValues.lastYear,
          value: _q.range('year'),
          group: false,
          openMax: false,
          onChanged: (r) => _set(_q.withRange('year', r)),
        ),
      ),
      _row(
        key: 'categories',
        icon: Icons.category_outlined,
        label: s.Kitsu_Categories,
        summary: _list(categories.map((c) => _tree?.titleOf(c) ?? c)),
        active: categories.isNotEmpty,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in categories)
              InputChip(
                label: Text(_tree?.titleOf(c) ?? c),
                onDeleted: () => _set(_q.withList('categories', [...categories]..remove(c))),
              ),
            ActionChip(
              key: const ValueKey('kse-filter-categories-choose'),
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: Text(s.Als_Choose),
              onPressed: _pickCategories,
            ),
          ],
        ),
      ),
    ];

    // --- Where to watch, age, length, rating
    final streamers = _q.filterList('streamers');
    final ages = _q.filterList('ageRating');
    final more = <Widget>[
      if (_anime)
        _row(
          key: 'streamers',
          icon: Icons.live_tv_outlined,
          label: s.Als_Sec_Streaming,
          summary: _list(streamers),
          active: streamers.isNotEmpty,
          child: _pills<String>(
            values: KitsuFilterValues.streamers,
            label: (v) => v,
            included: streamers.contains,
            onTap: (v) => _set(_q.withList('streamers', _toggle(streamers, v))),
          ),
        ),
      _row(
        key: 'ageRating',
        icon: Icons.family_restroom_rounded,
        label: s.Kmp_Age_Rating,
        summary: _list(ages),
        active: ages.isNotEmpty,
        child: _pills<String>(
          values: KitsuFilterValues.ageRatings,
          label: (v) => v,
          included: ages.contains,
          onTap: (v) => _set(_q.withList('ageRating', _toggle(ages, v))),
        ),
      ),
      if (_anime) ...[
        _rangeRow('episodeCount', Icons.format_list_numbered_rounded, s.Als_Sec_Episodes, KitsuFilterValues.maxEpisodes),
        _rangeRow('episodeLength', Icons.timer_outlined, s.Als_Sec_Duration, KitsuFilterValues.maxLength),
      ] else
        _rangeRow('chapterCount', Icons.format_list_numbered_rounded, s.Als_Sec_Chapters, KitsuFilterValues.maxChapters),
      _row(
        key: 'averageRating',
        icon: Icons.favorite_outline_rounded,
        label: s.Als_Sec_Score,
        summary: _rangeSummary('averageRating', suffix: '%'),
        active: !_q.range('averageRating').isOpen,
        child: _RangeSlider(
          min: 0,
          max: 100,
          divisions: 20,
          openMax: false,
          suffix: '%',
          value: _q.range('averageRating'),
          onChanged: (r) => _set(_q.withRange('averageRating', r)),
        ),
      ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          island([order]),
          const SizedBox(height: 12),
          island(main),
          const SizedBox(height: 12),
          island(more),
        ],
      ),
    );
  }

  Future<void> _pickCategories() async {
    final picked = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _CategoriesSheet(tree: widget.tree, selected: _q.filterList('categories')),
    );
    if (picked == null || !mounted) return;
    _set(_q.withList('categories', picked));
    _loadTree();
  }

  Widget _rangeRow(String name, IconData icon, String label, int max) => _row(
        key: name,
        icon: icon,
        label: label,
        summary: _rangeSummary(name),
        active: !_q.range(name).isOpen,
        child: _RangeSlider(min: 0, max: max, value: _q.range(name), onChanged: (r) => _set(_q.withRange(name, r))),
      );

  Widget _pills<T>({
    required List<T> values,
    required String Function(T value) label,
    required bool Function(T value) included,
    required ValueChanged<T> onTap,
  }) =>
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final v in values)
            FilterSheetPillChip(label: label(v), included: included(v), excluded: false, onTap: () => onTap(v)),
        ],
      );

  /// A row of the sheet: icon, label and value; a tap unfolds [child].
  Widget _row({
    required String key,
    required IconData icon,
    required String label,
    required String summary,
    required bool active,
    required Widget child,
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
          key: ValueKey('kse-filter-row-$key'),
          onTap: () => setState(() => _expanded = expanded ? null : key),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
            child: Row(
              children: [
                FilterSheetIcon(icon: icon, active: active),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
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
              ? Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 16), child: child)
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

/// A range slider over [min]..[max]; the whole range is "any". With [openMax] the top of the
/// slider means "and more" (no upper bound).
class _RangeSlider extends StatelessWidget {
  final int min;
  final int max;
  final int? divisions;
  final bool openMax;
  final bool group;
  final String suffix;
  final KitsuRange value;
  final ValueChanged<KitsuRange> onChanged;

  const _RangeSlider({
    required this.min,
    required this.max,
    required this.value,
    required this.onChanged,
    this.divisions,
    this.openMax = true,
    this.group = true,
    this.suffix = '',
  });

  @override
  Widget build(BuildContext context) {
    final lo = (value.min ?? min).clamp(min, max).toDouble();
    final hi = (value.max ?? max).clamp(min, max).toDouble();
    String fmt(double v) {
      final n = v.round();
      final text = group ? NumberFormat.decimalPattern(Intl.getCurrentLocale()).format(n) : '$n';
      return n == max && openMax ? '$text+' : '$text$suffix';
    }

    return RangeSlider(
      values: RangeValues(lo, hi > lo ? hi : lo),
      min: min.toDouble(),
      max: max.toDouble(),
      divisions: divisions ?? (max - min),
      labels: RangeLabels(fmt(lo), fmt(hi)),
      onChanged: (v) {
        final a = v.start.round();
        final b = v.end.round();
        onChanged(KitsuRange(min: a <= min ? null : a, max: b >= max ? null : b));
      },
    );
  }
}

/// Kitsu's categories by group (MyAnimeList's genre pills): a tap picks or unpicks one.
/// Answers the picked slugs.
class _CategoriesSheet extends StatefulWidget {
  final Future<KitsuCategoryTree> Function() tree;
  final List<String> selected;

  const _CategoriesSheet({required this.tree, required this.selected});

  @override
  State<_CategoriesSheet> createState() => _CategoriesSheetState();
}

class _CategoriesSheetState extends State<_CategoriesSheet> {
  late final Set<String> _picked = {...widget.selected};
  late Future<KitsuCategoryTree> _tree = widget.tree();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 1,
      builder: (context, controller) => Column(
        children: [
          Expanded(
            child: FutureBuilder<KitsuCategoryTree>(
              future: _tree,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return KitsuSectionNote(failed: true, onRetry: () => setState(() => _tree = widget.tree()));
                }
                final tree = snapshot.data;
                if (tree == null) return const Center(child: CircularProgressIndicator());
                final children = <Widget>[];
                for (final g in KitsuCategoryGroup.values) {
                  final top = tree.childrenOf(g.slug);
                  if (top.isEmpty) continue;
                  final all = [
                    for (final c in top) ...[c, ...tree.childrenOf(c.slug)],
                  ];
                  children.add(Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Text(g.label, style: theme.textTheme.titleSmall),
                  ));
                  children.add(Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final c in all)
                          FilterSheetPillChip(
                            key: ValueKey('kse-category-pill-${c.slug}'),
                            label: c.title,
                            included: _picked.contains(c.slug),
                            excluded: false,
                            onTap: () => setState(() => _picked.contains(c.slug) ? _picked.remove(c.slug) : _picked.add(c.slug)),
                          ),
                      ],
                    ),
                  ));
                }
                return ListView(controller: controller, children: children);
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('kse-categories-apply'),
                  onPressed: () => Navigator.of(context).pop(_picked.toList()),
                  child: Text(S.of(context).Als_Apply),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
