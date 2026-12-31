import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_detail_supplement.dart';

void main() {
  test('jikan-edge flat rows give the same adaptations, characters and staff as Tenrai', () {
    final map = TenraiDetailSupplement.fromPayloads(
      category: 'anime',
      full: {
        'mal_id': 52991,
        'title': 'Sousou no Frieren',
        'relations': [
          {'relation': 'Sequel', 'malId': 59978, 'type': 'anime', 'title': 'Sousou no Frieren 2nd Season'},
          {'relation': 'Adaptation', 'malId': 126287, 'type': 'manga', 'title': 'Sousou no Frieren'},
        ],
      },
      characters: [
        {
          'malId': 184947,
          'name': 'Frieren',
          'imageUrl': 'https://cdn.myanimelist.net/images/characters/7/525105.jpg',
          'role': 'Main',
          'voiceActors': [
            {'malId': 34785, 'name': 'Tanezaki, Atsumi', 'language': 'Japanese', 'imageUrl': 'https://cdn.myanimelist.net/va.jpg'},
          ],
        },
      ],
      staff: [
        {'malId': 2009, 'name': 'Saitou, Keiichirou', 'imageUrl': 'https://cdn.myanimelist.net/p.jpg', 'role': 'Director'},
      ],
    );

    final adaptations = map['adaptation'] as List;
    expect(adaptations, hasLength(1));
    expect((adaptations.single as Map)['animeTitle'], {
      'name': 'Sousou no Frieren',
      'url': 'https://myanimelist.net/manga/126287',
    });

    final cast = map['charactersVoiceActors'] as List;
    expect(cast, hasLength(1));
    final row = cast.single as Map;
    expect((row['character'] as Map)['name'], {'name': 'Frieren', 'url': 'https://myanimelist.net/character/184947'});
    expect((row['voiceActor'] as Map)['name'], {'name': 'Tanezaki, Atsumi', 'url': 'https://myanimelist.net/people/34785'});

    final staff = map['staff'] as List;
    expect(staff, hasLength(1));
    expect((staff.single as Map)['role'], 'Director');
  });
}
