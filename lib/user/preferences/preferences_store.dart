import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/user/preferences/app_preferences.dart';
import 'package:mywatchlist/user/preferences/content_preferences.dart';
import 'package:mywatchlist/user/preferences/general_preferences.dart';
import 'package:mywatchlist/user/preferences/list_preferences.dart';
import 'package:mywatchlist/user/preferences/notification_preferences.dart';
import 'package:mywatchlist/user/preferences/tracker_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists [AppPreferences] in SharedPreferences: one JSON string per group.
///
/// Reading never throws: a missing, corrupted or partly unknown group falls back to its
/// defaults field by field. Usable without the bloc (background isolate, notification
/// callbacks): `PreferencesStore(await SharedPreferences.getInstance()).readFor(tracker)`.
class PreferencesStore {
  static const String keyGeneral = 'prefs_general_v1';
  static const String keyContent = 'prefs_content_v1';
  static const String keyList = 'prefs_list_v1';
  static const String keyNotifications = 'prefs_notifications_v1';

  /// Written by `UserPreference.setTimezonePref` before this contract existed.
  static const String legacyKeyTimezone = 'timezone_pref';

  final SharedPreferences prefs;

  const PreferencesStore(this.prefs);

  /// Saved global preferences, with legacy values folded in when their group was never saved.
  AppPreferences read() {
    return AppPreferences(
      general: GeneralPreferences.fromJson(_decode(keyGeneral) ?? const {}),
      content: _readContent(),
      list: ListPreferences.fromJson(_decode(keyList) ?? const {}),
      notifications: NotificationPreferences.fromJson(_decode(keyNotifications) ?? const {}),
    );
  }

  /// [tracker]'s preferences: tracker-scoped fields from its own copy (`<base>:<tracker>`),
  /// falling back field by field to the global group; app-scoped fields and notifications
  /// from the global groups.
  ///
  /// `readFor(AccountType.none)` is equivalent to [read].
  AppPreferences readFor(AccountType tracker) {
    if (tracker == AccountType.none) return read();
    Map<String, dynamic> group(String base) {
      final merged = _decode(base) ?? <String, dynamic>{};
      final own = _decode(TrackerScope.key(base, tracker));
      if (own != null) {
        own.forEach((field, value) {
          if (TrackerScope.isTrackerField(base, field)) merged[field] = value;
        });
      }
      return merged;
    }

    final global = read();
    return AppPreferences(
      general: GeneralPreferences.fromJson(group(keyGeneral)),
      // The global read folds in the legacy time zone key.
      content: ContentPreferences.fromJson({
        ...global.content.toJson(),
        ...group(keyContent),
      }),
      list: ListPreferences.fromJson(group(keyList)),
      notifications: global.notifications,
    );
  }

  /// Moves legacy keys into the new groups, deletes them, and runs the one-time
  /// [migrateToTrackerScope] copy. Idempotent; `main` awaits it once before creating the bloc.
  Future<void> migrateLegacy() async {
    if (prefs.containsKey(legacyKeyTimezone)) {
      if (!prefs.containsKey(keyContent)) {
        await _write(keyContent, _readContent().toJson());
      }
      await prefs.remove(legacyKeyTimezone);
    }
    await migrateToTrackerScope();
  }

  /// One-time copy of tracker-scoped fields from the v1 global blobs (`prefs_general_v1`,
  /// `prefs_content_v1`, `prefs_list_v1`) into all four trackers' per-tracker keys so
  /// existing users keep their settings when switching to per-tracker storage.
  ///
  /// App-scoped fields stay in the global blobs; any existing per-tracker key is preserved.
  /// Idempotent.
  Future<void> migrateToTrackerScope() async {
    if (prefs.getBool(TrackerScope.migrationDoneKey) == true) return;
    for (final base in TrackerScope.scopedGroups) {
      final global = _decode(base);
      if (global == null) continue;
      final trackerFields = <String, dynamic>{};
      global.forEach((field, value) {
        if (TrackerScope.isTrackerField(base, field)) {
          trackerFields[field] = value;
        }
      });
      if (trackerFields.isEmpty) continue;
      final encoded = jsonEncode(trackerFields);
      for (final tracker in TrackerScope.trackers) {
        final targetKey = TrackerScope.key(base, tracker);
        if (!prefs.containsKey(targetKey)) {
          await prefs.setString(targetKey, encoded);
        }
      }
    }
    await prefs.setBool(TrackerScope.migrationDoneKey, true);
  }

  /// Saves the groups of [next] that differ from [previous] (all of them when null) into the
  /// global blobs.
  Future<void> write(AppPreferences next, {AppPreferences? previous}) async {
    if (previous == null || next.general != previous.general) {
      await _write(keyGeneral, next.general.toJson());
    }
    if (previous == null || next.content != previous.content) {
      await _write(keyContent, next.content.toJson());
    }
    if (previous == null || next.list != previous.list) {
      await _write(keyList, next.list.toJson());
    }
    if (previous == null || next.notifications != previous.notifications) {
      await _write(keyNotifications, next.notifications.toJson());
    }
  }

  /// Saves [next] as [tracker]'s preferences: tracker-scoped fields into its own copy,
  /// app-scoped fields into the global groups (other trackers' fallback values are left
  /// untouched), and [NotificationPreferences] into the global group. Only groups that
  /// differ from [previous] are written (all of them when null).
  ///
  /// `writeFor(AccountType.none, …)` is equivalent to [write].
  Future<void> writeFor(AccountType tracker, AppPreferences next, {AppPreferences? previous}) async {
    if (tracker == AccountType.none) return write(next, previous: previous);
    Future<void> group(String base, Map<String, dynamic> json) async {
      final own = <String, dynamic>{};
      final global = _decode(base) ?? <String, dynamic>{};
      json.forEach((field, value) {
        if (TrackerScope.isTrackerField(base, field)) {
          own[field] = value;
        } else {
          global[field] = value;
        }
      });
      await prefs.setString(TrackerScope.key(base, tracker), jsonEncode(own));
      if ((TrackerScope.appFields[base] ?? const {}).isNotEmpty) {
        await prefs.setString(base, jsonEncode(global));
      }
    }

    if (previous == null || next.general != previous.general) {
      await group(keyGeneral, next.general.toJson());
    }
    if (previous == null || next.content != previous.content) {
      await group(keyContent, next.content.toJson());
    }
    if (previous == null || next.list != previous.list) {
      await group(keyList, next.list.toJson());
    }
    if (previous == null || next.notifications != previous.notifications) {
      await _write(keyNotifications, next.notifications.toJson());
    }
  }

  /// Deletes [tracker]'s own copies (it falls back to the global values again).
  Future<void> clearFor(AccountType tracker) async {
    if (tracker == AccountType.none) return;
    for (final base in TrackerScope.scopedGroups) {
      await prefs.remove(TrackerScope.key(base, tracker));
    }
  }

  /// Deletes every saved group and per-tracker copy (back to defaults).
  Future<void> clear() async {
    for (final key in const [
      keyGeneral,
      keyContent,
      keyList,
      keyNotifications,
      TrackerScope.migrationDoneKey,
    ]) {
      await prefs.remove(key);
    }
    for (final tracker in TrackerScope.trackers) {
      await clearFor(tracker);
    }
  }

  ContentPreferences _readContent() {
    final saved = _decode(keyContent);
    if (saved != null) return ContentPreferences.fromJson(saved);
    final legacy = prefs.getString(legacyKeyTimezone);
    return ContentPreferences.fromJson({if (legacy != null) 'timezone': legacy});
  }

  Map<String, dynamic>? _decode(String key) {
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      final value = jsonDecode(raw);
      if (value is Map) return Map<String, dynamic>.from(value);
    } catch (e) {
      debugPrint('PreferencesStore: unreadable $key, using defaults ($e)');
    }
    return null;
  }

  Future<void> _write(String key, Map<String, dynamic> json) =>
      prefs.setString(key, jsonEncode(json));
}
