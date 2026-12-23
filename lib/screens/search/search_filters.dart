import 'package:flutter/foundation.dart';
import 'package:mywatchlist/enums.dart';
import 'package:mywatchlist/screens/search/search_catalog.dart';
import 'package:mywatchlist/widgets/MAL/search/filtermodal.dart';

/// The categories the search screen can look into, as the strings the rest of the app
/// already passes (`GeneralSearchScreen(category: 'manga')`).
abstract final class SearchCategory {
  static const all = 'all';
  static const anime = 'anime';
  static const manga = 'manga';
  static const character = 'character';
  static const person = 'person';
  static const user = 'user';
  static const forum = 'forum';
  static const featured = 'featured';
  static const news = 'news';
  static const club = 'club';
  static const interestStack = 'interest_stack';

  /// In the order of the category picker (DailyAL's order).
  static const values = [
    all,
    anime,
    manga,
    forum,
    character,
    person,
    user,
    featured,
    news,
    club,
    interestStack,
  ];

  /// Anime and manga: the categories with the rich filters and the display options.
  static bool isMedia(String category) => category == anime || category == manga;

  /// News and featured articles list the latest ones with no text and no tag (MyAnimeList's
  /// `/news` and `/featured`); text and tag only narrow them.
  static bool isBrowsable(String category) => category == news || category == featured;
}

/// Keys of [SearchFilters], the names the old `FilterOption.apiFieldName` used.
abstract final class FilterKey {
  static const type = 'type';
  static const status = 'status';
  static const rating = 'rating';
  static const orderBy = 'order_by';
  static const sort = 'sort';
  static const score = 'score';
  static const letter = 'letter';
  static const startDate = 'start_date';
  static const endDate = 'end_date';
  static const season = 'season';
  static const year = 'year';
  static const producer = 'producer';
  static const magazine = 'magazines';
  static const genresIn = 'genres_in';
  static const genresOut = 'genres_out';
  static const typesOut = 'types_out';
  static const statusesOut = 'statuses_out';
  static const ratingsOut = 'ratings_out';
  static const lettersOut = 'letters_out';
  static const producersOut = 'producers_out';
  static const magazinesOut = 'magazines_out';
  static const boardId = 'board_id';
  static const subboardId = 'subboard_id';
  static const topicUser = 'topic_user_name';
  static const user = 'user_name';
  static const location = 'loc';
  static const ageLow = 'agelow';
  static const ageHigh = 'agehigh';
  static const gender = 'g';
  static const tag = 'tags';
  static const stackType = 'stack_type';

  /// Display name of a producer or magazine whose id is not in the tables (a studio opened
  /// from another screen); never sent to an API.
  static const producerLabel = 'producer_label';
  static const magazineLabel = 'magazines_label';
}

enum GenreState { off, included, excluded }

/// The filters of one search, immutable. Values are API values (genre ids, producer ids, `tv`,
/// `r17`, `2024-04-07`…), never display text, so they do not depend on the app language.
@immutable
class SearchFilters {
  final Map<String, Object> _values;

  const SearchFilters._(this._values);

  static const empty = SearchFilters._({});

  bool get isEmpty => _values.isEmpty;
  bool get isNotEmpty => _values.isNotEmpty;

  bool has(String key) => _values.containsKey(key);

  String? text(String key) => _values[key] is String ? _values[key] as String : null;
  int? integer(String key) => _values[key] is int ? _values[key] as int : null;

  List<String> textList(String key) {
    final raw = _values[key];
    if (raw is String && raw.isNotEmpty) return [raw];
    if (raw is List) return [for (final v in raw) if (v is String && v.isNotEmpty) v];
    return const [];
  }

  List<int> intList(String key) {
    final raw = _values[key];
    if (raw is int) return [raw];
    if (raw is List) return [for (final v in raw) if (v is int) v];
    return const [];
  }

  /// Toggles [value] in a multi-select string filter.
  /// Keeps a single selection stored as a `String` for API/preset compatibility.
  SearchFilters toggleText(String key, String value) {
    final next = List<String>.of(textList(key));
    if (next.contains(value)) {
      next.remove(value);
    } else {
      next.add(value);
    }
    if (next.isEmpty) return remove(key);
    if (next.length == 1) return set(key, next.first);
    return set(key, List<String>.unmodifiable(next));
  }

  /// Toggles [value] in a multi-select integer filter.
  /// Keeps a single selection stored as an `int` for API/preset compatibility.
  SearchFilters toggleInt(String key, int value) {
    final next = List<int>.of(intList(key));
    if (next.contains(value)) {
      next.remove(value);
    } else {
      next.add(value);
    }
    if (next.isEmpty) return remove(key);
    if (next.length == 1) return set(key, next.first);
    return set(key, List<int>.unmodifiable(next));
  }

  /// Cycles [value] off → included → excluded → off across [includeKey] and
  /// [excludeKey] (mirroring My List's negative-tag filter cycling).
  SearchFilters cycleText(String includeKey, String excludeKey, String value) {
    final inc = List<String>.of(textList(includeKey));
    final exc = List<String>.of(textList(excludeKey));
    final wasInc = inc.remove(value);
    final wasExc = exc.remove(value);
    if (!wasInc && !wasExc) {
      inc.add(value);
    } else if (wasInc) {
      exc.add(value);
    }
    var next = inc.isEmpty
        ? remove(includeKey)
        : (inc.length == 1
            ? set(includeKey, inc.first)
            : set(includeKey, List<String>.unmodifiable(inc)));
    next = exc.isEmpty
        ? next.remove(excludeKey)
        : next.set(excludeKey, List<String>.unmodifiable(exc));
    return next;
  }

  /// Cycles integer [value] off → included → excluded → off across [includeKey]
  /// and [excludeKey] (e.g. Studio / Magazine include & exclude).
  SearchFilters cycleInt(String includeKey, String excludeKey, int value) {
    final inc = List<int>.of(intList(includeKey));
    final exc = List<int>.of(intList(excludeKey));
    final wasInc = inc.remove(value);
    final wasExc = exc.remove(value);
    if (!wasInc && !wasExc) {
      inc.add(value);
    } else if (wasInc) {
      exc.add(value);
    }
    var next = inc.isEmpty
        ? remove(includeKey)
        : (inc.length == 1
            ? set(includeKey, inc.first)
            : set(includeKey, List<int>.unmodifiable(inc)));
    next = exc.isEmpty
        ? next.remove(excludeKey)
        : next.set(excludeKey, List<int>.unmodifiable(exc));
    return next;
  }

  List<String> get types => textList(FilterKey.type);
  List<String> get typesOut => textList(FilterKey.typesOut);
  SearchFilters toggleType(String value) => toggleText(FilterKey.type, value);
  SearchFilters cycleType(String value) => cycleText(FilterKey.type, FilterKey.typesOut, value);

  List<String> get statuses => textList(FilterKey.status);
  List<String> get statusesOut => textList(FilterKey.statusesOut);
  SearchFilters toggleStatus(String value) => toggleText(FilterKey.status, value);
  SearchFilters cycleStatus(String value) =>
      cycleText(FilterKey.status, FilterKey.statusesOut, value);

  List<String> get ratings => textList(FilterKey.rating);
  List<String> get ratingsOut => textList(FilterKey.ratingsOut);
  SearchFilters toggleRating(String value) => toggleText(FilterKey.rating, value);
  SearchFilters cycleRating(String value) =>
      cycleText(FilterKey.rating, FilterKey.ratingsOut, value);

  List<String> get letters => textList(FilterKey.letter);
  List<String> get lettersOut => textList(FilterKey.lettersOut);
  SearchFilters toggleLetter(String value) => toggleText(FilterKey.letter, value);
  SearchFilters cycleLetter(String value) =>
      cycleText(FilterKey.letter, FilterKey.lettersOut, value);

  List<int> get producers => intList(FilterKey.producer);
  List<int> get producersOut => intList(FilterKey.producersOut);
  SearchFilters toggleProducer(int value) => toggleInt(FilterKey.producer, value);
  SearchFilters cycleProducer(int value) =>
      cycleInt(FilterKey.producer, FilterKey.producersOut, value);

  List<int> get magazines => intList(FilterKey.magazine);
  List<int> get magazinesOut => intList(FilterKey.magazinesOut);
  SearchFilters toggleMagazine(int value) => toggleInt(FilterKey.magazine, value);
  SearchFilters cycleMagazine(int value) =>
      cycleInt(FilterKey.magazine, FilterKey.magazinesOut, value);

  List<int> get genresIn => (_values[FilterKey.genresIn] as List<int>?) ?? const [];
  List<int> get genresOut => (_values[FilterKey.genresOut] as List<int>?) ?? const [];

  /// Total number of individual filter parameters currently active.
  /// Display-only label keys (`producerLabel`, `magazineLabel`) are excluded;
  /// list filters (`genresIn`, `genresOut`, multi-select `type`) count each item.
  int get activeCount {
    var count = 0;
    for (final entry in _values.entries) {
      final key = entry.key;
      if (key == FilterKey.producerLabel || key == FilterKey.magazineLabel) continue;
      final value = entry.value;
      if (value is List) {
        count += value.length;
      } else {
        count++;
      }
    }
    return count;
  }

  /// A copy with [key] set to [value]; a null or empty value removes the filter. Removing
  /// `order_by` removes `sort`, which means nothing alone, and a board excludes a sub board.
  SearchFilters set(String key, Object? value) {
    final next = Map<String, Object>.of(_values);
    final empty = value == null ||
        (value is List && value.isEmpty) ||
        (value is String && value.isEmpty);
    if (empty) {
      next.remove(key);
      if (key == FilterKey.orderBy) next.remove(FilterKey.sort);
      if (key == FilterKey.season) next.remove(FilterKey.year);
      if (key == FilterKey.year) next.remove(FilterKey.season);
      if (key == FilterKey.producer) next.remove(FilterKey.producerLabel);
      if (key == FilterKey.magazine) next.remove(FilterKey.magazineLabel);
    } else {
      next[key] = value;
      if (key == FilterKey.boardId) next.remove(FilterKey.subboardId);
      if (key == FilterKey.subboardId) next.remove(FilterKey.boardId);
    }
    return SearchFilters._(next);
  }

  SearchFilters remove(String key) => set(key, null);

  /// Date bounds `(startDate, endDate)` for a `(season, year)` filter when present.
  ({String start, String end})? get seasonDateBounds {
    final s = text(FilterKey.season)?.toLowerCase();
    final y = integer(FilterKey.year);
    if (s == null || y == null) return null;
    return switch (s) {
      'winter' => (start: '$y-01-01', end: '$y-03-31'),
      'spring' => (start: '$y-04-01', end: '$y-06-30'),
      'summer' => (start: '$y-07-01', end: '$y-09-30'),
      'fall' => (start: '$y-10-01', end: '$y-12-31'),
      _ => null,
    };
  }

  static const Set<String> _singleValueApiKeys = {
    FilterKey.type,
    FilterKey.status,
    FilterKey.rating,
    FilterKey.letter,
    FilterKey.producer,
    FilterKey.magazine,
  };

  static const Set<String> _clientOnlyExcludeKeys = {
    FilterKey.typesOut,
    FilterKey.statusesOut,
    FilterKey.ratingsOut,
    FilterKey.lettersOut,
    FilterKey.producersOut,
    FilterKey.magazinesOut,
  };

  /// The API values by key, display labels left out (what MyAnimeList's search page route
  /// takes, see `MalSearchQuery`).
  Map<String, Object?> toApiMap() {
    final out = <String, Object?>{
      for (final entry in _values.entries)
        if (entry.key != FilterKey.producerLabel &&
            entry.key != FilterKey.magazineLabel &&
            entry.key != FilterKey.season &&
            entry.key != FilterKey.year &&
            !_clientOnlyExcludeKeys.contains(entry.key) &&
            !(_singleValueApiKeys.contains(entry.key) && entry.value is List))
          entry.key: entry.value,
    };
    final bounds = seasonDateBounds;
    if (bounds != null) {
      out.putIfAbsent(FilterKey.startDate, () => bounds.start);
      out.putIfAbsent(FilterKey.endDate, () => bounds.end);
    }
    return out;
  }

  /// Native filter preset for a MAL anime ranking.
  static SearchFilters forAnimeRanking(RankingType type) => switch (type) {
        RankingType.ALL => empty.set(FilterKey.orderBy, 'rank').set(FilterKey.sort, 'asc'),
        RankingType.BYPOPULARITY =>
          empty.set(FilterKey.orderBy, 'popularity').set(FilterKey.sort, 'asc'),
        RankingType.FAVOURITE =>
          empty.set(FilterKey.orderBy, 'favorites').set(FilterKey.sort, 'desc'),
        RankingType.AIRING => empty
            .set(FilterKey.status, 'airing')
            .set(FilterKey.orderBy, 'score')
            .set(FilterKey.sort, 'desc'),
        RankingType.UPCOMING => empty
            .set(FilterKey.status, 'upcoming')
            .set(FilterKey.orderBy, 'members')
            .set(FilterKey.sort, 'desc'),
        RankingType.TV => empty
            .set(FilterKey.type, 'tv')
            .set(FilterKey.orderBy, 'score')
            .set(FilterKey.sort, 'desc'),
        RankingType.MOVIE => empty
            .set(FilterKey.type, 'movie')
            .set(FilterKey.orderBy, 'score')
            .set(FilterKey.sort, 'desc'),
        RankingType.OVA => empty
            .set(FilterKey.type, 'ova')
            .set(FilterKey.orderBy, 'score')
            .set(FilterKey.sort, 'desc'),
        RankingType.ONA => empty
            .set(FilterKey.type, 'ona')
            .set(FilterKey.orderBy, 'score')
            .set(FilterKey.sort, 'desc'),
        RankingType.SPECIAL => empty
            .set(FilterKey.type, 'special')
            .set(FilterKey.orderBy, 'score')
            .set(FilterKey.sort, 'desc'),
      };

  /// Native filter preset for a MAL manga ranking.
  static SearchFilters forMangaRanking(MangaRanking type) => switch (type) {
        MangaRanking.all => empty.set(FilterKey.orderBy, 'rank').set(FilterKey.sort, 'asc'),
        MangaRanking.bypopularity =>
          empty.set(FilterKey.orderBy, 'popularity').set(FilterKey.sort, 'asc'),
        MangaRanking.favorite =>
          empty.set(FilterKey.orderBy, 'favorites').set(FilterKey.sort, 'desc'),
        MangaRanking.manga => empty
            .set(FilterKey.type, 'manga')
            .set(FilterKey.orderBy, 'score')
            .set(FilterKey.sort, 'desc'),
        MangaRanking.novels => empty
            .set(FilterKey.type, 'novel')
            .set(FilterKey.orderBy, 'score')
            .set(FilterKey.sort, 'desc'),
        MangaRanking.lightnovels => empty
            .set(FilterKey.type, 'lightnovel')
            .set(FilterKey.orderBy, 'score')
            .set(FilterKey.sort, 'desc'),
        MangaRanking.oneshots => empty
            .set(FilterKey.type, 'oneshot')
            .set(FilterKey.orderBy, 'score')
            .set(FilterKey.sort, 'desc'),
        MangaRanking.doujin => empty
            .set(FilterKey.type, 'doujin')
            .set(FilterKey.orderBy, 'score')
            .set(FilterKey.sort, 'desc'),
        MangaRanking.manhwa => empty
            .set(FilterKey.type, 'manhwa')
            .set(FilterKey.orderBy, 'score')
            .set(FilterKey.sort, 'desc'),
        MangaRanking.manhua => empty
            .set(FilterKey.type, 'manhua')
            .set(FilterKey.orderBy, 'score')
            .set(FilterKey.sort, 'desc'),
      };

  /// Native filter preset for an anime season.
  static SearchFilters forSeason(SeasonType season, int year) =>
      empty.set(FilterKey.season, seasonMap[season]!).set(FilterKey.year, year);

  /// Returns the exact [RankingType] when these filters are an unmodified anime ranking preset.
  RankingType? matchAnimeRanking() {
    for (final type in RankingType.values) {
      if (this == forAnimeRanking(type)) return type;
    }
    return null;
  }

  /// Returns the exact [MangaRanking] when these filters are an unmodified manga ranking preset.
  MangaRanking? matchMangaRanking() {
    for (final type in MangaRanking.values) {
      if (this == forMangaRanking(type)) return type;
    }
    return null;
  }

  /// Returns `(season, year)` when these filters are an unmodified season preset.
  ({SeasonType season, int year})? matchSeason() {
    if (_values.length != 2) return null;
    final s = seasonMapInverse[text(FilterKey.season)?.toLowerCase()];
    final y = integer(FilterKey.year);
    if (s == null || y == null) return null;
    return (season: s, year: y);
  }

  GenreState genreState(int id) {
    if (genresIn.contains(id)) return GenreState.included;
    if (genresOut.contains(id)) return GenreState.excluded;
    return GenreState.off;
  }

  /// Cycles one genre off → included → excluded → off.
  SearchFilters cycleGenre(int id) {
    final state = genreState(id);
    final inc = List<int>.of(genresIn)..remove(id);
    final exc = List<int>.of(genresOut)..remove(id);
    if (state == GenreState.off) {
      inc.add(id);
    } else if (state == GenreState.included) {
      exc.add(id);
    }
    return set(FilterKey.genresIn, inc).set(FilterKey.genresOut, exc);
  }

  /// Keeps only the filters that make sense for [category].
  SearchFilters forCategory(String category) {
    final allowed = allowedKeys(category);
    return SearchFilters._({
      for (final entry in _values.entries)
        if (allowed.contains(entry.key)) entry.key: entry.value,
    });
  }

  static Set<String> allowedKeys(String category) {
    switch (category) {
      case SearchCategory.anime:
        return {
          FilterKey.type,
          FilterKey.typesOut,
          FilterKey.status,
          FilterKey.statusesOut,
          FilterKey.rating,
          FilterKey.ratingsOut,
          FilterKey.orderBy,
          FilterKey.sort,
          FilterKey.score,
          FilterKey.letter,
          FilterKey.lettersOut,
          FilterKey.startDate,
          FilterKey.endDate,
          FilterKey.season,
          FilterKey.year,
          FilterKey.producer,
          FilterKey.producersOut,
          FilterKey.producerLabel,
          FilterKey.genresIn,
          FilterKey.genresOut,
        };
      case SearchCategory.manga:
        return {
          FilterKey.type,
          FilterKey.typesOut,
          FilterKey.status,
          FilterKey.statusesOut,
          FilterKey.orderBy,
          FilterKey.sort,
          FilterKey.score,
          FilterKey.letter,
          FilterKey.lettersOut,
          FilterKey.startDate,
          FilterKey.endDate,
          FilterKey.magazine,
          FilterKey.magazinesOut,
          FilterKey.magazineLabel,
          FilterKey.genresIn,
          FilterKey.genresOut,
        };
      case SearchCategory.forum:
        return {FilterKey.boardId, FilterKey.subboardId, FilterKey.topicUser, FilterKey.user};
      case SearchCategory.user:
        return {FilterKey.location, FilterKey.ageLow, FilterKey.ageHigh, FilterKey.gender};
      case SearchCategory.featured:
      case SearchCategory.news:
        return {FilterKey.tag};
      case SearchCategory.interestStack:
        return {FilterKey.stackType};
      default:
        return const {};
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SearchFilters || _values.length != other._values.length) return false;
    for (final entry in _values.entries) {
      if (!other._values.containsKey(entry.key)) return false;
      final a = entry.value;
      final b = other._values[entry.key];
      if (a is List && b is List) {
        if (!listEquals(a, b)) return false;
      } else if (a != b) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(_values.entries.map((e) =>
      Object.hash(e.key, e.value is List ? Object.hashAll(e.value as List) : e.value)));

  /// Reads the `FilterOption` map the other screens pass to `GeneralSearchScreen(filterOutputs:)`:
  /// genres by name, a producer or a magazine by name or id, a news / featured tag.
  /// Genre names go through [SearchCatalog.genreId], so `Slice_of_Life`, `Slice of Life` and
  /// the id `36` all land on the same MyAnimeList genre.
  static SearchFilters fromOutputs(
    Map<String, FilterOption>? outputs, {
    required String category,
  }) {
    if (outputs == null || outputs.isEmpty) return empty;
    final manga = category == SearchCategory.manga;
    var filters = empty;
    for (final entry in outputs.entries) {
      final option = entry.value;
      final key = option.apiFieldName ?? entry.key;
      switch (key) {
        case 'genres':
          filters = filters
              .set(FilterKey.genresIn,
                  SearchCatalog.genreIds(option.includedOptions ?? const [], manga: manga))
              .set(FilterKey.genresOut,
                  SearchCatalog.genreIds(option.excludedOptions ?? const [], manga: manga));
        case FilterKey.producer:
          final id = _idOf(option, SearchCatalog.producerId);
          if (id != null) {
            filters = filters
                .set(FilterKey.producer, id)
                .set(FilterKey.producerLabel, _labelOf(option, SearchCatalog.producerName(id)));
          }
        case FilterKey.magazine:
          final id = _idOf(option, SearchCatalog.magazineId);
          if (id != null) {
            filters = filters
                .set(FilterKey.magazine, id)
                .set(FilterKey.magazineLabel, _labelOf(option, SearchCatalog.magazineName(id)));
          }
        case FilterKey.tag:
          final tag = _tagOf(option);
          if (tag != null) filters = filters.set(FilterKey.tag, tag);
        default:
          final value = option.value;
          if (value != null && value.isNotEmpty && allowedKeys(category).contains(key)) {
            final api = _apiValueOf(option);
            filters = filters.set(key, api is int || api is String ? api : value);
          }
      }
    }
    return filters.forCategory(category);
  }

  static int? _idOf(FilterOption option, int? Function(String name) byName) {
    final value = option.value;
    if (value == null || value.isEmpty) return null;
    final api = _apiValueOf(option);
    if (api is int) return api;
    return int.tryParse(value) ?? byName(value);
  }

  /// The name to show for an id: the table's, else the option's own text when it is not a number.
  static String? _labelOf(FilterOption option, String? known) {
    if (known != null) return null;
    final value = option.value;
    return value == null || int.tryParse(value.trim()) != null ? null : value;
  }

  /// The API value matching `option.value` in `option.values` / `option.apiValues`, if both exist.
  static Object? _apiValueOf(FilterOption option) {
    final values = option.values;
    final api = option.apiValues;
    final value = option.value;
    if (values == null || api == null || value == null) return null;
    final index = values.indexOf(value);
    return index >= 0 && index < api.length ? api[index] as Object? : null;
  }

  /// A news / featured tag key: an API key as is, a display label through `apiValues`; `All`
  /// means no tag.
  static String? _tagOf(FilterOption option) {
    final api = _apiValueOf(option);
    final value = api is String ? api : option.value;
    if (value == null || value.isEmpty || value == 'All') return null;
    return value;
  }
}
