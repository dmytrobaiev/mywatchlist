import 'package:mywatchlist/enums.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/seasonal/season_utils.dart' show seasonLabel;

/// What a `#…` query asks for. Special queries are what the "Anime / Manga categories" chips, the
/// season picker and the home sections type into the search field.
sealed class SpecialQuery {
  const SpecialQuery();

  /// Parses [raw] (the text after the `#`), or null when it is not a special query:
  /// - `airing`, `bypopularity`, `all`… an anime ranking;
  /// - `manga@manga`, `bypopularity@manga`… a manga ranking;
  /// - `winter@2025` a season (four-digit year);
  /// - `suggested@anime`, `suggested@manga` the user's suggestions.
  static SpecialQuery? parse(String raw) {
    final text = raw.trim().toLowerCase();
    if (text.isEmpty) return null;
    final animeRanking = _rankingByName(text);
    if (animeRanking != null) return RankingQuery(animeRanking, 'anime');

    final parts = text.split('@');
    if (parts.length != 2) return null;
    final head = parts[0];
    final tail = parts[1];

    final season = seasonMapInverse[head];
    if (season != null && tail.length == 4) {
      final year = int.tryParse(tail);
      if (year != null) return SeasonQuery(season, year);
    }
    if (head == 'suggested' && (tail == 'anime' || tail == 'manga')) {
      return SuggestedQuery(tail);
    }
    if (tail == 'manga') {
      for (final entry in mangaRankingMap.entries) {
        if (entry.value == head) return MangaRankingQuery(entry.key);
      }
    }
    return null;
  }

  static RankingType? _rankingByName(String name) {
    for (final entry in rankingMap.entries) {
      if (entry.value == name) return entry.key;
    }
    return null;
  }

  /// The query text for an anime ranking chip.
  static String animeRanking(RankingType type) => '#${rankingMap[type]}';

  /// The query text for a manga ranking chip.
  static String mangaRanking(MangaRanking type) => '#${mangaRankingMap[type]}@manga';

  static String season(SeasonType season, int year) => '#${seasonMap[season]}@$year';

  static String suggested(String category) => '#suggested@$category';

  /// Localized display title for a `#...` special query page header.
  static String? displayTitle(String rawQuery, S s) {
    final trimmed = rawQuery.trim();
    if (!trimmed.startsWith('#')) return null;
    final parsed = parse(trimmed.substring(1));
    if (parsed == null) return null;
    return switch (parsed) {
      RankingQuery(:final type) => desiredTopAnimeOrderSS(s)[type],
      MangaRankingQuery(:final type) => desiredMangaRankingMapSS(s)[type],
      SuggestedQuery(:final category) =>
        category == 'manga' ? s.Hw_Sec_Suggested : s.suggested_anime,
      SeasonQuery(:final season, :final year) => '${seasonLabel(season)} $year',
    };
  }

  /// Computes the next query string when backspacing an active `#...` special
  /// tag. Two-part tags like `#favorite@manga` strip `@manga` first (leaving
  /// `#favorite`), and a subsequent backspace clears `#favorite` completely.
  /// Returns `null` when the change is not a special-tag backspace.
  static String? stepBackspace(
    String prev,
    String next, {
    required bool wasSpecialTag,
  }) {
    if (!wasSpecialTag || !prev.startsWith('#') || prev.length <= 1) return null;
    if (next.isEmpty) return null;
    if (next.length >= prev.length || !prev.startsWith(next)) return null;
    final atIndex = prev.lastIndexOf('@');
    if (atIndex > 1) {
      return prev.substring(0, atIndex);
    }
    return '';
  }

  /// Matching `#...` preset suggestions for [raw] (used when tag suggestions
  /// are enabled in Settings).
  static List<({String query, String label})> suggestions(String raw, [DateTime? now]) {
    final trimmed = raw.trim().toLowerCase();
    if (!trimmed.startsWith('#')) return const [];
    final needle = trimmed.substring(1);
    final year = (now ?? DateTime.now()).year;
    final queries = [
      '#all',
      '#airing',
      '#upcoming',
      '#tv',
      '#ova',
      '#movie',
      '#special',
      '#bypopularity',
      '#favorite',
      '#all@manga',
      '#manga@manga',
      '#novels@manga',
      '#oneshots@manga',
      '#doujin@manga',
      '#manhwa@manga',
      '#manhua@manga',
      '#bypopularity@manga',
      '#favorite@manga',
      '#winter@$year',
      '#spring@$year',
      '#summer@$year',
      '#fall@$year',
      '#suggested@anime',
      '#suggested@manga',
    ];
    final s = S.current;
    final all = [for (final q in queries) (query: q, label: displayTitle(q, s) ?? q)];
    if (needle.isEmpty) return all.take(10).toList();
    return [
      for (final item in all)
        if (item.query.substring(1).contains(needle) ||
            item.label.toLowerCase().contains(needle))
          item,
    ];
  }
}

class RankingQuery extends SpecialQuery {
  final RankingType type;
  final String category;
  const RankingQuery(this.type, this.category);
}

class MangaRankingQuery extends SpecialQuery {
  final MangaRanking type;
  const MangaRankingQuery(this.type);
}

class SeasonQuery extends SpecialQuery {
  final SeasonType season;
  final int year;
  const SeasonQuery(this.season, this.year);
}

class SuggestedQuery extends SpecialQuery {
  final String category;
  const SuggestedQuery(this.category);
}

/// A query made only of digits is a MyAnimeList id ("1" is Cowboy Bebop).
bool isIdQuery(String query) => RegExp(r'^\d{1,8}$').hasMatch(query.trim());

/// Whether [query] can be a MyAnimeList user name (2 to 16 letters, digits, `_` or `-`).
bool looksLikeUsername(String query) => RegExp(r'^[A-Za-z0-9_-]{2,16}$').hasMatch(query.trim());

/// Last year the season picker offers: next year, since MyAnimeList lists announced seasons.
int lastSeasonYear([DateTime? now]) => (now ?? DateTime.now()).year + 1;
