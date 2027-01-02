import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';

part 'simkl_explore_images_data.dart';

/// The pictures of the Simkl Explore cards (rankings, genres, anime formats): one Simkl poster
/// per card, of a well-known title of that list, bundled under `assets/images/simkl_explore/`
/// by `tools/simkl_explore_images/fetch.py` (Simkl CDN posters; the title and Simkl id of each
/// picture are listed in `assets/images/simkl_explore/SOURCES.md`). Every lookup returns null
/// when no picture is bundled; the card then keeps its tonal look.
abstract final class SimklExploreImages {
  static const String folder = 'assets/images/simkl_explore';

  /// Picture of a ranking card of [kind] in [sort] order.
  static String? ranking(SimklKind kind, SimklGenreSort sort) => _path('rank_${kind.name}_${_sortWord(sort)}');

  /// Picture of a genre card of [kind] ([genre] is the Simkl slug, `martial-arts`).
  static String? genre(SimklKind kind, String genre) => _path('genre_${kind.name}_${genre.replaceAll('-', '_')}');

  /// Picture of an anime format card (ranking of that format, or the Formats row).
  static String? format(SimklFormat format) =>
      format == SimklFormat.all ? null : _path('format_anime_${format.api}');

  static String _sortWord(SimklGenreSort sort) => switch (sort) {
        SimklGenreSort.rank => 'rank',
        SimklGenreSort.popularMonth => 'popular_month',
        SimklGenreSort.popularAll => 'popular_all',
        SimklGenreSort.voted => 'voted',
        SimklGenreSort.releaseDate => 'newest',
      };

  /// Every file the lookups can return (tests check they are all bundled).
  @visibleForTesting
  static Iterable<String> get allFiles => _simklExploreFiles.map((k) => '$folder/$k.jpg');

  static String? _path(String key) => _simklExploreFiles.contains(key) ? '$folder/$key.jpg' : null;
}
