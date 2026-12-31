import 'package:flutter/material.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/studio_page.dart';
import 'package:mywatchlist/domain/models/constants.dart' show DisplayType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/ui/core/widgets/common/select/select_option.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart' show ListEntryStatus;
import 'package:mywatchlist/ui/features/search/views/search_catalog.dart' show SearchCatalog;

/// The Sort / Filter / Display sheet of a studio page: full My List parity
/// ([showListSortFilterSheet]) over the studio's anime. Facets match My List's
/// grouped Genres, Format (synced with the quick type chips), Year range slider
/// with decade presets, Score range slider, and My List status.
abstract final class StudioFilters {
  static const String genre = 'genre';
  static const String format = 'format';
  static const String year = 'year';
  static const String score = 'score';
  static const String myList = 'my_list';

  /// The "not on my list" value of [myList].
  static const String offList = 'none';

  static const String sortScore = 'score';
  static const String sortMembers = 'members';
  static const String sortStart = 'start';
  static const String sortTitle = 'title';

  static const ListViewSettings initial = ListViewSettings(
    sortKey: sortScore,
    display: ListDisplay(type: DisplayType.grid, gridColumns: 3),
  );

  static List<ListSortOption> get sorts => [
        ListSortOption(
          sortScore,
          S.current.Stp_Sort_Score,
          icon: Icons.star_outline_rounded,
          descendingLabel: S.current.Upv2_Filter_Highest,
          ascendingLabel: S.current.Upv2_Filter_Lowest,
        ),
        ListSortOption(
          sortMembers,
          S.current.Stp_Sort_Members,
          icon: Icons.group_outlined,
          descendingLabel: S.current.Upv2_Filter_Most,
          ascendingLabel: S.current.Upv2_Filter_Fewest,
        ),
        ListSortOption(
          sortStart,
          S.current.Stf_Sort_Start,
          icon: Icons.calendar_today_outlined,
          descendingLabel: S.current.Upv2_Filter_Newest,
          ascendingLabel: S.current.Upv2_Filter_Oldest,
        ),
        ListSortOption(
          sortTitle,
          S.current.Stp_Sort_Title,
          defaultDirection: SortDirection.ascending,
          icon: Icons.title_rounded,
          ascendingLabel: S.current.Upv2_Filter_A_To_Z,
          descendingLabel: S.current.Upv2_Filter_Z_To_A,
        ),
      ];

  static int? yearOf(StudioAnime a) => a.startDate > 0 ? a.startDate ~/ 10000 : null;

  static String formatLabel(StudioAnimeType t) => switch (t) {
        StudioAnimeType.tv => S.current.Stp_Tv,
        StudioAnimeType.ona => S.current.Stp_Ona,
        StudioAnimeType.ova => S.current.Stp_Ova,
        StudioAnimeType.movie => S.current.Stp_Movie,
        StudioAnimeType.other => S.current.Stp_Other,
      };

  static List<ListFacetGroup> _groupGenres(
    List<int> sortedGenres,
    Map<int, String> labels,
  ) {
    final catalog = SearchCatalog.genreGroups(manga: false);
    // Present in My List's canonical order: Genres, Themes, Demographics, Explicit.
    final ordered = [
      if (catalog.isNotEmpty) catalog[0],
      if (catalog.length > 2) catalog[2],
      if (catalog.length > 3) catalog[3],
      if (catalog.length > 1) catalog[1],
    ];
    final buckets = [for (var i = 0; i < ordered.length; i++) <SelectOption<String>>[]];
    final assigned = <int>{};
    for (final g in sortedGenres) {
      for (var i = 0; i < ordered.length; i++) {
        if (ordered[i].ids.contains(g)) {
          buckets[i].add(SelectOption('$g', labels[g]!));
          assigned.add(g);
          break;
        }
      }
    }
    for (final g in sortedGenres) {
      if (!assigned.contains(g) && buckets.isNotEmpty) {
        buckets[0].add(SelectOption('$g', labels[g]!));
      }
    }
    return [
      for (var i = 0; i < ordered.length; i++)
        if (buckets[i].isNotEmpty) ListFacetGroup(ordered[i].title, buckets[i]),
    ];
  }

  /// The facets of [anime] matching My List's sheet layout and controls;
  /// [statusOf] gives the user's list status of an id (null = not on the list),
  /// or is null when the list is unknown (signed out, not loaded).
  static List<ListFilterFacet> facets(
    List<StudioAnime> anime, {
    String? Function(int id)? statusOf,
    DateTime? now,
  }) {
    final genres = <int>{for (final a in anime) ...a.genres};
    final types = <StudioAnimeType>{for (final a in anime) a.type};
    final hasYear = anime.any((a) => yearOf(a) != null);
    final hasScore = anime.any((a) => a.score != null && a.score! > 0);
    final labels = {for (final g in genres) g: SearchCatalog.genreLabel(g, manga: false)};
    final sortedGenres = genres.toList()
      ..sort((a, b) => labels[a]!.toLowerCase().compareTo(labels[b]!.toLowerCase()));
    final genreGroups = _groupGenres(sortedGenres, labels);
    final statuses = <String>{
      if (statusOf != null)
        for (final a in anime) statusOf(a.id) ?? offList,
    };
    final currentYear = (now ?? DateTime.now()).year;
    final maxYear = (currentYear + 1).toDouble();

    return [
      if (sortedGenres.isNotEmpty)
        ListFilterFacet(
          key: genre,
          label: S.current.UserList_Facet_Genres,
          icon: Icons.category_outlined,
          options: [for (final g in sortedGenres) SelectOption('$g', labels[g]!)],
          groups: genreGroups,
          hint: S.current.Upv2_Filter_Genres_Hint,
          allowExclude: true,
          matchAll: true,
          picker: true,
        ),
      if (types.length > 1)
        ListFilterFacet(
          key: format,
          label: S.current.Upv2_Filter_Format,
          icon: Icons.tv_rounded,
          options: [
            for (final t in StudioAnimeType.values)
              if (types.contains(t)) SelectOption(t.name, formatLabel(t)),
          ],
          allowExclude: false,
        ),
      if (hasYear)
        ListFilterFacet(
          key: year,
          label: S.current.Upv2_Filter_Year,
          icon: Icons.calendar_today_outlined,
          range: ListRangeSpec(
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
          ),
        ),
      if (hasScore)
        ListFilterFacet(
          key: score,
          label: S.current.Upv2_Filter_Score,
          icon: Icons.star_outline_rounded,
          range: const ListRangeSpec(
            min: 0,
            max: 10,
            divisions: 20,
            isInteger: false,
            presets: [
              ListRangePreset('6+', min: 6),
              ListRangePreset('7+', min: 7),
              ListRangePreset('8+', min: 8),
              ListRangePreset('9+', min: 9),
            ],
          ),
        ),
      if (statuses.length > 1)
        ListFilterFacet(
          key: myList,
          label: S.current.Stf_My_List,
          icon: Icons.bookmark_outline_rounded,
          options: [
            for (final st in ListEntryStatus.values)
              if (statuses.contains(st.malValue(isAnime: true)))
                SelectOption(st.malValue(isAnime: true), st.label(isAnime: true)),
            if (statuses.contains(offList)) SelectOption(offList, S.current.Stf_Off_List),
          ],
          allowExclude: true,
        ),
    ];
  }

  static Set<String> _valuesOf(StudioAnime a, String facet, String? Function(int id)? statusOf) =>
      switch (facet) {
        genre => {for (final g in a.genres) '$g'},
        format => {a.type.name},
        year => {if (yearOf(a) != null) '${yearOf(a)}'},
        myList => {if (statusOf != null) statusOf(a.id) ?? offList},
        _ => const {},
      };

  static num? _rangeValueOf(StudioAnime a, String facet) => switch (facet) {
        year => yearOf(a),
        score => a.score,
        _ => null,
      };

  /// Syncs a single quick-chip selection ([type] == null clears format filter)
  /// into [filter]'s [format] facet.
  static ListFilter withFormatChip(ListFilter filter, StudioAnimeType? type) {
    final cleared = filter.clearFacet(format);
    if (type == null) return cleared;
    return cleared.toggle(format, type.name);
  }

  /// The single active [StudioAnimeType] when [filter] selects exactly one
  /// format, or null when All / multiple formats are selected.
  static StudioAnimeType? selectedFormatChip(ListFilter filter) {
    final selected = filter.includedOf(format);
    if (selected.length != 1) return null;
    final key = selected.first;
    return StudioAnimeType.values.where((t) => t.name == key).firstOrNull;
  }

  /// [anime] kept by [settings]' filter and optional [query], in its sort.
  static List<StudioAnime> apply(
    List<StudioAnime> anime,
    ListViewSettings settings, {
    String? Function(int id)? statusOf,
    String query = '',
  }) {
    final filter = settings.filter;
    final trimmedQuery = query.trim().toLowerCase();
    bool keeps(StudioAnime a) {
      if (trimmedQuery.isNotEmpty && !a.title.toLowerCase().contains(trimmedQuery)) {
        return false;
      }
      for (final entry in filter.included.entries) {
        if (entry.value.isEmpty) continue;
        final values = _valuesOf(a, entry.key, statusOf);
        final ok = entry.key == genre ? values.containsAll(entry.value) : entry.value.any(values.contains);
        if (!ok) return false;
      }
      for (final entry in filter.excluded.entries) {
        if (entry.value.isEmpty) continue;
        if (entry.value.any(_valuesOf(a, entry.key, statusOf).contains)) return false;
      }
      for (final entry in filter.ranges.entries) {
        if (entry.value.isEmpty) continue;
        if (!entry.value.matches(_rangeValueOf(a, entry.key))) return false;
      }
      return true;
    }

    final list = [for (final a in anime) if (keeps(a)) a];
    int compare(StudioAnime a, StudioAnime b) => switch (settings.sortKey) {
          sortMembers => a.members.compareTo(b.members),
          sortStart => a.startDate.compareTo(b.startDate),
          sortTitle => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          _ => (a.score ?? 0).compareTo(b.score ?? 0),
        };
    list.sort(settings.direction == SortDirection.ascending ? compare : (a, b) => compare(b, a));
    return list;
  }
}
