import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_screen.dart';

void main() {
  test('MAL fills what Tenrai left empty and keeps its links', () {
    final tenrai = <String, dynamic>{
      'charactersVoiceActors': <dynamic>[],
      'staff': [1, 2, 3, 4],
      'adaptation': <dynamic>[],
      'streamingPlatforms': ['tenrai'],
      'interestStacks': ['loaded'],
    };
    final mal = <String, dynamic>{
      'charactersVoiceActors': ['eren', 'mikasa'],
      'staff': [1, 2],
      'adaptation': ['manga'],
      'streamingPlatforms': ['crunchyroll'],
      'interestStacks': ['from html'],
      'favorites': 1200,
    };
    final merged = mergeDetailHtml(tenrai, mal);
    expect(merged['charactersVoiceActors'], ['eren', 'mikasa']);
    expect(merged['staff'], [1, 2, 3, 4]);
    expect(merged['adaptation'], ['manga']);
    expect(merged['streamingPlatforms'], ['crunchyroll']);
    expect(merged['interestStacks'], ['loaded']);
    expect(merged['favorites'], 1200);
  });
}
