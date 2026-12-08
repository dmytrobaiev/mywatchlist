import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_data.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/episodes_section.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';

DetailData _data(String? mediaType, {String category = 'anime'}) => DetailData(
      id: 32281,
      category: category,
      content: MalAnime(id: 32281, title: 'Kimi no Na wa.', mediaType: mediaType),
    );

void main() {
  test('a movie has no Episodes section (#494)', () {
    expect(episodesSection(_data('movie')), isNull);
    expect(episodesSection(_data('Movie')), isNull);
  });

  test('series keep it, manga never had it', () {
    expect(episodesSection(_data('tv')), isNotNull);
    expect(episodesSection(_data('ona')), isNotNull);
    expect(episodesSection(_data(null)), isNotNull);
    expect(episodesSection(_data('manga', category: 'manga')), isNull);
  });
}
