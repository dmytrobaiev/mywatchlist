import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_transport.dart';

import '../../helpers/no_network.dart';

http.Response _json(Object body, [int status = 200, Map<String, String> headers = const {}]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', ...headers});

/// A gate whose clock only moves when it sleeps.
class _Clock {
  DateTime now = DateTime.utc(2027, 1, 1, 12);
  final List<Duration> slept = [];
  late final KitsuRateGate gate = KitsuRateGate(
    clock: () => now,
    sleep: (d) async {
      slept.add(d);
      now = now.add(d);
    },
  );
}

void main() {
  setUpAll(forbidNetwork);

  group('hosts', () {
    test('JSON:API and GraphQL both go to kitsu.app', () async {
      final urls = <Uri>[];
      final client = MockClient((r) async {
        urls.add(r.url);
        return _json({'data': {'x': 1}});
      });
      await KitsuHttp(publicClient: client).getJson('/anime/1');
      await KitsuGraphql(client: client).execute('query { x }');
      expect(Constants.kitsuApiUrl, 'https://kitsu.app/api/edge');
      expect(urls.map((u) => '${u.scheme}://${u.host}${u.path}'),
          ['https://kitsu.app/api/edge/anime/1', 'https://kitsu.app/api/graphql']);
    });
  });

  group('network failures', () {
    test('a public read is sent again once after a dropped connection', () async {
      var calls = 0;
      final client = MockClient((r) async {
        if (++calls == 1) throw http.ClientException('Connection closed');
        return _json({'data': []});
      });
      final kitsu = KitsuHttp(publicClient: client);
      expect(await kitsu.getJson('/anime'), {'data': []});
      expect(calls, 2);
    });

    test('a read fails after the second failure', () async {
      var calls = 0;
      final client = MockClient((r) async {
        calls++;
        throw const SocketException('down');
      });
      await expectLater(KitsuHttp(publicClient: client).getJson('/anime'), throwsA(isA<SocketException>()));
      expect(calls, 2);
    });

    test('a GraphQL query is retried, a mutation never is', () async {
      var calls = 0;
      final client = MockClient((r) async {
        calls++;
        throw http.ClientException('reset');
      });
      final gql = KitsuGraphql(client: client);
      await expectLater(gql.execute('query { a }'), throwsA(isA<http.ClientException>()));
      expect(calls, 2);
      calls = 0;
      await expectLater(gql.execute('mutation { b }'), throwsA(isA<http.ClientException>()));
      expect(calls, 1);
    });

    test('signed-in reads are sent idempotent, writes are not', () async {
      final flags = <String, bool?>{};
      var last = '';
      final client = MockClient((r) async {
        last = '${r.method} ${r.url.path}';
        return _json({'data': {'ok': true}});
      });
      Future<http.Response?> auth(Future<http.Response> Function(http.Client, String) send, {bool? idempotent}) async {
        final response = await send(client, 'tok');
        flags[last] = idempotent;
        return response;
      }

      final kitsu = KitsuHttp(publicClient: client, auth: auth);
      await kitsu.getJson('/library-entries', auth: true);
      await kitsu.patchJson('/library-entries/1', {});
      await kitsu.postJson('/follows', {});
      await kitsu.deleteJson('/follows/1');
      final gql = KitsuGraphql(client: client, auth: auth);
      await gql.execute('query Q { currentAccount { id } }', auth: true);
      expect(flags, {
        'GET /api/edge/library-entries': true,
        'PATCH /api/edge/library-entries/1': false,
        'POST /api/edge/follows': false,
        'DELETE /api/edge/follows/1': false,
        'POST /api/graphql': true,
      });
      await gql.execute('mutation M { libraryEntry { id } }', auth: true);
      expect(flags['POST /api/graphql'], false);
    });

    test('the token goes in the Authorization header', () async {
      late http.BaseRequest seen;
      final client = MockClient((r) async {
        seen = r;
        return _json({'data': []});
      });
      await KitsuHttp(publicClient: client, auth: (send, {idempotent}) => send(client, 'tok'))
          .getJson('/library-entries', auth: true);
      expect(seen.headers['Authorization'], 'Bearer tok');
    });

    test('no session, or a 401, is KitsuSessionExpired', () async {
      final client = MockClient((r) async => _json({}, 401));
      await expectLater(KitsuHttp(publicClient: client, auth: (send, {idempotent}) async => null).getJson('/x', auth: true),
          throwsA(isA<KitsuSessionExpired>()));
      await expectLater(
          KitsuHttp(publicClient: client, auth: (send, {idempotent}) => send(client, 't')).getJson('/x', auth: true),
          throwsA(isA<KitsuSessionExpired>()));
    });
  });

  group('429', () {
    test('a read waits for Retry-After, holds every call, and is sent once more', () async {
      final clock = _Clock();
      var calls = 0;
      final client = MockClient((r) async {
        calls++;
        if (calls == 1) return _json({}, 429, {'retry-after': '7'});
        return _json({'data': []});
      });
      final kitsu = KitsuHttp(publicClient: client, gate: clock.gate);
      expect(await kitsu.getJson('/anime'), {'data': []});
      expect(calls, 2);
      expect(clock.slept, [const Duration(seconds: 7)]);
    });

    test('a write is never replayed, and the next call waits for the pause', () async {
      final clock = _Clock();
      final methods = <String>[];
      final client = MockClient((r) async {
        methods.add(r.method);
        if (r.method == 'PATCH') return _json({}, 429, {'retry-after': '5'});
        return _json({'data': []});
      });
      final kitsu = KitsuHttp(publicClient: client, auth: (send, {idempotent}) => send(client, 't'), gate: clock.gate);
      await expectLater(
        kitsu.patchJson('/library-entries/1', {}),
        throwsA(isA<KitsuRateLimited>().having((e) => e.retryAfter, 'retryAfter', const Duration(seconds: 5))),
      );
      expect(methods, ['PATCH']);
      expect(clock.gate.pausedUntil, isNotNull);
      await kitsu.getJson('/anime');
      expect(clock.slept, [const Duration(seconds: 5)]);
      expect(methods, ['PATCH', 'GET']);
    });

    test('one pause holds JSON:API and GraphQL alike', () async {
      final clock = _Clock();
      var first = true;
      final client = MockClient((r) async {
        if (first) {
          first = false;
          return _json({}, 429, {'retry-after': '3'});
        }
        return _json({'data': {'a': 1}});
      });
      final gql = KitsuGraphql(client: client, gate: clock.gate);
      final kitsu = KitsuHttp(publicClient: client, gate: clock.gate);
      await gql.execute('query { a }');
      expect(clock.slept, [const Duration(seconds: 3)]);
      clock.gate.observe(429, {'retry-after': '2'});
      await kitsu.getJson('/anime');
      expect(clock.slept, [const Duration(seconds: 3), const Duration(seconds: 2)]);
    });

    test('a wait longer than the read limit is thrown at once', () async {
      final clock = _Clock();
      var calls = 0;
      final client = MockClient((r) async {
        calls++;
        return _json({}, 429, {'retry-after': '600'});
      });
      await expectLater(KitsuHttp(publicClient: client, gate: clock.gate).getJson('/anime'),
          throwsA(isA<KitsuRateLimited>()));
      expect(calls, 1);
      expect(clock.slept, isEmpty);
    });

    test('without a gate (fakes) a 429 is thrown without waiting', () async {
      var calls = 0;
      final client = MockClient((r) async {
        calls++;
        return _json({}, 429);
      });
      await expectLater(KitsuGraphql(client: client).execute('query { a }'), throwsA(isA<KitsuRateLimited>()));
      expect(calls, 1);
    });

    test('Retry-After: seconds, an HTTP date, or the default pause', () {
      final now = DateTime.utc(2027, 1, 1, 12);
      expect(KitsuRateGate.retryAfterOf({'retry-after': '12'}, now: now), const Duration(seconds: 12));
      expect(KitsuRateGate.retryAfterOf({'retry-after': HttpDate.format(now.add(const Duration(seconds: 40)))}, now: now),
          const Duration(seconds: 40));
      expect(KitsuRateGate.retryAfterOf({}, now: now), KitsuRateGate.defaultPause);
      expect(KitsuRateGate.retryAfterOf({'retry-after': 'soon'}, now: now), KitsuRateGate.defaultPause);
    });
  });

  group('request log', () {
    test('GraphQL requests are named by their first root fields', () {
      expect(kitsuGraphqlFields(r'query MyEntry($id: ID!) { findAnimeById(id: $id) { id myLibraryEntry { id } } }'),
          'findAnimeById,myLibraryEntry');
      expect(kitsuGraphqlFields('query { a: findAnimeById(id: 1) { id } b: globalTrending(first: 2) { nodes { id } } }'),
          'findAnimeById,globalTrending,nodes');
      expect(kitsuGraphqlFields('nothing'), '');
    });
  });

  group('GraphQL batch', () {
    test('several named fields in one request, variables declared once', () async {
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((r) async {
        bodies.add(jsonDecode(r.body) as Map<String, dynamic>);
        return _json({
          'data': {
            'anime': {'id': '1'},
            'trending': {'nodes': []},
          }
        });
      });
      final batch = await KitsuGraphql(client: client).batch({
        'anime': r'findAnimeById(id: $id) { id }',
        'trending': 'globalTrending(mediaType: ANIME, first: 2) { nodes { id } }',
      }, variables: {'id': const KitsuGqlVar('ID!', '1')});
      expect(bodies, hasLength(1));
      final query = bodies.single['query'] as String;
      expect(query, startsWith(r'query ($id: ID!) {'));
      expect(query, contains(r'anime: findAnimeById(id: $id) { id }'));
      expect(query, contains('trending: globalTrending'));
      expect(bodies.single['variables'], {'id': '1'});
      expect(batch['anime'], {'id': '1'});
      expect(batch.require('trending'), {'nodes': []});
      expect(batch.errors, isEmpty);
    });

    test('a failed field keeps its errors, the others their data', () async {
      final client = MockClient((r) async => _json({
            'data': {'a': {'id': '1'}, 'b': null, 'c': null},
            'errors': [
              {'message': 'not found', 'path': ['b']},
              {'message': 'boom'},
            ],
          }));
      final batch = await KitsuGraphql(client: client).batch({'a': 'x { id }', 'b': 'y { id }', 'c': 'z { id }'});
      expect(batch['a'], {'id': '1'});
      expect(batch.errors['b']!.messages, ['not found']);
      expect(batch.errors['c']!.messages, ['boom']);
      expect(batch.errors.containsKey('a'), isFalse);
      expect(() => batch.require('b'), throwsA(isA<KitsuGraphqlError>()));
    });

    test('an empty batch sends nothing; a bad name is refused before sending', () async {
      var calls = 0;
      final client = MockClient((r) async {
        calls++;
        return _json({'data': {}});
      });
      final gql = KitsuGraphql(client: client);
      expect((await gql.batch({})).data, isEmpty);
      expect(() => gql.batch({'not a name': 'x'}), throwsArgumentError);
      expect(calls, 0);
    });

    test('nothing usable at all throws like execute', () async {
      final client = MockClient((r) async => _json({
            'data': null,
            'errors': [
              {'message': 'bad query'}
            ],
          }));
      await expectLater(KitsuGraphql(client: client).batch({'a': 'x { id }'}), throwsA(isA<KitsuGraphqlError>()));
    });
  });
}
