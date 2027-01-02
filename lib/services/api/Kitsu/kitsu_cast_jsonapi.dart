/// The character voices of Kitsu, read through JSON:API.
///
/// Kitsu's GraphQL answers an EMPTY `voices` list for every character of a title
/// (`findAnimeById { characters { nodes { voices } } }`) and of a character
/// (`findCharacterById { media { nodes { voices } } }`); JSON:API has them
/// (`mediaCharacters → characterVoices → people`). These helpers build the JSON:API queries and
/// turn the answers into the GraphQL shape the models already parse (`KitsuCharacterRole.parse`,
/// `KitsuCharacterPage.parse`), which is also what is kept on the device: a small, stable
/// document instead of the whole JSON:API answer.
///
/// A person's voices still come from GraphQL (`findPersonById { voices }` is filled).
library;

import 'dart:convert';

import 'package:mywatchlist/services/api/Kitsu/kitsu_json.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart' show KitsuDocument, kitsuAttrs;

/// The most items of one JSON:API page.
const int kitsuJsonApiPage = 20;

/// JSON:API's `role` (`main`, `supporting`, `recurring`, `cameo`) as GraphQL's
/// `CharacterRoleEnum` (GraphQL calls a supporting character `BACKGROUND`).
String kitsuRoleFromJsonApi(Object? role) => switch (kitsuStr(role)?.toLowerCase()) {
      'main' => 'MAIN',
      'recurring' => 'RECURRING',
      'cameo' => 'CAMEO',
      _ => 'BACKGROUND',
    };

/// A JSON:API picture (`{tiny, small, medium, large, original}`) as a GraphQL `Image`: the small
/// view for lists, and [big] (`large` by default, lighter than the original) as `original`.
///
/// [people]: a character's or a person's picture is the original only. Kitsu's resized copies of
/// those (tiny to large) are broken on its CDN (washed-out line art: Spike Spiegel), while the
/// original is fine and small (225×350).
Map<String, dynamic>? _image(Object? json, {String big = 'large', bool people = false}) {
  final m = kitsuMap(json);
  if (m == null) return null;
  if (people) {
    final url = kitsuStr(m['original']) ?? kitsuStr(m['large']) ?? kitsuStr(m['medium']) ?? kitsuStr(m['small']);
    return url == null ? null : {'original': {'url': url}};
  }
  final small = kitsuStr(m['small']) ?? kitsuStr(m['medium']);
  final original = kitsuStr(m[big]) ?? kitsuStr(m['original']) ?? small;
  if (original == null) return null;
  return {
    if (small != null)
      'views': [
        {'url': small},
      ],
    'original': {'url': original},
  };
}

/// The offset a page cursor stands for (`MjA` is 20): the same cursors as GraphQL's.
int kitsuOffsetOf(String? cursor) {
  if (cursor == null || cursor.isEmpty) return 0;
  try {
    final padded = cursor.padRight((cursor.length + 3) ~/ 4 * 4, '=');
    return int.tryParse(utf8.decode(base64.decode(padded))) ?? 0;
  } catch (_) {
    return 0;
  }
}

String _cursorOf(int offset) => base64.encode(utf8.encode('$offset')).replaceAll('=', '');

// -- a title's characters -------------------------------------------------------------------------

/// The query of `/{anime|manga}/{id}/characters`: [limit] characters from [offset], main ones
/// first (`sort=role`: `main` sorts before `supporting`), each with its picture and every voice
/// with its language and person.
Map<String, String> kitsuCastQuery({int offset = 0, int limit = kitsuJsonApiPage}) => {
      'include': 'character,voices.person',
      'sort': 'role',
      'page[limit]': '${limit.clamp(1, kitsuJsonApiPage)}',
      'page[offset]': '$offset',
      'fields[mediaCharacters]': 'role,character,voices',
      'fields[characters]': 'canonicalName,slug,image',
      'fields[characterVoices]': 'locale,person',
      'fields[people]': 'name,image',
    };

Map<String, dynamic>? _voice(KitsuDocument doc, Map<String, dynamic> voice) {
  final person = doc.related(voice, 'person');
  final id = kitsuStr(person?['id']);
  final name = kitsuStr(kitsuAttrs(person ?? const {})['name']);
  if (person == null || id == null || name == null) return null;
  return {
    'locale': kitsuStr(kitsuAttrs(voice)['locale']),
    'person': {'id': id, 'name': name, 'image': _image(kitsuAttrs(person)['image'], people: true)},
  };
}

Map<String, dynamic> _voices(KitsuDocument doc, Map<String, dynamic> mediaCharacter) => {
      'nodes': [
        for (final v in doc.relatedAll(mediaCharacter, 'voices'))
          if (_voice(doc, v) case final Map<String, dynamic> node) node,
      ],
    };

/// A JSON:API page of `/{anime|manga}/{id}/characters` read from [offset], as a GraphQL
/// `characters` connection (`totalCount`, `pageInfo`, `nodes { role character voices }`).
Map<String, dynamic> kitsuCastFromJsonApi(Map<String, dynamic> json, {required int offset}) {
  final doc = KitsuDocument.from(json);
  final nodes = <Map<String, dynamic>>[];
  for (final mc in doc.data) {
    final character = doc.related(mc, 'character');
    final id = kitsuStr(character?['id']);
    final a = kitsuAttrs(character ?? const {});
    final name = kitsuStr(a['canonicalName']);
    if (id == null || name == null) continue;
    nodes.add({
      'role': kitsuRoleFromJsonApi(kitsuAttrs(mc)['role']),
      'character': {
        'id': id,
        'slug': kitsuStr(a['slug']),
        'names': {'canonical': name},
        'image': _image(a['image'], people: true),
      },
      'voices': _voices(doc, mc),
    });
  }
  final count = doc.meta['count'];
  final total = count is num ? count.toInt() : null;
  final next = offset + doc.data.length;
  final hasNext = doc.data.isNotEmpty && (doc.hasNext || (total != null && next < total));
  return {
    'totalCount': total,
    'pageInfo': {'hasNextPage': hasNext, 'endCursor': hasNext ? _cursorOf(next) : null},
    'nodes': nodes,
  };
}

// -- a character's appearances --------------------------------------------------------------------

const String _animeFields = 'canonicalTitle,slug,posterImage,subtype,startDate,averageRating,userCount,episodeCount';
const String _mangaFields = 'canonicalTitle,slug,posterImage,subtype,startDate,averageRating,userCount,chapterCount';

/// The query of `/characters/{id}`: the character and EVERY title it appears in (Kitsu includes
/// the whole to-many relationship: 82 for Pikachu), each with every voice.
const Map<String, String> kitsuCharacterQuery = {
  'include': 'mediaCharacters.media,mediaCharacters.voices.person',
  'fields[characters]': 'canonicalName,names,otherNames,description,image,slug,mediaCharacters',
  'fields[mediaCharacters]': 'role,media,voices',
  'fields[characterVoices]': 'locale,person',
  'fields[people]': 'name,image',
  'fields[anime]': _animeFields,
  'fields[manga]': _mangaFields,
};

/// The query of `/media-characters?filter[characterId]=`: [limit] appearances from [offset].
Map<String, String> kitsuAppearancesQuery(String characterId, {int offset = 0, int limit = kitsuJsonApiPage}) => {
      'filter[characterId]': characterId,
      'include': 'media,voices.person',
      'page[limit]': '${limit.clamp(1, kitsuJsonApiPage)}',
      'page[offset]': '$offset',
      'fields[mediaCharacters]': 'role,media,voices',
      'fields[characterVoices]': 'locale,person',
      'fields[people]': 'name,image',
      'fields[anime]': _animeFields,
      'fields[manga]': _mangaFields,
    };

Map<String, dynamic>? _media(Map<String, dynamic>? resource) {
  final type = resource?['type'];
  final id = kitsuStr(resource?['id']);
  if (resource == null || id == null || (type != 'anime' && type != 'manga')) return null;
  final a = kitsuAttrs(resource);
  final anime = type == 'anime';
  return {
    '__typename': anime ? 'Anime' : 'Manga',
    'id': id,
    'slug': kitsuStr(a['slug']),
    'titles': {'canonical': kitsuStr(a['canonicalTitle'])},
    'posterImage': _image(a['posterImage'], big: 'original'),
    'subtype': kitsuStr(a['subtype']),
    'startDate': kitsuStr(a['startDate']),
    'averageRating': a['averageRating'],
    'userCount': a['userCount'],
    if (anime) 'episodeCount': a['episodeCount'] else 'chapterCount': a['chapterCount'],
  };
}

Map<String, dynamic>? _appearance(KitsuDocument doc, Map<String, dynamic> mc) {
  final media = _media(doc.related(mc, 'media'));
  if (media == null) return null;
  return {'role': kitsuRoleFromJsonApi(kitsuAttrs(mc)['role']), 'media': media, 'voices': _voices(doc, mc)};
}

/// `/characters/{id}` as GraphQL's `findCharacterById` object (names, description, picture and
/// the `media` connection, whole); null when the answer holds no character.
Map<String, dynamic>? kitsuCharacterFromJsonApi(Map<String, dynamic> json) {
  final doc = KitsuDocument.from(json);
  if (doc.data.isEmpty) return null;
  final c = doc.data.first;
  final id = kitsuStr(c['id']);
  if (id == null) return null;
  final a = kitsuAttrs(c);
  final names = kitsuMap(a['names']) ?? const <String, dynamic>{};
  final nodes = [
    for (final mc in doc.relatedAll(c, 'mediaCharacters'))
      if (_appearance(doc, mc) case final Map<String, dynamic> node) node,
  ];
  final description = kitsuStr(a['description']);
  final original = kitsuStr(names['ja_jp']);
  final romanized = kitsuStr(names['en_jp']);
  return {
    'id': id,
    'slug': kitsuStr(a['slug']),
    'names': {
      'canonical': kitsuStr(a['canonicalName']),
      'alternatives': a['otherNames'] is List ? a['otherNames'] : const [],
      'original': original,
      'romanized': romanized,
      // The other languages: the original and romanized names show apart.
      'localized': {
        for (final e in names.entries)
          if (kitsuStr(e.value) case final String v when v != original && v != romanized) e.key: v,
      },
    },
    'description': description == null ? null : {'en': description},
    'image': _image(a['image'], people: true),
    'media': {
      'totalCount': nodes.length,
      'pageInfo': {'hasNextPage': false, 'endCursor': null},
      'nodes': nodes,
    },
  };
}

/// A page of `/media-characters?filter[characterId]=` read from [offset], as GraphQL's
/// character `media` connection.
Map<String, dynamic> kitsuAppearancesFromJsonApi(Map<String, dynamic> json, {required int offset}) {
  final doc = KitsuDocument.from(json);
  final count = doc.meta['count'];
  final total = count is num ? count.toInt() : null;
  final next = offset + doc.data.length;
  final hasNext = doc.data.isNotEmpty && (doc.hasNext || (total != null && next < total));
  return {
    'totalCount': total,
    'pageInfo': {'hasNextPage': hasNext, 'endCursor': hasNext ? _cursorOf(next) : null},
    'nodes': [
      for (final mc in doc.data)
        if (_appearance(doc, mc) case final Map<String, dynamic> node) node,
    ],
  };
}
