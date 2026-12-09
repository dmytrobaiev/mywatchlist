import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/cache/response_cache.dart';
import 'package:mywatchlist/services/api/AnimeThemes/animethemes_models.dart';

/// Client for the public AnimeThemes API (`https://api.animethemes.moe`).
///
/// Uses [ResponseCache] (6h fresh / 7d stale) so transient upstream 503s or
/// offline states gracefully serve cached data or fall back cleanly.
class AnimeThemesApi {
  AnimeThemesApi({http.Client? client, ResponseCache? cache})
      : _client = client,
        _cache = cache;

  static AnimeThemesApi instance = AnimeThemesApi();

  static const String baseUrl = 'https://api.animethemes.moe';
  static const String videoHost = 'https://v.animethemes.moe';
  static const String audioHost = 'https://a.animethemes.moe';
  static const Duration _timeout = Duration(seconds: 12);
  static const Duration _freshTtl = Duration(hours: 6);
  static const Duration _staleTtl = Duration(days: 7);

  final http.Client? _client;
  final ResponseCache? _cache;

  ResponseCache get _store => _cache ?? ResponseCache.instance;

  static const Map<String, String> _headers = {
    'Accept': 'application/json',
    'User-Agent': 'MyWatchList',
  };

  /// Fetches Opening & Ending themes for a MyAnimeList [malId].
  /// Returns `null` if the upstream fails and no cached copy exists.
  Future<AnimeThemesBundle?> fetchByMalId(
    int malId, {
    String? fallbackTitle,
    String? fallbackCover,
    bool forceRefresh = false,
  }) async {
    if (malId <= 0) return null;
    final key = 'animethemes:mal:$malId';
    final uri = Uri.parse(
      '$baseUrl/anime'
      '?filter[has]=resources'
      '&filter[site]=MyAnimeList'
      '&filter[external_id]=$malId'
      '&include=animethemes.song.artists.images,animethemes.animethemeentries.videos.audio,images',
    );
    final raw = await _getJsonCached(key, uri, forceRefresh: forceRefresh);
    if (raw == null) return null;
    return parseAnimeResponse(
      raw,
      malId: malId,
      fallbackTitle: fallbackTitle,
      fallbackCover: fallbackCover,
    );
  }

  /// Fetches an artist's profile, links, and anime themes by AnimeThemes [slug].
  Future<AnimeThemeArtist?> fetchArtist(
    String slug, {
    bool forceRefresh = false,
  }) async {
    final clean = slug.trim();
    if (clean.isEmpty) return null;
    final key = 'animethemes:artist:$clean';
    final uri = Uri.parse(
      '$baseUrl/artist/${Uri.encodeComponent(clean)}'
      '?include=images,resources,songs.animethemes.anime.images,songs.animethemes.animethemeentries.videos.audio',
    );
    final raw = await _getJsonCached(key, uri, forceRefresh: forceRefresh);
    if (raw == null) return null;
    return parseArtistResponse(raw);
  }

  Future<Map<String, dynamic>?> _getJsonCached(
    String key,
    Uri uri, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final hit = await _store.get(key);
      if (hit != null && hit.isFresh(DateTime.now())) {
        return _decodeMap(hit.body);
      }
    }
    try {
      final client = _client ?? http.Client();
      try {
        final resp = await client.get(uri, headers: _headers).timeout(_timeout);
        if (resp.statusCode == 200) {
          final map = _decodeMap(resp.body);
          if (map != null) {
            await _store.put(
              key,
              CachedHttpResponse.fromHttpResponse(
                key: key,
                response: resp,
                storedAt: DateTime.now(),
                freshTtl: _freshTtl,
                staleTtl: _staleTtl,
              ),
            );
            return map;
          }
        }
      } finally {
        if (_client == null) client.close();
      }
    } catch (e) {
      if (kDebugMode) debugPrint('AnimeThemesApi($uri): $e');
    }
    // Serve stale cache on error / 503.
    final stale = await _store.get(key, includeStale: true);
    return stale == null ? null : _decodeMap(stale.body);
  }

  static Map<String, dynamic>? _decodeMap(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  /// Parses `GET /anime?...` JSON into an [AnimeThemesBundle].
  @visibleForTesting
  static AnimeThemesBundle? parseAnimeResponse(
    Map<String, dynamic> json, {
    int? malId,
    String? fallbackTitle,
    String? fallbackCover,
  }) {
    final animeList = json['anime'];
    if (animeList is! List || animeList.isEmpty) return null;
    final first = animeList.first;
    if (first is! Map) return null;
    final anime = Map<String, dynamic>.from(first);

    final animeTitle = (anime['name'] as String?)?.trim().isNotEmpty == true
        ? (anime['name'] as String).trim()
        : (fallbackTitle ?? '');
    final cover = _pickImage(anime['images']) ?? fallbackCover;

    final rawThemes = anime['animethemes'];
    if (rawThemes is! List || rawThemes.isEmpty) {
      return AnimeThemesBundle(
        animeTitle: animeTitle,
        coverUrl: cover,
        openings: const [],
        endings: const [],
      );
    }

    final openings = <AnimeThemeTrack>[];
    final endings = <AnimeThemeTrack>[];
    for (final item in rawThemes) {
      if (item is! Map) continue;
      final track = _parseTheme(
        Map<String, dynamic>.from(item),
        animeTitle: animeTitle,
        animeCover: cover,
        malId: malId,
      );
      if (track == null) continue;
      if (track.isOpening) {
        openings.add(track);
      } else {
        endings.add(track);
      }
    }
    openings.sort((a, b) => a.sequence.compareTo(b.sequence));
    endings.sort((a, b) => a.sequence.compareTo(b.sequence));

    return AnimeThemesBundle(
      animeTitle: animeTitle,
      coverUrl: cover,
      openings: openings,
      endings: endings,
    );
  }

  /// Parses `GET /artist/{slug}?...` JSON into an [AnimeThemeArtist].
  @visibleForTesting
  static AnimeThemeArtist? parseArtistResponse(Map<String, dynamic> json) {
    final raw = json['artist'];
    if (raw is! Map) return null;
    final artist = Map<String, dynamic>.from(raw);
    final id = (artist['id'] as num?)?.toInt() ?? 0;
    final name = (artist['name'] as String?)?.trim() ?? '';
    final slug = (artist['slug'] as String?)?.trim() ?? '';
    final imageUrl = _pickImage(artist['images']);

    final resources = <AnimeThemeLink>[];
    if (artist['resources'] is List) {
      for (final r in artist['resources'] as List) {
        if (r is! Map) continue;
        final link = AnimeThemeLink.fromJson(Map<String, dynamic>.from(r));
        if (link.url.isNotEmpty) resources.add(link);
      }
    }

    final selfStub = AnimeThemeArtist(
      id: id,
      name: name,
      slug: slug,
      imageUrl: imageUrl,
    );

    final tracks = <AnimeThemeTrack>[];
    final seenIds = <int>{};
    if (artist['songs'] is List) {
      for (final s in artist['songs'] as List) {
        if (s is! Map) continue;
        final song = Map<String, dynamic>.from(s);
        final songTitle = (song['title'] as String?)?.trim() ?? '';
        final rawThemes = song['animethemes'];
        if (rawThemes is! List) continue;
        for (final t in rawThemes) {
          if (t is! Map) continue;
          final themeMap = Map<String, dynamic>.from(t);
          final animeMap = themeMap['anime'] is Map
              ? Map<String, dynamic>.from(themeMap['anime'] as Map)
              : const <String, dynamic>{};
          final track = _parseTheme(
            themeMap,
            animeTitle: (animeMap['name'] as String?)?.trim() ?? '',
            animeCover: _pickImage(animeMap['images']),
            overrideSongTitle: songTitle,
            overrideArtists: [selfStub],
          );
          if (track != null && seenIds.add(track.id)) {
            tracks.add(track);
          }
        }
      }
    }

    return AnimeThemeArtist(
      id: id,
      name: name,
      slug: slug,
      imageUrl: imageUrl,
      resources: resources,
      themes: tracks,
    );
  }

  static AnimeThemeTrack? _parseTheme(
    Map<String, dynamic> theme, {
    required String animeTitle,
    String? animeCover,
    int? malId,
    String? overrideSongTitle,
    List<AnimeThemeArtist>? overrideArtists,
  }) {
    final id = (theme['id'] as num?)?.toInt() ?? 0;
    final type = ((theme['type'] as String?) ?? 'OP').toUpperCase();
    final sequence = (theme['sequence'] as num?)?.toInt() ?? 1;
    final slug = (theme['slug'] as String?)?.trim() ?? '$type$sequence';

    final song = theme['song'] is Map
        ? Map<String, dynamic>.from(theme['song'] as Map)
        : const <String, dynamic>{};
    final songTitle = (overrideSongTitle?.isNotEmpty == true)
        ? overrideSongTitle!
        : ((song['title'] as String?)?.trim() ?? slug);

    final artists = overrideArtists ?? _parseArtists(song['artists']);
    final entries = _parseEntries(theme['animethemeentries']);

    return AnimeThemeTrack(
      id: id,
      animeTitle: animeTitle,
      animeCoverUrl: animeCover,
      malId: malId,
      type: type,
      sequence: sequence,
      slug: slug,
      songTitle: songTitle,
      artists: artists,
      entries: entries,
    );
  }

  static List<AnimeThemeArtist> _parseArtists(dynamic raw) {
    if (raw is! List) return const [];
    final out = <AnimeThemeArtist>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final a = Map<String, dynamic>.from(item);
      final name = (a['name'] as String?)?.trim() ?? '';
      if (name.isEmpty) continue;
      out.add(AnimeThemeArtist(
        id: (a['id'] as num?)?.toInt() ?? 0,
        name: name,
        slug: (a['slug'] as String?)?.trim() ?? '',
        imageUrl: _pickImage(a['images']),
      ));
    }
    return out;
  }

  static List<AnimeThemeEntry> _parseEntries(dynamic raw) {
    if (raw is! List) return const [];
    final out = <AnimeThemeEntry>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final e = Map<String, dynamic>.from(item);
      final videos = e['videos'];
      String? videoUrl;
      String? audioUrl;
      if (videos is List && videos.isNotEmpty) {
        final v = videos.first;
        if (v is Map) {
          videoUrl = _resolveStreamUrl(
            v['link'] as String?,
            v['basename'] as String?,
            videoHost,
          );
          final audio = v['audio'];
          if (audio is Map) {
            audioUrl = _resolveStreamUrl(
              audio['link'] as String?,
              audio['basename'] as String?,
              audioHost,
            );
          }
        }
      }
      out.add(AnimeThemeEntry(
        version: (e['version'] as num?)?.toInt() ?? 1,
        episodes: (e['episodes'] as String?)?.trim(),
        nsfw: e['nsfw'] == true,
        spoiler: e['spoiler'] == true,
        notes: (e['notes'] as String?)?.trim(),
        videoUrl: videoUrl,
        audioUrl: audioUrl,
      ));
    }
    return out;
  }

  static String? _resolveStreamUrl(
    String? link,
    String? basename,
    String host,
  ) {
    final l = link?.trim();
    if (l != null && (l.startsWith('https://') || l.startsWith('http://'))) {
      return l;
    }
    final b = basename?.trim();
    if (b != null && b.isNotEmpty) {
      return '$host/$b';
    }
    return null;
  }

  static String? _pickImage(dynamic raw) {
    if (raw is! List || raw.isEmpty) return null;
    String? fallback;
    for (final item in raw) {
      if (item is! Map) continue;
      final link = (item['link'] as String?)?.trim();
      if (link == null || link.isEmpty) continue;
      final facet = (item['facet'] as String?)?.toLowerCase();
      if (facet == 'large cover' || facet == 'small cover') return link;
      fallback ??= link;
    }
    return fallback;
  }
}
