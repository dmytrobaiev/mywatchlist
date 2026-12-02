import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mwl_api/client/http_connect.dart';
import 'package:retry/retry.dart';
import 'package:test/test.dart';

int _callingIsolateParseCalls = 0;

dynamic _throwingFormatParser(Document doc) {
  _callingIsolateParseCalls++;
  throw const FormatException('Not a MyAnimeList page');
}

void main() {
  late HttpServer server;
  late String baseUrl;

  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://${server.address.address}:${server.port}';
    server.listen((request) {
      switch (request.uri.path) {
        case '/short-error':
          request.response
            ..statusCode = 404
            ..write('Not Found');
        case '/empty-error':
          request.response.statusCode = 500;
        case '/invalid-json':
          request.response
            ..statusCode = 200
            ..write('<html>not json</html>');
        case '/json-list':
          request.response
            ..statusCode = 200
            ..write('[1, 2, 3]');
        case '/valid-json':
          request.response
            ..statusCode = 200
            ..write(jsonEncode({'ok': true, 'id': 42}));
        case '/bad-html':
          request.response
            ..statusCode = 200
            ..write('<html><body>maintenance</body></html>');
        default:
          request.response.statusCode = 404;
      }
      request.response.close();
    });
  });

  tearDownAll(() async {
    await server.close(force: true);
  });

  group('HttpConnect.retryGetChecked', () {
    test('does not throw RangeError on short error bodies (< 200 chars)', () async {
      final result = await HttpConnect.retryGetChecked('$baseUrl/short-error', {});
      expect(result, isNull);
    });

    test('does not throw RangeError on empty error bodies', () async {
      final result = await HttpConnect.retryGetChecked('$baseUrl/empty-error', {});
      expect(result, isNull);
    });

    test('returns null on malformed JSON instead of throwing FormatException', () async {
      final result = await HttpConnect.retryGetChecked('$baseUrl/invalid-json', {});
      expect(result, isNull);
    });

    test('returns null on non-object JSON instead of throwing TypeError', () async {
      final result = await HttpConnect.retryGetChecked('$baseUrl/json-list', {});
      expect(result, isNull);
    });

    test('decodes valid JSON objects', () async {
      final result = await HttpConnect.retryGetChecked('$baseUrl/valid-json', {});
      expect(result, {'ok': true, 'id': 42});
    });
    test('uses shared HttpConnect.client instance across requests', () async {
      final previous = HttpConnect.client;
      var requests = 0;
      try {
        HttpConnect.client = MockClient((req) async {
          requests++;
          return http.Response(jsonEncode({'n': requests}), 200);
        });

        final r1 = await HttpConnect.retryGetChecked('https://shared.test/1', {});
        final r2 = await HttpConnect.retryGetChecked('https://shared.test/2', {});
        expect(r1, {'n': 1});
        expect(r2, {'n': 2});
        expect(requests, 2);
      } finally {
        HttpConnect.client = previous;
      }
    });
  });

  group('HttpConnect.htmlPage', () {
    test('does not re-parse on calling isolate after parser FormatException', () async {
      _callingIsolateParseCalls = 0;
      await expectLater(
        HttpConnect.htmlPage(
          '$baseUrl/bad-html',
          _throwingFormatParser,
          options: const RetryOptions(maxAttempts: 1),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        _callingIsolateParseCalls,
        0,
        reason: 'FormatException from background isolate must not trigger synchronous re-parse on calling isolate',
      );
    });
  });
}
