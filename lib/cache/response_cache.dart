import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:path_provider/path_provider.dart';

/// Cached HTTP payload stored in [ResponseCache] (both memory and disk tiers).
class CachedHttpResponse {
  final String key;
  final int statusCode;
  final String body;
  final Map<String, String> headers;
  final String? etag;
  final DateTime storedAt;
  final Duration freshTtl;
  final Duration staleTtl;

  const CachedHttpResponse({
    required this.key,
    required this.statusCode,
    required this.body,
    required this.headers,
    required this.storedAt,
    required this.freshTtl,
    required this.staleTtl,
    this.etag,
  });

  factory CachedHttpResponse.fromHttpResponse({
    required String key,
    required http.Response response,
    required DateTime storedAt,
    required Duration freshTtl,
    required Duration staleTtl,
  }) {
    final normalizedHeaders = <String, String>{
      for (final e in response.headers.entries) e.key.toLowerCase(): e.value,
    };
    final etag = normalizedHeaders['etag']?.trim();
    return CachedHttpResponse(
      key: key,
      statusCode: response.statusCode,
      body: response.body,
      headers: normalizedHeaders,
      etag: (etag == null || etag.isEmpty) ? null : etag,
      storedAt: storedAt,
      freshTtl: freshTtl,
      staleTtl: staleTtl,
    );
  }

  bool isFresh(DateTime now) => now.isBefore(storedAt.add(freshTtl));

  bool isWithinStale(DateTime now) => now.isBefore(storedAt.add(staleTtl));

  CachedHttpResponse refreshed({
    required DateTime storedAt,
    Duration? freshTtl,
    Duration? staleTtl,
    String? etag,
  }) =>
      CachedHttpResponse(
        key: key,
        statusCode: statusCode,
        body: body,
        headers: headers,
        etag: etag ?? this.etag,
        storedAt: storedAt,
        freshTtl: freshTtl ?? this.freshTtl,
        staleTtl: staleTtl ?? this.staleTtl,
      );

  http.Response toHttpResponse([Uri? url]) {
    final outHeaders = Map<String, String>.from(headers);
    final ct = outHeaders['content-type'];
    if (ct == null) {
      outHeaders['content-type'] = 'application/json; charset=utf-8';
    } else if (!ct.toLowerCase().contains('charset=')) {
      outHeaders['content-type'] = '$ct; charset=utf-8';
    }
    return http.Response.bytes(
      utf8.encode(body),
      statusCode,
      headers: outHeaders,
      request: url == null ? null : http.Request('GET', url),
    );
  }

  Map<String, dynamic> toJson() => {
        'k': key,
        's': statusCode,
        'b': body,
        'h': headers,
        if (etag != null) 'e': etag,
        't': storedAt.millisecondsSinceEpoch,
        'f': freshTtl.inMilliseconds,
        'x': staleTtl.inMilliseconds,
      };

  static CachedHttpResponse? fromJson(Map<String, dynamic> json) {
    final key = json['k'];
    final status = json['s'];
    final body = json['b'];
    final storedMs = json['t'];
    final freshMs = json['f'];
    final staleMs = json['x'];
    if (key is! String ||
        status is! int ||
        body is! String ||
        storedMs is! int ||
        freshMs is! int ||
        staleMs is! int) {
      return null;
    }
    final rawHeaders = json['h'];
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      for (final e in rawHeaders.entries) {
        headers['${e.key}'] = '${e.value}';
      }
    }
    final etag = json['e'];
    return CachedHttpResponse(
      key: key,
      statusCode: status,
      body: body,
      headers: headers,
      etag: etag is String && etag.isNotEmpty ? etag : null,
      storedAt: DateTime.fromMillisecondsSinceEpoch(storedMs),
      freshTtl: Duration(milliseconds: freshMs),
      staleTtl: Duration(milliseconds: staleMs),
    );
  }
}

/// Two-tier response cache:
/// - Tier 1: bounded in-memory LRU [LinkedHashMap] + in-flight request sharing.
/// - Tier 2: bounded disk folder (`<temp>/http_response_cache/`) with lazy LRU
///   pruning, supporting `ETag`/`If-None-Match` (`304 Not Modified`) refreshes
///   and stale-on-error offline fallback.
class ResponseCache {
  ResponseCache({
    this.maxMemoryEntries = 250,
    this.maxDiskBytes = 25 * 1024 * 1024,
    this.enableDisk = true,
    DateTime Function()? now,
    Future<Directory?> Function()? directoryProvider,
  })  : _now = now ?? DateTime.now,
        _directoryProvider = directoryProvider ?? _defaultDirectory;

  static const String folderName = 'http_response_cache';

  static ResponseCache instance = ResponseCache();

  static bool _sessionHooksRegistered = false;

  /// Registers MAL session-scoped cache clearing once with [SessionScopedCaches].
  static void ensureSessionHooks() {
    if (_sessionHooksRegistered) return;
    _sessionHooksRegistered = true;
    SessionScopedCaches.register(AccountType.myanimelist, () {
      unawaited(instance.invalidatePrefix('mal:'));
    });
  }

  final int maxMemoryEntries;
  final int maxDiskBytes;
  final bool enableDisk;
  final DateTime Function() _now;
  final Future<Directory?> Function() _directoryProvider;

  final LinkedHashMap<String, CachedHttpResponse> _memory = LinkedHashMap();
  final Map<String, Future<CachedHttpResponse>> _inFlight = {};

  Directory? _cachedDir;
  bool _dirResolved = false;
  int _writesSincePrune = 0;

  static bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  static Future<Directory?> _defaultDirectory() async {
    if (kIsWeb || _isFlutterTest) return null;
    try {
      final temp = await getTemporaryDirectory();
      final dir = Directory('${temp.path}${Platform.pathSeparator}$folderName');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<Directory?> _resolveDir() async {
    if (!enableDisk || kIsWeb) return null;
    if (_dirResolved) return _cachedDir;
    _dirResolved = true;
    try {
      final dir = await _directoryProvider();
      if (dir != null && !await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cachedDir = dir;
    } catch (_) {
      _cachedDir = null;
    }
    return _cachedDir;
  }

  /// Synchronously reads a fresh entry from the in-memory tier, if present.
  CachedHttpResponse? peekMemory(String key, {bool includeStale = false}) {
    final entry = _memory[key];
    if (entry == null) return null;
    final now = _now();
    if (entry.isFresh(now) || (includeStale && entry.isWithinStale(now))) {
      // Refresh LRU order.
      _memory.remove(key);
      _memory[key] = entry;
      return entry;
    }
    return null;
  }

  /// Reads an entry from Tier 1 (memory) or Tier 2 (disk).
  ///
  /// When [includeStale] is false, returns only entries whose [freshTtl] has
  /// not elapsed. When true, also returns entries within [staleTtl].
  Future<CachedHttpResponse?> get(String key, {bool includeStale = false}) async {
    final now = _now();
    final mem = _memory[key];
    if (mem != null) {
      if (mem.isFresh(now)) {
        _memory.remove(key);
        _memory[key] = mem;
        return mem;
      }
      if (includeStale && mem.isWithinStale(now)) {
        return mem;
      }
    }

    final disk = await _readDisk(key);
    if (disk == null) return null;
    if (disk.isFresh(now)) {
      _putMemory(key, disk);
      return disk;
    }
    if (includeStale && disk.isWithinStale(now)) {
      _putMemory(key, disk);
      return disk;
    }
    return null;
  }

  /// Stores [entry] into memory and disk tiers.
  Future<void> put(String key, CachedHttpResponse entry) async {
    _putMemory(key, entry);
    await _writeDisk(key, entry);
  }

  /// Fetches an [http.Response] through Tier 1 + Tier 2 cache with optional
  /// `ETag`/`304 Not Modified` revalidation and stale-on-error fallback.
  Future<http.Response> fetchHttp({
    required String key,
    required Uri url,
    required Duration freshTtl,
    Duration staleTtl = const Duration(hours: 24),
    bool forceRefresh = false,
    bool allowStaleOnError = true,
    required Future<http.Response> Function(String? etag) networkFetch,
  }) async {
    final cached = await fetchEntry(
      key: key,
      freshTtl: freshTtl,
      staleTtl: staleTtl,
      forceRefresh: forceRefresh,
      allowStaleOnError: allowStaleOnError,
      networkFetch: (etag) async {
        final response = await networkFetch(etag);
        return CachedHttpResponse.fromHttpResponse(
          key: key,
          response: response,
          storedAt: _now(),
          freshTtl: freshTtl,
          staleTtl: staleTtl,
        );
      },
    );
    return cached.toHttpResponse(url);
  }

  /// Fetches a [CachedHttpResponse] with in-flight deduplication, Tier 1/2
  /// lookup, `304 Not Modified` refresh, and stale-on-error fallback.
  Future<CachedHttpResponse> fetchEntry({
    required String key,
    required Duration freshTtl,
    Duration staleTtl = const Duration(hours: 24),
    bool forceRefresh = false,
    bool allowStaleOnError = true,
    required Future<CachedHttpResponse> Function(String? etag) networkFetch,
  }) {
    final now = _now();
    CachedHttpResponse? memStaleCandidate;

    if (!forceRefresh) {
      final mem = _memory[key];
      if (mem != null) {
        if (mem.isFresh(now)) {
          _memory.remove(key);
          _memory[key] = mem;
          return Future<CachedHttpResponse>.value(mem);
        }
        if (mem.isWithinStale(now)) {
          memStaleCandidate = mem;
        }
      }

      final pending = _inFlight[key];
      if (pending != null) return pending;
    }

    final future = _resolveDiskOrNetwork(
      key: key,
      now: now,
      freshTtl: freshTtl,
      staleTtl: staleTtl,
      forceRefresh: forceRefresh,
      memStaleCandidate: memStaleCandidate,
      allowStaleOnError: allowStaleOnError,
      networkFetch: networkFetch,
    );

    if (!forceRefresh) {
      _inFlight[key] = future;
      unawaited(
        future.then<void>((_) {}, onError: (_) {}).whenComplete(() {
          if (identical(_inFlight[key], future)) _inFlight.remove(key);
        }),
      );
    }

    return future;
  }

  Future<CachedHttpResponse> _resolveDiskOrNetwork({
    required String key,
    required DateTime now,
    required Duration freshTtl,
    required Duration staleTtl,
    required bool forceRefresh,
    required CachedHttpResponse? memStaleCandidate,
    required bool allowStaleOnError,
    required Future<CachedHttpResponse> Function(String? etag) networkFetch,
  }) async {
    var staleCandidate = memStaleCandidate;
    if (!forceRefresh && staleCandidate == null) {
      final disk = await _readDisk(key);
      if (disk != null) {
        if (disk.isFresh(now)) {
          _putMemory(key, disk);
          return disk;
        }
        if (disk.isWithinStale(now)) {
          staleCandidate = disk;
        }
      }
    }
    return _runNetwork(
      key: key,
      freshTtl: freshTtl,
      staleTtl: staleTtl,
      staleCandidate: staleCandidate,
      allowStaleOnError: allowStaleOnError,
      networkFetch: networkFetch,
    );
  }

  Future<CachedHttpResponse> _runNetwork({
    required String key,
    required Duration freshTtl,
    required Duration staleTtl,
    required CachedHttpResponse? staleCandidate,
    required bool allowStaleOnError,
    required Future<CachedHttpResponse> Function(String? etag) networkFetch,
  }) async {
    final sendEtag = staleCandidate?.etag;
    try {
      final fetched = await networkFetch(sendEtag);
      if (fetched.statusCode == 304 && staleCandidate != null) {
        final refreshed = staleCandidate.refreshed(
          storedAt: _now(),
          freshTtl: freshTtl,
          staleTtl: staleTtl,
          etag: fetched.etag ?? staleCandidate.etag,
        );
        await put(key, refreshed);
        return refreshed;
      }
      if (fetched.statusCode == 200) {
        await put(key, fetched);
      } else if (allowStaleOnError &&
          fetched.statusCode >= 500 &&
          staleCandidate != null) {
        return staleCandidate;
      }
      return fetched;
    } catch (_) {
      if (allowStaleOnError && staleCandidate != null) {
        return staleCandidate;
      }
      rethrow;
    }
  }

  /// Removes a single key from both memory and disk.
  Future<void> invalidate(String key) async {
    _memory.remove(key);
    final _ = _inFlight.remove(key);
    final dir = await _resolveDir();
    if (dir == null) return;
    final file = File('${dir.path}${Platform.pathSeparator}${_fileName(key)}');
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Removes every entry whose key starts with [prefix] from memory and disk.
  Future<void> invalidatePrefix(String prefix) async {
    _memory.removeWhere((k, _) => k.startsWith(prefix));
    _inFlight.removeWhere((k, _) => k.startsWith(prefix));
    final dir = await _resolveDir();
    if (dir == null) return;
    try {
      if (!await dir.exists()) return;
      final prefixTag = _prefixTag(prefix);
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isEmpty ? '' : entity.uri.pathSegments.last;
        if (!name.startsWith(prefixTag)) continue;
        try {
          final raw = await entity.readAsString();
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic> &&
              decoded['k'] is String &&
              (decoded['k'] as String).startsWith(prefix)) {
            await entity.delete();
          }
        } catch (_) {
          // Delete unreadable cache files matching prefix bucket.
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// Clears only the in-memory tier (useful for tests simulating app restart).
  void clearMemory() {
    _memory.clear();
    _inFlight.clear();
  }

  /// Clears both memory and disk tiers completely.
  Future<void> clear() async {
    _memory.clear();
    _inFlight.clear();
    final dir = await _resolveDir();
    if (dir == null) return;
    try {
      if (await dir.exists()) {
        await for (final entity in dir.list(followLinks: false)) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// Total bytes currently used by the disk cache directory.
  Future<int> sizeBytes() async {
    final dir = await _resolveDir();
    if (dir == null) return 0;
    var total = 0;
    try {
      if (!await dir.exists()) return 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

  void _putMemory(String key, CachedHttpResponse entry) {
    _memory.remove(key);
    _memory[key] = entry;
    while (_memory.length > maxMemoryEntries) {
      _memory.remove(_memory.keys.first);
    }
  }

  Future<CachedHttpResponse?> _readDisk(String key) async {
    final dir = await _resolveDir();
    if (dir == null) return null;
    final file = File('${dir.path}${Platform.pathSeparator}${_fileName(key)}');
    try {
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final entry = CachedHttpResponse.fromJson(decoded);
      if (entry == null || entry.key != key) return null;
      return entry;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDisk(String key, CachedHttpResponse entry) async {
    final dir = await _resolveDir();
    if (dir == null) return;
    final target = File('${dir.path}${Platform.pathSeparator}${_fileName(key)}');
    try {
      final encoded = jsonEncode(entry.toJson());
      await target.writeAsString(encoded, flush: false);
      _writesSincePrune++;
      if (_writesSincePrune >= 20) {
        _writesSincePrune = 0;
        unawaited(_pruneDisk(dir));
      }
    } catch (_) {}
  }

  Future<void> _pruneDisk(Directory dir) async {
    try {
      if (!await dir.exists()) return;
      final files = <(File, int, DateTime)>[];
      var total = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        try {
          final stat = await entity.stat();
          files.add((entity, stat.size, stat.modified));
          total += stat.size;
        } catch (_) {}
      }
      if (total <= maxDiskBytes) return;
      // Oldest modified first (LRU eviction).
      files.sort((a, b) => a.$3.compareTo(b.$3));
      final targetBytes = (maxDiskBytes * 0.8).round();
      for (final item in files) {
        if (total <= targetBytes) break;
        try {
          await item.$1.delete();
          total -= item.$2;
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Namespace prefix tag (e.g. `mal_` for `mal:...`) so [invalidatePrefix]
  /// only inspects matching files on disk.
  static String _prefixTag(String keyOrPrefix) {
    final colon = keyOrPrefix.indexOf(':');
    final ns = colon > 0 ? keyOrPrefix.substring(0, colon) : 'def';
    final safe = ns.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    return '${safe.isEmpty ? 'def' : safe}_';
  }

  /// Deterministic 64-bit FNV-1a + length filename scoped by namespace prefix.
  static String _fileName(String key) {
    final bytes = utf8.encode(key);
    // Two independent 32-bit FNV-1a lanes (works identically on Dart VM & JS/Web).
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    for (final b in bytes) {
      h1 ^= b;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 ^= (b ^ 0x5a);
      h2 = (h2 * 0x01000193) & 0xffffffff;
    }
    final hex =
        '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
    return '${_prefixTag(key)}$hex.json';
  }
}
