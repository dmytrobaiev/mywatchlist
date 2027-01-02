import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mwl_api/client/http_connect.dart';
import 'package:mwl_commons/mwl_commons.dart';
import 'package:test/test.dart';

void main() {
  late http.Client savedClient;
  late DateTime fakeNow;
  late List<Duration> sleeps;

  setUp(() {
    savedClient = HttpConnect.client;
    HttpConnect.resetRoutingStateForTest();
    fakeNow = DateTime.utc(2026, 12, 3, 12, 0, 0);
    sleeps = <Duration>[];
    HttpConnect.clock = () => fakeNow;
    HttpConnect.sleeper = (d) async {
      sleeps.add(d);
      fakeNow = fakeNow.add(d);
    };
    HttpConnect.tenraiMinGap = Duration.zero;
  });

  tearDown(() {
    HttpConnect.client = savedClient;
    HttpConnect.resetRoutingStateForTest();
  });

  test('mwl_commons Constants.jikanV4 points to jikan-edge', () {
    expect(Constants.jikanV4, 'https://jikan.lucashdo.com/v1/');
    expect(Constants.tenraiV1, 'https://api.tenrai.org/v1/');
  });

  test('jikanGetChecked is Tenrai-primary and never calls jikan-edge on 200', () async {
    final seen = <Uri>[];
    HttpConnect.client = MockClient((req) async {
      seen.add(req.url);
      return http.Response(jsonEncode({'data': {'mal_id': 1}}), 200);
    });

    final res = await HttpConnect.jikanGetChecked('anime/1');
    expect(res?['data']?['mal_id'], 1);
    expect(seen, [Uri.parse('https://api.tenrai.org/v1/anime/1')]);
  });

  test('jikanGetChecked falls back to jikan-edge on Tenrai 503 and trips Tenrai breaker',
      () async {
    final seen = <Uri>[];
    HttpConnect.client = MockClient((req) async {
      seen.add(req.url);
      if (req.url.host == 'api.tenrai.org') {
        return http.Response('down', 503);
      }
      return http.Response(jsonEncode({'data': {'source': 'jikan-edge'}}), 200);
    });

    final first = await HttpConnect.jikanGetChecked('anime/5114');
    expect(first?['data']?['source'], 'jikan-edge');
    expect(HttpConnect.tenraiDown, isTrue);
    expect(seen.map((u) => u.host).toList(), ['api.tenrai.org', 'jikan.lucashdo.com']);

    // While Tenrai breaker is open, subsequent calls go straight to jikan-edge.
    seen.clear();
    final second = await HttpConnect.jikanGetChecked('anime/5114');
    expect(second?['data']?['source'], 'jikan-edge');
    expect(seen.map((u) => u.host).toList(), ['jikan.lucashdo.com']);
  });

  test('jikanGetChecked(tenrai: false) skips Tenrai and hits jikan-edge directly', () async {
    final seen = <Uri>[];
    HttpConnect.client = MockClient((req) async {
      seen.add(req.url);
      return http.Response(jsonEncode({'data': []}), 200);
    });

    final res = await HttpConnect.jikanGetChecked('users/alice/clubs', tenrai: false);
    expect(res?['data'], isEmpty);
    expect(seen, [Uri.parse('https://jikan.lucashdo.com/v1/users/alice/clubs')]);
  });

  test('half-open probe guard allows only one concurrent probe when _jikanDownUntil expires',
      () async {
    var failFirst = true;
    final probeGate = Completer<void>();
    var jikanHits = 0;

    HttpConnect.client = MockClient((req) async {
      jikanHits++;
      if (failFirst) {
        failFirst = false;
        throw const SocketException('unreachable');
      }
      await probeGate.future;
      return http.Response(jsonEncode({'data': {'ok': true}}), 200);
    });

    // Trip jikan-edge breaker.
    await expectLater(
      () => HttpConnect.jikanGetChecked('users/a/clubs', tenrai: false),
      throwsA(isA<SocketException>()),
    );
    expect(HttpConnect.jikanDown, isTrue);
    expect(jikanHits, 1);

    // Advance past reprobe cooldown so circuit enters half-open.
    fakeNow = fakeNow.add(HttpConnect.jikanReprobe + const Duration(seconds: 1));
    expect(HttpConnect.jikanDown, isFalse);

    final firstProbe = HttpConnect.jikanGetChecked('users/a/clubs', tenrai: false);
    // While the single half-open probe is in flight, concurrent caller must be skipped.
    final secondConcurrent = await HttpConnect.jikanGetChecked('users/b/clubs', tenrai: false);
    expect(secondConcurrent, isNull);
    await Future<void>.delayed(Duration.zero);
    expect(jikanHits, 2, reason: 'only one half-open probe may be in flight');

    probeGate.complete();
    final probeRes = await firstProbe;
    expect(probeRes?['data']?['ok'], isTrue);
    expect(HttpConnect.jikanDown, isFalse);
  });

  test('Tenrai 120 req/min sliding window throttles once budget is reached', () async {
    HttpConnect.tenraiMaxPerMinute = 3;
    var calls = 0;
    HttpConnect.client = MockClient((req) async {
      calls++;
      return http.Response(jsonEncode({'data': calls}), 200);
    });

    for (var i = 0; i < 3; i++) {
      expect(await HttpConnect.tenraiGetChecked('anime/$i'), isNotNull);
    }
    expect(sleeps, isEmpty);

    // 4th request within the same minute must wait for the 60s window to expire.
    expect(await HttpConnect.tenraiGetChecked('anime/3'), isNotNull);
    expect(sleeps, contains(const Duration(minutes: 1)));
  });

  test('Tenrai 429 propagates Retry-After pause and retries once', () async {
    var attempts = 0;
    HttpConnect.client = MockClient((req) async {
      attempts++;
      if (attempts == 1) {
        return http.Response('rate limited', 429, headers: {'retry-after': '3'});
      }
      return http.Response(jsonEncode({'data': {'recovered': true}}), 200);
    });

    final res = await HttpConnect.tenraiGetChecked('anime/1');
    expect(res?['data']?['recovered'], isTrue);
    expect(attempts, 2);
    expect(sleeps, contains(const Duration(seconds: 3)));
  });
}
