import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the "+" of a Kitsu title that is not in the library does: add it at once with the status
/// picked for added titles (`TrackerAddStatus`), or open the Kitsu edit sheet on it. Kitsu's own
/// choice, apart from MyAnimeList's (`ContentPreferences.quickAddAction`), AniList's and Simkl's.
enum KitsuQuickAddAction { addToList, openSheet }

/// The saved [KitsuQuickAddAction] (`kitsu_quick_add_action`), read once from the device on
/// first use. Until the user picks one, "+" adds directly, as on MyAnimeList.
abstract final class KitsuQuickAdd {
  static const String prefKey = 'kitsu_quick_add_action';
  static const KitsuQuickAddAction fallback = KitsuQuickAddAction.addToList;

  static final ValueNotifier<KitsuQuickAddAction> _value = ValueNotifier(fallback);
  static Future<KitsuQuickAddAction>? _loading;

  /// The user picked a choice: the saved one, read after, must not replace it.
  static bool _changed = false;

  /// The choice, to listen to (the saved one is read in the background on first access).
  static ValueNotifier<KitsuQuickAddAction> get notifier {
    load().ignore();
    return _value;
  }

  /// The choice as known now (the fallback until [load] has read the saved one).
  static KitsuQuickAddAction get current => _value.value;

  /// The saved choice; reads the device once, then answers from memory.
  static Future<KitsuQuickAddAction> load() => _loading ??= () async {
        try {
          final prefs = await SharedPreferences.getInstance();
          final saved = prefs.getString(prefKey);
          final action = KitsuQuickAddAction.values.where((a) => a.name == saved).firstOrNull;
          if (action != null && !_changed) _value.value = action;
        } catch (_) {
          // nothing saved: the fallback
        }
        return _value.value;
      }();

  static void set(KitsuQuickAddAction action) {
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
