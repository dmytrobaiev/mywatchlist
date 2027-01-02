import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_explore_feed.dart' show KitsuCategoryTree;
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind;
import 'package:mywatchlist/services/api/Kitsu/kitsu_search_service.dart';
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_categories.dart' show kitsuSeasonLabel;
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';

/// The orders of the Kitsu search (Kitsu's `sort` values).
enum KitsuSortKey { relevance, popularity, score, favourites, startDate, added, length }

abstract final class KitsuSorts {
  /// The orders of a search: "best match" only with a text.
  static List<KitsuSortKey> keys({required bool hasText}) => [
        if (hasText) KitsuSortKey.relevance,
        KitsuSortKey.popularity,
        KitsuSortKey.score,
        KitsuSortKey.favourites,
        KitsuSortKey.startDate,
        KitsuSortKey.added,
        KitsuSortKey.length,
      ];

  /// Kitsu's `sort` of [key], best first when [descending] (the most followed, the best rated,
  /// the newest). Relevance is Kitsu's order of a text search: no `sort`.
  static String? of(KitsuSortKey key, {required bool descending, required bool isAnime}) {
    String d(String field) => descending ? '-$field' : field;
    return switch (key) {
      KitsuSortKey.relevance => null,
      KitsuSortKey.popularity => d('userCount'),
      // A rank: the best is the lowest, and the unrated titles have none (last going up).
      KitsuSortKey.score => descending ? 'ratingRank' : '-ratingRank',
      KitsuSortKey.favourites => d('favoritesCount'),
      KitsuSortKey.startDate => d('startDate'),
      KitsuSortKey.added => d('createdAt'),
      KitsuSortKey.length => d(isAnime ? 'episodeCount' : 'chapterCount'),
    };
  }

  static KitsuSortKey keyOf(String? sort) {
    final field = (sort ?? '').replaceFirst('-', '');
    return switch (field) {
      '' => KitsuSortKey.relevance,
      'userCount' || 'popularityRank' => KitsuSortKey.popularity,
      'ratingRank' || 'averageRating' => KitsuSortKey.score,
      'favoritesCount' => KitsuSortKey.favourites,
      'startDate' => KitsuSortKey.startDate,
      'createdAt' => KitsuSortKey.added,
      'episodeCount' || 'chapterCount' => KitsuSortKey.length,
      _ => KitsuSortKey.popularity,
    };
  }

  static bool isDescending(String? sort) {
    if (sort == null) return true;
    final field = sort.replaceFirst('-', '');
    final minus = sort.startsWith('-');
    // Ranks go up from the best.
    return field == 'ratingRank' || field == 'popularityRank' ? !minus : minus;
  }

  static String label(KitsuSortKey key, {required bool isAnime}) {
    final s = S.current;
    return switch (key) {
      KitsuSortKey.relevance => s.Als_Sort_SEARCH_MATCH,
      KitsuSortKey.popularity => s.Als_Sort_POPULARITY,
      KitsuSortKey.score => s.Als_Sort_SCORE,
      KitsuSortKey.favourites => s.Als_Sort_FAVOURITES,
      KitsuSortKey.startDate => s.Als_Sort_START_DATE,
      KitsuSortKey.added => s.Kse_Sort_Added,
      KitsuSortKey.length => isAnime ? s.Als_Sort_EPISODES : s.Als_Sort_CHAPTERS,
    };
  }
}

/// The values of the Kitsu filter sheet.
abstract final class KitsuFilterValues {
  static const List<String> statuses = ['current', 'finished', 'upcoming', 'unreleased', 'tba'];

  /// Kitsu's age ratings (R18 titles are hidden by Kitsu unless the account allows them).
  static const List<String> ageRatings = ['G', 'PG', 'R'];

  /// The streaming services Kitsu has links for (`/streamers`).
  static const List<String> streamers = ['Crunchyroll', 'Funimation', 'Hulu', 'Netflix', 'CONtv'];

  static const int firstYear = 1940;
  static int get lastYear => DateTime.now().year + 2;
  static const int maxEpisodes = 150;
  static const int maxLength = 120;
  static const int maxChapters = 500;
}

/// Translated names of the search's values.
abstract final class KitsuLabels {
  static String kind(KitsuSearchKind kind) {
    final s = S.current;
    return switch (kind) {
      KitsuSearchKind.anime => s.Als_Kind_Anime,
      KitsuSearchKind.manga => s.Als_Kind_Manga,
      KitsuSearchKind.characters => s.Als_Kind_Characters,
      KitsuSearchKind.people => s.Kse_Kind_People,
      KitsuSearchKind.users => s.Als_Kind_Users,
    };
  }

  static String status(String v, {required bool isAnime}) =>
      KitsuMediaFormat.status(v, isAnime ? KitsuMediaKind.anime : KitsuMediaKind.manga);

  static String subtype(String v) => KitsuMediaFormat.subtype(v);

  /// `1-12`, `12+`, `≤ 12`; [group] separates thousands (not for years).
  static String range(KitsuRange r, {bool group = true, String suffix = ''}) {
    final n = group ? NumberFormat.decimalPattern(Intl.getCurrentLocale()) : NumberFormat('0');
    if (r.min != null && r.max != null) {
      return r.min == r.max ? '${n.format(r.min)}$suffix' : '${n.format(r.min)}-${n.format(r.max)}$suffix';
    }
    if (r.min != null) return '${n.format(r.min)}$suffix+';
    return '≤ ${n.format(r.max)}$suffix';
  }
}

/// One active filter of a query, as a removable chip: its label and the query without it.
typedef KitsuActiveFilter = ({String label, KitsuMediaQuery Function() remove});

/// The active filters of [q], in the filter sheet's order. [tree] names the categories; without
/// it they show as their Kitsu address words.
List<KitsuActiveFilter> activeKitsuFilters(KitsuMediaQuery q, {KitsuCategoryTree? tree}) {
  final s = S.current;
  final out = <KitsuActiveFilter>[];
  void add(String label, KitsuMediaQuery Function() remove) => out.add((label: label, remove: remove));
  void addRange(String name, String label, {bool group = true, String suffix = ''}) {
    final r = q.range(name);
    if (!r.isOpen) add(s.Als_Range(label, KitsuLabels.range(r, group: group, suffix: suffix)), () => q.withFilter(name, null));
  }

  void addList(String name, String Function(String v) label) {
    final values = q.filterList(name);
    for (final v in values) {
      add(label(v), () => q.withList(name, [...values]..remove(v)));
    }
  }

  addList('categories', (slug) => tree?.titleOf(slug) ?? _words(slug));
  final season = q.filter('season');
  final seasonYear = q.filter('seasonYear');
  if (season != null || seasonYear != null) {
    add(
      [if (season != null) kitsuSeasonLabel(season), if (seasonYear != null) seasonYear].join(' '),
      () => q.withFilter('season', null).withFilter('seasonYear', null),
    );
  }
  addRange('year', s.Als_Sec_Year, group: false);
  addList('subtype', KitsuLabels.subtype);
  addList('status', (v) => KitsuLabels.status(v, isAnime: q.isAnime));
  addList('ageRating', (v) => v);
  addList('streamers', (v) => v);
  addRange('averageRating', s.Als_Sec_Score, suffix: '%');
  addRange('episodeCount', s.Als_Sec_Episodes);
  addRange('episodeLength', s.Als_Sort_DURATION);
  addRange('chapterCount', s.Als_Sec_Chapters);
  const known = {
    'categories', 'season', 'seasonYear', 'year', 'subtype', 'status', 'ageRating', 'streamers',
    'averageRating', 'episodeCount', 'episodeLength', 'chapterCount',
  };
  for (final e in q.filters.entries) {
    if (!known.contains(e.key)) add('${e.key}: ${e.value}', () => q.withFilter(e.key, null));
  }
  return out;
}

String _words(String slug) {
  final t = slug.replaceAll('-', ' ');
  return t.isEmpty ? slug : t[0].toUpperCase() + t.substring(1);
}
