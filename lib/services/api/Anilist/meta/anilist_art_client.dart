import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

/// One transparent title logo; [language] is a 2-letter code (`en`, `ja`) or null.
@immutable
class AnilistLogo {
  final String url;
  final String? language;
  const AnilistLogo(this.url, this.language);
}

/// The title logos of an AniList title, from the metadata API (`/art/anilist/{id}`). Only
/// the logos are read: the AniList app takes every other picture from AniList.
@immutable
class AnilistLogoArt {
  final List<AnilistLogo> logos;
  const AnilistLogoArt([this.logos = const []]);

  static const empty = AnilistLogoArt();

  bool get isEmpty => logos.isEmpty;

  static String? _lang(Object? code) {
    if (code is! String || code.isEmpty) return null;
    return switch (code.toLowerCase()) { 'eng' => 'en', 'jpn' => 'ja', final c => c };
  }

  /// Flutter cannot draw SVG; TMDB serves the same logo as a PNG.
  static String _drawable(String url) =>
      url.contains('image.tmdb.org') ? url.replaceFirst(RegExp(r'\.svg$', caseSensitive: false), '.png') : url;

  /// `logos: [{url, language}]` and / or `logo` (a URL or `{url, language}`).
  static AnilistLogoArt fromJson(Object? json) {
    if (json is! Map) return empty;
    final out = <AnilistLogo>[];
    final seen = <String>{};
    void add(Object? l) {
      String? url;
      Object? lang;
      if (l is String) {
        url = l;
      } else if (l is Map && l['url'] is String) {
        url = l['url'] as String;
        lang = l['language'];
      }
      if (url == null || url.isEmpty) return;
      final drawable = _drawable(url);
      if (seen.add(drawable)) out.add(AnilistLogo(drawable, _lang(lang)));
    }

    final list = json['logos'];
    if (list is List) list.forEach(add);
    add(json['logo']);
    return AnilistLogoArt(List.unmodifiable(out));
  }

  /// The logo for a title language (`en` for romaji and English): that language's best one,
  /// else the English one, else one without a language, else none.
  String? logoFor(String language) {
    for (final lang in <String?>{language, 'en', null}) {
      for (final l in logos) {
        if (l.language == lang) return l.url;
      }
    }
    return null;
  }
}

typedef AnilistArtFetch = Future<http.Response> Function(Uri uri);

/// The AniList app's only client of the metadata API: the title logos of `/art/anilist/{id}`
/// in the app's language. Answers are kept for the session (a failure is asked again next
/// time); a failure gives no logo, never an error.
class AnilistArtClient {
  AnilistArtClient({AnilistArtFetch? fetch, String Function()? language, this.host = defaultHost})
      : _fetch = fetch ?? _defaultFetch,
        _language = language ?? _appLanguage;

  static const String defaultHost = 'meta.mywatchlist.goddivor.dev';

  /// The shared client; tests replace it.
  static AnilistArtClient instance = AnilistArtClient();

  final AnilistArtFetch _fetch;
  final String Function() _language;
  final String host;

  final Map<String, AnilistLogoArt> _done = {};
  final Map<String, Future<AnilistLogoArt>> _running = {};

  /// Number of network requests made (tests).
  @visibleForTesting
  int requests = 0;

  static final http.Client _client = http.Client();

  static Future<http.Response> _defaultFetch(Uri uri) => _client.get(uri).timeout(const Duration(seconds: 12));

  /// The app's language as the API reads it (`fr`, `pt-BR`).
  static String _appLanguage() {
    final parts = Intl.getCurrentLocale().split(RegExp('[_-]'));
    final lang = parts.first.toLowerCase();
    if (!RegExp(r'^[a-z]{2}$').hasMatch(lang)) return 'en';
    if (parts.length > 1 && RegExp(r'^[A-Za-z]{2}$').hasMatch(parts[1])) return '$lang-${parts[1].toUpperCase()}';
    return lang;
  }

  String get language => _language();

  String _key(int id) => '$id|$language';

  /// The logos when already loaded this session (no request).
  AnilistLogoArt? peek(int id) => _done[_key(id)];

  /// The logos of AniList title [id]; [force] asks again.
  Future<AnilistLogoArt> logos(int id, {bool force = false}) {
    final key = _key(id);
    if (force) _done.remove(key);
    final known = _done[key];
    if (known != null) return Future.value(known);
    return _running[key] ??= _load(id, key).whenComplete(() {
      _running.remove(key); // a block: returning the removed future would wait on itself
    });
  }

  Future<AnilistLogoArt> _load(int id, String key) async {
    requests++;
    try {
      final res = await _fetch(Uri.https(host, '/art/anilist/$id', {'lang': key.split('|').last}));
      if (res.statusCode != 200) return AnilistLogoArt.empty;
      final art = AnilistLogoArt.fromJson(jsonDecode(utf8.decode(res.bodyBytes)));
      _done[key] = art;
      while (_done.length > 200) {
        _done.remove(_done.keys.first);
      }
      return art;
    } catch (e) {
      if (kDebugMode) debugPrint('AnilistArtClient: $id: $e');
      return AnilistLogoArt.empty;
    }
  }

  /// Forgets every answer (sign-out, tests).
  void clear() {
    _done.clear();
    _running.clear();
  }
}
