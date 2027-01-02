import 'dart:async';

import 'package:mwl_api/cache/cache_manager.dart';
import 'package:mwl_commons/mwl_commons.dart';
import 'package:test/test.dart';

void main() {
  final matcher = PathMatcher('anime/*id', (_, __, ___) async => {}, ['data']);

  group('CacheManager canonicalization & fromCache=false refresh (F-34)', () {
    test('strips fromCache and ttlHours and canonicalizes query param order', () {
      final a = CacheManager.canonicalKey(
        Uri.parse('http://localhost:8080/reviews?page=2&id=1&fromCache=true&ttlHours=1'),
      );
      final b = CacheManager.canonicalKey(
        Uri.parse('http://0.0.0.0:8080/reviews?id=1&fromCache=false&ttlHours=24&page=2'),
      );
      expect(a, '/reviews?id=1&page=2');
      expect(b, a);
    });

    test('fromCache=false refreshes the entry read by subsequent fromCache=true calls', () async {
      final cache = CacheManager();
      var version = 0;

      final first = await cache.getCachedResult(
        Uri.parse('http://localhost:8080/anime/1?fromCache=true&ttlHours=1'),
        matcher,
        fromCache: true,
        orElse: () async => {'data': {'v': ++version}},
      );
      expect(first!['data'], {'v': 1});
      expect(first['fromCache'], false);

      final refreshed = await cache.getCachedResult(
        Uri.parse('http://localhost:8080/anime/1?fromCache=false&ttlHours=1'),
        matcher,
        fromCache: false,
        orElse: () async => {'data': {'v': ++version}},
      );
      expect(refreshed!['data'], {'v': 2});
      expect(refreshed['fromCache'], false);

      final hit = await cache.getCachedResult(
        Uri.parse('http://localhost:8080/anime/1?fromCache=true&ttlHours=1'),
        matcher,
        fromCache: true,
        orElse: () async => {'data': {'v': ++version}},
      );
      expect(hit!['data'], {'v': 2});
      expect(hit['fromCache'], true);
      expect(version, 2);
    });
  });

  group('CacheManager deep copy safety (F-34)', () {
    test('mutating returned nested maps and lists does not corrupt cached entry', () async {
      final cache = CacheManager();
      final uri = Uri.parse('http://localhost:8080/anime/1');

      final first = await cache.getCachedResult(
        uri,
        matcher,
        orElse: () async => {
          'data': {
            'title': 'Cowboy Bebop',
            'tags': ['action', 'sci-fi'],
          },
        },
      );

      (first!['data'] as Map<String, dynamic>)['title'] = 'MUTATED';
      ((first['data'] as Map<String, dynamic>)['tags'] as List).add('CORRUPTED');

      final second = await cache.getCachedResult(
        uri,
        matcher,
        orElse: () async => throw StateError('should be served from cache'),
      );
      expect((second!['data'] as Map<String, dynamic>)['title'], 'Cowboy Bebop');
      expect((second['data'] as Map<String, dynamic>)['tags'], ['action', 'sci-fi']);
      expect(second['fromCache'], true);

      // Mutate the second copy as well and verify cache remains untouched
      ((second['data'] as Map<String, dynamic>)['tags'] as List).clear();
      final third = await cache.getCachedResult(
        uri,
        matcher,
        orElse: () async => throw StateError('should still be served from cache'),
      );
      expect((third!['data'] as Map<String, dynamic>)['tags'], ['action', 'sci-fi']);
    });
  });

  group('CacheManager LRU eviction & TTL bounds (F-34)', () {
    test('evicts least-recently-used entry when capacity is exceeded', () async {
      final cache = CacheManager(maxEntries: 3);

      cache.put('/k1', {'data': 1});
      cache.put('/k2', {'data': 2});
      cache.put('/k3', {'data': 3});

      // Touch /k1 so /k2 becomes least-recently-used
      expect(cache.get('/k1')!['data'], 1);

      cache.put('/k4', {'data': 4});
      expect(cache.length, 3);
      expect(cache.get('/k2'), isNull);
      expect(cache.get('/k1')!['data'], 1);
      expect(cache.get('/k3')!['data'], 3);
      expect(cache.get('/k4')!['data'], 4);
    });

    test('default maxEntries enforces 500-entry LRU cap', () {
      final cache = CacheManager();
      for (var i = 0; i < 550; i++) {
        cache.put('/item/$i', {'data': i});
      }
      expect(cache.length, 500);
      expect(cache.get('/item/0'), isNull);
      expect(cache.get('/item/49'), isNull);
      expect(cache.get('/item/50')!['data'], 50);
      expect(cache.get('/item/549')!['data'], 549);
    });

    test('clamps TTL bounds and expires entries accurately', () {
      var now = DateTime.utc(2026, 1, 1, 12, 0);
      final cache = CacheManager(clock: () => now);

      expect(CacheManager.clampTtlHours(0), CacheManager.minTtlHours);
      expect(CacheManager.clampTtlHours(-10), CacheManager.minTtlHours);
      expect(CacheManager.clampTtlHours(999999), CacheManager.maxTtlHours);

      cache.put('/entry', {'data': 'fresh'});

      // Even if caller passes ttlHours: 0, clamped minimum is 1 hour
      now = now.add(const Duration(minutes: 30));
      expect(cache.get('/entry', ttlHours: 0)!['data'], 'fresh');

      // After 1 hour, expires for ttlHours: 1
      now = now.add(const Duration(minutes: 31));
      expect(cache.get('/entry', ttlHours: 1), isNull);

      // Huge ttlHours is clamped to maxTtlHours (7 days)
      cache.put('/long', {'data': 'v'});
      now = now.add(const Duration(hours: CacheManager.maxTtlHours));
      expect(cache.get('/long', ttlHours: 999999), isNull);
    });
  });

  group('CacheManager in-flight deduplication & mandatoryFields (F-34)', () {
    test('deduplicates concurrent in-flight misses and isolates caller copies', () async {
      final cache = CacheManager();
      final uri = Uri.parse('http://localhost:8080/anime/99');
      final completer = Completer<Map<String, dynamic>>();
      var calls = 0;

      final f1 = cache.getCachedResult(uri, matcher, orElse: () {
        calls++;
        return completer.future;
      });
      final f2 = cache.getCachedResult(uri, matcher, orElse: () {
        calls++;
        return completer.future;
      });

      completer.complete({'data': {'list': [1]}});
      final results = await Future.wait([f1, f2]);

      expect(calls, 1);
      ((results[0]!['data'] as Map<String, dynamic>)['list'] as List).add(2);
      expect((results[1]!['data'] as Map<String, dynamic>)['list'], [1]);
    });

    test('supports mandatoryFields override (e.g. htmlOnly=true uses [html])', () async {
      final cache = CacheManager();
      final animeMatcher = PathMatcher('anime/*id', (_, __, ___) async => {}, ['api']);
      final uri = Uri.parse('http://localhost:8080/anime/1?htmlOnly=true');
      var calls = 0;

      final r1 = await cache.getCachedResult(
        uri,
        animeMatcher,
        mandatoryFields: const ['html'],
        orElse: () async {
          calls++;
          return {'html': {'title': 'Bebop'}};
        },
      );
      expect(r1!['fromCache'], false);

      final r2 = await cache.getCachedResult(
        uri,
        animeMatcher,
        mandatoryFields: const ['html'],
        orElse: () async {
          calls++;
          return {'html': {'title': 'Second'}};
        },
      );
      expect(r2!['fromCache'], true);
      expect(calls, 1);
    });
  });
}
