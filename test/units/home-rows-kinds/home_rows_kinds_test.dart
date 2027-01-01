import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/user/MAL/mal_home_page_preferences.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_rows.dart';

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

HomeSectionPreference _pref(SectionType t) => HomeSectionPreference(type: t);

void main() {
  test('each new kind is a MAL content row', () {
    for (final t in _newKinds) {
      expect(t.isContentRow, isTrue, reason: t.name);
    }
  });

  group('Kitsu', () {
    test('every new kind maps to a search of the right media', () {
      for (final t in _newKinds) {
        final q = kitsuQueryForSection(_pref(t));
        expect(q, isNotNull, reason: t.name);
        expect(q!.isAnime,
            t == SectionType.topAnimeOva || t == SectionType.topAnimeOna,
            reason: t.name);
      }
    });

    test('subtypes match', () {
      String? sub(SectionType t) =>
          kitsuQueryForSection(_pref(t))!.filters['subtype'];
      expect(sub(SectionType.topAnimeOva), 'OVA');
      expect(sub(SectionType.topAnimeOna), 'ONA');
      expect(sub(SectionType.topManhwa), 'manhwa');
      expect(sub(SectionType.topManhua), 'manhua');
      expect(sub(SectionType.topNovels), 'novel');
      expect(sub(SectionType.topOneshots), 'oneshot');
      expect(sub(SectionType.topDoujin), 'doujin');
    });
  });
}
