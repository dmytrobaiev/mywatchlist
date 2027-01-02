import 'package:mywatchlist/constants/constants.dart' show TabType;
import 'package:mywatchlist/screens/MAL/detail/detail_data.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_sections.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/MAL/content/adaptation_widget.dart'
    show adaptationCategory, adaptationKindLabel;
import 'package:mywatchlist/widgets/relations/entry_card_row.dart';

final RegExp _malEntryId = RegExp(r'/(?:anime|manga)/(\d+)');

/// Adaptations from the MAL page (the fullest source: manga, light novel, web novel, film…)
/// with the Related row's cards: the status on the poster, the media type under the title,
/// and the + button that adds the title to the list.
DetailSection? adaptationsSection(DetailData data) {
  if (data.adaptations.isEmpty) return null;
  final categories = <int, String>{};
  final kinds = <int, String>{};
  final nodes = <Anime>[];
  for (final adaptation in data.adaptations) {
    final url = adaptation.animeTitle.url;
    final id = int.tryParse(_malEntryId.firstMatch(url)?.group(1) ?? '');
    if (id == null || id <= 0) continue;
    categories[id] = adaptationCategory(url);
    kinds[id] = adaptationKindLabel(adaptation);
    nodes.add(Anime(
      id: id,
      title: adaptation.animeTitle.name,
      imageUrl: adaptation.image,
      score: 0,
      members: 0,
    ));
  }
  if (nodes.isEmpty) return null;
  return DetailSection(
    TabType.Adaptations,
    AnimeEntryCardRow(
      items: nodes,
      category: data.isManga ? 'anime' : 'manga',
      categoryOf: (node) => categories[node.id] ?? (data.isManga ? 'anime' : 'manga'),
      tagOf: (node) => kinds[node.id],
      horizPadding: detailHorizPadding,
    ),
  );
}
