import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A cached profile payload and when it was stored.
class CachedProfileEntry {
  final Map<String, dynamic> json;
  final DateTime savedAt;

  const CachedProfileEntry(this.json, this.savedAt);

  Duration get age => DateTime.now().difference(savedAt);
}

/// Disk cache of MyAnimeList profiles backed by [QueryCache] (SQLite `query_cache`
/// when [AppDatabase] is open, with graceful `SharedPreferences` fallback for
/// isolated tests that do not open the database).
class CachedUserProfile {
  CachedUserProfile._();

  static final CachedUserProfile instance = CachedUserProfile._();

  /// A profile younger than this is shown without a request.
  static const Duration freshFor = Duration(hours: 1);

  /// Oldest entry still served when the network fails.
  static const Duration staleFor = Duration(days: 14);

  static const String _legacyPrefix = 'cached_user_profile_v1_';

  static String _cacheKey(String username) =>
      'profile:mal:${username.trim().toLowerCase()}';

  static String _legacyKey(String username) =>
      '$_legacyPrefix${username.trim().toLowerCase()}';

  Future<CachedProfileEntry?> read(String username) async {
    final key = _cacheKey(username);
    final mem = QueryCache.instance.peek<CachedProfileEntry>(key, maxAge: staleFor);
    if (mem != null) return mem;

    if (AppDatabase.instanceOrNull != null) {
      final disk = await QueryCache.instance.readDiskRaw(key, maxAge: staleFor);
      if (disk != null) {
        try {
          final decoded = jsonDecode(disk.payload);
          if (decoded is Map<String, dynamic>) {
            final entry = CachedProfileEntry(decoded, disk.fetchedAt);
            QueryCache.instance.putMemory<CachedProfileEntry>(
              key,
              entry,
              staleAfter: freshFor,
              expireAfter: staleFor,
              tags: const <String>{'profile'},
              tracker: AccountType.myanimelist,
              fetchedAt: disk.fetchedAt,
            );
            return entry;
          }
        } catch (e) {
          if (kDebugMode) debugPrint('CachedUserProfile.read(disk): $e');
        }
      }
      return null;
    }

    // Legacy fallback for isolated unit tests without AppDatabase.
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_legacyKey(username));
      if (raw == null) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final savedAt = DateTime.tryParse(map['savedAt'] as String? ?? '');
      final data = map['data'];
      if (savedAt == null || data is! Map<String, dynamic>) return null;
      final entry = CachedProfileEntry(data, savedAt);
      return entry.age > staleFor ? null : entry;
    } catch (e) {
      if (kDebugMode) debugPrint('CachedUserProfile.read: $e');
      return null;
    }
  }

  Future<void> write(String username, Map<String, dynamic> data) async {
    final now = DateTime.now();
    final key = _cacheKey(username);
    QueryCache.instance.putMemory<CachedProfileEntry>(
      key,
      CachedProfileEntry(data, now),
      staleAfter: freshFor,
      expireAfter: staleFor,
      tags: const <String>{'profile'},
      tracker: AccountType.myanimelist,
      fetchedAt: now,
    );

    if (AppDatabase.instanceOrNull != null) {
      await QueryCache.instance.writeDiskRaw(
        key,
        jsonEncode(data),
        staleAfter: freshFor,
        expireAfter: staleFor,
        tags: const <String>{'profile'},
        tracker: AccountType.myanimelist,
        fetchedAt: now,
      );
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _legacyKey(username),
        jsonEncode(<String, Object?>{
          'savedAt': now.toIso8601String(),
          'data': data,
        }),
      );
    } catch (e) {
      if (kDebugMode) debugPrint('CachedUserProfile.write: $e');
    }
  }

  Future<void> remove(String username) async {
    QueryCache.instance.invalidateKey(_cacheKey(username));
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_legacyKey(username));
    } catch (e) {
      if (kDebugMode) debugPrint('CachedUserProfile.remove: $e');
    }
  }
}
