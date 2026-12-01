import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/jikan_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'source_fakes.dart';

Future<SharedPreferences> _prefs([Map<String, Object> values = const {}]) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  group('launch choice (Tenrai primary, jikan-edge fallback)', () {
    test('Tenrai answers the probe: Tenrai is the source, Jikan is never asked for catalogue routes',
        () async {
      final rig = SourceRig(probe: true);
      await rig.source.start(await _prefs());
      expect(rig.source.active, DataSource.tenrai);
      expect(rig.source.tenraiMuted, isFalse);
      final response = await rig.get('/anime/1/full');
      expect(response.body, contains('"tenrai"'));
      expect(rig.jikanServer.requests, isEmpty);
      expect(rig.tenraiServer.requests.single.toString(), 'https://api.tenrai.org/v1/anime/1/full');
    });

    test('Tenrai fails the probe: Jikan only, Tenrai muted one day and saved', () async {
      final rig = SourceRig(probe: false);
      final prefs = await _prefs();
      await rig.source.start(prefs);
      expect(rig.source.active, DataSource.jikan);
      expect(rig.source.tenraiMutedUntil, rig.clock.add(const Duration(days: 1)));
      await Future<void>.delayed(Duration.zero);
      expect(DateTime.parse(prefs.getString(JikanSource.mutedUntilKey)!),
          rig.clock.add(const Duration(days: 1)));

      final response = await rig.get('/anime/1/full');
      expect(response.body, contains('"jikan"'));
      expect(rig.tenraiServer.requests, isEmpty);
    });

    test('a probe that times out or throws selects Jikan', () async {
      final silent = SourceRig(probe: null);
      await silent.source.start(await _prefs());
      expect(silent.source.active, DataSource.jikan, reason: 'probeTimeout elapsed');

      final throwing = JikanSource(probe: () async => throw http.ClientException('refused'));
      await throwing.start(await _prefs());
      expect(throwing.active, DataSource.jikan);
    });

    test('the default probe: one light Tenrai request, a 5xx counts as down, a 429 as up',
        () async {
      final asked = <Uri>[];
      var status = 503;
      JikanSource build() => JikanSource(
            probeClient: MockClient((r) async {
              asked.add(r.url);
              return http.Response('{}', status);
            }),
          );
      final down = build();
      await down.start(await _prefs());
      expect(down.active, DataSource.jikan);
      expect(asked.single, JikanSource.probeUrl);
      status = 429;
      final up = build();
      await up.start(await _prefs());
      expect(up.active, DataSource.tenrai);
    });

    test('a saved mute: Jikan without probing Tenrai until the date, then a probe again', () async {
      final until = DateTime(2026, 11, 20);
      final saved = {
        JikanSource.mutedUntilKey: until.toIso8601String(),
        JikanSource.mutedSinceKey: DateTime(2026, 10, 21).toIso8601String(),
      };
      final rig = SourceRig(probe: true);
      await rig.source.start(await _prefs(saved));
      expect(rig.probe.calls, 0, reason: 'muted Tenrai is not probed');
      expect(rig.source.active, DataSource.jikan);
      expect(rig.source.tenraiMutedUntil, until);
      await rig.get('/anime/1/full');
      await rig.get('/top/anime');
      expect(rig.tenraiServer.requests, isEmpty, reason: 'muted Tenrai is never called');

      final later = SourceRig(probe: true, now: until.add(const Duration(minutes: 1)));
      await later.source.start(await _prefs(saved));
      expect(later.probe.calls, 1);
      expect(later.source.active, DataSource.tenrai);
      expect(later.source.tenraiMuted, isFalse);
    });

    test('requests wait for the probe and go only to the chosen source', () async {
      final rig = SourceRig(probe: null);
      final probing = rig.source.start(await _prefs());
      final response = rig.get('/anime/1/full');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(rig.jikanServer.requests, isEmpty, reason: 'nothing leaves before the choice');
      expect(rig.tenraiServer.requests, isEmpty);
      rig.probe.pending!.complete(false);
      await probing;
      expect((await response).body, contains('"jikan"'));
      expect(rig.tenraiServer.requests, isEmpty);
    });

    test('the wait for the probe is bounded', () async {
      final rig = SourceRig(probe: null, readyTimeout: const Duration(milliseconds: 30));
      unawaited(rig.source.start(await _prefs()));
      final response = await rig.get('/anime/1/full');
      expect(response.body, contains('"tenrai"'), reason: 'still undecided: the default primary');
    });

    test('a source never started uses Tenrai at once', () async {
      final rig = SourceRig();
      expect(await rig.source.ready.then((_) => rig.source.active), DataSource.tenrai);
      await rig.get('/anime/1/full');
      expect(rig.tenraiServer.requests, hasLength(1));
      expect(rig.probe.calls, 0);
    });
  });

  group('during the session', () {
    test('Tenrai refused: Jikan answers after the failure, Tenrai is muted, next requests skip it',
        () async {
      final rig = SourceRig(tenrai: ServerMode.refused);
      final prefs = await _prefs();
      await rig.source.start(prefs);
      expect(rig.source.active, DataSource.tenrai);

      final response = await rig.get('/anime/1/full');
      expect(response.body, contains('"jikan"'));
      expect(rig.source.active, DataSource.jikan);
      expect(rig.source.tenraiMuted, isTrue);
      expect(rig.inFlight.max, 1, reason: 'never both servers at once');
      await Future<void>.delayed(Duration.zero);
      expect(prefs.getString(JikanSource.mutedUntilKey), isNotNull);

      await rig.get('/anime/1/characters');
      expect(rig.tenraiServer.requests, hasLength(1));
      expect(rig.client.isUnreachable, isFalse);
    });

    test('a silent Tenrai: Jikan only after the Tenrai timeout, never in parallel', () async {
      final rig = SourceRig(tenrai: ServerMode.silent, requestTimeout: const Duration(milliseconds: 60));
      await rig.source.start(await _prefs());
      final watch = Stopwatch()..start();
      final response = await rig.get('/anime/1/statistics');
      expect(response.body, contains('"jikan"'));
      expect(watch.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 60)),
          reason: 'Jikan is asked only once Tenrai gave up, no hedge');
      expect(rig.source.active, DataSource.jikan);
    });

    test('many requests failing together switch once and none reaches both servers at once', () async {
      final rig = SourceRig(tenrai: ServerMode.refused);
      await rig.source.start(await _prefs());
      var changes = 0;
      rig.source.addListener(() => changes++);
      final answers = await Future.wait([
        for (final p in ['/anime/1/full', '/anime/2/full', '/anime/3/full']) rig.get(p),
      ]);
      expect(answers.every((r) => r.body.contains('"jikan"')), isTrue);
      expect(changes, 1);
      for (final p in ['/anime/1/full', '/anime/2/full', '/anime/3/full']) {
        expect(rig.tenraiServer.requests.where((u) => u.path == '/v1$p'), hasLength(1));
        expect(rig.jikanServer.requests.where((u) => u.path == '/v4$p'), hasLength(1));
      }
    });

    test('a Tenrai 5xx fails over to Jikan and mutes Tenrai', () async {
      final rig = SourceRig(tenrai: ServerMode.error503);
      await rig.source.start(await _prefs());
      final response = await rig.get('/anime/1/reviews');
      expect(response.statusCode, 200);
      expect(response.body, contains('"jikan"'));
      expect(rig.source.active, DataSource.jikan);
      expect(rig.source.tenraiMuted, isTrue);
    });

    test('Jikan down while Tenrai is muted: the request fails, Tenrai is not asked', () async {
      final rig = SourceRig(probe: false, jikan: ServerMode.refused);
      await rig.source.start(await _prefs());
      await expectLater(rig.get('/anime/1/full'), throwsA(isA<JikanUnavailable>()));
      expect(rig.tenraiServer.requests, isEmpty);
      expect(rig.client.isUnreachable, isTrue, reason: 'no source left: callers go to their fallbacks');
    });

    test('Jikan down while Tenrai is no longer muted: Tenrai takes over', () async {
      final rig = SourceRig(probe: false, jikan: ServerMode.refused);
      await rig.source.start(await _prefs({JikanSource.muteDurationKey: 'oneWeek'}));
      rig.clock = rig.clock.add(const Duration(days: 2));
      await rig.source.setMuteDuration(JikanMuteDuration.oneDay);
      expect(rig.source.tenraiMuted, isFalse);
      expect(rig.source.active, DataSource.jikan);
      final response = await rig.get('/anime/1/full');
      expect(response.body, contains('"tenrai"'));
      expect(rig.source.active, DataSource.tenrai);
      expect(rig.inFlight.max, 1);
    });

    test('endpoints Tenrai lacks route directly to jikan-edge without muting Tenrai', () async {
      final rig = SourceRig(probe: true);
      await rig.source.start(await _prefs());
      for (final path in ['/users/someone/full', '/users/someone/statistics', '/anime/1/userupdates', '/clubs/1']) {
        final response = await rig.get(path);
        expect(response.body, contains('"jikan"'));
      }
      expect(rig.jikanServer.requests, hasLength(4));
      expect(rig.tenraiServer.requests, isEmpty);
      expect(rig.source.active, DataSource.tenrai);
      expect(rig.client.isUnreachable, isFalse);
    });

    test('Retry buttons do not end a mute', () async {
      final rig = SourceRig(probe: false);
      await rig.source.start(await _prefs());
      rig.client.resetReachability();
      expect(rig.source.tenraiMuted, isTrue);
      expect(rig.source.active, DataSource.jikan);
    });
  });

  group('settings', () {
    test('Test again: Tenrai answers -> unmuted and saved; fails -> muted again from now', () async {
      final rig = SourceRig(probe: false);
      final prefs = await _prefs();
      await rig.source.start(prefs);
      expect(rig.source.active, DataSource.jikan);

      rig.probe.answer = true;
      expect(await rig.source.testAgain(), DataSource.tenrai);
      expect(rig.source.tenraiMuted, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(prefs.getString(JikanSource.mutedUntilKey), isNull);
      await rig.get('/anime/1/full');
      expect(rig.tenraiServer.requests, hasLength(1));

      rig.clock = rig.clock.add(const Duration(days: 2));
      rig.probe.answer = false;
      expect(await rig.source.testAgain(), DataSource.jikan);
      expect(rig.source.tenraiMutedUntil, rig.clock.add(const Duration(days: 1)));
    });

    test('the mute duration is saved, read at launch and applied to the next mute', () async {
      final rig = SourceRig(probe: true);
      final prefs = await _prefs();
      await rig.source.start(prefs);
      await rig.source.setMuteDuration(JikanMuteDuration.oneWeek);
      expect(prefs.getString(JikanSource.muteDurationKey), 'oneWeek');

      final next = SourceRig(probe: false);
      await next.source.start(prefs);
      expect(next.source.muteDuration, JikanMuteDuration.oneWeek);
      expect(next.source.tenraiMutedUntil, next.clock.add(const Duration(days: 7)));
    });

    test('changing the mute duration updates an active mute from its start', () async {
      final start = DateTime(2026, 10, 30, 12);
      final rig = SourceRig(probe: false, now: start);
      await rig.source.start(await _prefs());
      await rig.source.setMuteDuration(JikanMuteDuration.threeDays);
      expect(rig.source.tenraiMutedUntil, start.add(const Duration(days: 3)));
    });

    test('baseFor follows the active source and Tenrai coverage', () async {
      final rig = SourceRig(probe: true);
      await rig.source.start(await _prefs());
      expect(rig.source.baseFor('/anime/1/full'), JikanSource.tenraiBase);
      expect(rig.source.baseFor('/users/Xinil/full'), JikanSource.jikanBase);
      expect(rig.source.baseFor('/anime/1/userupdates'), JikanSource.jikanBase);
      rig.source.tenraiFailed();
      expect(rig.source.baseFor('/anime/1/full'), JikanSource.jikanBase);
    });
  });
}
