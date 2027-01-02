import 'package:flutter/foundation.dart';

part 'anilist_explore_images_data.dart';

/// The pictures of the AniList Explore and search cards (rankings, genre groups, genres,
/// formats), as MyAnimeList's and Simkl's cards have theirs: one hand-picked AniList title per
/// card, its banner (else its cover) bundled under `assets/images/anilist_explore/` by
/// `tools/anilist_explore_images/fetch.py` (sources in that folder's `SOURCES.md`). Nothing is
/// asked of AniList to draw a card. Every lookup returns null when no picture is bundled (an
/// adult genre, a new AniList genre); the card then keeps its tonal look.
abstract final class AnilistExploreImages {
  static const String folder = 'assets/images/anilist_explore';

  /// Every picture is 320 px wide: decoding wider would only upscale.
  static const int sourceWidth = 320;

  static String _cat(String category) => category == 'manga' ? 'manga' : 'anime';

  /// A file word of an AniList value: `Slice of Life` → `slice_of_life`, `TV_SHORT` → `tv_short`.
  @visibleForTesting
  static String word(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');

  /// Picture of the AniList genre [genre] of [category].
  static String? genre(String category, String genre) => _path('genre_${_cat(category)}_${word(genre)}');

  /// Picture of a format card: an AniList `MediaFormat` (`TV`, `ONE_SHOT`…) or `MANHWA` /
  /// `MANHUA` (manga by country).
  static String? format(String category, String format) => _path('format_${_cat(category)}_${word(format)}');

  /// Picture of a ranking card ([ranking] is an [AnilistRankingId] name).
  static String? ranking(String category, String ranking) => _path('rank_${_cat(category)}_${word(ranking)}');

  /// Picture of a genre group card ([group] is an [AnilistGenreGroupId] name).
  static String? group(String category, String group) => _path('group_${_cat(category)}_${word(group)}');

  /// Every file the lookups can return (tests check they are all bundled).
  @visibleForTesting
  static Iterable<String> get allFiles => _anilistExploreFiles.map((k) => '$folder/$k.jpg');

  static String? _path(String key) => _anilistExploreFiles.contains(key) ? '$folder/$key.jpg' : null;
}
