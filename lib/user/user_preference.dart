import 'package:shared_preferences/shared_preferences.dart';

// The timezone of airing times is `Preferences.content.timezone`; its enum is re-exported here.
export 'package:mywatchlist/user/preferences/content_preferences.dart' show TimezonePref;

/// Device settings (first launch, cross-tracker sync). Preferences live in
/// `lib/user/preferences/` and language / theme in `LanguageBloc` / `ThemeBloc`.
class UserPreference {
  static const String _keyFirstTime = "first_time";
  static const String _keyCrossTracker = "cross_tracker_enabled";

  final Future<SharedPreferences> _prefs = SharedPreferences.getInstance();

  Future<bool> isFirstTime() async {
    final prefs = await _prefs;
    return prefs.getBool(_keyFirstTime) ?? true;
  }

  /// Called once the onboarding is done.
  Future<void> setFirstTimeFalse() async {
    final prefs = await _prefs;
    await prefs.setBool(_keyFirstTime, false);
  }

  /// Cross-tracker sync, on by default.
  Future<bool> getCrossTrackerEnabled() async {
    final prefs = await _prefs;
    return prefs.getBool(_keyCrossTracker) ?? true;
  }

  Future<void> setCrossTrackerEnabled(bool enabled) async {
    final prefs = await _prefs;
    await prefs.setBool(_keyCrossTracker, enabled);
  }
}
