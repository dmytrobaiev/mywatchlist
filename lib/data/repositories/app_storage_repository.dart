import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Typed Data Layer facade over [SharedPreferences], replacing direct
/// `SharedPreferences.getInstance()` calls across UI and services.
///
/// Inject via `RepositoryProvider<AppStorageRepository>` in `main.dart`; use
/// [AppStorageRepository.inMemory] in offline unit tests for full isolation.
class AppStorageRepository {
  AppStorageRepository(SharedPreferences prefs)
      : _prefs = prefs,
        _memory = null;

  /// Pure in-memory storage backing for deterministic offline unit tests.
  @visibleForTesting
  AppStorageRepository.inMemory([Map<String, Object>? initial])
      : _prefs = null,
        _memory = <String, Object>{...?initial};

  final SharedPreferences? _prefs;
  final Map<String, Object>? _memory;

  String? getString(String key) {
    final prefs = _prefs;
    if (prefs != null) return prefs.getString(key);
    final v = _memory![key];
    return v is String ? v : null;
  }

  Future<bool> setString(String key, String value) async {
    final prefs = _prefs;
    if (prefs != null) return prefs.setString(key, value);
    _memory![key] = value;
    return true;
  }

  bool? getBool(String key) {
    final prefs = _prefs;
    if (prefs != null) return prefs.getBool(key);
    final v = _memory![key];
    return v is bool ? v : null;
  }

  Future<bool> setBool(String key, bool value) async {
    final prefs = _prefs;
    if (prefs != null) return prefs.setBool(key, value);
    _memory![key] = value;
    return true;
  }

  int? getInt(String key) {
    final prefs = _prefs;
    if (prefs != null) return prefs.getInt(key);
    final v = _memory![key];
    return v is int ? v : null;
  }

  Future<bool> setInt(String key, int value) async {
    final prefs = _prefs;
    if (prefs != null) return prefs.setInt(key, value);
    _memory![key] = value;
    return true;
  }

  List<String>? getStringList(String key) {
    final prefs = _prefs;
    if (prefs != null) return prefs.getStringList(key);
    final v = _memory![key];
    return v is List<String> ? List<String>.of(v) : null;
  }

  Future<bool> setStringList(String key, List<String> value) async {
    final prefs = _prefs;
    if (prefs != null) return prefs.setStringList(key, value);
    _memory![key] = List<String>.of(value);
    return true;
  }

  Map<String, dynamic>? getJsonMap(String key) {
    final raw = getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic>
          ? decoded
          : (decoded is Map ? Map<String, dynamic>.from(decoded) : null);
    } catch (_) {
      return null;
    }
  }

  Future<bool> setJsonMap(String key, Map<String, Object?> value) =>
      setString(key, jsonEncode(value));

  Future<bool> remove(String key) async {
    final prefs = _prefs;
    if (prefs != null) return prefs.remove(key);
    _memory!.remove(key);
    return true;
  }

  Set<String> keysWithPrefix(String prefix) {
    final all = _prefs != null ? _prefs.getKeys() : _memory!.keys;
    return <String>{
      for (final k in all)
        if (k.startsWith(prefix)) k,
    };
  }
}
