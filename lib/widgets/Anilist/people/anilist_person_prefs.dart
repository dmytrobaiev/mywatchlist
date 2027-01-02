import 'package:shared_preferences/shared_preferences.dart';

/// The grid / list choice of the AniList people pages' title lists, kept across pages and
/// launches (read once, then from memory).
class AnilistPersonPrefs {
  AnilistPersonPrefs._();

  static const String key = 'anilist_person_titles_grid';

  /// The last known choice (grid by default, like MAL's person page).
  static bool grid = true;
  static bool _loaded = false;

  static Future<bool> load() async {
    if (_loaded) return grid;
    try {
      grid = (await SharedPreferences.getInstance()).getBool(key) ?? grid;
    } catch (_) {}
    _loaded = true;
    return grid;
  }

  static Future<void> save(bool value) async {
    grid = value;
    _loaded = true;
    try {
      await (await SharedPreferences.getInstance()).setBool(key, value);
    } catch (_) {}
  }
}
