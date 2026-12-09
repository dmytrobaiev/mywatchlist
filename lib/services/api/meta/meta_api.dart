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

/// Client of MyWatchList's metadata API (`meta.mywatchlist.goddivor.dev`): pictures and
/// episodes of a show from its tracker id. No key: the API holds them. Answers are kept for
/// the session; a failure gives an empty answer, never an error.
class MetaApi {
  MetaApi._();

  static const host = 'meta.mywatchlist.goddivor.dev';

  /// Replaced in tests.
  @visibleForTesting
  static http.Client Function() client = http.Client.new;

  static final Map<String, Future<Map<int, MetaEpisode>>> _episodes = {};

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
      if (map.isEmpty) _episodes.remove(key);
    });
    return future;
  }

  static Future<Map<int, MetaEpisode>> _loadEpisodes(
      String base, int id, String lang) async {
    final uri = Uri.https(host, '/episodes/$base/$id', {'lang': lang});
    final c = client();
    try {
      final res = await c.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return const {};
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      final list = body is Map ? body['episodes'] : null;
      if (list is! List) return const {};
      return {
        for (final e in list.map(MetaEpisode.fromJson).whereType<MetaEpisode>())
          e.number: e,
      };
    } catch (e) {
      if (kDebugMode) debugPrint('MetaApi: $uri: $e');
      return const {};
    } finally {
      c.close();
    }
  }

  @visibleForTesting
  static void clearCache() => _episodes.clear();
}
