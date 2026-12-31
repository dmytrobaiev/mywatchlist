import 'package:mywatchlist/domain/models/constants.dart' show TabType;
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_sections.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/ui/features/detail/widgets/relations/relations_summary_card.dart';

/// "Related" section powered by `api.tenrai.org` (`/{anime|manga}/{id}/relations`)
/// with a graceful fallback to MAL's direct related entries, and a header link
/// to the full Watch/Reading Order timeline.
///
/// Always mounts once [DetailData.hasContent] is true because MAL's API v2 omits
/// cross-media links (`related_manga` on anime, `related_anime` on manga), so a
/// title whose only relation is a manga/anime adaptation still loads via Tenrai;
/// [RelationsSummaryCard] collapses cleanly to `SizedBox.shrink()` if empty.
DetailSection? relatedSection(DetailData data) {
  if (!data.hasContent) return null;
  final content = data.content;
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
