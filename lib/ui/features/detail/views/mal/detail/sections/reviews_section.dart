import 'package:flutter/widgets.dart';
import 'package:mywatchlist/domain/models/constants.dart' show TabType, gotoPage;
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_sections.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/show_reviews.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/reviews_list_screen.dart';

/// User reviews (loaded by the widget itself); the section header arrow opens
/// every review in one vertical list, as DailyAL.
DetailSection? reviewsSection(DetailData data) {
  if (!data.hasContent) return null;
  final status = data.content?.status;
  final isCurrentlyAiring =
      status == 'currently_airing' || status == 'currently_publishing';
  void openAll(BuildContext context) => gotoPage(
        context: context,
        newPage: ReviewsListScreen(
          id: data.id,
          category: data.category,
          isCurrentlyAiring: isCurrentlyAiring,
        ),
      );
  return DetailSection(
    TabType.Reviews,
    ShowAnimeReviews(
      animeId: data.id,
      category: data.category,
      isCurrentlyAiring: isCurrentlyAiring,
    ),
    onViewAll: openAll,
  );
}
