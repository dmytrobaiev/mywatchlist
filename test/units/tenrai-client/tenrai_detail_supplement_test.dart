import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_detail_supplement.dart';

void main() {
  group('TenraiDetailSupplement.fromPayloads', () {
    test('maps anime /full, /characters, and /staff into DetailData.html shape', () {
      final result = TenraiDetailSupplement.fromPayloads(
        category: 'anime',
        full: {
          'mal_id': 52991,
          'title': 'Sousou no Frieren',
          'favorites': 77100,
          'images': {
            'jpg': {
              'image_url': 'https://cdn.myanimelist.net/images/anime/1015/138006.jpg',
              'large_image_url': 'https://cdn.myanimelist.net/images/anime/1015/138006l.jpg',
            },
          },
          'trailer': {
            'youtube_id': 'Iwr1aLEDpe4',
            'url': 'https://www.youtube.com/watch?v=Iwr1aLEDpe4',
            'images': {
              'maximum_image_url': 'https://img.youtube.com/vi/Iwr1aLEDpe4/maxresdefault.jpg',
            },
          },
          'producers': [
            {'mal_id': 17, 'name': 'Aniplex'},
          ],
          'licensors': [
            {'mal_id': 1468, 'name': 'Crunchyroll'},
          ],
          'themes': [
            {'mal_id': 50, 'name': 'Adult Cast'},
          ],
          'demographics': [
            {'mal_id': 27, 'name': 'Shounen'},
          ],
          'streaming': [
            {'name': 'Crunchyroll', 'url': 'https://www.crunchyroll.com/frieren'},
          ],
          'external': [
            {'name': 'Official Site', 'url': 'https://frieren-anime.jp/'},
            {'name': 'Wikipedia', 'url': 'https://en.wikipedia.org/wiki/Frieren'},
          ],
          'relations': [
            {
              'relation': 'Adaptation',
              'entry': [
                {'mal_id': 126287, 'type': 'manga', 'name': 'Sousou no Frieren'},
              ],
            },
          ],
          'titles': [
            {'type': 'Default', 'title': 'Sousou no Frieren'},
            {'type': 'English', 'title': 'Frieren: Beyond Journey\'s End'},
            {'type': 'Japanese', 'title': '葬送のフリーレン'},
          ],
        },
        characters: [
          {
            'character': {
              'mal_id': 184313,
              'name': 'Frieren',
              'images': {
                'jpg': {'image_url': 'https://cdn.myanimelist.net/images/characters/7/525105.jpg'},
              },
            },
            'role': 'Main',
            'voice_actors': [
              {
                'language': 'Japanese',
                'person': {
                  'mal_id': 17215,
                  'name': 'Tanezaki, Atsumi',
                  'images': {
                    'jpg': {'image_url': 'https://cdn.myanimelist.net/images/voiceactors/3/77190.jpg'},
                  },
                },
              },
            ],
          },
        ],
        staff: [
          {
            'person': {
              'mal_id': 40529,
              'name': 'Saitou, Keiichirou',
              'images': {
                'jpg': {'image_url': 'https://cdn.myanimelist.net/images/voiceactors/1/70000.jpg'},
              },
            },
            'positions': ['Director'],
          },
        ],
      );

      expect(result['favorites'], 77100);
      expect(result['mainPicture'], 'https://cdn.myanimelist.net/images/anime/1015/138006l.jpg');
      expect((result['trailer'] as Map)['url'], 'https://www.youtube.com/watch?v=Iwr1aLEDpe4');
      expect((result['producers'] as List).single['name'], 'Aniplex');
      expect((result['licensors'] as List).single['name'], 'Crunchyroll');
      expect((result['themes'] as List).single['name'], 'Adult Cast');
      expect((result['demographics'] as List).single['name'], 'Shounen');
      expect((result['streamingPlatforms'] as List).single['name'], 'Crunchyroll');
      expect((result['availableAt'] as List).single['name'], 'Official Site');
      expect((result['resources'] as List).single['name'], 'Wikipedia');
      expect(((result['adaptation'] as List).single['animeTitle'] as Map)['name'], 'Sousou no Frieren');
      expect((result['charactersVoiceActors'] as List), hasLength(1));
      expect((result['staff'] as List), hasLength(1));
    });

    test('maps manga /full and /characters into mangaCharacters key', () {
      final result = TenraiDetailSupplement.fromPayloads(
        category: 'manga',
        full: {
          'mal_id': 126287,
          'title': 'Sousou no Frieren',
          'favorites': 12000,
        },
        characters: [
          {
            'character': {'mal_id': 184313, 'name': 'Frieren'},
            'role': 'Main',
          },
        ],
      );

      expect(result['favorites'], 12000);
      expect(result.containsKey('mangaCharacters'), isTrue);
      expect((result['mangaCharacters'] as List), hasLength(1));
      expect(result.containsKey('charactersVoiceActors'), isFalse);
    });
  });
}
