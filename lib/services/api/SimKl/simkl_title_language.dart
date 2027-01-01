import 'package:mywatchlist/services/api/SimKl/simkl_user.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_user_prof.dart';

/// The title language of the Simkl profile (`anime_title_language` of `GET /users/settings`).
enum SimklTitleLanguage {
  /// Simkl's default title (English when the title has one).
  english,

  /// The romanised Japanese title.
  romaji,

  /// The title in its original script.
  original;

  /// Reads the setting tolerantly (Simkl documents no value list): unknown or empty = [english].
  static SimklTitleLanguage parse(Object? value) {
    final v = value is String ? value.trim().toLowerCase() : '';
    if (v.contains('romaji') || v.contains('romaj')) return romaji;
    if (v == 'ja' || v == 'jp' || v.contains('native') || v.contains('original') || v.contains('japan')) {
      return original;
    }
    return english;
  }
}

/// The title language kept for the session: set when the settings are read, applied to the
/// titles of the CDN feeds and of the title page.
abstract final class SimklTitlePreference {
  static SimklTitleLanguage language = SimklTitleLanguage.english;
  static bool _loaded = false;
  static Future<void>? _loading;
  static DateTime? _failedAt;
  static int _gen = 0;

  /// After a failed read, opens within this time do not wait for the settings again.
  static const Duration retryAfter = Duration(minutes: 2);

  /// Clock of the failure back-off (tests).
  static DateTime Function() now = DateTime.now;

  /// Reads `GET /users/settings` once per app run (settings are set-and-forget: Simkl asks not
  /// to refetch on a timer; a copy saved less than [SimklUser.settingsSavedFor] ago is read
  /// instead) and keeps the language. Every caller waits for the same request. A
  /// failure keeps the default and is not tried again for [retryAfter]; [force] asks again.
  static Future<void> ensureLoaded({SimklUser? user, bool force = false}) {
    if (force) {
      _loaded = false;
      _failedAt = null;
    }
    if (_loaded) return Future<void>.value();
    final failed = _failedAt;
    if (failed != null && now().difference(failed) < retryAfter) return Future<void>.value();
    return _loading ??= _load(user, force: force);
  }

  static Future<void> _load(SimklUser? user, {bool force = false}) async {
    final gen = _gen;
    try {
      final UserProfSimkl info = await (user ?? SimklUser()).settings(force: force).timeout(const Duration(seconds: 4));
      if (gen != _gen) return;
      language = info.titleLanguage;
      _loaded = true;
      _failedAt = null;
    } catch (_) {
      if (gen == _gen) _failedAt = now(); // signed out or offline: the default for now
    } finally {
      if (gen == _gen) _loading = null;
    }
  }

  /// Forgets the language (sign out, another account).
  static void reset() {
    _gen++;
    language = SimklTitleLanguage.english;
    _loaded = false;
    _loading = null;
    _failedAt = null;
  }

  /// [title] (Simkl's default), [romaji] and [original] picked by [lang]; missing ones fall back
  /// to [title].
  static String pick(SimklTitleLanguage lang, String title, {String? romaji, String? original}) =>
      switch (lang) {
        SimklTitleLanguage.english => title,
        SimklTitleLanguage.romaji => romaji ?? title,
        SimklTitleLanguage.original => original ?? romaji ?? title,
      };
}
