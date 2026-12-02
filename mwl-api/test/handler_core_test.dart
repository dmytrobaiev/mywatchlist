import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mwl_api/cache/cache_manager.dart';
import 'package:mwl_api/client/http_connect.dart';
import 'package:mwl_api/handlers/handler_core.dart';
import 'package:mwl_api/mwl_local_api.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late CacheManager cache;
  late HandlerCore core;
  late http.Client previousClient;

  setUp(() {
    previousClient = HttpConnect.client;
    cache = CacheManager();
    core = HandlerCore(cacheManager: cache);
  });

  tearDown(() {
    HttpConnect.client = previousClient;
  });

  Future<(int, Map<String, dynamic>)> get(String pathAndQuery) async {
    final res = await core.respond(Uri.parse('http://localhost:8080/$pathAndQuery'));
    final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
    return (res.statusCode, body);
  }

  group('Unknown routes & HTTP verbs (F-35)', () {
    test('returns 404 on unknown routes instead of 500', () async {
      final (status, body) = await get('does/not/exist');
      expect(status, 404);
      expect(body['error'], true);
      expect(body['status'], 404);
    });

    test('handleRequestAsString returns 404 status JSON on unknown routes', () async {
      final raw = await core.handleRequestAsString(
        Uri.parse('http://localhost:8080/no/such/route'),
      );
      expect(raw, isNotNull);
      final body = jsonDecode(raw!) as Map<String, dynamic>;
      expect(body['error'], true);
      expect(body['status'], 404);
    });

    for (final method in ['POST', 'PUT', 'DELETE', 'PATCH']) {
      test('rejects $method with 405 Method Not Allowed on HandlerCore and MwlLocalApi', () async {
        final req = Request(method, Uri.parse('http://localhost:8080/news'));

        final coreRes = await core.handleRequest(req);
        expect(coreRes.statusCode, 405);
        expect(coreRes.headers['allow'], 'GET');

        final pipelineHandler = MwlLocalApi.createHandler(handlerCore: core);
        final pipeRes = await pipelineHandler(req);
        expect(pipeRes.statusCode, 405);
        expect(pipeRes.headers['allow'], 'GET');
      });
    }
  });

  group('Sanitized 500 error bodies (F-35)', () {
    test('does not leak internal exception details in 500 response body', () async {
      HttpConnect.client = MockClient((req) async {
        throw StateError('SECRET_INTERNAL_TOKEN_12345');
      });

      final (status, body) = await get('search/content?category=anime&q=naruto');
      expect(status, 500);
      expect(body['error'], true);
      expect(body['message'], 'Internal Server Error');
      expect(jsonEncode(body), isNot(contains('SECRET_INTERNAL_TOKEN_12345')));
    });
  });

  group('Parameter injection & bounds validation (F-35)', () {
    final invalidRoutes = <String, String>{
      'anime/0': 'id',
      'anime/-5': 'id',
      'manga/0': 'id',
      'character/0': 'id',
      'people/-1': 'id',
      'character/0/pics': 'id',
      'people/-3/pics': 'id',
      'news?page=0': 'page',
      'news?page=-2': 'page',
      'news?page=abc': 'page',
      'news?tag=../../admin': 'tag',
      'news?tag=foo?bar=1': 'tag',
      'featured?page=0': 'page',
      'featured?tag=../secret': 'tag',
      'reviews?id=0': 'id',
      'reviews?page=0': 'page',
      'reviews?category=../../etc': 'category',
      'content/characters?id=0': 'id',
      'content/characters?id=1&category=invalid': 'category',
      'characters?page=0': 'page',
      'people?page=-1': 'page',
      'genres?category=../../secret': 'category',
      'users/search?offset=-1': 'offset',
      'users/about?username=': 'username',
      'users/about?username=../admin': 'username',
      'users/friends?username=alice/bob': 'username',
      'users/friends?username=alice&page=0': 'page',
      'users/history?username=': 'username',
      'users/history?username=../etc': 'username',
      'users/history?username=alice&type=../../bad': 'type',
      'users/clubs?username=': 'username',
      'users/clubs?username=foo?bar=1': 'username',
      'clubs?id=0': 'id',
      'clubs?page=0': 'page',
      'clubs/type?id=0&type=members': 'id',
      'clubs/type?id=1&type=members&offset=-1': 'offset',
      'schedules?source=evil': 'source',
      'schedules?source=jikan&type=../../bad': 'type',
      'schedules?type=../../bad': 'type',
      'schedules?year=0': 'year',
      'stacks/invalid_type': 'stackType',
      'stacks/anime?page=0': 'page',
      'stacks/detail?id=0': 'id',
      'stacks/content?categoryId=0': 'categoryId',
      'stacks/content?categoryId=1&category=../bad': 'category',
      'stacks/content?categoryId=1&page=0': 'page',
      'content/featured?id=0': 'id',
      'content/featured?id=1&category=evil': 'category',
      'content/featured?id=1&name=../../admin': 'name',
      'recommendations?id=0': 'id',
      'recommendations?id=1&category=evil': 'category',
      'recommendations/recent?category=evil': 'category',
      'recommendations/recent?show=-1': 'show',
    };

    for (final entry in invalidRoutes.entries) {
      test('${entry.key} returns 400 rejecting ${entry.value}', () async {
        // Ensure any accidental upstream request fails immediately
        HttpConnect.client = MockClient((req) async {
          fail('Upstream should not be called for invalid route: ${entry.key} (tried ${req.url})');
        });
        final (status, body) = await get(entry.key);
        expect(status, 400);
        expect(body['error'], true);
        expect(body['message'], contains(entry.value));
      });
    }
  });

  group('HandlerCore caching rules (F-34)', () {
    test('anime htmlOnly=true caches and hits using [html] mandatory field', () async {
      var upstreamHits = 0;
      HttpConnect.client = MockClient((req) async {
        upstreamHits++;
        return http.Response(
          '<html><body><h1 class="title-name"><strong>Cowboy Bebop</strong></h1></body></html>',
          200,
        );
      });

      final (s1, b1) = await get('anime/1?htmlOnly=true&fromCache=true');
      expect(s1, 200);
      expect(b1['fromCache'], false);
      expect((b1['html'] as Map<String, dynamic>)['title'], 'Cowboy Bebop');
      expect(upstreamHits, 1);

      final (s2, b2) = await get('anime/1?htmlOnly=true&fromCache=true');
      expect(s2, 200);
      expect(b2['fromCache'], true);
      expect((b2['html'] as Map<String, dynamic>)['title'], 'Cowboy Bebop');
      expect(upstreamHits, 1);
    });

    test('stacks/*stackType and recommendations enforce [data] mandatory cached field', () async {
      var hits = 0;
      HttpConnect.client = MockClient((req) async {
        hits++;
        // Return 503 on first hit (produces data: null), 200 on second hit
        if (hits == 1) return http.Response('unavailable', 503);
        return http.Response('<html><body></body></html>', 200);
      });

      final (s1, b1) = await get('recommendations?id=1&category=anime');
      expect(s1, 200);
      expect(b1['data'], isNull);

      final (s2, b2) = await get('recommendations?id=1&category=anime');
      expect(s2, 200);
      expect(b2['data'], isA<List>());
      expect(b2['fromCache'], false);
      expect(hits, 2);

      // Third hit should now be cached!
      final (s3, b3) = await get('recommendations?id=1&category=anime');
      expect(s3, 200);
      expect(b3['fromCache'], true);
      expect(hits, 2);
    });
  });
}
