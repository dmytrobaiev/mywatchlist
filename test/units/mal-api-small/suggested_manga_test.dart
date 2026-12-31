import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/ui/features/search/views/search_queries.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_api.dart';

void main() {
  test('suggested@manga still parses (empty state is served by the API layer)', () {
    expect(SpecialQuery.parse('suggested@anime'), isA<SuggestedQuery>());
    expect(SpecialQuery.parse('suggested@manga'), isA<SuggestedQuery>());
  });

  test('manga suggestions answer empty without any request', () async {
    final result = await MalApi.getContentSuggestionsResult(category: 'manga');
    expect(result.data, isEmpty);
  });
}
