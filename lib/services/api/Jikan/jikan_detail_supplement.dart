import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_character.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_picture.dart' as jikan_pic;
import 'package:mywatchlist/services/api/Jikan/jikan_anime_staff.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';

/// Builds [MalAnime], [DetailData.html], and recommendation payloads directly
/// from `jikan-edge` or Tenrai when a debug API override forces Jikan/Tenrai.
///
/// Unused in production (`DebugApiOverride.auto`).
class JikanDetailSupplement {
  JikanDetailSupplement._();

  /// Loads core [MalAnime] details (plus pictures, recommendations, relations,
  /// background, and opening/ending themes) from `jikan-edge` or Tenrai.
  static Future<MalAnime> loadMalAnime(String category, int id) async {
    final jikan = JikanApi();
    final fullFuture = _fetchFullData(category, id);
    final picsFuture = jikan
        .getAnimePictures(id, category: category)
        .then((r) => r.data)
        .catchError((_) => <jikan_pic.Images>[]);
    final recsFuture = jikan
        .getRecommendations(id, category: category)
        .catchError((_) => <({int id, String title, String? imageUrl, int votes})>[]);

    final full = await fullFuture;
    if (full == null) {
      throw StateError('Jikan/Tenrai $category/$id/full unavailable');
    }
    final pics = await picsFuture;
    final recs = await recsFuture;

    final base = MalAnime.fromJikanFullById(full);
    final theme = jikanMap(full['theme']);
    final rawOpenings =
        (theme?['openings'] ?? full['openingThemes'] ?? full['opening_themes']) as List?;
    final rawEndings =
        (theme?['endings'] ?? full['endingThemes'] ?? full['ending_themes']) as List?;

    final relatedAnime = <RelatedAnime>[];
    final relatedManga = <RelatedManga>[];
    if (full['relations'] is List) {
      for (final relRaw in (full['relations'] as List).whereType<Map>()) {
        final relation = (relRaw['relation'] as String?) ?? '';
        final entries = relRaw['entry'] as List? ?? const [];
        for (final entryRaw in entries.whereType<Map>()) {
          final e = Map<String, dynamic>.from(entryRaw);
          final malId = jikanInt(e['malId'] ?? e['mal_id']);
          if (malId == null) continue;
          final type = (e['type'] as String? ?? '').toLowerCase();
          final node = Anime(
            id: malId,
            title: (e['name'] ?? e['title'] ?? '') as String,
            imageUrl: jikanBestImage(e, preferLarge: true) ?? '',
            score: 0.0,
            members: 0,
          );
          if (type == 'manga') {
            relatedManga.add(RelatedManga(
              manganode: node,
              relationType: relation.toLowerCase().replaceAll(' ', '_'),
              relationTypeFormatted: relation,
            ));
          } else {
            relatedAnime.add(RelatedAnime(
              animenode: node,
              relationType: relation.toLowerCase().replaceAll(' ', '_'),
              relationTypeFormatted: relation,
            ));
          }
        }
      }
    }

    return MalAnime(
      id: base.id != 0 ? base.id : id,
      title: base.title,
      mainPicture: base.mainPicture,
      alternativeTitles: base.alternativeTitles,
      startDate: base.startDate,
      endDate: base.endDate,
      synopsis: base.synopsis,
      mean: base.mean,
      rank: base.rank,
      popularity: base.popularity,
      numListUsers: base.numListUsers,
      numScoringUsers: base.numScoringUsers,
      mediaType: base.mediaType,
      status: base.status,
      genres: base.genres,
      numEpisodes: base.numEpisodes,
      startSeason: base.startSeason,
      broadcast: base.broadcast,
      source: base.source,
      averageEpisodeDuration: base.averageEpisodeDuration,
      rating: base.rating,
      background: full['background'] as String?,
      studios: base.studios,
      numVolumes: base.numVolumes,
      numChapters: base.numChapters,
      serialization: base.serialization,
      pictures: [
        for (final p in pics)
          if ((p.jpg?.largeImageUrl ?? p.jpg?.imageUrl) case final url?)
            Picture(medium: p.jpg?.imageUrl ?? url, large: url),
      ],
      relatedAnime: relatedAnime.isEmpty ? null : relatedAnime,
      relatedManga: relatedManga.isEmpty ? null : relatedManga,
      recommendations: [
        for (final r in recs)
          Recommendation(
            animenode: Anime(
              id: r.id,
              title: r.title,
              imageUrl: r.imageUrl ?? '',
              score: 0.0,
              members: 0,
            ),
            numRecommendations: r.votes,
          ),
      ],
      openingSongs: rawOpenings
          ?.map((e) => ThemeSong(name: '$e', animeId: id))
          .toList(),
      endingSongs: rawEndings
          ?.map((e) => ThemeSong(name: '$e', animeId: id))
          .toList(),
    );
  }

  /// Loads recommendation tabs in `ContentFullRecommendation`'s map format from
  /// `jikan-edge` or Tenrai (user recommendation blurbs are empty because
  /// neither API exposes per-user recommendation text).
  static Future<List<Map<String, dynamic>>> loadRecommendationsForFullPage(
      String category, int id) async {
    final recs = await JikanApi().getRecommendations(id, category: category);
    return [
      for (final r in recs)
        {
          'relatedNode': {
            'id': r.id,
            'title': r.title,
            'mainPicture': {
              'large': r.imageUrl ?? '',
              'medium': r.imageUrl ?? '',
            },
          },
          'recommendations': <Map<String, dynamic>>[],
        },
    ];
  }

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
