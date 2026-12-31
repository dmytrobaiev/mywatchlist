import 'package:mywatchlist/domain/models/constants.dart' show TabType;
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_sections.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/show_news.dart';

/// MAL news about this title.
DetailSection? newsSection(DetailData data) {
  if (!data.hasContent) return null;
  return DetailSection(
    TabType.News,
    ShowAnimeNews(animeId: data.id, category: data.category),
  );
}
