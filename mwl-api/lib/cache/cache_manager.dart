import 'package:mwl_commons/mwl_commons.dart';

/// In-memory LRU cache with TTL expiration, deep-copy isolation, and in-flight
/// request deduplication for backend responses.
class CacheManager {
  static final CacheManager instance = CacheManager();

  /// Default cache duration: 1 hour.
  static const int defaultTtlHours = 1;

  /// Minimum allowed TTL (hours).
  static const int minTtlHours = 1;

  /// Maximum allowed TTL (hours): 7 days.
  static const int maxTtlHours = 24 * 7;

  /// Default maximum number of cached entries (LRU eviction).
  static const int defaultMaxEntries = 500;

  final int maxEntries;
  final DateTime Function() _now;
  final Map<String, _CacheEntry> _cache = {};
  final Map<String, Future<Map<String, dynamic>>> _inFlight = {};

  CacheManager({
    this.maxEntries = defaultMaxEntries,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  /// Number of entries currently stored in the cache.
  int get length => _cache.length;

  /// Canonicalize [uri] into a cache key by normalizing the path, stripping
  /// cache-control query parameters (`fromCache`, `ttlHours`), and sorting
  /// remaining query parameters.
  static String canonicalKey(Uri uri) {
    final normalizedPath =
        uri.path.startsWith('/') ? uri.path : '/${uri.path}';
    final entries = uri.queryParameters.entries
        .where((e) => e.key != 'fromCache' && e.key != 'ttlHours')
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    if (entries.isEmpty) return normalizedPath;
    return Uri(
      path: normalizedPath,
      queryParameters: Map<String, String>.fromEntries(entries),
    ).toString();
  }

  /// Clamp [ttlHours] within `[minTtlHours, maxTtlHours]`.
  static int clampTtlHours(int ttlHours) =>
      ttlHours.clamp(minTtlHours, maxTtlHours);

  /// Get cached result or compute via [orElse].
  ///
  /// Checks cache first (respecting TTL and mandatory fields), deduplicates
  /// concurrent in-flight misses for the same canonical key, and returns a
  /// deep copy so caller mutations never corrupt cached entries.
  Future<Map<String, dynamic>?> getCachedResult(
    Uri uri,
    PathMatcher matcher, {
    required Future<Map<String, dynamic>> Function() orElse,
    bool fromCache = true,
    int ttlHours = defaultTtlHours,
    List<String>? mandatoryFields,
  }) async {
    final key = canonicalKey(uri);
    final effectiveTtl = clampTtlHours(ttlHours);
    final requiredFields = mandatoryFields ?? matcher.mandatoryCachedFields;

    if (fromCache) {
      final cached = _readEntry(key, effectiveTtl);
      if (cached != null && _hasAllFields(cached.data, requiredFields)) {
        final copy = _deepCopyMap(cached.data);
        copy['fromCache'] = true;
        return copy;
      }

      final pending = _inFlight[key];
      if (pending != null) {
        final result = await pending;
        return _deepCopyMap(result);
      }
    }

    final future = _computeAndStore(key, requiredFields, orElse);
    _inFlight[key] = future;
    try {
      final result = await future;
      return _deepCopyMap(result);
    } finally {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    }
  }

  Future<Map<String, dynamic>> _computeAndStore(
    String key,
    List<String> requiredFields,
    Future<Map<String, dynamic>> Function() orElse,
  ) async {
    final raw = await orElse();
    final result = _deepCopyMap(raw);
    _putMeta(result, key);
    if (result['error'] != true && _hasAllFields(result, requiredFields)) {
      _putEntry(key, _CacheEntry(_deepCopyMap(result), _now()));
    }
    return result;
  }

  /// Store a deep copy of [data] in cache manually under [key].
  void put(String key, Map<String, dynamic> data) {
    _putEntry(key, _CacheEntry(_deepCopyMap(data), _now()));
  }

  /// Get a deep copy of a cached value without computing.
  Map<String, dynamic>? get(String key, {int ttlHours = defaultTtlHours}) {
    final entry = _readEntry(key, clampTtlHours(ttlHours));
    if (entry != null) {
      return _deepCopyMap(entry.data);
    }
    return null;
  }

  /// Clear all cached data.
  void clear() => _cache.clear();

  _CacheEntry? _readEntry(String key, int effectiveTtl) {
    final entry = _cache[key];
    if (entry == null) return null;
    if (entry.isExpired(effectiveTtl, _now())) {
      _cache.remove(key);
      return null;
    }
    // Promote to most-recently-used position in LinkedHashMap.
    _cache.remove(key);
    _cache[key] = entry;
    return entry;
  }

  void _putEntry(String key, _CacheEntry entry) {
    if (maxEntries <= 0) return;
    _cache.remove(key);
    _cache[key] = entry;
    while (_cache.length > maxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  void _putMeta(Map<String, dynamic> data, String key) {
    data['lastUpdated'] = _now().toIso8601String();
    data['fromCache'] = false;
    data['url'] = key;
  }

  bool _hasAllFields(Map<String, dynamic> data, List<String> fields) {
    for (final field in fields) {
      if (!data.containsKey(field) || data[field] == null) {
        return false;
      }
    }
    return true;
  }

  static dynamic _deepCopy(dynamic value) {
    if (value is Map) {
      return Map<String, dynamic>.fromEntries(
        value.entries.map((e) => MapEntry('${e.key}', _deepCopy(e.value))),
      );
    }
    if (value is List) {
      return value.map(_deepCopy).toList();
    }
    return value;
  }

  static Map<String, dynamic> _deepCopyMap(Map<String, dynamic> map) =>
      _deepCopy(map) as Map<String, dynamic>;
}

class _CacheEntry {
  final Map<String, dynamic> data;
  final DateTime createdAt;

  _CacheEntry(this.data, this.createdAt);

  bool isExpired(int ttlHours, DateTime now) {
    return now.difference(createdAt) >= Duration(hours: ttlHours);
  }
}
