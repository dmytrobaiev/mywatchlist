import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mwl_api/handlers/handler_core.dart';
import 'package:mywatchlist/user/base_user.dart';
import 'package:mywatchlist/user/user_mal_v2.dart';

/// Network helpers of the MAL calls: GET with retries, authenticated
/// requests and a connectivity check. Local backend URLs are answered
/// in-process.
class MalConnect {
  static const int _maxAttempts = 8;
  static const Duration _retryTimeout = Duration(seconds: 10);

  /// No new attempt starts after this: a network that times out instead of
  /// refusing fails in about half a minute, not after eight timeouts.
  static const Duration _retryDeadline = Duration(seconds: 25);

  static HandlerCore? _handlerCore;
  static final http.Client _sharedClient = http.Client();

  @visibleForTesting
  static http.Client? httpClientForTesting;

  @visibleForTesting
  static HandlerCore? handlerCoreForTesting;

  @visibleForTesting
  static Duration Function(int attempt)? retryDelayForTesting;

  static http.Client get _client => httpClientForTesting ?? _sharedClient;

  /// Whether the URL targets the local in-process backend.
  static bool isLocalBackend(String url) => _isLocalBackend(url);

  static bool _isLocalBackend(String url) {
    return url.startsWith('http://0.0.0.0:8080') ||
        url.startsWith('http://localhost:8080') ||
        url.startsWith('http://127.0.0.1:8080');
  }

  /// Get or create the shared HandlerCore instance.
  static HandlerCore get _handler {
    if (handlerCoreForTesting != null) return handlerCoreForTesting!;
    _handlerCore ??= HandlerCore();
    return _handlerCore!;
  }

  static Duration _delayFor(int attempt) =>
      retryDelayForTesting?.call(attempt) ??
      Duration(milliseconds: 250 * attempt);

  /// Perform an HTTP GET with automatic retry on transient failures.
  /// Retries up to [_maxAttempts] times on SocketException, TimeoutException,
  /// or http.ClientException, and starts no attempt after [_retryDeadline].
  /// For local backend URLs, routes requests in-process via HandlerCore once
  /// (avoiding nested retries since the backend retries upstream calls itself)
  /// and propagates the real HTTP status code.
  static Future<http.Response> retryGet(
    String url,
    Map<String, String> headers,
  ) async {
    if (_isLocalBackend(url)) {
      final shelfResponse = await _handler.respond(Uri.parse(url));
      final body = await shelfResponse.readAsString();
      return http.Response.bytes(
        utf8.encode(body),
        shelfResponse.statusCode,
        headers: {
          'content-type':
              shelfResponse.headers['content-type'] ??
                  'application/json; charset=utf-8',
        },
      );
    }

    Object? lastError;
    final elapsed = Stopwatch()..start();

    for (int attempt = 1; attempt <= _maxAttempts; attempt++) {
      try {
        final response = await _client
            .get(Uri.parse(url), headers: headers)
            .timeout(_retryTimeout);
        return response;
      } on SocketException catch (e) {
        lastError = e;
        if (kDebugMode) {
          debugPrint('MalConnect: retry $attempt/$_maxAttempts (SocketException)');
        }
      } on TimeoutException catch (e) {
        lastError = e;
        if (kDebugMode) {
          debugPrint('MalConnect: retry $attempt/$_maxAttempts (Timeout)');
        }
      } on http.ClientException catch (e) {
        lastError = e;
        if (kDebugMode) {
          debugPrint('MalConnect: retry $attempt/$_maxAttempts (ClientException)');
        }
      }
      if (attempt < _maxAttempts) {
        await Future<void>.delayed(_delayFor(attempt));
        if (elapsed.elapsed >= _retryDeadline) break;
      }
    }

    throw lastError ?? Exception('Failed after $_maxAttempts attempts');
  }

  // ---------------------------------------------------------------------
  // Authenticated MAL requests. They always go through the refreshing path
  // of the user: token renewed before expiry, one refresh + replay on 401,
  // transient network errors retried with backoff, other 4xx never retried.
  // The Authorization header is set here; callers must not build it.
  // ---------------------------------------------------------------------

  /// Authenticated GET. Throws [MalSessionExpired] when the account has no
  /// usable credentials (signed out or session dead).
  static Future<http.Response> authGet(
    String url, {
    Map<String, String>? headers,
    BaseUser? user,
  }) =>
      _authSend(user, (client, token) => client.get(
            Uri.parse(url),
            headers: {...?headers, 'Authorization': 'Bearer $token'},
          ));

  /// Authenticated PATCH (form encoded or raw [body], as given).
  static Future<http.Response> authPatch(
    String url, {
    Map<String, String>? headers,
    Object? body,
    BaseUser? user,
  }) =>
      _authSend(user, (client, token) => client.patch(
            Uri.parse(url),
            headers: {...?headers, 'Authorization': 'Bearer $token'},
            body: body,
          ));

  /// Authenticated DELETE.
  static Future<http.Response> authDelete(
    String url, {
    Map<String, String>? headers,
    BaseUser? user,
  }) =>
      _authSend(user, (client, token) => client.delete(
            Uri.parse(url),
            headers: {...?headers, 'Authorization': 'Bearer $token'},
          ));

  static Future<http.Response> _authSend(
    BaseUser? user,
    Future<http.Response> Function(http.Client, String) send,
  ) async {
    final response = await (user ?? UserMalV2.instance).sendAuthenticated(send);
    if (response == null) throw const MalSessionExpired();
    return response;
  }

  /// Check if the device has network connectivity.
  static Future<bool> hasConnection() async {
    try {
      final result = await Connectivity().checkConnectivity();
      return !result.contains(ConnectivityResult.none);
    } catch (e) {
      return false;
    }
  }
}

/// The MAL account has no valid credentials and must sign in again.
class MalSessionExpired implements Exception {
  const MalSessionExpired();

  @override
  String toString() => 'MalSessionExpired: sign in again';
}

/// A list write was attempted while the selected account is not a
/// MyAnimeList account.
class MalAccountRequired implements Exception {
  const MalAccountRequired();

  @override
  String toString() => 'MalAccountRequired: sign in with MyAnimeList';
}
