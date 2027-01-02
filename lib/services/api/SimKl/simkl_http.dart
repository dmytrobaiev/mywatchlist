import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// One long-lived HTTP client for every Simkl host (the API, the CDN, simkl.com): its
/// connections stay open between calls, so a burst of requests (a detail open, the relations
/// walk, the three list checks) pays DNS, TCP and TLS once instead of once per request.
abstract final class SimklHttp {
  static http.Client? _shared;

  /// The shared client; never closed by its users.
  static http.Client get shared => _shared ??= _make();

  static http.Client _make() {
    if (kIsWeb) return http.Client();
    return IOClient(HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 15));
  }

  /// GET through [shared]; when [timeout] expires the request is aborted (its connection is
  /// dropped, the others stay) and a [TimeoutException] is thrown.
  static Future<http.Response> get(
    Uri uri,
    Map<String, String> headers, {
    required Duration timeout,
    http.Client? client,
  }) async {
    SimklHttp.trace('GET', uri);
    final abort = Completer<void>();
    final timer = Timer(timeout, abort.complete);
    final request = http.AbortableRequest('GET', uri, abortTrigger: abort.future)..headers.addAll(headers);
    try {
      return await http.Response.fromStream(await (client ?? shared).send(request));
    } on http.RequestAbortedException {
      throw TimeoutException('Simkl request timed out', timeout);
    } finally {
      timer.cancel();
    }
  }

  /// A client for one attempt of the retry policy (`BaseUser.clientFactory`) that sends through
  /// [shared]. The policy closes it after every attempt: that keeps the shared connections and
  /// only aborts the requests of this attempt that are still running (a timed-out call).
  static http.Client session() => SimklSessionClient(shared);

  static final bool _underTest = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  /// Debug and profile builds log every request sent (`adb logcat | grep simkl-req`), to
  /// count what a screen costs; release builds and tests log nothing.
  static void trace(String method, Uri uri) {
    if (kReleaseMode || _underTest) return;
    debugPrint('simkl-req ${DateTime.now().toIso8601String().substring(11, 19)} $method ${uri.host}${uri.path}');
  }
}

/// See [SimklHttp.session].
@visibleForTesting
class SimklSessionClient extends http.BaseClient {
  SimklSessionClient(this._inner);

  final http.Client _inner;
  final Set<Completer<void>> _running = {};
  bool _closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_closed) throw http.ClientException('Client is already closed.', request.url);
    SimklHttp.trace(request.method, request.url);
    final abort = Completer<void>();
    _running.add(abort);
    void done() => _running.remove(abort);
    final http.BaseRequest out;
    if (request is http.Request && request is! http.Abortable) {
      out = http.AbortableRequest(request.method, request.url, abortTrigger: abort.future)
        ..headers.addAll(request.headers)
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..persistentConnection = request.persistentConnection
        ..bodyBytes = request.bodyBytes;
    } else {
      out = request;
    }
    final http.StreamedResponse response;
    try {
      response = await _inner.send(out);
    } catch (_) {
      done();
      rethrow;
    }
    final body = response.stream.transform(StreamTransformer<List<int>, List<int>>.fromHandlers(
      handleError: (e, st, sink) {
        done();
        sink.addError(e, st);
      },
      handleDone: (sink) {
        done();
        sink.close();
      },
    ));
    return http.StreamedResponse(
      body,
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  /// Aborts what this attempt still has running; the shared client stays open.
  @override
  void close() {
    _closed = true;
    for (final abort in _running.toList()) {
      if (!abort.isCompleted) abort.complete();
    }
    _running.clear();
  }
}
