// ignore_for_file: depend_on_referenced_packages

import 'package:shared_preferences/shared_preferences.dart';

// The timezone of airing times is a contract preference now (`Preferences.content.timezone`);
// re-exported so the callers that only need the enum keep compiling.
export 'package:mywatchlist/data/services/user/preferences/content_preferences.dart' show TimezonePref;

/// MWL-only device settings (first launch, cross-tracker sync). Preferences live in
/// `lib/user/preferences/` and language / theme in `LanguageBloc` / `ThemeBloc`.
class UserPreference {
  static const String _keyFirstTime = "first_time";
  static const String _keyCrossTracker = "cross_tracker_enabled";

  final Future<SharedPreferences> _prefs = SharedPreferences.getInstance();

  // Check if it's the first app launch
  Future<bool> isFirstTime() async {
    final prefs = await _prefs;
    return prefs.getBool(_keyFirstTime) ?? true;
  }

  // Set first launch to false after onboarding
  Future<void> setFirstTimeFalse() async {
    final prefs = await _prefs;
    await prefs.setBool(_keyFirstTime, false);
  }

  // Get cross-tracker sync preference (enabled by default)
  Future<bool> getCrossTrackerEnabled() async {
    final prefs = await _prefs;
    return prefs.getBool(_keyCrossTracker) ?? true;
  }

  // Set cross-tracker sync preference
  Future<void> setCrossTrackerEnabled(bool enabled) async {
    final prefs = await _prefs;
    await prefs.setBool(_keyCrossTracker, enabled);
  }
}
