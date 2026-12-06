import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/user/preferences/preferences_store.dart';

/// Which preferences belong to one tracker and where each tracker's copy is stored
/// (owner rule 2026-10-29: switching the active account is switching app, so every
/// tracker-related setting is kept per tracker).
///
/// ## Storage (frozen)
///
/// A tracker's copy of a stored key `<base>` lives under `<base>:<tracker>`, with
/// `<tracker>` = [AccountType.name] ([key]). For the preference groups of
/// [PreferencesStore]:
///
/// * `prefs_general_v1:<tracker>`, `prefs_content_v1:<tracker>`, `prefs_list_v1:<tracker>`
///   hold only that tracker's fields (every field of the group except [appFields]);
/// * the global `prefs_*_v1` blobs keep the app fields, and stay the fallback of a tracker
///   that never saved its own value (so nobody loses a setting);
/// * `prefs_notifications_v1` is never split here (the notifications units own it).
///
/// Other per-tracker keys (home layout, bookmarks filter…) use [key] on their own base.
abstract final class TrackerScope {
  /// The groups of [PreferencesStore] with a per-tracker copy.
  static const List<String> scopedGroups = [
    PreferencesStore.keyGeneral,
    PreferencesStore.keyContent,
    PreferencesStore.keyList,
  ];

  /// Fields (JSON names) of each scoped group shared by every tracker: app behaviour and
  /// looks. Every other field of a scoped group is tracker-scoped, new fields included.
  static const Map<String, Set<String>> appFields = {
    PreferencesStore.keyGeneral: {'keepPagesInMemory', 'statsChartColors', 'statsBreakdownChart'},
    PreferencesStore.keyContent: {'timezone'},
    PreferencesStore.keyList: {},
  };

  /// The trackers that have their own copy (every [AccountType] but `none`).
  static const List<AccountType> trackers = [
    AccountType.myanimelist,
    AccountType.anilist,
    AccountType.kitsu,
    AccountType.simkl,
  ];

  /// Marker set once [PreferencesStore.migrateToTrackerScope] has copied any existing
  /// global v1 preference blobs into every tracker's per-tracker keys.
  static const String migrationDoneKey = 'prefs_tracker_scope_migrated_v1';

  /// The stored key of [tracker]'s copy of [base]: `<base>:<tracker>`. Throws for `none`.
  static String key(String base, AccountType tracker) {
    if (tracker == AccountType.none) {
      throw ArgumentError.value(tracker, 'tracker', 'no per-tracker copy without a tracker');
    }
    return '$base:${tracker.name}';
  }

  /// Whether [field] of [group] is stored per tracker (false for a group not in
  /// [scopedGroups]).
  static bool isTrackerField(String group, String field) =>
      scopedGroups.contains(group) && !(appFields[group]?.contains(field) ?? false);
}
