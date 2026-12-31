import 'package:flutter/material.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/MAL/home/contentlistwidget.dart';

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

  /// The width of the Related cards on the same page (RelationsSummaryCard), so the two
  /// rows match; the home page's tile size no longer applies here.
  static const double cardWidth = 122;

  /// A poster's 2:3 ratio.
  static const double cardHeight = cardWidth * 3 / 2;

  @override
  Widget build(BuildContext context) {
    return ContentListWidget(
      category: category,
      padding: EdgeInsets.symmetric(horizontal: horizPadding + 5.0),
      items: recommAnime.map((recommendation) => recommendation.animenode).toList(),
      height: cardHeight,
      tileWidth: cardWidth,
      tileHeight: cardHeight,
    );
  }
}
