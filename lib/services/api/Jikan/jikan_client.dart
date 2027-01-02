import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_client.dart';
import 'package:mywatchlist/services/api/jikan_source.dart';

/// HTTP gateway of every Jikan call.
///
/// Jikan allows about 3 requests per second and 60 per minute, and answers
/// `429` beyond that. Rapid navigation fires many calls at once, so this
/// client:
/// - spaces the requests by [minInterval] (one shared queue);
/// - shares one network call between identical requests in flight;
/// - keeps successful answers for [cacheTtl] (revisiting a page costs nothing);
/// - on a `429`, waits (`Retry-After`, else an exponential backoff), pauses the
///   whole queue for that time and retries up to [maxRetries] times. When Jikan
///   keeps refusing, the last `429` response is returned for the caller to
///   report;
/// - gives up on a request after [requestTimeout] (Jikan is unreachable from
///   some networks and the socket can hang for minutes), throwing
///   [JikanUnavailable]; after such a failure every request fails at once for
///   [unreachableCooldown], so a detail page does not wait once per section.
///   [resetReachability] (a Retry button) ends that pause early.
///
/// With a [source] (the app's [instance] has [JikanSource.instance]), each
/// Jikan URL goes to ONE server, [JikanSource.active], never to both at once.
/// Requests first wait for the launch choice ([JikanSource.ready]). When the
/// active server fails at the network level (timeout, network error; for
/// Tenrai a 5xx too) the source switches ([JikanSource.jikanFailed] mutes
/// Jikan, [JikanSource.tenraiFailed] goes back to Jikan only when it is not
/// muted) and the same request is sent once to the new source, after the
/// failure. A Jikan 5xx is returned to the caller unchanged. Endpoints Tenrai
/// lacks fail at once ([JikanUnavailable]) while Tenrai is the source; the
/// client pauses ([isUnreachable]) only when no source could answer.
class JikanClient {
  JikanClient({
    http.Client? client,
    this.minInterval = const Duration(milliseconds: 350),
    this.cacheTtl = const Duration(minutes: 5),
    this.maxCacheEntries = 150,
    this.maxRetries = 3,
    this.baseBackoff = const Duration(seconds: 1),
    this.maxBackoff = const Duration(seconds: 8),
    this.requestTimeout = const Duration(seconds: 12),
    this.unreachableCooldown = const Duration(seconds: 30),
    JikanSource? source,
    DateTime Function()? now,
    Future<void> Function(Duration)? delay,
  })  : _client = client,
        _source = source,
        _now = now ?? DateTime.now,
        _delay = delay ?? Future<void>.delayed,
        _queryCache = (now != null || maxCacheEntries != 150)
            ? QueryCache(maxMemoryEntries: maxCacheEntries, clock: now)
            : QueryCache.instance,
        _usesSharedCache = now == null && maxCacheEntries == 150;

  /// The client used by the app (tests may replace it with one built on a
  /// fake `http.Client`).
  static JikanClient instance = JikanClient(source: JikanSource.instance);

  final http.Client? _client;
  final JikanSource? _source;

  /// The Jikan / Tenrai selector of this client (null: Jikan only).
  JikanSource? get source => _source;
  final Duration minInterval;
  final Duration cacheTtl;
  final int maxCacheEntries;
  final int maxRetries;
  final Duration baseBackoff;
  final Duration maxBackoff;

  /// Longest wait for one answer.
  final Duration requestTimeout;

  /// How long requests fail fast after a timeout or a network error.
  final Duration unreachableCooldown;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _delay;
  final QueryCache _queryCache;
  final bool _usesSharedCache;

  DateTime _nextSlot = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _unreachableUntil;
  final Map<String, Future<http.Response>> _inFlight = {};

  static String _cacheKey(String url) => 'jikan:$url';

  /// GET [url]. [useCache] false skips both the cache and the in-flight
  /// sharing (the answer is still stored).
  Future<http.Response> get(Uri url, {bool useCache = true}) {
    final key = url.toString();
    if (useCache) {
      final cached = _queryCache.peek<http.Response>(_cacheKey(key), now: _now());
      if (cached != null) {
        return Future.value(cached);
      }
      final pending = _inFlight[key];
      if (pending != null) return pending;
    }
    final future = _fetch(url, key, useCache: useCache);
    if (useCache) {
      _inFlight[key] = future;
      future.then<void>((_) {}, onError: (_) {}).whenComplete(() {
        if (identical(_inFlight[key], future)) _inFlight.remove(key);
      });
    }
    return future;
  }

  /// Forget every stored answer.
  void clearCache() {
    if (_usesSharedCache) {
      _queryCache.invalidateByTag('jikan');
    } else {
      _queryCache.evictMemory();
    }
  }

  /// True while requests fail fast after Jikan did not answer (with a
  /// [source]: after Jikan and Tenrai both failed).
  bool get isUnreachable {
    final until = _unreachableUntil;
    return until != null && _now().isBefore(until);
  }

  /// Let the next request reach the network again (used by Retry buttons).
  /// Also bumps [retryGeneration], so answers remembered by the fallback
  /// sources are asked again. A muted Jikan stays muted (only Settings > Data
  /// sources > Test again ends a mute).
  void resetReachability() {
    _unreachableUntil = null;
    _retryGeneration++;
    _source?.tenrai.resetReachability();
  }

  int _retryGeneration = 0;

  /// Number of [resetReachability] calls (a Retry button was pressed).
  int get retryGeneration => _retryGeneration;

  void _throwIfUnreachable(Uri url) {
    if (isUnreachable) throw JikanUnavailable(url, 'unreachable, skipped');
  }

  void _markUnreachable() =>
      _unreachableUntil = _now().add(unreachableCooldown);

  Future<http.Response> _fetch(Uri url, String key, {required bool useCache}) async {
    final source = _source;
    if (source == null || !source.isJikan(url)) return _fetchJikan(url, key, null);
    _throwIfUnreachable(url);
    await source.ready;
    // Endpoints Tenrai does not serve (/users, /clubs, /watch, /userupdates,
    // non-episode /forum) always route directly to jikan-edge without muting
    // Tenrai or pausing Tenrai-backed catalogue requests.
    if (!source.tenraiServes(url)) {
      return _fetchJikan(url, key, source);
    }
    return source.active == DataSource.tenrai
        ? _viaTenrai(url, key, source, useCache: useCache)
        : _viaJikan(url, key, source, tenraiTried: false, useCache: useCache);
  }

  /// Tenrai is primary: ask it first; on HTTP 5xx mute Tenrai immediately and
  /// fall back once to `jikan-edge`. On a network/timeout error, try
  /// `jikan-edge` first and only mute Tenrai if `jikan-edge` actually answers
  /// (so losing Wi-Fi / mobile internet never mutes Tenrai).
  Future<http.Response> _viaTenrai(
    Uri url,
    String key,
    JikanSource source, {
    required bool useCache,
  }) async {
    try {
      return await _fromTenrai(url, key, source, useCache: useCache);
    } on _TenraiServerError catch (e) {
      source.tenraiFailed(verifiedOnline: true);
      return _viaJikan(
        url,
        key,
        source,
        tenraiTried: true,
        tenraiError: e,
        useCache: useCache,
      );
    } catch (e) {
      final response = await _viaJikan(
        url,
        key,
        source,
        tenraiTried: true,
        tenraiError: e,
        useCache: useCache,
      );
      // Reaching here means jikan-edge answered — internet works and Tenrai
      // specifically failed, so mute Tenrai for the configured duration.
      source.tenraiFailed(verifiedOnline: true);
      return response;
    }
  }

  /// `jikan-edge` is active (fallback): ask it; on network failure try Tenrai
  /// once unless Tenrai is muted or was just tried.
  Future<http.Response> _viaJikan(
    Uri url,
    String key,
    JikanSource source, {
    required bool tenraiTried,
    Object? tenraiError,
    required bool useCache,
  }) async {
    try {
      return await _fetchJikan(url, key, source);
    } on JikanUnavailable catch (jikanError) {
      if (!tenraiTried && source.jikanFailed()) {
        try {
          return await _fromTenrai(url, key, source, useCache: useCache);
        } on _TenraiServerError catch (e) {
          source.tenraiFailed(verifiedOnline: true);
          _markUnreachable();
          throw JikanUnavailable(url, 'Jikan: ${jikanError.reason}; Tenrai: $e');
        } catch (e) {
          // Both jikan-edge and Tenrai failed at transport level (offline):
          // do NOT mute Tenrai.
          _markUnreachable();
          throw JikanUnavailable(url, 'Jikan: ${jikanError.reason}; Tenrai: $e');
        }
      }
      _markUnreachable();
      final detail = tenraiError != null
          ? 'Tenrai: $tenraiError; Jikan: ${jikanError.reason}'
          : 'Jikan: ${jikanError.reason}';
      throw JikanUnavailable(url, detail);
    }
  }

  /// The Tenrai answer to the Jikan URL [url]; a 5xx counts as a server error.
  Future<http.Response> _fromTenrai(
    Uri url,
    String key,
    JikanSource source, {
    required bool useCache,
  }) async {
    final tenraiUrl = source.toTenrai(url);
    final response = await source.tenrai.get(tenraiUrl, useCache: useCache);
    if (response.statusCode >= 500) {
      throw _TenraiServerError(tenraiUrl, 'HTTP ${response.statusCode}');
    }
    _unreachableUntil = null;
    if (response.statusCode == 200) _store(key, response);
    return response;
  }

  /// One Jikan request (with the 429 retries). Without a [source] a failure
  /// pauses every request ([unreachableCooldown]); with one the caller
  /// switches the source instead.
  Future<http.Response> _fetchJikan(Uri url, String key, JikanSource? source) async {
    var attempt = 0;
    while (true) {
      if (source == null) _throwIfUnreachable(url);
      await _waitForSlot();
      if (source == null) _throwIfUnreachable(url);
      final http.Response rawResponse;
      final client = _client;
      try {
        final request = client != null ? client.get(url) : http.get(url);
        rawResponse = await request.timeout(requestTimeout);
      } on TimeoutException {
        if (source == null) _markUnreachable();
        throw JikanUnavailable(url, 'no answer after ${requestTimeout.inSeconds} s');
      } on http.ClientException catch (e) {
        if (source == null) _markUnreachable();
        throw JikanUnavailable(url, e.message);
      } on Exception catch (e) {
        // TLS handshake and other socket failures not wrapped by package:http.
        if (source == null) _markUnreachable();
        throw JikanUnavailable(url, '$e');
      }
      final response = _ensureUtf8Header(rawResponse);
      _unreachableUntil = null;
      if (response.statusCode == 429 && attempt < maxRetries) {
        final wait = retryDelay(response, attempt);
        if (kDebugMode) debugPrint('Jikan 429 for $url, retrying in ${wait.inMilliseconds} ms');
        _pauseQueue(wait);
        attempt++;
        continue;
      }
      if (response.statusCode == 200) _store(key, response);
      return response;
    }
  }

  /// Ensures `package:http`'s [http.Response.body] decodes UTF-8 JSON even when
  /// upstream omits `; charset=utf-8` (as `jikan-edge` does on `application/json`).
  static http.Response _ensureUtf8Header(http.Response response) {
    final ct = response.headers['content-type'];
    if (ct == null || ct.toLowerCase().contains('charset=')) return response;
    if (!ct.toLowerCase().contains('json') && !ct.toLowerCase().startsWith('text/')) {
      return response;
    }
    return http.Response.bytes(
      response.bodyBytes,
      response.statusCode,
      headers: {...response.headers, 'content-type': '$ct; charset=utf-8'},
      request: response.request,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  /// Waiting time before the retry number [attempt] (0 based): the
  /// `Retry-After` header in seconds when present, else an exponential
  /// backoff, never above [maxBackoff].
  Duration retryDelay(http.Response response, int attempt) {
    final seconds = int.tryParse(response.headers['retry-after'] ?? '');
    final wait = seconds != null
        ? Duration(seconds: seconds)
        : baseBackoff * (1 << attempt);
    return wait > maxBackoff ? maxBackoff : wait;
  }

  Future<void> _waitForSlot() {
    final now = _now();
    final slot = _nextSlot.isAfter(now) ? _nextSlot : now;
    _nextSlot = slot.add(minInterval);
    final wait = slot.difference(now);
    return wait > Duration.zero ? _delay(wait) : Future<void>.value();
  }

  /// No request leaves before [wait] has elapsed.
  void _pauseQueue(Duration wait) {
    final until = _now().add(wait);
    if (until.isAfter(_nextSlot)) _nextSlot = until;
  }

  void _store(String key, http.Response response) {
    _queryCache.putMemory<http.Response>(
      _cacheKey(key),
      response,
      staleAfter: cacheTtl,
      expireAfter: cacheTtl,
      tags: const <String>{'jikan'},
      fetchedAt: _now(),
    );
  }
}

/// Jikan did not answer in time, the network failed, or a recent failure
/// made the client skip the request.
class JikanUnavailable implements Exception {
  final Uri url;
  final String reason;
  const JikanUnavailable(this.url, this.reason);

  @override
  String toString() => 'JikanUnavailable($url): $reason';
}

class _TenraiServerError extends TenraiUnavailable {
  const _TenraiServerError(super.url, super.reason);
}
