import 'package:flutter/material.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/relations/entry_card_row.dart';

class RecommendedAnimeWidget extends StatelessWidget {
  final List<Recommendation> recommAnime;
  final String category;
  final double horizPadding;
  const RecommendedAnimeWidget({
    super.key,
    required this.recommAnime,
    this.category = "anime",
    required this.horizPadding,
  });

  /// The same cards as the Related row of the anime page ([AnimeEntryCardRow]), not the home
  /// page's horizontal list.
  @override
  Widget build(BuildContext context) {
    return AnimeEntryCardRow(
      items: [for (final r in recommAnime) r.animenode],
      category: category,
      horizPadding: horizPadding,
    );
  }
}
