import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Simkl search's own memory: the last searches and the titles last opened from it, kept
/// under Simkl keys (MyAnimeList's search history is another store).
class SimklSearchHistory {
  SimklSearchHistory({Future<SharedPreferences> Function()? prefs})
      : _prefs = prefs ?? SharedPreferences.getInstance;

  static SimklSearchHistory instance = SimklSearchHistory();

  static const String queriesKey = 'simkl_search_queries';
  static const String recentKey = 'simkl_search_recent';
  static const int maxQueries = 12;
  static const int maxRecent = 20;

  final Future<SharedPreferences> Function() _prefs;

  /// Newest first.
  final ValueNotifier<List<String>> queries = ValueNotifier(const []);

  /// Newest first, every catalogue mixed.
  final ValueNotifier<List<SimklMedia>> recent = ValueNotifier(const []);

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
            if (_fromJson(item) case final m?) m,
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
  Future<void> addRecent(SimklMedia media) async {
    await load();
    final next = [media, ...recent.value.where((m) => m.simklId != media.simklId)];
    recent.value = List.unmodifiable(next.take(maxRecent));
    await _saveRecent();
  }

  Future<void> removeRecent(int simklId) async {
    await load();
    recent.value = List.unmodifiable(recent.value.where((m) => m.simklId != simklId));
    await _saveRecent();
  }

  Future<void> clearRecent() async {
    recent.value = const [];
    await _saveRecent();
  }

  Future<void> _saveQueries() async {
    try {
      await (await _prefs()).setStringList(queriesKey, queries.value);
    } catch (_) {}
  }

  Future<void> _saveRecent() async {
    try {
      await (await _prefs()).setString(recentKey, jsonEncode([for (final m in recent.value) _toJson(m)]));
    } catch (_) {}
  }

  static Map<String, Object?> _toJson(SimklMedia m) => {
        'id': m.simklId,
        'kind': m.kind.name,
        'title': m.title,
        if (m.slug != null) 'slug': m.slug,
        if (m.posterUrl != null) 'poster': m.posterUrl,
        if (m.year != null) 'year': m.year,
        if (m.rating != null) 'rating': m.rating,
        if (m.animeType != null) 'type': m.animeType,
      };

  static SimklMedia? _fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    if (id is! int || title is! String) return null;
    final rating = raw['rating'];
    return SimklMedia(
      simklId: id,
      kind: SimklKind.values.where((k) => k.name == raw['kind']).firstOrNull ?? SimklKind.anime,
      title: title,
      slug: raw['slug'] as String?,
      posterUrl: raw['poster'] as String?,
      year: raw['year'] as int?,
      rating: rating is num ? rating.toDouble() : null,
      animeType: raw['type'] as String?,
    );
  }
}
