import 'dart:async';
import 'dart:io' show HandshakeException, HttpDate, Platform, SocketException;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/user/user_kitsu_v2.dart';

/// Kitsu answered with an error status.
class KitsuHttpError implements Exception {
  final int statusCode;
  const KitsuHttpError(this.statusCode);

  @override
  String toString() => 'KitsuHttpError($statusCode)';
}

/// Kitsu refused the call with a 429. [retryAfter] is how long Kitsu asked to wait (its
/// `Retry-After` header, else [KitsuRateGate.defaultPause]). Every Kitsu call of the app already
/// waits that long before its next request: a page only shows the error and offers to retry.
class KitsuRateLimited extends KitsuHttpError {
  final Duration retryAfter;
  const KitsuRateLimited(this.retryAfter) : super(429);

  @override
  String toString() => 'KitsuRateLimited(${retryAfter.inSeconds}s)';
}

/// The Kitsu session is gone (never signed in, or the refresh was refused): the user must sign
/// in again.
class KitsuSessionExpired implements Exception {
  const KitsuSessionExpired();

  @override
  String toString() => 'KitsuSessionExpired';
}

/// Sends one authenticated request: `UserKitsuV2.sendAuthenticated` in the app, a fake in tests.
typedef KitsuAuthSender = Future<http.Response?> Function(
  Future<http.Response> Function(http.Client client, String token) send, {
  bool? idempotent,
});

/// The pause every Kitsu request of the app keeps after a 429.
///
/// Kitsu has no global read limit (no token bucket is needed), but it may still answer 429 to a
/// burst: the `Retry-After` it sends then holds every request, JSON:API and GraphQL alike, until
/// it is over.
class KitsuRateGate {
  KitsuRateGate({DateTime Function()? clock, Future<void> Function(Duration)? sleep})
      : _clock = clock ?? DateTime.now,
        _sleep = sleep ?? _defaultSleep;

  /// The gate of the app: every Kitsu client built without fakes uses it.
  static final KitsuRateGate shared = KitsuRateGate();

  /// Wait after a 429 that carries no usable `Retry-After`.
  static const Duration defaultPause = Duration(seconds: 30);

  final DateTime Function() _clock;
  final Future<void> Function(Duration) _sleep;
  DateTime? _pausedUntil;

  static Future<void> _defaultSleep(Duration d) => Future<void>.delayed(d);

  /// End of the pause asked by the last 429, null when none is running.
  DateTime? get pausedUntil {
    final until = _pausedUntil;
    return until != null && _clock().isBefore(until) ? until : null;
  }

  /// Returns once no pause is running.
  Future<void> wait() async {
    while (true) {
      final until = _pausedUntil;
      if (until == null) return;
      final now = _clock();
      if (!now.isBefore(until)) return;
      await _sleep(until.difference(now));
    }
  }

  /// Reads one answer: a 429 starts (or lengthens) the pause and returns its length; any other
  /// status returns null.
  Duration? observe(int statusCode, Map<String, String> headers) {
    if (statusCode != 429) return null;
    final now = _clock();
    final pause = retryAfterOf(headers, now: now);
    final until = now.add(pause);
    if (_pausedUntil == null || until.isAfter(_pausedUntil!)) _pausedUntil = until;
    return pause;
  }

  /// The wait a `Retry-After` header asks for: seconds, or an HTTP date.
  static Duration retryAfterOf(Map<String, String> headers, {DateTime? now}) {
    final raw = headers['retry-after']?.trim();
    if (raw == null || raw.isEmpty) return defaultPause;
    final seconds = int.tryParse(raw);
    if (seconds != null) return seconds < 0 ? defaultPause : Duration(seconds: seconds);
    try {
      final left = HttpDate.parse(raw).difference((now ?? DateTime.now()).toUtc());
      return left.isNegative ? Duration.zero : left;
    } catch (_) {
      return defaultPause;
    }
  }
}

/// The path and the start of the query of [url], for the request log.
String _traceOf(Uri url) {
  final path = url.path.replaceFirst('/api/edge', '');
  if (url.query.isEmpty) return path;
  final q = Uri.decodeQueryComponent(url.query);
  return '$path?${q.length > 160 ? q.substring(0, 160) : q}';
}

final bool _underTest = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

/// Debug and profile builds log every Kitsu request sent (`adb logcat | grep kitsu-req`), to
/// count what a screen costs; release builds and tests log nothing.
void kitsuTraceRequest(String method, String what) {
  if (kReleaseMode || _underTest) return;
  debugPrint('kitsu-req ${DateTime.now().toIso8601String().substring(11, 19)} $method $what');
}

/// The first root fields of a GraphQL [document] (`findAnimeById,categories`), for the log.
String kitsuGraphqlFields(String document, {int take = 4}) {
  final open = document.indexOf('{');
  if (open < 0) return '';
  final fields = RegExp(r'\b([A-Za-z_][A-Za-z0-9_]*)\s*(?:\(|\{)')
      .allMatches(document.substring(open + 1))
      .map((m) => m.group(1)!)
      .where((w) => w != 'query' && w != 'mutation' && w != 'on')
      .take(take);
  return fields.join(',');
}

/// A failure that means the request may not have reached Kitsu (a closed keep-alive socket, no
/// network, a timeout): a read may be sent again.
bool kitsuNetworkFailure(Object error) =>
    error is http.ClientException ||
    error is SocketException ||
    error is TimeoutException ||
    error is HandshakeException;

/// How every Kitsu request leaves the app, JSON:API and GraphQL alike.
///
/// - Public calls go out plain on one shared client; signed-in calls go through
///   `UserKitsuV2.sendAuthenticated` (fresh token, one replay after a 401).
/// - Reads are idempotent: one network failure is retried. Writes are never replayed.
/// - Every request waits for the [KitsuRateGate] pause. A read refused with a 429 waits for its
///   `Retry-After` and is sent once more when that wait is at most [maxReadRetryWait]; otherwise,
///   and for every write, [KitsuRateLimited] is thrown.
/// - A signed-in call without a session, or answered 401, throws [KitsuSessionExpired].
class KitsuTransport {
  /// With fakes ([auth] or [client]) there is no gate unless one is passed, so tests never wait.
  KitsuTransport({
    KitsuAuthSender? auth,
    http.Client? client,
    KitsuRateGate? gate,
    this.maxReadRetryWait = const Duration(minutes: 1),
    this.timeout = const Duration(seconds: 30),
  })  : _authOverride = auth,
        _client = client,
        _gate = gate ?? (auth == null && client == null ? KitsuRateGate.shared : null);

  static final http.Client _sharedClient = http.Client();

  final KitsuAuthSender? _authOverride;
  final http.Client? _client;
  final KitsuRateGate? _gate;

  /// Longest `Retry-After` a read waits through by itself.
  final Duration maxReadRetryWait;
  final Duration timeout;

  KitsuAuthSender get _auth => _authOverride ?? UserKitsuV2.instance.sendAuthenticated;
  http.Client get _public => _client ?? _sharedClient;

  /// Requests handed to the network (tests).
  @visibleForTesting
  int sent = 0;

  /// Sends one request and returns Kitsu's answer (any status but 429, and 401 when [auth]).
  /// [label] is what the log shows after the method.
  Future<http.Response> send(
    String method,
    Uri url, {
    required Map<String, String> headers,
    String? body,
    required bool auth,
    required bool write,
    String? label,
  }) async {
    var retried = false;
    while (true) {
      await _gate?.wait();
      kitsuTraceRequest(method, label ?? _traceOf(url));
      final response = auth
          ? await _sendAuthed(method, url, headers, body, write: write)
          : await _sendPublic(method, url, headers, body, write: write);
      final pause = _gate?.observe(response.statusCode, response.headers);
      if (response.statusCode == 429) {
        final wait = pause ?? KitsuRateGate.retryAfterOf(response.headers);
        // The gate holds every request (this one included) until the pause is over.
        if (!write && !retried && _gate != null && wait <= maxReadRetryWait) {
          retried = true;
          continue;
        }
        throw KitsuRateLimited(wait);
      }
      if (auth && response.statusCode == 401) throw const KitsuSessionExpired();
      return response;
    }
  }

  Future<http.Response> _request(
      http.Client client, String method, Uri url, Map<String, String> headers, String? body) {
    final request = http.Request(method, url)..headers.addAll(headers);
    if (body != null) request.body = body;
    return client.send(request).then(http.Response.fromStream);
  }

  Future<http.Response> _sendPublic(String method, Uri url, Map<String, String> headers, String? body,
      {required bool write}) async {
    Future<http.Response> once() {
      sent++;
      return _request(_public, method, url, headers, body).timeout(timeout);
    }

    try {
      return await once();
    } catch (e) {
      // A read is sent again once: a closed keep-alive socket or a dropped connection.
      if (write || !kitsuNetworkFailure(e)) rethrow;
      return once();
    }
  }

  Future<http.Response> _sendAuthed(String method, Uri url, Map<String, String> headers, String? body,
      {required bool write}) async {
    final response = await _auth(
      (client, token) {
        sent++;
        return _request(client, method, url, {...headers, 'Authorization': 'Bearer $token'}, body);
      },
      // A read may be replayed after a network failure; a write never is.
      idempotent: !write,
    );
    if (response == null) throw const KitsuSessionExpired();
    return response;
  }
}
