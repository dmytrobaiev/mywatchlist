import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/services/api/MAL/web/recommendation_write_api.dart';
import 'package:mywatchlist/services/api/MAL/web/review_write_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('review and recommendation pages are the ones MAL links', () {
    expect(ReviewWriteApi.writeUrl(category: 'anime', id: 1), 'https://myanimelist.net/myreviews.php?seriesid=1&go=write');
    expect(ReviewWriteApi.writeUrl(category: 'manga', id: 2), 'https://myanimelist.net/myreviews.php?mid=2&go=write');
    expect(RecommendationWriteApi.pageUrl(category: 'manga', id: 2), 'https://myanimelist.net/manga/2/_/userrecs');
  });
}
