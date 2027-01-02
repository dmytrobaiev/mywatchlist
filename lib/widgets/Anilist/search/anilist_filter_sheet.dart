import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_catalog.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_tag_explorer.dart';
import 'package:mywatchlist/widgets/common/list_sort_filter.dart'
    show FilterSheetDragControls, FilterSheetIcon, FilterSheetPillChip, filterSheetActiveColor, showDraggableFilterModalSheet;

/// AniList's filter sheet, on MyAnimeList's search sheet (the shared draggable sheet: top
/// bar with close and reset, islands of rows that unfold their pills, sticky Apply pill):
/// the order, format, status, season and years, genres and tags to include or exclude,
/// minimum tag rank, tag categories, streaming (or reading) services, country, source, length
/// ranges, score, popularity, my list, licensing and adult content. Answers the edited query,
/// null when dismissed.
Future<AnilistMediaQuery?> showAnilistFilterSheet(
  BuildContext context, {
  required AnilistMediaQuery query,
  required AnilistCatalogData catalog,
  required bool signedIn,
  required bool adultAllowed,
}) {
  return showDraggableFilterModalSheet<AnilistMediaQuery>(
    context: context,
    builder: (sheetContext, scrollController, dragControls) => AnilistFilterSheet(
      query: query,
      catalog: catalog,
      signedIn: signedIn,
      adultAllowed: adultAllowed,
      scrollController: scrollController,
      dragControls: dragControls,
      onApply: (q) => Navigator.of(sheetContext).pop(q),
      onClose: () => Navigator.of(sheetContext).pop(),
    ),
  );
}

class AnilistFilterSheet extends StatefulWidget {
  final AnilistMediaQuery query;
  final AnilistCatalogData catalog;
  final bool signedIn;
  final bool adultAllowed;
  final ValueChanged<AnilistMediaQuery>? onApply;
  final VoidCallback? onClose;
  final ScrollController? scrollController;
  final FilterSheetDragControls? dragControls;

  const AnilistFilterSheet({
    super.key,
    required this.query,
    required this.catalog,
    required this.signedIn,
    required this.adultAllowed,
    this.onApply,
    this.onClose,
    this.scrollController,
    this.dragControls,
  });

  @override
  State<AnilistFilterSheet> createState() => _AnilistFilterSheetState();
}

class _AnilistFilterSheetState extends State<AnilistFilterSheet> {
  late AnilistMediaQuery _q = widget.query;
  String? _expanded;

  bool get _manga => _q.category == 'manga';

  void _set(AnilistMediaQuery q) => setState(() => _q = q);

  List<T> _toggle<T>(List<T> list, T v) => list.contains(v) ? ([...list]..remove(v)) : [...list, v];

  void _apply() => widget.onApply != null ? widget.onApply!(_q) : Navigator.of(context).pop(_q);
  void _close() => widget.onClose != null ? widget.onClose!() : Navigator.of(context).pop();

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
                key: const ValueKey('alx-filter-apply'),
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
                key: const ValueKey('alx-filter-reset'),
                onPressed: _q.hasFilters ? () => _set(_q.cleared()) : null,
                child: Text(S.current.Srch_Reset),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _list(Iterable<String> values) => values.isEmpty ? S.current.Als_Any : values.join(', ');

  String _rangeSummary(AnilistRange r, {bool group = true, String suffix = ''}) =>
      r.isOpen ? S.current.Als_Any : '${AnilistLabels.range(r, group: group)}$suffix';

  Widget _body(BuildContext context) {
    final s = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    final catalog = widget.catalog;
    final adult = widget.adultAllowed;
    final sources = catalog.sourcesFor(_q.category);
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
    final sortKey = AnilistSorts.keyOf(_q.sort);
    final descending = _q.sort == AnilistSorts.searchMatch || AnilistSorts.isDescending(_q.sort);
    final sortKeys = [
      if (_q.hasSearch || sortKey == AnilistSorts.searchMatch) AnilistSorts.searchMatch,
      ...AnilistSorts.keysFor(_q.category),
    ];
    final order = _row(
      key: 'sort',
      icon: Icons.swap_vert_rounded,
      label: s.Upv2_Filter_Sort_By,
      summary: sortKey == AnilistSorts.searchMatch
          ? AnilistLabels.sortKey(sortKey)
          : '${AnilistLabels.sortKey(sortKey)} · ${descending ? s.Srch_Sort_Desc : s.Srch_Sort_Asc}',
      active: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _pills<String>(
            values: sortKeys,
            label: AnilistLabels.sortKey,
            included: (k) => k == sortKey,
            onTap: (k) => _set(_q.copyWith(sort: AnilistSorts.of(k, descending: descending))),
          ),
          if (sortKey != AnilistSorts.searchMatch) ...[
            const SizedBox(height: 12),
            _pills<bool>(
              values: const [true, false],
              label: (d) => d ? s.Srch_Sort_Desc : s.Srch_Sort_Asc,
              included: (d) => d == descending,
              onTap: (d) => _set(_q.copyWith(sort: AnilistSorts.of(sortKey, descending: d))),
            ),
          ],
        ],
      ),
    );

    // --- Title filters
    final genres = catalog.genresFor(adult: adult);
    final tagCount = _q.allTags.length + _q.tagsExcluded.length;
    final main = <Widget>[
      _row(
        key: 'format',
        icon: Icons.movie_creation_outlined,
        label: s.Als_Sec_Format,
        summary: _list(_q.formats.map(AnilistLabels.format)),
        active: _q.formats.isNotEmpty,
        child: _pills<String>(
          values: AnilistFilterValues.formatsFor(_q.category),
          label: AnilistLabels.format,
          included: _q.formats.contains,
          onTap: (v) => _set(_q.copyWith(formats: _toggle(_q.formats, v))),
        ),
      ),
      _row(
        key: 'status',
        icon: Icons.schedule_rounded,
        label: s.Als_Sec_Status,
        summary: _list(_q.allStatuses.map(AnilistLabels.status)),
        active: _q.allStatuses.isNotEmpty,
        child: _pills<String>(
          values: AnilistFilterValues.statuses,
          label: AnilistLabels.status,
          included: _q.allStatuses.contains,
          onTap: (v) => _set(_q.copyWith(status: null, statuses: _toggle(_q.allStatuses, v))),
        ),
      ),
      if (!_manga)
        _row(
          key: 'season',
          icon: Icons.wb_sunny_outlined,
          label: s.Als_Sec_Season,
          summary: _q.season == null
              ? s.Als_Any
              : '${AnilistLabels.season(_q.season!)}${_q.seasonYear == null ? '' : ' ${_q.seasonYear}'}',
          active: _q.season != null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _pills<String>(
                values: AnilistFilterValues.seasons,
                label: AnilistLabels.season,
                included: (v) => _q.season == v,
                onTap: (v) => _set(_q.copyWith(
                  season: _q.season == v ? null : v,
                  seasonYear: _q.season == v ? null : (_q.seasonYear ?? DateTime.now().year),
                )),
              ),
              if (_q.season != null) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (var y = AnilistFilterValues.lastYear; y >= AnilistFilterValues.firstYear; y--)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: FilterSheetPillChip(
                            label: '$y',
                            included: _q.seasonYear == y,
                            excluded: false,
                            onTap: () => _set(_q.copyWith(seasonYear: y)),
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
        key: 'years',
        icon: Icons.calendar_today_outlined,
        label: s.Als_Sec_Year,
        summary: _rangeSummary(_q.years, group: false),
        active: !_q.years.isOpen,
        child: _RangeSlider(
          min: AnilistFilterValues.firstYear,
          max: AnilistFilterValues.lastYear,
          value: _q.years,
          group: false,
          onChanged: (r) => _set(_q.copyWith(years: r)),
        ),
      ),
      _row(
        key: 'genres',
        icon: Icons.category_outlined,
        label: s.Als_Sec_Genres,
        summary: _list([..._q.allGenres, for (final g in _q.genresExcluded) s.Als_Not(g)]),
        active: _q.allGenres.isNotEmpty || _q.genresExcluded.isNotEmpty,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.Srch_Genres_Hint,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final g in genres)
                  FilterSheetPillChip(
                    key: ValueKey('alx-genre-pill-$g'),
                    label: g,
                    included: _q.allGenres.contains(g),
                    excluded: _q.genresExcluded.contains(g),
                    onTap: () => _cycleGenre(g),
                  ),
              ],
            ),
          ],
        ),
      ),
      if (catalog.tags.isNotEmpty) ...[
        _row(
          key: 'tags',
          icon: Icons.sell_outlined,
          label: s.Als_Sec_Tags,
          summary: tagCount == 0 ? s.Als_Any : s.Als_Tag_Count(tagCount),
          active: tagCount > 0,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in _q.allTags)
                FilterSheetPillChip(label: t, included: true, excluded: false, onTap: () => _cycleTag(t)),
              for (final t in _q.tagsExcluded)
                FilterSheetPillChip(label: t, included: false, excluded: true, onTap: () => _cycleTag(t)),
              ActionChip(
                avatar: const Icon(Icons.add_rounded, size: 18),
                label: Text(s.Als_Choose),
                onPressed: _pickTags,
              ),
            ],
          ),
        ),
        _row(
          key: 'tagRank',
          icon: Icons.percent_rounded,
          label: s.Als_Sec_Tag_Rank,
          summary: _q.minimumTagRank == null ? s.Als_Any : '${_q.minimumTagRank}%',
          active: _q.minimumTagRank != null,
          child: Slider(
            value: (_q.minimumTagRank ?? 0).toDouble(),
            max: 100,
            divisions: 20,
            label: '${_q.minimumTagRank ?? 0}%',
            onChanged: (v) => _set(_q.copyWith(minimumTagRank: v.round() == 0 ? null : v.round())),
          ),
        ),
        _row(
          key: 'tagCategories',
          icon: Icons.folder_outlined,
          label: s.Als_Sec_Tag_Categories,
          summary: _list(_q.tagCategories),
          active: _q.tagCategories.isNotEmpty,
          child: _pills<String>(
            values: catalog.categoriesFor(adult: adult),
            label: (c) => c,
            included: _q.tagCategories.contains,
            onTap: (v) => _set(_q.copyWith(tagCategories: _toggle(_q.tagCategories, v))),
          ),
        ),
      ],
    ];

    // --- Where it comes from, how long, how it is rated
    final more = <Widget>[
      if (sources.isNotEmpty)
        _row(
          key: 'sources',
          icon: Icons.live_tv_outlined,
          label: _manga ? s.Als_Sec_Reading : s.Als_Sec_Streaming,
          summary: _list([for (final id in _q.licensedByIds) catalog.sourceWithId(id)?.label ?? '#$id']),
          active: _q.licensedByIds.isNotEmpty,
          child: _SourcesPicker(
            sources: sources,
            selected: _q.licensedByIds,
            onChanged: (ids) => _set(_q.copyWith(licensedByIds: ids)),
          ),
        ),
      _row(
        key: 'country',
        icon: Icons.flag_outlined,
        label: s.Als_Sec_Country,
        summary: _list(_q.allCountries.map(AnilistLabels.country)),
        active: _q.allCountries.isNotEmpty,
        child: _pills<String>(
          values: AnilistFilterValues.countries,
          label: AnilistLabels.country,
          included: _q.allCountries.contains,
          onTap: (v) => _set(_q.copyWith(country: null, countries: _toggle(_q.allCountries, v))),
        ),
      ),
      _row(
        key: 'source',
        icon: Icons.source_outlined,
        label: s.Als_Sec_Source,
        summary: _list(_q.sources.map(AnilistLabels.source)),
        active: _q.sources.isNotEmpty,
        child: _pills<String>(
          values: AnilistFilterValues.sources,
          label: AnilistLabels.source,
          included: _q.sources.contains,
          onTap: (v) => _set(_q.copyWith(sources: _toggle(_q.sources, v))),
        ),
      ),
      if (!_manga) ...[
        _rangeRow('episodes', Icons.format_list_numbered_rounded, s.Als_Sec_Episodes, _q.episodes,
            AnilistFilterValues.maxEpisodes, (r) => _q.copyWith(episodes: r)),
        _rangeRow('duration', Icons.timer_outlined, s.Als_Sec_Duration, _q.duration, AnilistFilterValues.maxDuration,
            (r) => _q.copyWith(duration: r)),
      ] else ...[
        _rangeRow('chapters', Icons.format_list_numbered_rounded, s.Als_Sec_Chapters, _q.chapters,
            AnilistFilterValues.maxChapters, (r) => _q.copyWith(chapters: r)),
        _rangeRow('volumes', Icons.auto_stories_outlined, s.Als_Sec_Volumes, _q.volumes, AnilistFilterValues.maxVolumes,
            (r) => _q.copyWith(volumes: r)),
      ],
      _row(
        key: 'score',
        icon: Icons.star_outline_rounded,
        label: s.Als_Sec_Score,
        summary: _rangeSummary(_q.score, suffix: '%'),
        active: !_q.score.isOpen,
        child: _RangeSlider(
          min: 0,
          max: 100,
          divisions: 20,
          openMax: false,
          suffix: '%',
          value: _q.score,
          onChanged: (r) => _set(_q.copyWith(score: r)),
        ),
      ),
      _singleRow<int?>(
        key: 'popularity',
        icon: Icons.groups_outlined,
        label: s.Als_Sec_Popularity,
        values: const [null, 1000, 10000, 50000, 100000],
        labelOf: (v) => v == null
            ? s.Als_Any
            : s.Als_Popularity_Min(NumberFormat.compact(locale: Intl.getCurrentLocale()).format(v)),
        value: _q.popularityMin,
        onChanged: (v) => _q.copyWith(popularityMin: v),
      ),
      if (widget.signedIn)
        _singleRow<bool?>(
          key: 'onList',
          icon: Icons.playlist_add_check_rounded,
          label: s.Als_Sec_My_List,
          values: const [null, true, false],
          labelOf: (v) => v == null ? s.Als_Any : (v ? s.Als_On_List : s.Als_Off_List),
          value: _q.onList,
          onChanged: (v) => _q.copyWith(onList: v),
        ),
      _singleRow<bool?>(
        key: 'licensing',
        icon: Icons.verified_outlined,
        label: s.Als_Sec_Licensing,
        values: const [null, true, false],
        labelOf: (v) => v == null ? s.Als_Any : (v ? s.Als_Licensed : s.Als_Doujin),
        value: _q.isLicensed,
        onChanged: (v) => _q.copyWith(isLicensed: v),
      ),
      if (adult)
        _singleRow<bool?>(
          key: 'adult',
          icon: Icons.explicit_outlined,
          label: s.Als_Sec_Adult,
          values: const [null, false, true],
          labelOf: (v) => v == null ? s.Als_Any : (v ? s.Als_Adult_Only : s.Als_Adult_Hide),
          value: _q.adult,
          onChanged: (v) => _q.copyWith(adult: v),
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

  /// A genre cycles none → included → excluded → none.
  void _cycleGenre(String g) {
    final included = _q.allGenres.contains(g);
    final excluded = _q.genresExcluded.contains(g);
    _set(_q.copyWith(
      genre: null,
      genres: included ? ([..._q.allGenres]..remove(g)) : excluded ? _q.allGenres : [..._q.allGenres, g],
      genresExcluded: included
          ? [..._q.genresExcluded, g]
          : excluded
              ? ([..._q.genresExcluded]..remove(g))
              : _q.genresExcluded,
    ));
  }

  /// A picked tag cycles included → excluded → removed.
  void _cycleTag(String t) {
    if (_q.allTags.contains(t)) {
      _set(_q.copyWith(tag: null, tags: [..._q.allTags]..remove(t), tagsExcluded: [..._q.tagsExcluded, t]));
    } else {
      _set(_q.copyWith(tagsExcluded: [..._q.tagsExcluded]..remove(t)));
    }
  }

  Future<void> _pickTags() async {
    final picked = await pickAnilistTags(
      context,
      catalog: widget.catalog,
      adultAllowed: widget.adultAllowed,
      included: _q.allTags,
      excluded: _q.tagsExcluded,
    );
    if (picked != null && mounted) {
      _set(_q.copyWith(tag: null, tags: picked.included, tagsExcluded: picked.excluded));
    }
  }

  Widget _rangeRow(String key, IconData icon, String label, AnilistRange value, int max,
          AnilistMediaQuery Function(AnilistRange r) apply) =>
      _row(
        key: key,
        icon: icon,
        label: label,
        summary: _rangeSummary(value),
        active: !value.isOpen,
        child: _RangeSlider(min: 0, max: max, value: value, onChanged: (r) => _set(apply(r))),
      );

  Widget _singleRow<T>({
    required String key,
    required IconData icon,
    required String label,
    required List<T> values,
    required String Function(T value) labelOf,
    required T value,
    required AnilistMediaQuery Function(T value) onChanged,
  }) =>
      _row(
        key: key,
        icon: icon,
        label: label,
        summary: labelOf(value),
        active: value != null,
        child: _pills<T>(
          values: values,
          label: labelOf,
          included: (v) => v == value,
          onTap: (v) => _set(onChanged(v)),
        ),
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
          key: ValueKey('alx-filter-row-$key'),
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
  final AnilistRange value;
  final ValueChanged<AnilistRange> onChanged;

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
        onChanged(AnilistRange(min: a <= min ? null : a, max: b >= max ? null : b));
      },
    );
  }
}

/// The selected services as chips, plus a button opening the searchable list of all of them.
class _SourcesPicker extends StatelessWidget {
  final List<AnilistLinkSource> sources;
  final List<int> selected;
  final ValueChanged<List<int>> onChanged;

  const _SourcesPicker({required this.sources, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final byId = {for (final s in sources) s.id: s};
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final id in selected)
          InputChip(
            label: Text(byId[id]?.label ?? '#$id'),
            onDeleted: () => onChanged([...selected]..remove(id)),
          ),
        ActionChip(
          avatar: const Icon(Icons.add_rounded, size: 18),
          label: Text(S.of(context).Als_Choose),
          onPressed: () async {
            final picked = await showModalBottomSheet<List<int>>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              showDragHandle: true,
              builder: (_) => _SourcesSheet(sources: sources, selected: selected),
            );
            if (picked != null) onChanged(picked);
          },
        ),
      ],
    );
  }
}

class _SourcesSheet extends StatefulWidget {
  final List<AnilistLinkSource> sources;
  final List<int> selected;
  const _SourcesSheet({required this.sources, required this.selected});

  @override
  State<_SourcesSheet> createState() => _SourcesSheetState();
}

class _SourcesSheetState extends State<_SourcesSheet> {
  late final Set<int> _picked = {...widget.selected};
  final TextEditingController _search = TextEditingController();
  String _text = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final shown = [
      for (final src in widget.sources)
        if (_text.isEmpty || src.label.toLowerCase().contains(_text)) src,
    ];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 1,
      builder: (context, controller) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded)),
              onChanged: (v) => setState(() => _text = v.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: controller,
              itemCount: shown.length,
              itemExtent: 52,
              itemBuilder: (context, i) {
                final src = shown[i];
                return CheckboxListTile(
                  value: _picked.contains(src.id),
                  title: Text(src.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onChanged: (on) => setState(() => on == true ? _picked.add(src.id) : _picked.remove(src.id)),
                );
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
                  onPressed: () => Navigator.of(context).pop([
                    for (final src in widget.sources)
                      if (_picked.contains(src.id)) src.id,
                  ]),
                  child: Text(s.Als_Apply),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
