import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The AniList search's own memory, on the device: the last searches and the titles last
/// opened from it, under AniList keys (the MyAnimeList and Simkl searches keep their own).
class AnilistSearchHistory {
  AnilistSearchHistory({Future<SharedPreferences> Function()? prefs})
      : _prefs = prefs ?? SharedPreferences.getInstance;

  static AnilistSearchHistory instance = AnilistSearchHistory();

  static const String queriesKey = 'anilist_search_queries_v1';
  static const String recentKey = 'anilist_search_recent_v1';
  static const int maxQueries = 12;
  static const int maxRecent = 20;

  final Future<SharedPreferences> Function() _prefs;

  /// Newest first.
  final ValueNotifier<List<String>> queries = ValueNotifier(const []);

  /// Newest first, anime and manga mixed.
  final ValueNotifier<List<AnilistMedia>> recent = ValueNotifier(const []);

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

  /// [media] was opened from the search: first of the recent titles.
  Future<void> addRecent(AnilistMedia media) async {
    await load();
    final next = [media, ...recent.value.where((m) => m.id != media.id)];
    recent.value = List.unmodifiable(next.take(maxRecent));
    await _saveRecent();
  }

  Future<void> removeRecent(int id) async {
    await load();
    recent.value = List.unmodifiable(recent.value.where((m) => m.id != id));
    await _saveRecent();
  }

  /// Forgets the recent titles ([category] `anime` or `manga`: only those).
  Future<void> clearRecent({String? category}) async {
    recent.value = category == null
        ? const []
        : List.unmodifiable(recent.value.where((m) => m.category != category));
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
  static Map<String, Object?> toJson(AnilistMedia m) => {
        'id': m.id,
        'category': m.category,
        'title': m.title,
        if (m.coverUrl != null) 'cover': m.coverUrl,
        if (m.format != null) 'format': m.format,
        if (m.seasonYear != null) 'year': m.seasonYear,
        if (m.score != null) 'score': m.score,
      };

  @visibleForTesting
  static AnilistMedia? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    if (id is! int || title is! String) return null;
    final score = raw['score'];
    return AnilistMedia(
      id: id,
      category: raw['category'] == 'manga' ? 'manga' : 'anime',
      title: title,
      coverUrl: raw['cover'] as String?,
      format: raw['format'] as String?,
      seasonYear: raw['year'] as int?,
      score: score is num ? score.toDouble() : null,
    );
  }
}
