import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, SocketException;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/music/music_query_pack.dart';

/// AnimeThemes did not answer, or answered with GraphQL errors.
class MusicApiError implements Exception {
  final String message;
  final int? status;
  const MusicApiError(this.message, {this.status});

  @override
  String toString() => 'MusicApiError($status): $message';
}

/// Client of AnimeThemes' public GraphQL API (`graphql.animethemes.moe`, no key). Queries come
/// from the [MusicQueryPackLoader] by name. A read failing on the network is sent once more; a
/// `429` waits for `Retry-After` (at most 30 s) and pauses every call meanwhile.
///
/// Debug and profile builds log each request: `adb logcat | grep music-req`.
class AnimeThemesClient {
  AnimeThemesClient({http.Client Function()? client, MusicQueryPackLoader? pack})
      : _client = client,
        _pack = pack;

  static AnimeThemesClient instance = AnimeThemesClient();

  static final Uri endpoint = Uri.https('graphql.animethemes.moe', '/');

  final http.Client Function()? _client;
  final MusicQueryPackLoader? _pack;

  MusicQueryPackLoader get _packs => _pack ?? MusicQueryPackLoader.instance;

  /// Calls wait until then (a `429` was answered).
  DateTime? _pausedUntil;

  /// Requests sent (tests count them).
  int sent = 0;

  /// The `data` of the query [name] with [variables].
  Future<Map<String, dynamic>> query(String name, [Map<String, Object?> variables = const {}]) async {
    final pack = await _packs.load();
    final body = jsonEncode({'query': pack.query(name), 'variables': variables});
    for (var attempt = 0;; attempt++) {
      await _waitForPause();
      final http.Response res;
      try {
        res = await _post(body, name, variables);
      } on SocketException catch (e) {
        if (attempt == 0) continue;
        throw MusicApiError('network: $e');
      } on TimeoutException {
        if (attempt == 0) continue;
        throw const MusicApiError('timeout');
      } on http.ClientException catch (e) {
        if (attempt == 0) continue;
        throw MusicApiError('network: $e');
      }
      if (res.statusCode == 429 && attempt < 2) {
        final seconds = int.tryParse(res.headers['retry-after'] ?? '') ?? 5;
        _pausedUntil = DateTime.now().add(Duration(seconds: seconds.clamp(1, 30)));
        continue;
      }
      if (res.statusCode >= 500 && attempt == 0) continue;
      if (res.statusCode != 200) throw MusicApiError('HTTP ${res.statusCode}', status: res.statusCode);
      final Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(res.bodyBytes));
      } catch (_) {
        throw const MusicApiError('not JSON');
      }
      if (decoded is! Map) throw const MusicApiError('not an object');
      final data = decoded['data'];
      final errors = decoded['errors'];
      if (data is! Map<String, dynamic>) {
        throw MusicApiError(errors is List && errors.isNotEmpty ? '${errors.first}' : 'no data');
      }
      if (errors is List && errors.isNotEmpty && kDebugMode) {
        debugPrint('AnimeThemes $name: ${errors.first}');
      }
      return data;
    }
  }

  Future<void> _waitForPause() async {
    final until = _pausedUntil;
    if (until == null) return;
    final left = until.difference(DateTime.now());
    if (left > Duration.zero) await Future<void>.delayed(left);
  }

  Future<http.Response> _post(String body, String name, Map<String, Object?> variables) async {
    final custom = _client?.call();
    final c = custom ?? http.Client();
    sent++;
    _trace(name, variables);
    try {
      return await c
          .post(endpoint,
              headers: const {
                'content-type': 'application/json',
                'accept': 'application/json',
                'user-agent': 'MyWatchList',
              },
              body: body)
          .timeout(const Duration(seconds: 20));
    } finally {
      c.close();
    }
  }

  static final bool _silent = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  static void _trace(String name, Map<String, Object?> variables) {
    if (kReleaseMode || _silent) return;
    final vars = jsonEncode(variables);
    debugPrint('music-req ${DateTime.now().toIso8601String().substring(11, 19)} $name '
        '${vars.length > 120 ? vars.substring(0, 120) : vars}');
  }
}
