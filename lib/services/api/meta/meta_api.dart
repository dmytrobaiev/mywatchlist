import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

/// One episode from MyWatchList's metadata API (TMDB, else Cinemeta), numbered like the
/// tracker entry.
@immutable
class MetaEpisode {
  final int number;

  /// Title in the app's language, English when it has none; null when unknown.
  final String? title;
  final String? overview;
  final String? thumbnail;
  final DateTime? released;

  const MetaEpisode({
    required this.number,
    this.title,
    this.overview,
    this.thumbnail,
    this.released,
  });

  static MetaEpisode? fromJson(Object? json) {
    if (json is! Map) return null;
    final number = json['number'];
    if (number is! int || number < 1) return null;
    String? text(String key) {
      final v = json[key];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    final released = text('released');
    return MetaEpisode(
      number: number,
      title: text('title'),
      overview: text('overview'),
      thumbnail: text('thumbnail'),
      released: released == null ? null : DateTime.tryParse(released),
    );
  }
}

/// One transparent logo of a show; [language] is a 2-letter code ("en", "ja") or null.
@immutable
class MetaLogo {
  final String url;
  final String? language;
  const MetaLogo(this.url, this.language);
}

/// Pictures of a show from the metadata API: its logos (best first in each language)
/// and its wide banner.
@immutable
class MetaArt {
  final List<MetaLogo> logos;
  final String? background;

  const MetaArt({this.logos = const [], this.background});

  static const empty = MetaArt();

  /// Flutter cannot draw SVG; TMDB serves the same logo as a PNG under the `.png` name (older
  /// API answers, still in the CDN cache, give the `.svg` one).
  static String drawableUrl(String url) =>
      url.contains('image.tmdb.org') ? url.replaceFirst(RegExp(r'\.svg$', caseSensitive: false), '.png') : url;

  /// TheTVDB writes 3-letter codes ("eng", "jpn"), TMDB 2-letter ones.
  static String? _lang(Object? code) {
    if (code is! String || code.isEmpty) return null;
    return switch (code.toLowerCase()) { 'eng' => 'en', 'jpn' => 'ja', final c => c };
  }

  static MetaArt fromJson(Object? json) {
    if (json is! Map) return empty;
    final logos = <MetaLogo>[];
    final list = json['logos'];
    if (list is List) {
      for (final l in list) {
        final url = l is Map ? l['url'] : null;
        if (url is String && url.isNotEmpty) logos.add(MetaLogo(drawableUrl(url), _lang(l['language'])));
      }
    }
    final bg = json['background'];
    return MetaArt(logos: logos, background: bg is String && bg.isNotEmpty ? bg : null);
  }

  /// The one logo to show for a title language: the language's best logo (English for
  /// romaji), else the English one, else one without a language (TMDB leaves some Latin or
  /// textless logos untagged), else none (the title stays text). The API lists TMDB's logos
  /// first, each language by vote, then TheTVDB's by score.
  String? logoFor(String language) {
    for (final lang in <String?>{language, 'en', null}) {
      for (final l in logos) {
        if (l.language == lang) return l.url;
      }
    }
    return null;
  }
}

/// One version of an opening or ending (v1, v2 with other pictures or episodes).
@immutable
class MetaThemeVersion {
  final int version;

  /// Episodes it plays in, as AnimeThemes writes them ("1-12, 14").
  final String? episodes;
  final bool spoiler;
  final bool nsfw;

  /// WebM video (creditless when [creditless]) and its OGG soundtrack.
  final String video;
  final String? audio;
  final bool creditless;

  const MetaThemeVersion({
    required this.version,
    required this.video,
    this.episodes,
    this.spoiler = false,
    this.nsfw = false,
    this.audio,
    this.creditless = false,
  });

  /// What to listen to: the soundtrack, else the video's sound.
  String get listenUrl => audio ?? video;

  static MetaThemeVersion? fromJson(Object? json) {
    if (json is! Map) return null;
    final video = json['video'];
    if (video is! String || video.isEmpty) return null;
    final audio = json['audio'];
    final episodes = json['episodes'];
    return MetaThemeVersion(
      version: json['version'] is int ? json['version'] as int : 1,
      video: video,
      audio: audio is String && audio.isNotEmpty ? audio : null,
      episodes: episodes is String && episodes.isNotEmpty ? episodes : null,
      spoiler: json['spoiler'] == true,
      nsfw: json['nsfw'] == true,
      creditless: json['creditless'] == true,
    );
  }
}

/// An opening (`OP`), ending (`ED`) or insert song (`IN`) of a show, from AnimeThemes.
@immutable
class MetaTheme {
  /// "OP1", "ED2".
  final String slug;
  final String type;
  final int sequence;
  final String? title;
  final List<String> artists;
  final List<MetaThemeVersion> versions;

  /// The song's cover (Deezer or iTunes album art), else the artist's picture; null when
  /// neither is known.
  final String? cover;

  const MetaTheme({
    required this.slug,
    required this.type,
    required this.versions,
    this.sequence = 1,
    this.title,
    this.artists = const [],
    this.cover,
  });

  bool get isOpening => type == 'OP';
  bool get isEnding => type == 'ED';

  /// The version played: the first one.
  MetaThemeVersion get main => versions.first;

  /// Combined episode range across every version of this theme (e.g.
  /// `["1-7", "8", "9-"]` → `"1-"`, `["1-3", "5", "6-10"]` → `"1-3, 5-10"`).
  String? get episodes => mergeEpisodeRanges(
        [for (final v in versions) if (v.episodes != null) v.episodes!],
      );

  /// Merges AnimeThemes episode range strings from multiple versions of a song.
  static String? mergeEpisodeRanges(List<String> ranges) {
    final nonEmpty =
        ranges.map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (nonEmpty.isEmpty) return null;
    if (nonEmpty.length == 1) return nonEmpty.first;

    final intervals = <({int start, int? end})>[];
    final extras = <String>[];
    final singleRe = RegExp(r'^(\d+)$');
    final closedRe = RegExp(r'^(\d+)\s*-\s*(\d+)$');
    final openRe = RegExp(r'^(\d+)\s*-\s*$');

    for (final raw in nonEmpty) {
      for (final part in raw.split(',')) {
        final token = part.trim();
        if (token.isEmpty) continue;
        if (singleRe.firstMatch(token) case final m?) {
          final n = int.parse(m.group(1)!);
          intervals.add((start: n, end: n));
        } else if (closedRe.firstMatch(token) case final m?) {
          final a = int.parse(m.group(1)!);
          final b = int.parse(m.group(2)!);
          intervals.add((start: a <= b ? a : b, end: a <= b ? b : a));
        } else if (openRe.firstMatch(token) case final m?) {
          final a = int.parse(m.group(1)!);
          intervals.add((start: a, end: null));
        } else if (!extras.contains(token)) {
          extras.add(token);
        }
      }
    }

    if (intervals.isEmpty && extras.isEmpty) return null;
    intervals.sort((a, b) {
      final cmp = a.start.compareTo(b.start);
      if (cmp != 0) return cmp;
      if (a.end == null && b.end == null) return 0;
      if (a.end == null) return 1;
      if (b.end == null) return -1;
      return a.end!.compareTo(b.end!);
    });

    final merged = <({int start, int? end})>[];
    for (final item in intervals) {
      if (merged.isEmpty) {
        merged.add(item);
        continue;
      }
      final last = merged.last;
      if (last.end == null) continue;
      if (item.start <= last.end! + 1) {
        final nextEnd = item.end == null
            ? null
            : (item.end! > last.end! ? item.end! : last.end!);
        merged[merged.length - 1] = (start: last.start, end: nextEnd);
      } else {
        merged.add(item);
      }
    }

    final parts = <String>[
      for (final r in merged)
        if (r.end == null)
          '${r.start}-'
        else if (r.end == r.start)
          '${r.start}'
        else
          '${r.start}-${r.end}',
      ...extras,
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }

  /// Hidden until tapped when every version is marked as a spoiler.
  bool get spoiler => versions.every((v) => v.spoiler);

  String get artistLine => artists.join(', ');

  static MetaTheme? fromJson(Object? json) {
    if (json is! Map) return null;
    final versions = json['versions'];
    final list = versions is List
        ? versions.map(MetaThemeVersion.fromJson).whereType<MetaThemeVersion>().toList()
        : const <MetaThemeVersion>[];
    final slug = json['slug'];
    final type = json['type'];
    if (list.isEmpty || slug is! String || type is! String) return null;
    final title = json['title'];
    final artists = json['artists'];
    final cover = json['cover'];
    return MetaTheme(
      cover: cover is String && cover.isNotEmpty ? cover : null,
      slug: slug,
      type: type,
      sequence: json['sequence'] is int ? json['sequence'] as int : 1,
      title: title is String && title.isNotEmpty ? title : null,
      artists: artists is List ? artists.whereType<String>().toList() : const [],
      versions: list,
    );
  }

  static List<MetaTheme> listFromJson(Object? json) {
    final list = json is Map ? json['themes'] : null;
    if (list is! List) return const [];
    return list.map(fromJson).whereType<MetaTheme>().toList();
  }
}

/// Client of MyWatchList's metadata API (`meta.mywatchlist.goddivor.dev`): pictures and
/// episodes of a show from its tracker id. No key: the API holds them. Answers are kept for
/// the session; a failure gives an empty answer, never an error.
class MetaApi {
  MetaApi._();

  static const host = 'meta.mywatchlist.goddivor.dev';

  /// Replaced in tests.
  @visibleForTesting
  static http.Client Function()? client;

  static final http.Client _sharedClient = http.Client();

  static final Map<String, Future<Map<int, MetaEpisode>>> _episodes = {};
  static final Map<String, Map<int, MetaEpisode>> _episodesResolved = {};
  static final Map<String, Future<MetaArt>> _art = {};
  static final Map<String, MetaArt> _artResolved = {};
  static final Map<String, Future<List<MetaTheme>?>> _themes = {};

  /// The app's language as the API reads it ("fr", "pt-BR").
  static String get language {
    final parts = Intl.getCurrentLocale().split(RegExp('[_-]'));
    final lang = parts.first.toLowerCase();
    if (!RegExp(r'^[a-z]{2}$').hasMatch(lang)) return 'en';
    if (parts.length > 1 && RegExp(r'^[A-Za-z]{2}$').hasMatch(parts[1])) {
      return '$lang-${parts[1].toUpperCase()}';
    }
    return lang;
  }

  /// Synchronously returns cached episodes for [malId] when already resolved
  /// this session, or null when not yet loaded.
  static Map<int, MetaEpisode>? peekMalEpisodes(int malId) =>
      _episodesResolved['mal:$malId:$language'];

  /// Episodes of a MyAnimeList anime by number; empty when the API knows none.
  static Future<Map<int, MetaEpisode>> malEpisodes(int malId) =>
      episodes('mal', malId);

  /// Episodes by number for a tracker id (`mal`, `anilist`, `kitsu`, `simkl`).
  static Future<Map<int, MetaEpisode>> episodes(String base, int id) {
    final lang = language;
    final key = '$base:$id:$lang';
    final cached = _episodes[key];
    if (cached != null) return cached;
    final future = _loadEpisodes(base, id, lang);
    _episodes[key] = future;
    // A failure is not kept: the next opening tries again.
    future.then((map) {
      if (map.isEmpty) {
        _episodes.remove(key);
      } else {
        _episodesResolved[key] = map;
      }
    });
    return future;
  }

  /// Logos and banner of a MyAnimeList anime; [MetaArt.empty] when the API has none.
  /// Openings and endings of a MyAnimeList anime (AnimeThemes); an empty list when it has
  /// none, null when the API does not answer (not kept: the next page asks again).
  static Future<List<MetaTheme>?> malThemes(int malId) {
    final key = 'mal:$malId';
    final cached = _themes[key];
    if (cached != null) return cached;
    final future = _getJson('/themes/mal/$malId', {})
        .then((body) => body is Map ? MetaTheme.listFromJson(body) : null);
    _themes[key] = future;
    future.then((list) {
      if (list == null) _themes.remove(key);
    });
    return future;
  }

  /// Synchronously returns cached art for [malId] when already resolved this
  /// session, or null when not yet loaded.
  static MetaArt? peekMalArt(int malId) => _artResolved['mal:$malId'];

  static Future<MetaArt> malArt(int malId) {
    final key = 'mal:$malId';
    final cached = _art[key];
    if (cached != null) return cached;
    final future = _getJson('/art/mal/$malId', {}).then(MetaArt.fromJson);
    _art[key] = future;
    future.then((art) {
      if (art.logos.isEmpty && art.background == null) {
        _art.remove(key);
      } else {
        _artResolved[key] = art;
      }
    });
    return future;
  }

  static Future<Object?> _getJson(String path, Map<String, String> query) async {
    final uri = Uri.https(host, path, query.isEmpty ? null : query);
    final custom = client?.call();
    final c = custom ?? _sharedClient;
    try {
      final res = await c.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      return jsonDecode(utf8.decode(res.bodyBytes));
    } catch (e) {
      if (kDebugMode) debugPrint('MetaApi: $uri: $e');
      return null;
    } finally {
      custom?.close();
    }
  }

  static Future<Map<int, MetaEpisode>> _loadEpisodes(String base, int id, String lang) async {
    final body = await _getJson('/episodes/$base/$id', {'lang': lang});
    final list = body is Map ? body['episodes'] : null;
    if (list is! List) return const {};
    return {
      for (final e in list.map(MetaEpisode.fromJson).whereType<MetaEpisode>()) e.number: e,
    };
  }

  /// Clears in-memory session caches (called by NavigationMemory on idle/sign-out and tests).
  static void clearCache() {
    _episodes.clear();
    _episodesResolved.clear();
    _art.clear();
    _artResolved.clear();
    _themes.clear();
  }
}
