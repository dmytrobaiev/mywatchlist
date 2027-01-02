import 'package:flutter/foundation.dart';

part 'kitsu_explore_images_data.dart';

/// The pictures of the Kitsu Explore and search cards (rankings, category groups, formats), as
/// MyAnimeList's, AniList's and Simkl's cards have theirs: one hand-picked Kitsu title per card,
/// its Kitsu cover (else its poster) bundled under `assets/images/kitsu_explore/` by
/// `tools/kitsu_explore_images/fetch.py` (sources in that folder's `SOURCES.md`). Nothing is
/// asked of Kitsu to draw a card. Every lookup returns null when no picture is bundled; the card
/// then keeps its tonal look.
abstract final class KitsuExploreImages {
  static const String folder = 'assets/images/kitsu_explore';

  /// Every picture is 320 px wide: decoding wider would only upscale.
  static const int sourceWidth = 320;

  static String _cat(bool isAnime) => isAnime ? 'anime' : 'manga';

  /// A file word: `next_season`, `oneshot`.
  @visibleForTesting
  static String word(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');

  /// Picture of a format card: a Kitsu subtype (`TV`, `movie`, `oneshot`, `oel`…).
  static String? format(bool isAnime, String subtype) => _path('format_${_cat(isAnime)}_${word(subtype)}');

  /// Picture of a ranking card ([ranking] is a `KitsuRankingId` name in snake case).
  static String? ranking(bool isAnime, String ranking) => _path('rank_${_cat(isAnime)}_${word(ranking)}');

  /// Picture of a category group card ([group] is a `KitsuCategoryGroup` name).
  static String? group(bool isAnime, String group) => _path('group_${_cat(isAnime)}_${word(group)}');

  /// Every file the lookups can return (tests check they are all bundled).
  @visibleForTesting
  static Iterable<String> get allFiles => _kitsuExploreFiles.map((k) => '$folder/$k.jpg');

  static String? _path(String key) => _kitsuExploreFiles.contains(key) ? '$folder/$key.jpg' : null;
}
