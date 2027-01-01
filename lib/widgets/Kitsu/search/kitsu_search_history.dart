import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Kitsu search's own memory, on the device: the last searches and the titles last opened
/// from it, under Kitsu keys (the MyAnimeList, AniList and Simkl searches keep their own).
class KitsuSearchHistory {
  KitsuSearchHistory({Future<SharedPreferences> Function()? prefs}) : _prefs = prefs ?? SharedPreferences.getInstance;

  static KitsuSearchHistory instance = KitsuSearchHistory();

  static const String queriesKey = 'kitsu_search_queries_v1';
  static const String recentKey = 'kitsu_search_recent_v1';
  static const int maxQueries = 12;
  static const int maxRecent = 20;

  final Future<SharedPreferences> Function() _prefs;

  /// Newest first.
  final ValueNotifier<List<String>> queries = ValueNotifier(const []);

  /// Newest first, anime and manga mixed.
  final ValueNotifier<List<KitsuMedia>> recent = ValueNotifier(const []);

  Future<void>? _loading;

  /// Reads the saved history once.
  Future<void> load() => _loading ??= _read();

  Future<void> _read() async {
    try {
      final p = await _prefs();
      queries.value = List.unmodifiable(p.getStringList(queriesKey) ?? const <String>[]);
      final raw = p.getString(recentKey);
      final list = raw == null ? null : jsonDecode(raw);
      if (list is List) {
        recent.value = List.unmodifiable([
          for (final item in list)
            if (fromJson(item) case final m?) m,
        ]);
      }
    } catch (_) {
      // Nothing saved, or an unreadable value: an empty history.
    }
  }

  Future<void> addQuery(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    await load();
    final next = [q, ...queries.value.where((e) => e.toLowerCase() != q.toLowerCase())];
    queries.value = List.unmodifiable(next.take(maxQueries));
    await _saveQueries();
  }

  Future<void> removeQuery(String query) async {
    await load();
    queries.value = List.unmodifiable(queries.value.where((e) => e != query));
    await _saveQueries();
  }

  Future<void> clearQueries() async {
    queries.value = const [];
    await _saveQueries();
  }

  static bool _same(KitsuMedia a, KitsuMedia b) => a.id == b.id && a.isAnime == b.isAnime;

  /// [media] was opened from the search: first of the recent titles.
  Future<void> addRecent(KitsuMedia media) async {
    await load();
    final next = [media, ...recent.value.where((m) => !_same(m, media))];
    recent.value = List.unmodifiable(next.take(maxRecent));
    await _saveRecent();
  }

  Future<void> removeRecent(KitsuMedia media) async {
    await load();
    recent.value = List.unmodifiable(recent.value.where((m) => !_same(m, media)));
    await _saveRecent();
  }

  /// Forgets the recent titles ([isAnime] given: only the anime, or only the manga).
  Future<void> clearRecent({bool? isAnime}) async {
    recent.value =
        isAnime == null ? const [] : List.unmodifiable(recent.value.where((m) => m.isAnime != isAnime));
    await _saveRecent();
  }

  Future<void> _saveQueries() async {
    try {
      await (await _prefs()).setStringList(queriesKey, queries.value);
    } catch (_) {}
  }

  Future<void> _saveRecent() async {
    try {
      await (await _prefs()).setString(recentKey, jsonEncode([for (final m in recent.value) toJson(m)]));
    } catch (_) {}
  }

  @visibleForTesting
  static Map<String, Object?> toJson(KitsuMedia m) => {
        'id': m.id,
        'anime': m.isAnime,
        'title': m.title,
        if (m.largePosterUrl ?? m.posterUrl case final poster?) 'poster': poster,
        if (m.subtype != null) 'subtype': m.subtype,
        if (m.meanScore != null) 'score': m.meanScore,
        if (m.userCount > 0) 'users': m.userCount,
        if (m.total > 0) 'total': m.total,
      };

  @visibleForTesting
  static KitsuMedia? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    if (id is! int || title is! String) return null;
    final score = raw['score'];
    final poster = raw['poster'];
    return KitsuMedia(
      id: id,
      isAnime: raw['anime'] != false,
      title: title,
      posterUrl: poster is String ? poster : null,
      largePosterUrl: poster is String ? poster : null,
      subtype: raw['subtype'] is String ? raw['subtype'] as String : null,
      meanScore: score is num ? score.toDouble() : null,
      userCount: raw['users'] is int ? raw['users'] as int : 0,
      total: raw['total'] is int ? raw['total'] as int : 0,
    );
  }
}
