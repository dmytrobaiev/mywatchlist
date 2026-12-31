import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart';
import 'package:mywatchlist/widgets/MAL/home/animecharacterwidget.dart'
    show sortStaffBySeniority;

/// Builds the detail-page supplemental map (`DetailData.html`) from Tenrai /
/// `jikan-edge` endpoints (`/{anime|manga}/{id}/full`, `/characters`, and
/// `/staff` for anime), avoiding full MAL HTML page scrapes on every detail
/// open.
class TenraiDetailSupplement {
  TenraiDetailSupplement._();

  static const int _maxPreviewCast = 12;
  static const int _maxPreviewStaff = 18;

  /// Fetches `/{category}/{id}/full`, `/characters`, and (for anime) `/staff`
  /// **all in parallel** via [JikanClient] (which routes Tenrai primary →
  /// `jikan-edge` fallback through `TenraiClient`'s cache). Returns `null` if
  /// the `/full` call fails so callers can fall back to
  /// `MwlApi.getAnimeDetailedHtml`.
  static Future<Map<String, dynamic>?> fetch({
    required String category,
    required int id,
    JikanClient? client,
    bool forceRefresh = false,
  }) async {
    final httpClient = client ?? JikanClient.instance;
    final seg = category == 'manga' ? 'manga' : 'anime';
    final useCache = !forceRefresh;

    final fullFuture = _getDataMap(
      httpClient,
      Uri.parse('${Constants.jikanV4}/$seg/$id/full'),
      useCache: useCache,
    );
    final charsFuture = _getDataList(
      httpClient,
      Uri.parse('${Constants.jikanV4}/$seg/$id/characters'),
      useCache: useCache,
    ).catchError((_) => const <Map<String, dynamic>>[]);
    final staffFuture = seg == 'anime'
        ? _getDataList(
            httpClient,
            Uri.parse('${Constants.jikanV4}/anime/$id/staff'),
            useCache: useCache,
          ).catchError((_) => const <Map<String, dynamic>>[])
        : Future<List<Map<String, dynamic>>>.value(const []);

    final full = await fullFuture;
    if (full == null || full.isEmpty) return null;

    final chars = await charsFuture;
    final staff = await staffFuture;
    return fromPayloads(
      category: seg,
      full: full,
      characters: chars,
      staff: staff,
    );
  }

  /// Only the cast: `/characters` and (for anime) `/staff`, the full lists the MAL page
  /// cuts short (about ten characters, four staff). Empty lists when Tenrai fails.
  static Future<Map<String, dynamic>> fetchCast({
    required String category,
    required int id,
    JikanClient? client,
  }) async {
    final httpClient = client ?? JikanClient.instance;
    final isManga = category == 'manga';
    final seg = isManga ? 'manga' : 'anime';
    final charsFuture = _getDataList(
      httpClient,
      Uri.parse('${Constants.jikanV4}/$seg/$id/characters'),
      useCache: true,
    ).catchError((_) => const <Map<String, dynamic>>[]);
    final staffFuture = isManga
        ? Future<List<Map<String, dynamic>>>.value(const [])
        : _getDataList(
            httpClient,
            Uri.parse('${Constants.jikanV4}/anime/$id/staff'),
            useCache: true,
          ).catchError((_) => const <Map<String, dynamic>>[]);
    final chars = await charsFuture;
    final staff = await staffFuture;
    return {
      if (isManga)
        'mangaCharacters': _mapMangaCharacters(chars)
      else ...{
        'charactersVoiceActors': _mapAnimeCharacters(chars),
        'staff': _mapStaff(staff),
      },
    };
  }

  /// Pure converter from decoded `/full`, `/characters`, and `/staff` `data`
  /// payloads into the `DetailData.html` map shape.
  @visibleForTesting
  static Map<String, dynamic> fromPayloads({
    required String category,
    required Map<String, dynamic> full,
    List<Map<String, dynamic>> characters = const [],
    List<Map<String, dynamic>> staff = const [],
  }) {
    final isManga = category == 'manga';
    final links = _splitExternalLinks(full['external']);
    final streaming = _mapLinks(full['streaming']);

    final map = <String, dynamic>{
      'title': jikanStr(full['title']),
      'mainPicture': jikanBestImage(full, preferLarge: true),
      if (jikanInt(full['favorites']) case final fav?) 'favorites': fav,
      if (_mapTrailer(full['trailer']) case final tr?) 'trailer': tr,
      'producers': _mapMalEntities(full['producers'], kind: 'producer', category: category),
      'licensors': _mapMalEntities(full['licensors'], kind: 'producer', category: category),
      'themes': _mapMalEntities(full['themes'], kind: 'genre', category: category),
      'demographics': _mapMalEntities(full['demographics'], kind: 'genre', category: category),
      'streamingPlatforms': streaming,
      'availableAt': links.availableAt,
      'resources': links.resources,
      'adaptation': _mapAdaptations(full['relations']),
      'additionalTitles': _mapAdditionalTitles(full['titles']),
      if (isManga)
        'mangaCharacters': _mapMangaCharacters(characters)
      else ...{
        'charactersVoiceActors': _mapAnimeCharacters(characters),
        'staff': _mapStaff(staff),
      },
    };
    return map;
  }

  static Future<Map<String, dynamic>?> _getDataMap(
    JikanClient client,
    Uri url, {
    required bool useCache,
  }) async {
    final res = await client.get(url, useCache: useCache);
    if (res.statusCode != 200) return null;
    final decoded = jsonDecode(res.body);
    if (decoded is! Map) return null;
    return jikanMap(decoded['data']);
  }

  static Future<List<Map<String, dynamic>>> _getDataList(
    JikanClient client,
    Uri url, {
    required bool useCache,
  }) async {
    final res = await client.get(url, useCache: useCache);
    if (res.statusCode != 200) return const [];
    final decoded = jsonDecode(res.body);
    if (decoded is! Map) return const [];
    final raw = decoded['data'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  static Map<String, dynamic>? _mapTrailer(Object? raw) {
    final map = jikanMap(raw);
    if (map == null) return null;
    final url = jikanStr(map['url'] ?? map['embed_url'] ?? map['embedUrl']);
    final ytId = jikanStr(map['youtube_id'] ?? map['youtubeId']);
    final resolvedUrl =
        url ?? (ytId != null ? 'https://www.youtube.com/watch?v=$ytId' : null);
    if (resolvedUrl == null) return null;
    final images = jikanMap(map['images']);
    final thumb = images == null
        ? null
        : jikanStr(
            images['maximum_image_url'] ??
                images['maximumImageUrl'] ??
                images['medium_image_url'] ??
                images['mediumImageUrl'] ??
                images['large_image_url'] ??
                images['largeImageUrl'] ??
                images['image_url'] ??
                images['imageUrl'],
          );
    return {
      'title': jikanStr(map['title']) ?? 'PV',
      'url': resolvedUrl,
      if (thumb != null) 'imageUrl': thumb,
    };
  }

  static List<Map<String, dynamic>> _mapMalEntities(
    Object? raw, {
    required String kind,
    required String category,
  }) {
    if (raw is! List) return const [];
    final out = <Map<String, dynamic>>[];
    for (final item in raw) {
      final map = jikanMap(item);
      if (map == null) continue;
      final name = jikanStr(map['name']);
      if (name == null) continue;
      final id = jikanInt(map['mal_id'] ?? map['malId']);
      final url = jikanStr(map['url']) ??
          (id != null ? 'https://myanimelist.net/$category/$kind/$id' : '');
      out.add({'name': name, 'url': url});
    }
    return out;
  }

  static List<Map<String, dynamic>> _mapLinks(Object? raw) {
    if (raw is! List) return const [];
    final out = <Map<String, dynamic>>[];
    for (final item in raw) {
      final map = jikanMap(item);
      if (map == null) continue;
      final name = jikanStr(map['name']);
      final url = jikanStr(map['url']);
      if (name == null || url == null) continue;
      out.add({'name': name, 'url': url});
    }
    return out;
  }

  static const Set<String> _resourceHosts = {
    'anidb.net',
    'animenewsnetwork.com',
    'wikipedia.org',
    'cal.syoboi.jp',
    'bangumi.tv',
    'bgm.tv',
    'fandom.com',
    'wikidata.org',
  };

  static ({
    List<Map<String, dynamic>> availableAt,
    List<Map<String, dynamic>> resources,
  }) _splitExternalLinks(Object? raw) {
    final availableAt = <Map<String, dynamic>>[];
    final resources = <Map<String, dynamic>>[];
    for (final link in _mapLinks(raw)) {
      final url = link['url'] as String;
      final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
      final isResource =
          _resourceHosts.any((h) => host == h || host.endsWith('.$h'));
      if (isResource) {
        resources.add(link);
      } else {
        availableAt.add(link);
      }
    }
    return (availableAt: availableAt, resources: resources);
  }

  static List<Map<String, dynamic>> _mapAdaptations(Object? raw) {
    if (raw is! List) return const [];
    final out = <Map<String, dynamic>>[];
    for (final group in raw) {
      final map = jikanMap(group);
      if (map == null) continue;
      final relation = jikanStr(map['relation']);
      if (relation == null || relation.toLowerCase() != 'adaptation') continue;
      // Tenrai groups the titles (`entry: [...]`); jikan-edge lists one title
      // per relation row (`{relation, malId, type, title}`).
      final entries = map['entry'] is List ? map['entry'] as List : [map];
      for (final entry in entries) {
        final e = jikanMap(entry);
        if (e == null) continue;
        final name = jikanStr(e['name'] ?? e['title']);
        final id = jikanInt(e['mal_id'] ?? e['malId']);
        final type = (jikanStr(e['type']) ?? 'manga').toLowerCase();
        final mediaType = jikanStr(e['media_type'] ?? e['mediaType']);
        final url = jikanStr(e['url']) ??
            (id != null ? 'https://myanimelist.net/$type/$id' : '');
        if (name == null || url.isEmpty) continue;
        final label = mediaType != null ? '$relation ($mediaType)' : relation;
        out.add({
          'image': jikanBestImage(e) ?? '',
          'relation': label,
          'animeTitle': {'name': name, 'url': url},
        });
      }
    }
    return out;
  }

  static List<Map<String, dynamic>> _mapAdditionalTitles(Object? raw) {
    if (raw is! List) return const [];
    const standardTypes = {'default', 'english', 'japanese', 'synonym'};
    final out = <Map<String, dynamic>>[];
    for (final item in raw) {
      final map = jikanMap(item);
      if (map == null) continue;
      final type = jikanStr(map['type']);
      final title = jikanStr(map['title']);
      if (type == null || title == null) continue;
      if (standardTypes.contains(type.toLowerCase())) continue;
      out.add({'language': type, 'title': title});
    }
    return out;
  }

  static List<Map<String, dynamic>> _mapAnimeCharacters(
    List<Map<String, dynamic>> raw,
  ) {
    final sorted = List<Map<String, dynamic>>.of(raw)
      ..sort((a, b) {
        final aMain = (jikanStr(a['role'])?.toLowerCase() == 'main') ? 0 : 1;
        final bMain = (jikanStr(b['role'])?.toLowerCase() == 'main') ? 0 : 1;
        if (aMain != bMain) return aMain.compareTo(bMain);
        final aFav = jikanInt(a['favorites']) ?? 0;
        final bFav = jikanInt(b['favorites']) ?? 0;
        return bFav.compareTo(aFav);
      });
    final out = <Map<String, dynamic>>[];
    for (final item in sorted.take(_maxPreviewCast)) {
      // Tenrai nests the character; jikan-edge puts its fields on the row.
      final ch = jikanMap(item['character']) ?? item;
      final chId = jikanInt(ch['mal_id'] ?? ch['malId']);
      final chName = jikanStr(ch['name']) ?? '';
      if (chName.isEmpty) continue;
      final chUrl = jikanStr(ch['url']) ??
          (chId != null ? 'https://myanimelist.net/character/$chId' : '');
      final chImg = jikanBestImage(ch) ?? '';
      final role = jikanStr(item['role']) ?? '';

      Map<String, dynamic>? chosenVa;
      final vas = item['voice_actors'] ?? item['voiceActors'];
      if (vas is List && vas.isNotEmpty) {
        for (final va in vas) {
          final vm = jikanMap(va);
          if (vm == null) continue;
          if (jikanStr(vm['language'])?.toLowerCase() == 'japanese') {
            chosenVa = vm;
            break;
          }
          chosenVa ??= vm;
        }
      }
      final person = chosenVa != null ? (jikanMap(chosenVa['person']) ?? chosenVa) : null;
      final vaId = person != null ? jikanInt(person['mal_id'] ?? person['malId']) : null;
      final vaName = person != null ? (jikanStr(person['name']) ?? '') : '';
      final vaUrl = person != null
          ? (jikanStr(person['url']) ??
              (vaId != null ? 'https://myanimelist.net/people/$vaId' : ''))
          : '';
      final vaImg = person != null ? (jikanBestImage(person) ?? '') : '';
      final vaLang = chosenVa != null ? (jikanStr(chosenVa['language']) ?? '') : '';

      out.add({
        'character': {
          'image': chImg,
          'name': {'name': chName, 'url': chUrl},
          'role': role,
        },
        'voiceActor': {
          'image': vaImg,
          'name': {'name': vaName, 'url': vaUrl},
          'role': vaLang,
        },
      });
    }
    return out;
  }

  static List<Map<String, dynamic>> _mapMangaCharacters(
    List<Map<String, dynamic>> raw,
  ) {
    final sorted = List<Map<String, dynamic>>.of(raw)
      ..sort((a, b) {
        final aMain = (jikanStr(a['role'])?.toLowerCase() == 'main') ? 0 : 1;
        final bMain = (jikanStr(b['role'])?.toLowerCase() == 'main') ? 0 : 1;
        return aMain.compareTo(bMain);
      });
    final out = <Map<String, dynamic>>[];
    for (final item in sorted.take(_maxPreviewCast)) {
      // Tenrai nests the character; jikan-edge puts its fields on the row.
      final ch = jikanMap(item['character']) ?? item;
      final chId = jikanInt(ch['mal_id'] ?? ch['malId']);
      final chName = jikanStr(ch['name']) ?? '';
      if (chName.isEmpty) continue;
      final chUrl = jikanStr(ch['url']) ??
          (chId != null ? 'https://myanimelist.net/character/$chId' : '');
      out.add({
        'character': {
          'image': jikanBestImage(ch) ?? '',
          'name': {'name': chName, 'url': chUrl},
          'role': jikanStr(item['role']) ?? '',
        },
      });
    }
    return out;
  }

  static List<Map<String, dynamic>> _mapStaff(List<Map<String, dynamic>> raw) {
    final mapped = <Map<String, dynamic>>[];
    for (final item in raw) {
      // Tenrai nests the person; jikan-edge puts its fields on the row.
      final person = jikanMap(item['person']) ?? item;
      final id = jikanInt(person['mal_id'] ?? person['malId']);
      final name = jikanStr(person['name']) ?? '';
      if (name.isEmpty) continue;
      final url = jikanStr(person['url']) ??
          (id != null ? 'https://myanimelist.net/people/$id' : '');
      final positions = item['positions'] ?? item['role'];
      final role = positions is List
          ? positions.whereType<String>().join(', ')
          : (jikanStr(positions) ?? '');
      mapped.add({
        'image': jikanBestImage(person) ?? '',
        'name': {'name': name, 'url': url},
        'role': role,
      });
    }
    final sorted = sortStaffBySeniority(mapped, (e) => (e['role'] as String?) ?? '');
    return sorted.take(_maxPreviewStaff).toList();
  }
}
