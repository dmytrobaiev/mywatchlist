import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the "+" of a Simkl title that is not on the list does: add it at once with the status
/// picked for added titles, or open the edit sheet on it. Simkl's own choice, apart from
/// MyAnimeList's (`ContentPreferences.quickAddAction`).
enum SimklQuickAddAction { addToList, openSheet }

/// The saved [SimklQuickAddAction] (`simkl_quick_add_action`), read once from the device on first
/// use. Until the user picks one, "+" adds directly, as on MyAnimeList.
abstract final class SimklQuickAdd {
  static const String prefKey = 'simkl_quick_add_action';
  static const SimklQuickAddAction fallback = SimklQuickAddAction.addToList;

  static final ValueNotifier<SimklQuickAddAction> _value = ValueNotifier(fallback);
  static Future<SimklQuickAddAction>? _loading;

  /// The user picked a choice: the saved one, read after, must not replace it.
  static bool _changed = false;

  /// The choice, to listen to (the saved one is read in the background on first access).
  static ValueNotifier<SimklQuickAddAction> get notifier {
    load().ignore();
    return _value;
  }

  /// The choice as known now (the fallback until [load] has read the saved one).
  static SimklQuickAddAction get current => _value.value;

  /// The saved choice; reads the device once, then answers from memory.
  static Future<SimklQuickAddAction> load() => _loading ??= () async {
        try {
          final prefs = await SharedPreferences.getInstance();
          final saved = prefs.getString(prefKey);
          final action = SimklQuickAddAction.values.where((a) => a.name == saved).firstOrNull;
          if (action != null && !_changed) _value.value = action;
        } catch (_) {
          // nothing saved: the fallback
        }
        return _value.value;
      }();

  static void set(SimklQuickAddAction action) {
    _changed = true;
    _loading ??= Future.value(action);
    if (_value.value == action) return;
    _value.value = action;
    SharedPreferences.getInstance().then((p) => p.setString(prefKey, action.name)).ignore();
  }

  /// Tests: forget the choice and read the device again on next use.
  @visibleForTesting
  static void reset() {
    _loading = null;
    _changed = false;
    _value.value = fallback;
  }
}
