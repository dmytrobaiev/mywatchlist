import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/cache/bookmarks.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/api/MAL/models/search_result.dart';
import 'package:mywatchlist/data/repositories/private_notes/private_notes_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CacheManager {
  static const String homepageService = 'homepage';

  static CacheManager instance = new CacheManager();
  static SharedPreferences? pref;

  CacheManager() {
    SharedPreferences.getInstance().then((value) => pref = value);
  }

  Future<SharedPreferences> get _pref async =>
      pref ?? await SharedPreferences.getInstance();

  Future<bool> checkIfExists(String url) async {
    try {
      pref = pref ?? await SharedPreferences.getInstance();
      return pref!.containsKey(url);
    } catch (e) {
      // logDal(e);
    }
    return false;
  }

  Future<dynamic> getCachedContent(String url) async {
    try {
      pref = pref ?? await SharedPreferences.getInstance();
      if (!(await checkIfExists(url))) {
        return null;
      }
      Map<String, dynamic> _map = jsonDecode(pref?.getString(url) ?? "{}");
      return _map.isEmpty ? null : _map;
    } catch (e) {
      // logDal(e);
    }
    return null;
  }

  Future<bool> setCachedJson(String url, dynamic result,
      {SharedPreferences? pref}) async {
    try {
      pref = pref ?? await SharedPreferences.getInstance();
      return await pref.setString(url, jsonEncode(result));
    } catch (e) {
      // logDal(e);
    }
    return false;
  }

  Future<void> resetData() async {
    pref = pref ?? await SharedPreferences.getInstance();
    await pref?.clear();
  }

  Future<String?> getValue(String key) async {
    return (pref ?? await SharedPreferences.getInstance()).getString(key);
  }

  Future<void> setValue(String key, String value) async {
    (pref ?? await SharedPreferences.getInstance()).setString(key, value);
  }

  Future<String?> getValueForService(String serviceName, String key) async {
    return getValue("$serviceName - $key");
  }

  Future<String?> getValueForServiceAutoExpire(
    String serviceName,
    String key, [
    int expiresIn = 60 * 60 * 24,
  ]) async {
    final maxAge = Duration(seconds: expiresIn);
    final qcKey = 'cm:$serviceName:$key';
    if (AppDatabase.instanceOrNull != null) {
      final mem = QueryCache.instance.peek<String>(qcKey, maxAge: maxAge);
      if (mem != null) return mem;
      final disk = await QueryCache.instance.readDiskRaw(qcKey, maxAge: maxAge);
      if (disk != null) {
        QueryCache.instance.putMemory<String>(
          qcKey,
          disk.payload,
          staleAfter: maxAge,
          expireAfter: const Duration(days: 7),
          tags: <String>{'cachemanager', serviceName},
          fetchedAt: disk.fetchedAt,
        );
        return disk.payload;
      }
      return null;
    }
    final value = await getValue("$serviceName - $key");
    if (value != null) {
      final map = jsonDecode(value);
      if (map is Map) {
        final time = map["time"];
        if (time is int) {
          final now = DateTime.now().millisecondsSinceEpoch;
          expiresIn *= 1000;
          if ((now - time) < expiresIn) {
            return map['value'];
          }
        }
      }
    }
    return null;
  }

  Future<void> setValueForServiceAutoExpireIn(
      String serviceName, String key, String? value) async {
    final qcKey = 'cm:$serviceName:$key';
    if (AppDatabase.instanceOrNull != null) {
      if (value == null) {
        QueryCache.instance.invalidateKey(qcKey);
      } else {
        QueryCache.instance.putMemory<String>(
          qcKey,
          value,
          staleAfter: const Duration(hours: 2),
          expireAfter: const Duration(days: 7),
          tags: <String>{'cachemanager', serviceName},
        );
        await QueryCache.instance.writeDiskRaw(
          qcKey,
          value,
          staleAfter: const Duration(hours: 2),
          expireAfter: const Duration(days: 7),
          tags: <String>{'cachemanager', serviceName},
        );
      }
      return;
    }
    if (value == null) {
      await pref?.remove("$serviceName - $key");
    } else {
      await setValueForService(
          serviceName,
          key,
          jsonEncode({
            "time": DateTime.now().millisecondsSinceEpoch,
            "value": value,
          }));
    }
  }

  Future<void> setValueForService(
      String serviceName, String key, String value) async {
    setValue("$serviceName - $key", value);
  }

  Future<String?> getUserImage(String? username) async {
    if (username == null) return null;
    return await CacheManager.instance
        .getValueForService("cached-user-image", username);
  }

  Future<void> setUserImage(String? username, String? url) async {
    if (username != null && url != null)
      await CacheManager.instance
          .setValueForService("cached-user-image", username, url);
  }

  /// The whole backup as a JSON string (settings, bookmarks, private notes); see
  /// [BackupService]. Kept under its old name for existing callers.
  Future<String> getBackUpData({String? appVersion}) =>
      BackupService.create(appVersion: appVersion);

  /// Restores a backup string without asking anything (merge, every section). Screens
  /// preview first with [BackupService.parse] and call [BackupService.restore] themselves.
  Future<bool> restoreData(String data) async {
    try {
      await BackupService.restore(BackupService.parse(data));
      return true;
    } catch (e) {
      debugPrint('Restore failed: $e');
      return false;
    }
  }

  Future<bool> isFirstTime(String key) async {
    final value = await getValue(key);
    if (value == null) {
      setValue(key, "true");
      return true;
    }
    return false;
  }

  void setFirstTime(String s) {
    setValue(s, "true");
  }

  // --- Homepage cache helpers ---

  Future<void> cacheAnimeList(String sectionKey, List<Anime> animeList) async {
    final jsonList = animeList.map((a) => a.toJson()).toList();
    final jsonString = jsonEncode(jsonList);
    await setValueForServiceAutoExpireIn(homepageService, sectionKey, jsonString);
  }

  Future<List<Anime>?> getCachedAnimeList(
      String sectionKey, [int expiresInSeconds = 7200]) async {
    final jsonString = await getValueForServiceAutoExpire(
        homepageService, sectionKey, expiresInSeconds);
    if (jsonString == null) return null;
    try {
      final List<dynamic> jsonList = jsonDecode(jsonString);
      return jsonList
          .map((json) => Anime.fromMAlJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('Cache error (anime) $sectionKey: $e');
      return null;
    }
  }

  Future<void> cacheNewsList(
      String sectionKey, List<Map<String, String>> news) async {
    final jsonString = jsonEncode(news);
    await setValueForServiceAutoExpireIn(homepageService, sectionKey, jsonString);
  }

  Future<List<Map<String, String>>?> getCachedNewsList(
      String sectionKey, [int expiresInSeconds = 28800]) async {
    final jsonString = await getValueForServiceAutoExpire(
        homepageService, sectionKey, expiresInSeconds);
    if (jsonString == null) return null;
    try {
      final List<dynamic> jsonList = jsonDecode(jsonString);
      return jsonList
          .map((item) => Map<String, String>.from(item as Map))
          .toList();
    } catch (e) {
      debugPrint('Cache error (news) $sectionKey: $e');
      return null;
    }
  }

  /// Cache a SearchResult with auto-expiry.
  Future<void> cacheSearchResult(String sectionKey, SearchResult result) async {
    final jsonString = jsonEncode(result.toJson());
    await setValueForServiceAutoExpireIn(homepageService, sectionKey, jsonString);
  }

  /// Get a cached SearchResult.
  Future<SearchResult?> getCachedSearchResult(
      String sectionKey, [int expiresInSeconds = 7200]) async {
    final jsonString = await getValueForServiceAutoExpire(
        homepageService, sectionKey, expiresInSeconds);
    if (jsonString == null) return null;
    try {
      final Map<String, dynamic> jsonMap = jsonDecode(jsonString);
      return SearchResult.fromJson(jsonMap);
    } catch (e) {
      debugPrint('Cache error (searchResult) $sectionKey: $e');
      return null;
    }
  }

  Future<void> clearHomepageCache() async {
    QueryCache.instance.invalidateByTag(homepageService);
    pref = pref ?? await SharedPreferences.getInstance();
    final keys =
        pref!.getKeys().where((key) => key.startsWith('$homepageService - '));
    for (final key in keys.toList()) {
      await pref!.remove(key);
    }
  }

  /// Prefixes of the SharedPreferences entries that are only a cache of something that
  /// can be fetched again (home sections, avatars, profiles, list statuses).
  static const List<String> dataCachePrefixes = [
    'homepage - ',
    'cached-user-image - ',
    'cached_user_profile_v1_',
    'list_status_cache_v1',
  ];

  /// True for an entry that [clearDataCaches] removes.
  static bool isDataCacheKey(String key) =>
      dataCachePrefixes.any(key.startsWith);

  /// How many cache entries are stored and roughly how many bytes they take.
  Future<({int entries, int bytes})> dataCacheStats() async {
    final prefs = await _pref;
    var entries = 0;
    var bytes = 0;
    for (final key in prefs.getKeys()) {
      if (!isDataCacheKey(key)) continue;
      entries++;
      bytes += key.length + (prefs.getString(key)?.length ?? 0);
    }
    final qcStats = await QueryCache.instance.stats();
    entries += qcStats.diskEntries;
    bytes += qcStats.diskBytes;
    return (entries: entries, bytes: bytes);
  }

  /// Removes every cache entry of [isDataCacheKey]; settings, bookmarks and notes stay.
  Future<int> clearDataCaches() async {
    final prefs = await _pref;
    var removed = 0;
    for (final key in prefs.getKeys().toList()) {
      if (!isDataCacheKey(key)) continue;
      await prefs.remove(key);
      removed++;
    }
    return removed;
  }
}

/// A backup file read and checked, not yet applied: what the restore preview shows.
class BackupBundle {
  final int version;
  final DateTime? createdAt;
  final String? appVersion;

  /// SharedPreferences entries (key to String, bool, int, double or List of String).
  final Map<String, Object> settings;

  /// `PrivateNotesStore.export()` payload, or null when the file has no notes.
  final Map<String, dynamic>? notes;

  /// `Bookmarks.export()` payload, or null when the file has no bookmarks.
  final Map<String, dynamic>? bookmarks;

  /// Format v2: exported manual cross-tracker work links (`WorkIdentityRepository`).
  final List<Map<String, Object?>>? workLinks;

  /// Format v2: exported opt-in sync mirror rules (`EntryWriteQueueRepository`).
  final List<Map<String, Object?>>? mirrorRules;

  const BackupBundle({
    required this.version,
    this.createdAt,
    this.appVersion,
    this.settings = const {},
    this.notes,
    this.bookmarks,
    this.workLinks,
    this.mirrorRules,
  });

  int get settingsCount => settings.length;
  int get notesCount => (notes?['notes'] as Map?)?.length ?? 0;
  int get bookmarksCount => (bookmarks?['bookmarks'] as List?)?.length ?? 0;
  int get workLinksCount => workLinks?.length ?? 0;
  int get mirrorRulesCount => mirrorRules?.length ?? 0;

  bool get isEmpty =>
      settingsCount == 0 &&
      notesCount == 0 &&
      bookmarksCount == 0 &&
      workLinksCount == 0 &&
      mirrorRulesCount == 0;
}

/// The parts of a backup.
enum BackupSection { settings, bookmarks, notes }

/// What a restore wrote.
class BackupRestoreResult {
  final int settings;
  final int bookmarks;
  final int notes;
  final int workLinks;
  final int mirrorRules;
  const BackupRestoreResult({
    this.settings = 0,
    this.bookmarks = 0,
    this.notes = 0,
    this.workLinks = 0,
    this.mirrorRules = 0,
  });
}

/// Builds, checks and applies the JSON backup: preferences, bookmarks, private notes,
/// and (format v2) SQLite manual work links and sync mirror rules.
///
/// Backwards-compatible: [parse] and [restore] accept both legacy v1 and v2 backups.
/// Account tokens live in secure storage and are never part of it; neither are device
/// paths (background pictures, download folder) nor caches.
abstract final class BackupService {
  static const int format = 2;
  static const String appId = 'mywatchlist';

  /// Settings that travel with a backup (exact keys).
  static const Set<String> settingsKeys = {
    'prefs_general_v1',
    'prefs_content_v1',
    'prefs_list_v1',
    'prefs_notifications_v1',
    'seed_color',
    'dynamic_color_v1',
    'custom_seed_colors_v1',
    'font_family',
    'theme_mode_name',
    'show_bg',
    'language_code',
    'use_system_language',
    'mal_home_preferences',
    'cross_tracker_enabled',
    'accent_season_v1',
    // Search history, recently opened titles and the search display choice
    // (lib/screens/search/search_history.dart).
    'search_query_history',
    'search_recent_anime',
    'search_recent_manga',
    'search_display_type',
    'search_display_sub_type',
    'search_grid_axis_count',
    'search_grid_height',
  };

  /// Settings that travel with a backup (key prefixes): list views, seasonal views and
  /// cross-tracker links.
  static const List<String> settingsPrefixes = [
    'user_list_view_v1:',
    'user_list_place_v1:',
    'seasonal_view_v1:',
    // One home layout per tracker (#348).
    'mal_home_preferences:',
    'tracker_link_',
  ];

  /// Largest file a restore accepts.
  static const int maxBytes = 20 * 1024 * 1024;

  static bool isSettingsKey(String key) =>
      settingsKeys.contains(key) || settingsPrefixes.any(key.startsWith);

  static bool _validValue(Object? v) =>
      v is String ||
      v is bool ||
      v is int ||
      v is double ||
      (v is List && v.every((e) => e is String));

  /// The settings of this device that a backup carries.
  static Map<String, Object> collectSettings(SharedPreferences prefs) {
    final out = <String, Object>{};
    for (final key in prefs.getKeys()) {
      if (!isSettingsKey(key)) continue;
      final value = prefs.get(key);
      if (value is List) {
        out[key] = value.cast<String>().toList();
      } else if (value != null) {
        out[key] = value;
      }
    }
    return out;
  }

  /// The backup text.
  static Future<String> create({
    String? appVersion,
    DateTime? now,
    SharedPreferences? prefs,
    PrivateNotesStore? notesStore,
    WorkIdentityRepository? identityRepo,
    EntryWriteQueueRepository? writeQueueRepo,
  }) async {
    prefs ??= await SharedPreferences.getInstance();
    final notes = await (notesStore ?? PrivateNotesStore.instance).export();
    final bookmarks = await Bookmarks.export();
    final identity = identityRepo ?? WorkIdentityRepository.instanceOrNull;
    final queue = writeQueueRepo ?? EntryWriteQueueRepository.instanceOrNull;
    final workLinks =
        identity != null ? await identity.exportManualLinks() : null;
    final mirrorRules =
        queue != null ? await queue.exportMirrorRules() : null;
    return jsonEncode({
      'app': appId,
      'format': format,
      'createdAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
      if (appVersion != null) 'appVersion': appVersion,
      'settings': collectSettings(prefs),
      'bookmarks': bookmarks,
      'notes': notes,
      if (workLinks != null && workLinks.isNotEmpty) 'workLinks': workLinks,
      if (mirrorRules != null && mirrorRules.isNotEmpty) 'mirrorRules': mirrorRules,
    });
  }

  /// Reads and checks [raw]; throws a [FormatException] when it is not a MyWatchList
  /// backup or comes from a newer format. Unknown settings and malformed values are
  /// dropped (counted nowhere), so the preview shows only what a restore can write.
  /// Top-level friendly for `compute`.
  static BackupBundle parse(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('Not a JSON file');
    }
    if (decoded is! Map || decoded['app'] != appId) {
      throw const FormatException('Not a MyWatchList backup');
    }
    final Map<dynamic, dynamic> root = decoded;
    final version = root['format'];
    if (version is! int || version < 1) {
      throw const FormatException('Missing backup format');
    }
    if (version > format) {
      throw FormatException('Backup format $version is newer than this app');
    }
    final settings = <String, Object>{};
    final rawSettings = root['settings'];
    if (rawSettings is Map) {
      rawSettings.forEach((key, value) {
        if (key is String && isSettingsKey(key) && _validValue(value)) {
          settings[key] = value is List ? value.cast<String>().toList() : value as Object;
        }
      });
    }
    final bookmarks = _readBookmarks(root['bookmarks']);
    final notes = _readNotes(root['notes']);
    final workLinks = _readMapList(root['workLinks']);
    final mirrorRules = _readMapList(root['mirrorRules']);

    final createdRaw = root['createdAt'];
    return BackupBundle(
      version: version,
      createdAt: createdRaw is String ? DateTime.tryParse(createdRaw)?.toLocal() : null,
      appVersion: root['appVersion'] is String ? root['appVersion'] as String : null,
      settings: settings,
      bookmarks: bookmarks,
      notes: notes,
      workLinks: workLinks,
      mirrorRules: mirrorRules,
    );
  }

  static List<Map<String, Object?>>? _readMapList(Object? raw) {
    if (raw == null) return null;
    if (raw is! List) return null;
    final out = <Map<String, Object?>>[];
    for (final item in raw) {
      if (item is Map) out.add(Map<String, Object?>.from(item));
    }
    return out;
  }

  static final RegExp _noteKey = RegExp(r'^[a-z0-9_]+:[a-z0-9_]+:\d+$');

  /// Checks a section's version, or throws a [BackupSectionException].
  static void _checkSectionVersion(String name, Object? version, int supported) {
    if (version is! int || version < 1) {
      throw BackupSectionException(name, 'has no valid version');
    }
    if (version > supported) {
      throw BackupSectionException(name, 'version $version is newer than this app', tooNew: true);
    }
  }

  /// The bookmarks section reduced to the entries a restore writes (valid, one per key),
  /// so the preview count equals the restored count. Null when the file has no section.
  static Map<String, dynamic>? _readBookmarks(Object? raw) {
    if (raw == null) return null;
    if (raw is! Map) throw const BackupSectionException('bookmarks', 'is not an object');
    _checkSectionVersion('bookmarks', raw['version'], Bookmarks.exportVersion);
    final list = raw['bookmarks'];
    if (list is! List) throw const BackupSectionException('bookmarks', 'has no list');
    final byKey = <String, Map<String, dynamic>>{};
    for (final e in list) {
      final b = Bookmark.tryFromJson(e);
      if (b != null) byKey[b.key] = b.toJson();
    }
    return {'version': raw['version'], 'bookmarks': byKey.values.toList()};
  }

  /// The notes section reduced to the entries a restore writes. Null when absent.
  static Map<String, dynamic>? _readNotes(Object? raw) {
    if (raw == null) return null;
    if (raw is! Map) throw const BackupSectionException('notes', 'is not an object');
    _checkSectionVersion('notes', raw['version'], PrivateNotesStore.exportVersion);
    final notes = raw['notes'];
    if (notes is! Map) throw const BackupSectionException('notes', 'has no notes map');
    final out = <String, String>{};
    notes.forEach((key, value) {
      if (key is String && _noteKey.hasMatch(key) && value is String && value.trim().isNotEmpty) {
        out[key] = value;
      }
    });
    return {'version': raw['version'], 'notes': out};
  }

  /// Checks a whole bundle again (it may have been built by hand): throws a
  /// [BackupSectionException] when a section would fail to import.
  static void validate(BackupBundle bundle) {
    final b = bundle.bookmarks;
    if (b != null) _readBookmarks(b);
    final n = bundle.notes;
    if (n != null) _readNotes(n);
  }

  /// What this device holds now, for the "N here, M in the file" lines.
  static Future<BackupBundle> current({
    SharedPreferences? prefs,
    PrivateNotesStore? notesStore,
    WorkIdentityRepository? identityRepo,
    EntryWriteQueueRepository? writeQueueRepo,
  }) async {
    prefs ??= await SharedPreferences.getInstance();
    final identity = identityRepo ?? WorkIdentityRepository.instanceOrNull;
    final queue = writeQueueRepo ?? EntryWriteQueueRepository.instanceOrNull;
    return BackupBundle(
      version: format,
      settings: collectSettings(prefs),
      bookmarks: await Bookmarks.export(),
      notes: await (notesStore ?? PrivateNotesStore.instance).export(),
      workLinks: identity != null ? await identity.exportManualLinks() : null,
      mirrorRules: queue != null ? await queue.exportMirrorRules() : null,
    );
  }

  /// Writes the chosen [sections] of [bundle]. With [replace] each chosen section first
  /// loses what the device holds; otherwise the file's entries are added or overwrite the
  /// same keys and nothing else is removed. The caller shows the preview and asks first.
  ///
  /// All or nothing: the whole bundle is validated before the first write, and when a write
  /// fails midway the device is put back as it was and the error is rethrown.
  static Future<BackupRestoreResult> restore(
    BackupBundle bundle, {
    Set<BackupSection> sections = const {
      BackupSection.settings,
      BackupSection.bookmarks,
      BackupSection.notes,
    },
    bool replace = false,
    SharedPreferences? prefs,
    PrivateNotesStore? notesStore,
    WorkIdentityRepository? identityRepo,
    EntryWriteQueueRepository? writeQueueRepo,
  }) async {
    validate(bundle);
    prefs ??= await SharedPreferences.getInstance();
    final store = notesStore ?? PrivateNotesStore.instance;
    final identity = identityRepo ?? WorkIdentityRepository.instanceOrNull;
    final queue = writeQueueRepo ?? EntryWriteQueueRepository.instanceOrNull;
    final before = await current(
      prefs: prefs,
      notesStore: store,
      identityRepo: identity,
      writeQueueRepo: queue,
    );
    try {
      return await _write(
        bundle,
        sections,
        replace,
        prefs,
        store,
        identity,
        queue,
      );
    } catch (_) {
      try {
        await _write(
          before,
          BackupSection.values.toSet(),
          true,
          prefs,
          store,
          identity,
          queue,
        );
      } catch (e) {
        debugPrint('Backup rollback failed: $e');
      }
      rethrow;
    }
  }

  static Future<BackupRestoreResult> _write(
    BackupBundle bundle,
    Set<BackupSection> sections,
    bool replace,
    SharedPreferences prefs,
    PrivateNotesStore notesStore,
    WorkIdentityRepository? identity,
    EntryWriteQueueRepository? queue,
  ) async {
    var settings = 0, bookmarks = 0, notes = 0, workLinks = 0, mirrorRules = 0;
    if (sections.contains(BackupSection.settings)) {
      if (bundle.settings.isNotEmpty) {
        if (replace) {
          for (final key in prefs.getKeys().toList()) {
            if (isSettingsKey(key) && !bundle.settings.containsKey(key)) {
              await prefs.remove(key);
            }
          }
        }
        for (final entry in bundle.settings.entries) {
          final v = entry.value;
          if (v is String) {
            await prefs.setString(entry.key, v);
          } else if (v is bool) {
            await prefs.setBool(entry.key, v);
          } else if (v is int) {
            await prefs.setInt(entry.key, v);
          } else if (v is double) {
            await prefs.setDouble(entry.key, v);
          } else if (v is List<String>) {
            await prefs.setStringList(entry.key, v);
          } else {
            continue;
          }
          settings++;
        }
      }
      if (identity != null && bundle.workLinks != null) {
        workLinks = await identity.importManualLinks(
          bundle.workLinks!,
          replace: replace,
        );
      }
      if (queue != null && bundle.mirrorRules != null) {
        mirrorRules = await queue.importMirrorRules(
          bundle.mirrorRules!,
          replace: replace,
        );
      }
    }
    if (sections.contains(BackupSection.bookmarks) && bundle.bookmarks != null) {
      bookmarks = await Bookmarks.import(bundle.bookmarks!, replace: replace);
    }
    if (sections.contains(BackupSection.notes) && bundle.notes != null) {
      notes = await notesStore.import(bundle.notes!, replace: replace);
    }
    return BackupRestoreResult(
      settings: settings,
      bookmarks: bookmarks,
      notes: notes,
      workLinks: workLinks,
      mirrorRules: mirrorRules,
    );
  }
}

/// A section of a backup file (bookmarks, notes) is malformed or from a newer app; the
/// whole file is refused and nothing is written.
class BackupSectionException extends FormatException {
  final String section;
  final bool tooNew;
  const BackupSectionException(this.section, String problem, {this.tooNew = false})
      : super('Backup section $section $problem');
}
