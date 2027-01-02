import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/api/SimKl/simkl_http.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';

/// Shared client stand-in: honours abort triggers as IOClient does, never opens a socket.
class _Inner extends http.BaseClient {
  final List<http.BaseRequest> sent = [];
  int closed = 0;
  int aborted = 0;
  bool hang = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    sent.add(request);
    final body = request is http.Request ? request.body : '';
    if (hang) {
      final trigger = request is http.Abortable ? request.abortTrigger : null;
      if (trigger == null) return Completer<http.StreamedResponse>().future;
      await trigger;
      aborted++;
      throw http.RequestAbortedException(request.url);
    }
    return http.StreamedResponse(Stream.value(utf8.encode('ok ${request.method} $body')), 200);
  }

  @override
  void close() => closed++;
}

void main() {
  final url = Uri.parse('https://api.simkl.com/x');

  test('S8 attempts closed after their answer leave the shared client open and untouched', () async {
    final inner = _Inner();
    for (var i = 0; i < 3; i++) {
      final attempt = SimklSessionClient(inner);
      final r = await attempt.post(url, body: '{"a":1}', headers: {'Content-Type': 'application/json'});
      expect(r.body, 'ok POST {"a":1}');
      attempt.close();
    }
    expect(inner.closed, 0);
    expect(inner.aborted, 0);
    final first = inner.sent.first as http.Request;
    expect(first.headers['Content-Type'], startsWith('application/json'));
    expect(first, isA<http.Abortable>());
  });

  test('S8 closing an attempt aborts only its own running request', () async {
    final inner = _Inner()..hang = true;
    final stuck = SimklSessionClient(inner);
    final pending = stuck.get(url);
    await Future<void>.delayed(Duration.zero);
    stuck.close();
    await expectLater(pending, throwsA(isA<http.ClientException>()));
    expect(inner.aborted, 1);
    expect(inner.closed, 0);
    inner.hang = false;
    expect((await SimklSessionClient(inner).get(url)).body, 'ok GET ');
  });

  test('S8 a timed-out GET is aborted and reported as a timeout', () async {
    final inner = _Inner()..hang = true;
    await expectLater(
      SimklHttp.get(url, const {}, timeout: const Duration(milliseconds: 20), client: inner),
      throwsA(isA<TimeoutException>()),
    );
    expect(inner.aborted, 1);
  });

  test('S8 the Simkl session sends through the shared client', () {
    expect(UserSimklV2.instance.clientFactory(), isA<SimklSessionClient>());
  });
}
