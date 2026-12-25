import 'package:mywatchlist/constants/constants.dart' show TabType, nullOrEmpty;
import 'package:mywatchlist/screens/MAL/detail/detail_data.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_sections.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/relations/relations_summary_card.dart';

/// Compact "Related" summary card powered by AniList's relation graph, with a
/// graceful fallback to MAL's direct related titles when AniList has no match.
DetailSection? relatedSection(DetailData data) {
  final content = data.content;
  if (nullOrEmpty(content?.relatedAnime) &&
      nullOrEmpty(content?.relatedManga)) {
    return null;
  }
  final related = [
    ...?content?.relatedAnime,
    ...?content?.relatedManga?.map((rm) => RelatedAnime(
          animenode: rm.manganode,
          relationType: rm.relationType,
          relationTypeFormatted: rm.relationTypeFormatted,
        )),
  ];
  final title = data.node?.title ?? content?.title;
  return DetailSection(
    TabType.Related,
    RelationsSummaryCard(
      id: data.id,
      category: data.category,
      title: title,
      horizPadding: detailHorizPadding,
      fallbackRelated: related,
    ),
    skipTitle: true,
  );
}
