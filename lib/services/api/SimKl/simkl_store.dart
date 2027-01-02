import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_json.dart';

/// The Simkl app's copy of its answers in the app's SQLite database (the `query_cache` table):
/// raw text (JSON, or a simkl.com page without its scripts), never Dart objects, under the
/// `simkl` tracker, so that a restart shows what was read without asking again while it is
/// younger than its max age.
///
/// Keys start with [prefix]; the signed-in user's data (lists, profile, settings) with
/// [userPrefix] of the account. Every call does nothing when the database is not open (web,
/// most tests): the services then keep everything in memory only.
abstract final class SimklStore {
  static const String prefix = 'simkl:';

  /// Whether the database is open (else every call does nothing).
  static bool get available => AppDatabase.instanceOrNull?.isOpen ?? false;

  /// Key prefix of the rows of [who] (its lists, profile, settings).
  static String userPrefix(String who) => '${prefix}u:$who:';

  /// The text saved under [key] when it is younger than [maxAge] at [now] (null otherwise, or
  /// when the database cannot be read).
  static Future<DiskCacheEntry?> read(String key, {required Duration maxAge, DateTime? now}) async {
    try {
      return await QueryCache.instance.readDiskRaw(key, maxAge: maxAge, now: now ?? DateTime.now());
    } catch (_) {
      return null;
    }
  }

  /// The text of [read], or null.
  static Future<String?> readText(String key, {required Duration maxAge, DateTime? now}) async =>
      (await read(key, maxAge: maxAge, now: now))?.payload;

  /// Saves [payload] under [key], kept [maxAge] from [now]. A failure is ignored (the answer
  /// is read again next time).
  static Future<void> write(String key, String payload, {required Duration maxAge, DateTime? now}) async {
    try {
      await QueryCache.instance.writeDiskRaw(
        key,
        payload,
        staleAfter: maxAge,
        expireAfter: maxAge,
        tags: const {'simkl'},
        tracker: AccountType.simkl,
        fetchedAt: now ?? DateTime.now(),
      );
    } catch (_) {
      // no disk: memory only
    }
  }

  /// Saves [json] encoded (off the UI isolate when large).
  static Future<void> writeJson(String key, Object? json, {required Duration maxAge, DateTime? now}) async {
    final String text;
    try {
      text = await encode(json);
    } catch (_) {
      return;
    }
    await write(key, text, maxAge: maxAge, now: now);
  }

  /// The JSON saved under [key] (decoded off the UI isolate when large), or null.
  static Future<Object?> readJson(String key, {required Duration maxAge, DateTime? now}) async {
    final text = await readText(key, maxAge: maxAge, now: now);
    if (text == null) return null;
    try {
      return await decode(text);
    } catch (_) {
      return null; // an unreadable row: asked again
    }
  }

  static Future<void> remove(String key) async {
    try {
      await QueryCache.instance.invalidateKey(key);
    } catch (_) {}
  }

  /// Forgets every row of [who] (another account signed in).
  static Future<void> clearUser(String who) async {
    try {
      await QueryCache.instance.invalidatePrefix(userPrefix(who));
    } catch (_) {}
  }

  /// Forgets every Simkl row (sign out).
  static Future<void> clearAll() async {
    try {
      await QueryCache.instance.invalidateTracker(AccountType.simkl);
    } catch (_) {}
  }

  /// JSON text to value, off the UI isolate past 32 kB.
  static Future<Object?> decode(String text) async =>
      text.length > simklIsolateDecodeLength ? compute(_decode, text) : _decode(text);

  /// Value to JSON text, off the UI isolate for a large list or map.
  static Future<String> encode(Object? json) async {
    final big = (json is List && json.length > 200) || (json is Map && json.length > 200);
    return big ? compute(jsonEncode, json) : jsonEncode(json);
  }
}

Object? _decode(String text) => jsonDecode(text);
