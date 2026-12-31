import 'package:mywatchlist/constants/constants.dart' show TabType;
import 'package:mywatchlist/screens/MAL/detail/detail_data.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_sections.dart';
import 'package:mywatchlist/widgets/MAL/content/synopsis_widget.dart';

/// Synopsis and genres.
DetailSection? synopsisSection(DetailData data) {
  final content = data.content;
  if (content == null) return null;
  return DetailSection(
    TabType.Synopsis,
    SysonpsisWidget(
      synopsis: content.synopsis,
      genres: content.genres,
      category: data.category,
      horizPadding: detailHorizPadding,
      nextEpisode: data.isAnime &&
              (content.status == 'currently_airing' ||
                  content.status == 'not_yet_aired')
          ? data.nextEpisode
          : null,
    ),
  );
}
