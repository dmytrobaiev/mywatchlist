import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the "+" of an AniList title that is not on the list does: add it at once with the
/// status picked for added titles, or open the AniList editor on it. AniList's own choice,
/// apart from MyAnimeList's (`ContentPreferences.quickAddAction`) and Simkl's.
enum AnilistQuickAddAction { addToList, openSheet }

/// The saved [AnilistQuickAddAction] (`anilist_quick_add_action`), read once from the device on
/// first use. Until the user picks one, "+" adds directly, as on MyAnimeList.
abstract final class AnilistQuickAdd {
  static const String prefKey = 'anilist_quick_add_action';
  static const AnilistQuickAddAction fallback = AnilistQuickAddAction.addToList;

  static final ValueNotifier<AnilistQuickAddAction> _value = ValueNotifier(fallback);
  static Future<AnilistQuickAddAction>? _loading;

  /// The user picked a choice: the saved one, read after, must not replace it.
  static bool _changed = false;

  /// The choice, to listen to (the saved one is read in the background on first access).
  static ValueNotifier<AnilistQuickAddAction> get notifier {
    load().ignore();
    return _value;
  }

  /// The choice as known now (the fallback until [load] has read the saved one).
  static AnilistQuickAddAction get current => _value.value;

  /// The saved choice; reads the device once, then answers from memory.
  static Future<AnilistQuickAddAction> load() => _loading ??= () async {
        try {
          final prefs = await SharedPreferences.getInstance();
          final saved = prefs.getString(prefKey);
          final action = AnilistQuickAddAction.values.where((a) => a.name == saved).firstOrNull;
          if (action != null && !_changed) _value.value = action;
        } catch (_) {
          // nothing saved: the fallback
        }
        return _value.value;
      }();

  static void set(AnilistQuickAddAction action) {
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

/// The AniList statuses every card shows, kept in the shared [ListStatusCache] under
/// [AccountType.anilist]: the card corners read them without a request.
abstract final class AnilistListStatuses {
  /// The cache entry of one AniList row (null when it has no status).
  static CachedListStatus? of(ListEntryView e) {
    final status = e.status;
    if (status == null) return null;
    return CachedListStatus(
      status: status.malValue(isAnime: e.isAnime),
      score: e.score,
      progress: e.progress,
      repeating: e.repeating,
    );
  }

  /// The whole AniList list of [category] just read: every card follows it (titles gone from
  /// the list lose their status).
  static void replaceAll(String category, List<ListEntryView> entries, {String? owner, ListStatusCache? cache}) {
    final target = cache ?? ListStatusCache.instance;
    // Another account's statuses go first.
    target.bindOwner(AccountType.anilist, owner);
    target.replaceStatuses(
      {
        for (final e in entries)
          if (of(e) case final CachedListStatus c) e.id: c,
      },
      statuses: null,
      category: category,
      tracker: AccountType.anilist,
    );
  }

  /// [id] left the list.
  static void remove(int id, String category, {ListStatusCache? cache}) =>
      (cache ?? ListStatusCache.instance).remove(id, category: category, tracker: AccountType.anilist);

  /// One row saved just now.
  static void put(ListEntryView e, {ListStatusCache? cache}) {
    final c = of(e);
    final target = cache ?? ListStatusCache.instance;
    if (c == null) {
      remove(e.id, e.category, cache: target);
    } else {
      target.put(e.id, c, category: e.category, tracker: AccountType.anilist);
    }
  }
}
