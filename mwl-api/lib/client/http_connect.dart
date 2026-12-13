import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as parser;
import 'package:http/http.dart' as http;
import 'package:mwl_commons/mwl_commons.dart';
import 'package:retry/retry.dart';

/// HTTP client with retry logic for the backend.
///
/// Pure Dart — no Flutter dependency.
class HttpConnect {
  static const _options = RetryOptions(maxAttempts: 8);

  /// Two quick attempts: the search routes must fail fast, the app bounds
  /// the whole call anyway.
  static const quickRetry = RetryOptions(maxAttempts: 2, delayFactor: Duration(milliseconds: 400));
  static const _retryDuration = Duration(seconds: 10);

  static http.Client _client = http.Client();

  /// Shared HTTP client for connection pooling (overrideable in tests).
  static http.Client get client => _client;
  static set client(http.Client value) => _client = value;

  static Map<String, dynamic>? _decodeJsonMap(String body, String context) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      logMwl('Expected JSON object from $context, got ${decoded.runtimeType}');
      return null;
    } on FormatException catch (e) {
      logMwl('Invalid JSON from $context: $e');
      return null;
    }
  }

  /// GET with automatic retry on transient failures.
  static Future<http.Response> retryGet(
    String url,
    Map<String, String> headers, {
    RetryOptions options = _options,
  }) async {
    logMwl('hitting -> $url');
    final response = await options.retry(
      () => _client.get(Uri.parse(url), headers: headers).timeout(_retryDuration),
      retryIf: (e) {
        logMwl('retrying... on $e');
        return e is SocketException || e is TimeoutException;
      },
    );
    return response;
  }

  /// GET with status check and JSON parsing.
  static Future<Map<String, dynamic>?> retryGetChecked(
    String url,
    Map<String, String> headers,
  ) async {
    final response = await retryGet(url, headers);
    if (response.statusCode != 200) {
      final preview =
          response.body.substring(0, math.min(200, response.body.length));
      logMwl('Error ${response.statusCode}: $preview');
      return null;
    }
    return _decodeJsonMap(response.body, url);
  }

  /// Clock and sleep hooks (overrideable in tests).
  static DateTime Function() clock = DateTime.now;
  static Future<void> Function(Duration) sleeper = Future<void>.delayed;

  /// When jikan-edge failed, it is skipped until then (circuit breaker).
  static DateTime? _jikanDownUntil;
  static bool _jikanProbing = false;

  /// When Tenrai failed, it is skipped until then (circuit breaker).
  static DateTime? _tenraiDownUntil;
  static bool _tenraiProbing = false;

  /// How long a failed upstream stays skipped before a single half-open probe runs.
  static Duration jikanReprobe = const Duration(minutes: 5);
  static Duration tenraiReprobe = const Duration(minutes: 5);

  /// Longest wait for one Jikan/Tenrai answer before failing over.
  static Duration jikanTimeout = const Duration(seconds: 8);

  /// Tenrai rate-limit configuration (4 req/s spacing, 120 req/min sliding window).
  static int tenraiMaxPerMinute = 120;
  static Duration tenraiMinGap = const Duration(milliseconds: 250);
  static DateTime _nextTenraiSlot = DateTime.fromMillisecondsSinceEpoch(0);
  static DateTime _tenraiPausedUntil = DateTime.fromMillisecondsSinceEpoch(0);
  static final List<DateTime> _tenraiWindow = <DateTime>[];

  /// Resets all routing, circuit-breaker, and rate-limiter state (for tests).
  static void resetRoutingStateForTest() {
    clock = DateTime.now;
    sleeper = Future<void>.delayed;
    _jikanDownUntil = null;
    _jikanProbing = false;
    _tenraiDownUntil = null;
    _tenraiProbing = false;
    jikanReprobe = const Duration(minutes: 5);
    tenraiReprobe = const Duration(minutes: 5);
    jikanTimeout = const Duration(seconds: 8);
    tenraiMaxPerMinute = 120;
    tenraiMinGap = const Duration(milliseconds: 250);
    _nextTenraiSlot = DateTime.fromMillisecondsSinceEpoch(0);
    _tenraiPausedUntil = DateTime.fromMillisecondsSinceEpoch(0);
    _tenraiWindow.clear();
  }

  /// True while jikan-edge is open-circuit (or a half-open probe is already in flight).
  static bool get jikanDown {
    final until = _jikanDownUntil;
    if (until == null) return false;
    return clock().isBefore(until) || _jikanProbing;
  }

  /// True while Tenrai is open-circuit (or a half-open probe is already in flight).
  static bool get tenraiDown {
    final until = _tenraiDownUntil;
    if (until == null) return false;
    return clock().isBefore(until) || _tenraiProbing;
  }

  static void _markJikanDown() {
    logMwl('jikan-edge marked down for ${jikanReprobe.inMinutes} min');
    _jikanDownUntil = clock().add(jikanReprobe);
  }

  static void _markTenraiDown() {
    logMwl('Tenrai marked down for ${tenraiReprobe.inMinutes} min');
    _tenraiDownUntil = clock().add(tenraiReprobe);
  }

  /// Attempts to acquire permission to call jikan-edge. Returns `null` if skipped;
  /// returns `true` if this call owns the half-open probe slot, or `false` for normal traffic.
  static bool? _acquireJikanSlot() {
    final until = _jikanDownUntil;
    if (until == null) return false;
    if (clock().isBefore(until) || _jikanProbing) return null;
    _jikanProbing = true;
    return true;
  }

  /// Attempts to acquire permission to call Tenrai. Returns `null` if skipped;
  /// returns `true` if this call owns the half-open probe slot, or `false` for normal traffic.
  static bool? _acquireTenraiSlot() {
    final until = _tenraiDownUntil;
    if (until == null) return false;
    if (clock().isBefore(until) || _tenraiProbing) return null;
    _tenraiProbing = true;
    return true;
  }

  /// Fetches [path] (`characters/1/full`, no leading slash) using **Tenrai-primary**
  /// with automatic fallback to **jikan-edge** (`Constants.jikanV4`).
  ///
  /// - When [tenrai] is true (default), Tenrai is tried first unless open-circuit.
  ///   On timeout, network error, or 5xx, Tenrai is marked down (with a single-flight
  ///   half-open probe after [tenraiReprobe]) and the request falls back to jikan-edge.
  /// - When [tenrai] is false (endpoints Tenrai lacks, e.g. `users/*`, `clubs/*`),
  ///   the request goes directly to jikan-edge (guarded by its half-open circuit breaker).
  static Future<Map<String, dynamic>?> jikanGetChecked(
    String path, {
    bool tenrai = true,
  }) async {
    var tenraiTransportFailed = false;
    if (tenrai) {
      final probe = _acquireTenraiSlot();
      if (probe != null) {
        try {
          final outcome = await _tenraiGetWithStatus(path);
          if (outcome.reachedUpstream) {
            _tenraiDownUntil = null;
            return outcome.data;
          }
          _markTenraiDown();
        } on TimeoutException {
          tenraiTransportFailed = true;
          _markTenraiDown();
        } on SocketException {
          tenraiTransportFailed = true;
          _markTenraiDown();
        } on http.ClientException {
          tenraiTransportFailed = true;
          _markTenraiDown();
        } finally {
          if (probe) _tenraiProbing = false;
        }
      }
    }

    final fallback = await _jikanEdgeGetChecked(path, rethrowTransport: !tenrai);
    // If both Tenrai and jikan-edge failed with transport errors, the device is
    // likely offline — do not keep Tenrai open-circuit for 5 minutes.
    if (tenraiTransportFailed && fallback == null && _jikanDownUntil != null) {
      _tenraiDownUntil = null;
    }
    return fallback;
  }

  static Future<Map<String, dynamic>?> _jikanEdgeGetChecked(
    String path, {
    required bool rethrowTransport,
  }) async {
    final probe = _acquireJikanSlot();
    if (probe == null) return null;
    final jikanUrl = '${Constants.jikanV4}$path';
    try {
      logMwl('hitting -> $jikanUrl');
      final response =
          await _client.get(Uri.parse(jikanUrl)).timeout(jikanTimeout);
      if (response.statusCode < 500) {
        _jikanDownUntil = null;
        if (response.statusCode == 200) {
          return _decodeJsonMap(response.body, jikanUrl);
        }
        logMwl('jikan-edge error ${response.statusCode} for $jikanUrl');
        return null;
      }
      _markJikanDown();
      return null;
    } on TimeoutException {
      _markJikanDown();
      if (rethrowTransport) rethrow;
      return null;
    } on SocketException {
      _markJikanDown();
      if (rethrowTransport) rethrow;
      return null;
    } on http.ClientException {
      _markJikanDown();
      if (rethrowTransport) rethrow;
      return null;
    } finally {
      if (probe) _jikanProbing = false;
    }
  }

  /// Tenrai [path] (no leading slash), decoded; null on a non-200 answer.
  /// Enforces 4 req/s spacing, a 120 req/min sliding window, and propagates
  /// 429 `Retry-After` pauses across concurrent callers (retrying once).
  static Future<Map<String, dynamic>?> tenraiGetChecked(String path) async {
    final outcome = await _tenraiGetWithStatus(path);
    return outcome.data;
  }

  static Future<({bool reachedUpstream, Map<String, dynamic>? data})>
      _tenraiGetWithStatus(String path) async {
    final url = '${Constants.tenraiV1}$path';
    for (var attempt = 0;; attempt++) {
      await _waitForTenraiBudget();
      final response = await retryGet(url, {}, options: quickRetry);
      if (response.statusCode == 429) {
        final pause = _parseRetryAfter(response.headers['retry-after']);
        final resumeAt = clock().add(pause);
        if (resumeAt.isAfter(_tenraiPausedUntil)) {
          _tenraiPausedUntil = resumeAt;
        }
        if (attempt == 0) {
          await sleeper(pause);
          continue;
        }
        logMwl('Tenrai rate limited (429) for $url');
        return (reachedUpstream: true, data: null);
      }
      if (response.statusCode >= 500) {
        logMwl('Tenrai error ${response.statusCode} for $url');
        return (reachedUpstream: false, data: null);
      }
      if (response.statusCode != 200) {
        logMwl('Tenrai error ${response.statusCode} for $url');
        return (reachedUpstream: true, data: null);
      }
      return (reachedUpstream: true, data: _decodeJsonMap(response.body, url));
    }
  }

  static Duration _parseRetryAfter(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      final secs = int.tryParse(trimmed);
      if (secs != null) return Duration(seconds: secs.clamp(1, 5));
      try {
        final date = HttpDate.parse(trimmed);
        final diff = date.difference(clock()).inSeconds;
        return Duration(seconds: diff.clamp(1, 5));
      } catch (_) {}
    }
    return const Duration(seconds: 1);
  }

  static Future<void> _waitForTenraiBudget() async {
    const window = Duration(minutes: 1);
    while (true) {
      final now = clock();
      if (_tenraiPausedUntil.isAfter(now)) {
        await sleeper(_tenraiPausedUntil.difference(now));
        continue;
      }
      final cutoff = now.subtract(window);
      _tenraiWindow.removeWhere((ts) => !ts.isAfter(cutoff));
      if (_tenraiWindow.length >= tenraiMaxPerMinute) {
        final waitUntil = _tenraiWindow.first.add(window);
        final wait = waitUntil.difference(now);
        await sleeper(wait.isNegative ? Duration.zero : wait);
        continue;
      }
      final slot = _nextTenraiSlot.isAfter(now) ? _nextTenraiSlot : now;
      _nextTenraiSlot = slot.add(tenraiMinGap);
      _tenraiWindow.add(slot);
      if (slot.isAfter(now)) {
        await sleeper(slot.difference(now));
      }
      return;
    }
  }

  /// Fetch an HTML page and parse it with a custom parser function.
  ///
  /// Parsing (DOM build + [fromHtml] + `toJson`) runs on a short-lived
  /// background isolate so the in-process backend never parses a large MAL
  /// page on the Flutter UI isolate. Where isolates are unavailable (web) or
  /// the parser cannot be sent, it falls back to parsing inline.
  ///
  /// [okStatuses] are the statuses whose body is parsed (MAL's search pages
  /// answer "no titles matched" with a 404 page); [options] bounds the
  /// retries (default: 8 attempts).
  static Future<T?> htmlPage<T>(
    String url,
    dynamic Function(Document) fromHtml, {
    Map<String, String>? headers,
    Set<int> okStatuses = const {200},
    RetryOptions options = _options,
  }) async {
    final response = await retryGet(url, headers ?? {}, options: options);
    if (!okStatuses.contains(response.statusCode)) {
      logMwl('HTML error ${response.statusCode} for $url');
      return null;
    }
    final body = response.body;
    dynamic parsed;
    try {
      parsed = await Isolate.run(() => parseHtml(body, fromHtml));
    } on UnsupportedError {
      // Platform has no isolate support (e.g. web): parse inline.
      parsed = parseHtml(body, fromHtml);
    } on ArgumentError catch (e) {
      // Unsendable closure/captured state cannot cross isolate boundary.
      final msg = e.toString().toLowerCase();
      if (msg.contains('isolate') || msg.contains('unsendable')) {
        parsed = parseHtml(body, fromHtml);
      } else {
        rethrow;
      }
    }
    return parsed as T?;
  }

  /// Parse [body] with [fromHtml] and turn the result into JSON-ready data
  /// (maps, lists and primitives), so it can cross isolates and be cached.
  static dynamic parseHtml(String body, dynamic Function(Document) fromHtml) {
    return toJsonReady(fromHtml(parser.parse(body)));
  }

  /// Recursively convert models (anything with `toJson`) to plain JSON data.
  static dynamic toJsonReady(dynamic value) {
    if (value == null || value is num || value is String || value is bool) {
      return value;
    }
    if (value is Map) {
      return value.map((k, v) => MapEntry('$k', toJsonReady(v)));
    }
    if (value is Iterable) return value.map(toJsonReady).toList();
    try {
      return toJsonReady((value as dynamic).toJson());
    } on NoSuchMethodError {
      return value.toString();
    }
  }
}
