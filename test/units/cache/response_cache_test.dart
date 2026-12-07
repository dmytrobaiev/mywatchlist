import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/cache/response_cache.dart';

void main() {
  late Directory tempDir;
  late DateTime clock;
  late ResponseCache cache;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mwl_response_cache_test_');
    clock = DateTime(2026, 12, 6, 12, 0, 0);
    cache = ResponseCache(
      maxMemoryEntries: 3,
      maxDiskBytes: 256 * 1024,
      enableDisk: true,
      now: () => clock,
      directoryProvider: () async => tempDir,
    );
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('Tier 1 memory hit and Tier 2 disk hit after memory clear', () async {
    var networkCalls = 0;
    final url = Uri.parse('https://api.tenrai.org/v1/anime/52991/full');

    Future<http.Response> fetch({bool forceRefresh = false}) => cache.fetchHttp(
          key: 'tenrai:$url',
          url: url,
          freshTtl: const Duration(minutes: 10),
          forceRefresh: forceRefresh,
          networkFetch: (_) async {
            networkCalls++;
            return http.Response('{"data":{"mal_id":52991,"seq":$networkCalls}}', 200);
          },
        );

    final first = await fetch();
    expect(first.body, contains('"seq":1'));
    expect(networkCalls, 1);

    // Tier 1 memory hit.
    final second = await fetch();
    expect(second.body, contains('"seq":1'));
    expect(networkCalls, 1);

    // Clear Tier 1 memory; Tier 2 disk serves the fresh entry without network.
    cache.clearMemory();
    final fromDisk = await fetch();
    expect(fromDisk.body, contains('"seq":1'));
    expect(networkCalls, 1);

    // Force refresh bypasses cache and updates both tiers.
    final refreshed = await fetch(forceRefresh: true);
    expect(refreshed.body, contains('"seq":2'));
    expect(networkCalls, 2);
  });

  test('ETag conditional request refreshes TTL on 304 Not Modified', () async {
    final receivedEtags = <String?>[];
    final url = Uri.parse('https://api.tenrai.org/v1/anime/52991/full');

    Future<http.Response> fetch() => cache.fetchHttp(
          key: 'tenrai:$url',
          url: url,
          freshTtl: const Duration(minutes: 10),
          staleTtl: const Duration(hours: 24),
          networkFetch: (etag) async {
            receivedEtags.add(etag);
            if (etag == '"v1-etag"') {
              return http.Response('', 304, headers: {'etag': '"v1-etag"'});
            }
            return http.Response(
              '{"data":{"title":"Frieren"}}',
              200,
              headers: {'etag': '"v1-etag"'},
            );
          },
        );

    final first = await fetch();
    expect(first.statusCode, 200);
    expect(first.body, contains('Frieren'));
    expect(receivedEtags, [null]);

    // Advance past fresh TTL (within stale TTL) -> sends If-None-Match.
    clock = clock.add(const Duration(minutes: 15));
    final revalidated = await fetch();
    expect(revalidated.statusCode, 200);
    expect(revalidated.body, contains('Frieren'));
    expect(receivedEtags, [null, '"v1-etag"']);

    // Revalidated entry is now fresh again for another 10 minutes.
    clock = clock.add(const Duration(minutes: 5));
    final cachedAgain = await fetch();
    expect(cachedAgain.body, contains('Frieren'));
    expect(receivedEtags, hasLength(2));
  });

  test('stale-on-error serves expired entry when network fails offline', () async {
    final url = Uri.parse('https://api.myanimelist.net/v2/anime/52991');
    await cache.fetchHttp(
      key: 'mal:u1:$url',
      url: url,
      freshTtl: const Duration(minutes: 3),
      staleTtl: const Duration(hours: 24),
      networkFetch: (_) async => http.Response('{"id":52991,"title":"Frieren"}', 200),
    );

    clock = clock.add(const Duration(minutes: 30));
    final stale = await cache.fetchHttp(
      key: 'mal:u1:$url',
      url: url,
      freshTtl: const Duration(minutes: 3),
      staleTtl: const Duration(hours: 24),
      networkFetch: (_) async => throw const SocketException('Offline'),
    );
    expect(stale.statusCode, 200);
    expect(stale.body, contains('Frieren'));
  });

  test('in-flight deduplication shares one network fetch across concurrent callers', () async {
    var calls = 0;
    final completer = Completer<http.Response>();
    final url = Uri.parse('https://api.tenrai.org/v1/anime/1/full');

    final f1 = cache.fetchHttp(
      key: 'tenrai:$url',
      url: url,
      freshTtl: const Duration(minutes: 10),
      networkFetch: (_) {
        calls++;
        return completer.future;
      },
    );
    final f2 = cache.fetchHttp(
      key: 'tenrai:$url',
      url: url,
      freshTtl: const Duration(minutes: 10),
      networkFetch: (_) {
        calls++;
        return completer.future;
      },
    );

    completer.complete(http.Response('{"data":{"mal_id":1}}', 200));
    final results = await Future.wait([f1, f2]);
    expect(calls, 1);
    expect(results[0].body, results[1].body);
  });

  test('Tier 1 LRU eviction and prefix invalidation across memory and disk', () async {
    for (var i = 1; i <= 4; i++) {
      await cache.put(
        'mal:u1:anime:$i',
        CachedHttpResponse(
          key: 'mal:u1:anime:$i',
          statusCode: 200,
          body: '{"id":$i}',
          headers: const {},
          storedAt: clock,
          freshTtl: const Duration(minutes: 10),
          staleTtl: const Duration(hours: 1),
        ),
      );
    }
    await cache.put(
      'tenrai:anime:1',
      CachedHttpResponse(
        key: 'tenrai:anime:1',
        statusCode: 200,
        body: '{"id":1}',
        headers: const {},
        storedAt: clock,
        freshTtl: const Duration(minutes: 10),
        staleTtl: const Duration(hours: 1),
      ),
    );

    // Memory cap is 3, so oldest key was evicted from Tier 1 (still on disk).
    expect(cache.peekMemory('mal:u1:anime:1'), isNull);
    expect(await cache.get('mal:u1:anime:1'), isNotNull);

    // Prefix invalidation removes only mal:* entries (memory + disk).
    await cache.invalidatePrefix('mal:');
    expect(await cache.get('mal:u1:anime:1'), isNull);
    expect(await cache.get('mal:u1:anime:4'), isNull);
    expect(await cache.get('tenrai:anime:1'), isNotNull);
  });
}
