import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/enums.dart';

void main() {
  group('season maps', () {
    test('every season has a lowercase API value that maps back', () {
      for (final season in SeasonType.values) {
        final value = seasonMap[season];
        expect(value, isNotNull, reason: '$season has no API value');
        expect(value, value!.toLowerCase());
        expect(seasonMapInverse[value], season);
      }
    });
  });

  group('status maps', () {
    test('the "all" maps are the list maps plus an "all" entry', () {
      expect(allAnimeStatusMap.keys.first, 'all');
      expect(allAnimeStatusMap.keys.skip(1), myAnimeStatusMap.keys);
      expect(allMangaStatusMap.keys.first, 'all');
      expect(allMangaStatusMap.keys.skip(1), myMangaStatusMap.keys);
    });

    test('combined map covers anime and manga statuses', () {
      expect(
        combinedStatusMap.keys.toSet(),
        {...allAnimeStatusMap.keys, ...allMangaStatusMap.keys},
      );
    });
  });

  group('ranking and type maps', () {
    test('every manga ranking has an API value', () {
      for (final ranking in MangaRanking.values) {
        expect(mangaRankingMap[ranking], isNotEmpty, reason: '$ranking');
      }
    });
  });
}
