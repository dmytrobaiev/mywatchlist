import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_transport.dart';

export 'package:mywatchlist/services/api/Kitsu/kitsu_transport.dart'
    show KitsuAuthSender, KitsuHttpError, KitsuRateGate, KitsuRateLimited, KitsuSessionExpired, KitsuTransport;

/// The one place that talks to the Kitsu JSON:API.
///
/// Public reads (catalogue, trending, categories) go out without a token. Everything about the
/// signed-in user goes through `sendAuthenticated`, which refreshes an expiring token, replays
/// once after a 401 and retries transient network errors of reads, so no call builds its own
/// Bearer header. Every request goes through [KitsuTransport]: reads are retried once on a
/// network failure, a 429 pauses every Kitsu call for its `Retry-After`, writes are never
/// replayed. Bodies of 32 KB or more are decoded off the UI isolate.
class KitsuHttp {
  KitsuHttp({KitsuAuthSender? auth, http.Client? publicClient, KitsuRateGate? gate})
      : transport = KitsuTransport(auth: auth, client: publicClient, gate: gate);

  /// Replaced by tests.
  static KitsuHttp instance = KitsuHttp();

  static const String base = Constants.kitsuApiUrl;
  static const String mime = 'application/vnd.api+json';
  static const Map<String, String> _headers = {'Accept': mime, 'Content-Type': mime};

  /// How the requests leave the app.
  final KitsuTransport transport;

  Uri uri(String path, [Map<String, String>? query]) {
    final url = Uri.parse('$base$path');
    return query == null || query.isEmpty ? url : url.replace(queryParameters: query);
  }

  /// GET [path] and the decoded JSON:API document. [auth] sends the user's token.
  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, String>? query,
    bool auth = false,
  }) async {
    final response =
        await transport.send('GET', uri(path, query), headers: _headers, auth: auth, write: false);
    return decode(response);
  }

  /// PATCH [path] with a JSON:API [body] as the signed-in user. Sent once: a network failure is
  /// not replayed.
  Future<Map<String, dynamic>> patchJson(String path, Map<String, dynamic> body) async {
    final response = await transport.send('PATCH', uri(path),
        headers: _headers, body: jsonEncode(body), auth: true, write: true, label: path);
    return decode(response);
  }

  /// POST [path] with a JSON:API [body] as the signed-in user. Not replayed: a follow is never
  /// created twice.
  Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body) async {
    final response = await transport.send('POST', uri(path),
        headers: _headers, body: jsonEncode(body), auth: true, write: true, label: path);
    return decode(response);
  }

  /// DELETE [path] as the signed-in user (Kitsu answers 204 with no body). Sent once.
  Future<void> deleteJson(String path) async {
    final response =
        await transport.send('DELETE', uri(path), headers: _headers, auth: true, write: true, label: path);
    await decode(response);
  }

  /// The JSON object of a 2xx answer; throws [KitsuHttpError] otherwise.
  @visibleForTesting
  Future<Map<String, dynamic>> decode(http.Response response) async {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw KitsuHttpError(response.statusCode);
    }
    if (response.bodyBytes.isEmpty) return const {};
    // Kitsu sends `application/vnd.api+json` with no charset, which `response.body` reads as
    // Latin-1 ("KaiyÅ«"): the bytes are always UTF-8.
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    final decoded = body.length > 32 * 1024 ? await compute(_decode, body) : _decode(body);
    return decoded;
  }
}

Map<String, dynamic> _decode(String body) {
  final value = json.decode(body);
  return value is Map<String, dynamic> ? value : <String, dynamic>{};
}
