import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mwl_api/handlers/handler_core.dart';
import 'package:mywatchlist/services/api/MAL/mal_connect.dart';
// ignore: depend_on_referenced_packages
import 'package:shelf/shelf.dart' as shelf;

class _FakeHandlerCore extends HandlerCore {
  final Future<shelf.Response> Function(Uri uri) onRespond;
  int calls = 0;

  _FakeHandlerCore(this.onRespond);

  @override
  Future<shelf.Response> respond(Uri uri) {
    calls++;
    return onRespond(uri);
  }
}

void main() {
  setUp(() {
    MalConnect.retryDelayForTesting = (_) => Duration.zero;
  });

  tearDown(() {
    MalConnect.httpClientForTesting = null;
    MalConnect.handlerCoreForTesting = null;
    MalConnect.retryDelayForTesting = null;
  });

  group('MalConnect.retryGet / retryPut ClientException handling (F-36)', () {
    test('retryGet catches http.ClientException and retries until success', () async {
      var attempts = 0;
      MalConnect.httpClientForTesting = MockClient((req) async {
        attempts++;
        if (attempts < 3) {
          throw http.ClientException('connection reset', req.url);
        }
        return http.Response(jsonEncode({'ok': true}), 200);
      });

      final res = await MalConnect.retryGet('https://example.test/data', {});
      expect(res.statusCode, 200);
      expect(attempts, 3);
    });

    test('retryGet throws http.ClientException after exhausting attempts', () async {
      var attempts = 0;
      MalConnect.httpClientForTesting = MockClient((req) async {
        attempts++;
        throw http.ClientException('boom', req.url);
      });

      await expectLater(
        MalConnect.retryGet('https://example.test/fail', {}),
        throwsA(isA<http.ClientException>()),
      );
      expect(attempts, 8);
    });

    test('retryPut catches http.ClientException and retries until success', () async {
      var attempts = 0;
      MalConnect.httpClientForTesting = MockClient((req) async {
        attempts++;
        if (attempts < 2) {
          throw http.ClientException('broken pipe', req.url);
        }
        return http.Response(jsonEncode({'updated': true}), 200);
      });

      final res = await MalConnect.retryPut(
        'https://example.test/update',
        {},
        body: {'score': '9'},
      );
      expect(res.statusCode, 200);
      expect(attempts, 2);
    });
  });

  group('MalConnect in-process local backend routing (F-36)', () {
    test('propagates real HTTP status codes (400, 404, 500, 200) instead of hardcoding 200', () async {
      final realCore = HandlerCore();
      MalConnect.handlerCoreForTesting = realCore;

      final bad = await MalConnect.retryGet('http://localhost:8080/anime/0', {});
      expect(bad.statusCode, 400);

      final missing = await MalConnect.retryGet('http://127.0.0.1:8080/unknown/route', {});
      expect(missing.statusCode, 404);

      final fake500 = _FakeHandlerCore((uri) async => shelf.Response.internalServerError(
            body: jsonEncode({'error': true, 'message': 'Internal Server Error'}),
            headers: {'content-type': 'application/json; charset=utf-8'},
          ));
      MalConnect.handlerCoreForTesting = fake500;
      final err = await MalConnect.retryGet('http://0.0.0.0:8080/news', {});
      expect(err.statusCode, 500);
      expect(fake500.calls, 1);

      final fake200 = _FakeHandlerCore((uri) async => shelf.Response.ok(
            jsonEncode({'data': [1, 2]}),
            headers: {'content-type': 'application/json; charset=utf-8'},
          ));
      MalConnect.handlerCoreForTesting = fake200;
      final ok = await MalConnect.retryGet('http://localhost:8080/news', {});
      expect(ok.statusCode, 200);
      expect(jsonDecode(ok.body), {'data': [1, 2]});
      expect(fake200.calls, 1);
    });

    test('does not perform nested 8x8=64x retries for local backend calls', () async {
      final fake = _FakeHandlerCore((uri) async {
        throw const SocketException('upstream unreachable');
      });
      MalConnect.handlerCoreForTesting = fake;

      await expectLater(
        MalConnect.retryGet('http://0.0.0.0:8080/anime/1', {}),
        throwsA(isA<SocketException>()),
      );
      expect(
        fake.calls,
        1,
        reason: 'Local backend calls must run once without outer 8x retry loop',
      );
    });

    test('does not retry TimeoutException on local backend calls', () async {
      final fake = _FakeHandlerCore((uri) async {
        throw TimeoutException('timed out');
      });
      MalConnect.handlerCoreForTesting = fake;

      await expectLater(
        MalConnect.retryGet('http://localhost:8080/anime/1', {}),
        throwsA(isA<TimeoutException>()),
      );
      expect(fake.calls, 1);
    });
  });
}
