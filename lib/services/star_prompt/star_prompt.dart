import 'package:shared_preferences/shared_preferences.dart';

/// What the user chose in the star prompt. Dismissing the sheet counts as [later].
enum StarPromptAnswer { star, later }

/// Decides when to ask for a GitHub star. Everything stays in the preferences of this phone;
/// nothing is sent anywhere.
///
/// The prompt is due on the [daysBeforePrompt]th distinct local day the app is opened. "Later"
/// the first time asks once more [reminderDelay] after; after that second showing, or after
/// "Star on GitHub" at any time, it is never due again.
class StarPrompt {
  StarPrompt(this._prefs, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final SharedPreferences _prefs;
  final DateTime Function() _now;

  static const int daysBeforePrompt = 5;
  static const Duration reminderDelay = Duration(days: 30);

  static const String daysKey = 'star_prompt_days';
  static const String lastDayKey = 'star_prompt_last_day';
  static const String remindAtKey = 'star_prompt_remind_at';
  static const String doneKey = 'star_prompt_done';

  /// Local calendar day, as `yyyy-mm-dd`.
  String _today() {
    final now = _now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${now.year}-${two(now.month)}-${two(now.day)}';
  }

  /// Distinct days the app was opened so far.
  int get daysUsed => _prefs.getInt(daysKey) ?? 0;

  /// Counts today as a day of use; a second call on the same day changes nothing.
  Future<void> recordOpen() async {
    final today = _today();
    if (_prefs.getString(lastDayKey) == today) return;
    await _prefs.setString(lastDayKey, today);
    await _prefs.setInt(daysKey, daysUsed + 1);
  }

  /// Whether the prompt should be shown now.
  bool get isDue {
    if (_prefs.getBool(doneKey) ?? false) return false;
    final remindAt = _prefs.getInt(remindAtKey);
    if (remindAt != null) return !_now().isBefore(DateTime.fromMillisecondsSinceEpoch(remindAt));
    return daysUsed >= daysBeforePrompt;
  }

  /// Saves the answer to a prompt that was shown.
  Future<void> answer(StarPromptAnswer answer) async {
    final firstLater = answer == StarPromptAnswer.later && _prefs.getInt(remindAtKey) == null;
    if (firstLater) {
      await _prefs.setInt(remindAtKey, _now().add(reminderDelay).millisecondsSinceEpoch);
    } else {
      await _prefs.setBool(doneKey, true);
    }
  }
}
