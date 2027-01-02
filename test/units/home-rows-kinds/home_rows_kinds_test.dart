import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/user/MAL/mal_home_page_preferences.dart';

const _newKinds = [
  SectionType.topAnimeOva,
  SectionType.topAnimeOna,
  SectionType.topMangaOnly,
  SectionType.topOneshots,
  SectionType.topDoujin,
  SectionType.topLightNovels,
  SectionType.topNovels,
  SectionType.topManhwa,
  SectionType.topManhua,
  SectionType.topMangaFavorites,
];

void main() {
  test('each new kind is a MAL content row', () {
    for (final t in _newKinds) {
      expect(t.isContentRow, isTrue, reason: t.name);
    }
  });
}
