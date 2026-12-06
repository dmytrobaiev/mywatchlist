import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Recent search queries scoped strictly to Simkl (`simkl_search_history_v1`),
/// isolated from MAL, AniList, and Kitsu search histories.
class SimklSearchHistory extends ChangeNotifier {
  SimklSearchHistory({
    this.key = storageKey,
    this.maxEntries = defaultMaxEntries,
    Future<SharedPreferences> Function()? prefsProvider,
  }) : _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  /// SharedPreferences key scoped to Simkl search history.
  static const String storageKey = 'simkl_search_history_v1';

  /// Maximum number of recent queries retained.
  static const int defaultMaxEntries = 10;

  /// Shared instance used by Simkl search screens.
  static SimklSearchHistory instance = SimklSearchHistory();

  final String key;
  final int maxEntries;
  final Future<SharedPreferences> Function() _prefsProvider;

  List<String> _queries = const [];
  bool _loaded = false;
  bool _disposed = false;

  /// Recent queries, newest first.
  List<String> get queries => List.unmodifiable(_queries);

  /// Whether history has been loaded from storage at least once.
  bool get loaded => _loaded;

  /// Loads stored queries from [SharedPreferences].
  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    final prefs = await _prefsProvider();
    if (_disposed) return;
    final raw = prefs.getStringList(key) ?? const <String>[];
    _queries = _normalize(raw);
    _loaded = true;
    _notify();
  }

  /// Records [query] at the top of recent history, deduplicating case-insensitively.
  Future<void> add(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    if (!_loaded) await load();
    if (_disposed) return;
    final lower = trimmed.toLowerCase();
    final next = <String>[
      trimmed,
      for (final existing in _queries)
        if (existing.toLowerCase() != lower) existing,
    ];
    _queries = next.length > maxEntries ? next.sublist(0, maxEntries) : next;
    _notify();
    final prefs = await _prefsProvider();
    await prefs.setStringList(key, _queries);
  }

  /// Removes a single [query] from history.
  Future<void> remove(String query) async {
    if (!_loaded) await load();
    if (_disposed) return;
    final lower = query.trim().toLowerCase();
    final next = [
      for (final existing in _queries)
        if (existing.toLowerCase() != lower) existing,
    ];
    if (next.length == _queries.length) return;
    _queries = next;
    _notify();
    final prefs = await _prefsProvider();
    await prefs.setStringList(key, _queries);
  }

  /// Clears all saved Simkl search history.
  Future<void> clear() async {
    _loaded = true;
    if (_queries.isNotEmpty) {
      _queries = const [];
      _notify();
    }
    final prefs = await _prefsProvider();
    await prefs.remove(key);
  }

  /// Resets the in-memory cache so the next [load] reads fresh storage (test helper).
  @visibleForTesting
  void resetCache() {
    _loaded = false;
    _queries = const [];
  }

  List<String> _normalize(List<String> raw) {
    final seen = <String>{};
    final out = <String>[];
    for (final item in raw) {
      final trimmed = item.trim();
      if (trimmed.isEmpty) continue;
      if (seen.add(trimmed.toLowerCase())) {
        out.add(trimmed);
        if (out.length >= maxEntries) break;
      }
    }
    return out;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
