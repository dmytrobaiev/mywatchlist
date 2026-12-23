part of 'general_search_screen.dart';

/// A horizontal row of removable chips, one per active filter (each genre has its own).
class _ActiveFilters extends StatelessWidget {
  final SearchFilters filters;
  final String category;
  final void Function(List<String> keys) onRemove;
  final void Function(int genreId) onRemoveGenre;

  const _ActiveFilters({
    required this.filters,
    required this.category,
    required this.onRemove,
    required this.onRemoveGenre,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final manga = category == SearchCategory.manga;
    final chips = <Widget>[];

    for (final id in filters.genresIn) {
      chips.add(_chip(SearchCatalog.genreLabel(id, manga: manga), () => onRemoveGenre(id),
          background: scheme.primaryContainer, foreground: scheme.onPrimaryContainer));
    }
    for (final id in filters.genresOut) {
      chips.add(_chip('− ${SearchCatalog.genreLabel(id, manga: manga)}', () => onRemoveGenre(id),
          background: scheme.errorContainer, foreground: scheme.onErrorContainer));
    }
    for (final entry in _describeExcluded()) {
      chips.add(_chip(entry.$2, () => onRemove(entry.$1),
          background: scheme.errorContainer, foreground: scheme.onErrorContainer));
    }
    for (final entry in _describe()) {
      chips.add(_chip(entry.$2, () => onRemove(entry.$1)));
    }
    if (chips.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, index) => Center(child: chips[index]),
      ),
    );
  }

  Widget _chip(String label, VoidCallback onDeleted, {Color? background, Color? foreground}) {
    return InputChip(
      label: Text(label, style: TextStyle(color: foreground, fontSize: 12)),
      backgroundColor: background,
      deleteIconColor: foreground,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onDeleted: onDeleted,
    );
  }

  /// (keys to remove, text) for excluded non-genre negative filters.
  List<(List<String>, String)> _describeExcluded() {
    final manga = category == SearchCategory.manga;
    String? option<T>(List<SelectOption<T>> options, T? value) => labelOf(options, value);
    final f = filters;
    final out = <(List<String>, String)>[];
    void add(String key, List<String> labels) {
      if (labels.isNotEmpty) out.add(([key], '− ${labels.join(', ')}'));
    }

    final typeOptions = manga ? SearchOptions.mangaTypes() : SearchOptions.animeTypes();
    add(FilterKey.typesOut, [for (final v in f.typesOut) option(typeOptions, v) ?? v]);
    final statusOptions = manga ? SearchOptions.mangaStatuses() : SearchOptions.animeStatuses();
    add(FilterKey.statusesOut, [for (final v in f.statusesOut) option(statusOptions, v) ?? v]);
    add(FilterKey.ratingsOut, [for (final v in f.ratingsOut) option(SearchOptions.ratings(), v) ?? v]);
    add(FilterKey.lettersOut, f.lettersOut);
    add(FilterKey.producersOut, [
      for (final id in f.producersOut) SearchCatalog.producerName(id) ?? '#$id',
    ]);
    add(FilterKey.magazinesOut, [
      for (final id in f.magazinesOut) SearchCatalog.magazineName(id) ?? '#$id',
    ]);
    return out;
  }

  /// (keys to remove, text) for every non-genre filter.
  List<(List<String>, String)> _describe() {
    final manga = category == SearchCategory.manga;
    String? option<T>(List<SelectOption<T>> options, T? value) => labelOf(options, value);
    final f = filters;
    final out = <(List<String>, String)>[];
    void add(String key, String? text, {List<String>? keys}) {
      if (text != null && text.isNotEmpty) out.add((keys ?? [key], text));
    }

    final typeOptions = manga ? SearchOptions.mangaTypes() : SearchOptions.animeTypes();
    final selectedTypes = f.types;
    if (selectedTypes.isNotEmpty) {
      final typeLabels = [
        for (final t in selectedTypes) option(typeOptions, t) ?? t,
      ];
      add(FilterKey.type, typeLabels.join(', '));
    }
    final statusOptions = manga ? SearchOptions.mangaStatuses() : SearchOptions.animeStatuses();
    final selectedStatuses = f.statuses;
    if (selectedStatuses.isNotEmpty) {
      add(
        FilterKey.status,
        [for (final v in selectedStatuses) option(statusOptions, v) ?? v].join(', '),
      );
    }
    final selectedRatings = f.ratings;
    if (selectedRatings.isNotEmpty) {
      final ratingOptions = SearchOptions.ratings();
      add(
        FilterKey.rating,
        [for (final v in selectedRatings) option(ratingOptions, v) ?? v].join(', '),
      );
    }
    final order = option(manga ? SearchOptions.mangaOrders() : SearchOptions.animeOrders(), f.text(FilterKey.orderBy));
    final sort = option(SearchOptions.sorts(), f.text(FilterKey.sort));
    add(FilterKey.orderBy, order == null ? null : (sort == null ? order : '$order · $sort'),
        keys: [FilterKey.orderBy, FilterKey.sort]);
    if (f.integer(FilterKey.score) != null) add(FilterKey.score, '${f.integer(FilterKey.score)}+');
    final selectedLetters = f.letters;
    if (selectedLetters.isNotEmpty) {
      add(FilterKey.letter, selectedLetters.join(', '));
    }
    final seasonName = f.text(FilterKey.season);
    final seasonYear = f.integer(FilterKey.year);
    if (seasonName != null && seasonYear != null) {
      final cap = seasonName.isEmpty
          ? ''
          : '${seasonName[0].toUpperCase()}${seasonName.substring(1)}';
      add(FilterKey.season, '$cap $seasonYear', keys: [FilterKey.season, FilterKey.year]);
    }
    add(FilterKey.startDate, f.text(FilterKey.startDate) == null ? null : '≥ ${f.text(FilterKey.startDate)}');
    add(FilterKey.endDate, f.text(FilterKey.endDate) == null ? null : '≤ ${f.text(FilterKey.endDate)}');
    final producers = f.producers;
    if (producers.isNotEmpty) {
      final fallbackLabel = f.text(FilterKey.producerLabel);
      add(
        FilterKey.producer,
        [
          for (final id in producers)
            SearchCatalog.producerName(id) ??
                (producers.length == 1 ? fallbackLabel : null) ??
                '#$id',
        ].join(', '),
      );
    }
    final magazines = f.magazines;
    if (magazines.isNotEmpty) {
      final fallbackLabel = f.text(FilterKey.magazineLabel);
      add(
        FilterKey.magazine,
        [
          for (final id in magazines)
            SearchCatalog.magazineName(id) ??
                (magazines.length == 1 ? fallbackLabel : null) ??
                '#$id',
        ].join(', '),
      );
    }
    final board = f.integer(FilterKey.boardId);
    if (board != null) add(FilterKey.boardId, option(SearchOptions.boards(), board));
    final subBoard = f.integer(FilterKey.subboardId);
    if (subBoard != null) add(FilterKey.subboardId, option(SearchOptions.subBoards(), subBoard));
    add(FilterKey.topicUser, f.text(FilterKey.topicUser));
    add(FilterKey.user, f.text(FilterKey.user));
    add(FilterKey.location, f.text(FilterKey.location));
    if (f.integer(FilterKey.ageLow) != null) add(FilterKey.ageLow, '≥ ${f.integer(FilterKey.ageLow)}');
    if (f.integer(FilterKey.ageHigh) != null) add(FilterKey.ageHigh, '≤ ${f.integer(FilterKey.ageHigh)}');
    if (f.integer(FilterKey.gender) != null) add(FilterKey.gender, option(SearchOptions.genders(), f.integer(FilterKey.gender)));
    final tag = f.text(FilterKey.tag);
    if (tag != null) add(FilterKey.tag, SearchOptions.tagLabel(tag) ?? tag);
    add(FilterKey.stackType, option(SearchOptions.stackTypes(), f.text(FilterKey.stackType)));
    return out;
  }
}
