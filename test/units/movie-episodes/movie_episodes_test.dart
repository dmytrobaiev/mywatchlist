import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/sections/episodes_section.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';

DetailData _data(String? mediaType, {String category = 'anime', int? episodes}) => DetailData(
      id: 32281,
      category: category,
      content: MalAnime(id: 32281, title: 'Kimi no Na wa.', mediaType: mediaType, numEpisodes: episodes),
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

  test('one episode has no Episodes section, whatever the type (#532)', () {
    for (final type in ['music', 'ova', 'special', 'tv', 'ona', 'movie', null]) {
      expect(episodesSection(_data(type, episodes: 1)), isNull, reason: '$type');
    }
  });

  test('from 2 episodes the section shows, a movie series included', () {
    expect(episodesSection(_data('ova', episodes: 2)), isNotNull);
    expect(episodesSection(_data('music', episodes: 3)), isNotNull);
    expect(episodesSection(_data('movie', episodes: 3)), isNotNull);
    // Count unknown (still airing): a series keeps it.
    expect(episodesSection(_data('tv', episodes: 0)), isNotNull);
  });
}
