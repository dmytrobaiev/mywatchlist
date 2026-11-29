import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_character.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_staff.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart';

/// Builds a [DetailData.html]-compatible supplement map from `jikan-edge` or
/// Tenrai when a debug API override forces Jikan/Tenrai instead of MAL HTML.
///
/// Unused in production (`DebugApiOverride.auto`).
class JikanDetailSupplement {
  JikanDetailSupplement._();

  static Future<Map<String, dynamic>?> load(String category, int id) async {
    final isManga = category == 'manga';
    final jikan = JikanApi();
    final fullFuture = _fetchFullData(category, id);
    final charsFuture = isManga
        ? jikan
            .getMangaCharacters(id)
            .then((raw) => raw.map(AnimeCharacter.fromJson).toList())
            .catchError((_) => <AnimeCharacter>[])
        : jikan
            .getAnimeCharacters(id)
            .catchError((_) => <AnimeCharacter>[]);
    final staffFuture = isManga
        ? Future.value(<AnimeStaff>[])
        : jikan.getAnimeStaff(id).catchError((_) => <AnimeStaff>[]);

    final full = await fullFuture;
    final chars = await charsFuture;
    final staff = await staffFuture;

    if (full == null && chars.isEmpty && staff.isEmpty) return null;

    final out = <String, dynamic>{};
    if (isManga) {
      out['mangaCharacters'] = [
        for (final c in chars.take(10))
          {
            'character': {
              'image': c.character.images?.jpg?.imageUrl ?? '',
              'name': {
                'name': c.character.name ?? '',
                'url': c.character.url ??
                    'https://myanimelist.net/character/${c.character.malId ?? 0}',
              },
              'role': c.role ?? '',
            },
          },
      ];
    } else {
      out['charactersVoiceActors'] = [
        for (final c in chars.take(10)) _characterVaJson(c),
      ];
      out['staff'] = [
        for (final s in staff.take(10))
          {
            'image': s.person.images?.jpg?.imageUrl ?? '',
            'name': {
              'name': s.person.name ?? '',
              'url': s.person.url ??
                  'https://myanimelist.net/people/${s.person.malId ?? 0}',
            },
            'role': (s.positions ?? const []).join(', '),
          },
      ];
    }

    if (full != null) {
      out['favorites'] = jikanInt(full['favorites']);
      out['streamingPlatforms'] = _links(full['streaming']);
      out['resources'] = _links(full['external']);
      out['producers'] = _malLinks(full['producers'], 'anime/producer');
      out['licensors'] = _malLinks(full['licensors'], 'anime/producer');
      out['themes'] = _malLinks(full['themes'], '$category/genre');
      out['demographics'] = _malLinks(full['demographics'], '$category/genre');
    }

    return out;
  }

  static Future<Map<String, dynamic>?> _fetchFullData(
      String category, int id) async {
    try {
      final path = category == 'manga' ? 'manga' : 'anime';
      final res = await JikanClient.instance
          .get(Uri.parse('${Constants.jikanV4}/$path/$id/full'));
      if (res.statusCode != 200) return null;
      final body = jsonDecode(res.body);
      return jikanMap(jikanMap(body)?['data']);
    } catch (e) {
      debugPrint('JikanDetailSupplement full failed ($category/$id): $e');
      return null;
    }
  }

  static Map<String, dynamic> _characterVaJson(AnimeCharacter c) {
    final vas = c.voiceActors ?? const <VoiceActor>[];
    final jp = vas.where((v) => v.language?.toLowerCase() == 'japanese').firstOrNull;
    final picked = jp ?? vas.firstOrNull;
    return {
      'character': {
        'image': c.character.images?.jpg?.imageUrl ?? '',
        'name': {
          'name': c.character.name ?? '',
          'url': c.character.url ??
              'https://myanimelist.net/character/${c.character.malId ?? 0}',
        },
        'role': c.role ?? '',
      },
      'voiceActor': {
        'image': picked?.person?.images?.jpg?.imageUrl ?? '',
        'name': {
          'name': picked?.person?.name ?? '',
          'url': picked?.person?.url ??
              (picked?.person?.malId != null
                  ? 'https://myanimelist.net/people/${picked!.person!.malId}'
                  : ''),
        },
        'role': picked?.language ?? '',
      },
    };
  }

  static List<Map<String, dynamic>> _links(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map && item['name'] != null && item['url'] != null)
          {
            'name': '${item['name']}',
            'url': '${item['url']}',
          },
    ];
  }

  static List<Map<String, dynamic>> _malLinks(Object? raw, String basePath) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map && item['name'] != null)
          {
            'name': '${item['name']}',
            'url': jikanStr(item['url']) ??
                'https://myanimelist.net/$basePath/${jikanInt(item['malId'] ?? item['mal_id']) ?? 0}',
          },
    ];
  }
}
