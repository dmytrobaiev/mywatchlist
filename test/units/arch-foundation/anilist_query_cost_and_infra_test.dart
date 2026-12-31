import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/services/connectivity_monitor.dart';
import 'package:mywatchlist/data/services/rate_limit_registry.dart';
import 'package:mywatchlist/data/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/ui/core/scroll/scroll_chrome_controller.dart';

void main() {
  group('AnilistRateLimiter queryCost & RateLimitRegistry', () {
    test('estimates higher cost for multi-alias / Page batches than simple queries', () {
      const simple = 'query (\$id: Int) { Media(id: \$id) { id title { romaji } } }';
      const batched = '''
        query {
          trending: Page(page: 1, perPage: 10) { media { id } }
          popular: Page(page: 1, perPage: 10) { media { id } }
          upcoming: Page(page: 1, perPage: 10) { media { id } }
          top: Page(page: 1, perPage: 10) { media { id } }
        }
      ''';

      final simpleCost = AnilistRateLimiter.estimateQueryCost(simple);
      final batchedCost = AnilistRateLimiter.estimateQueryCost(batched);

      expect(simpleCost, 1);
      expect(batchedCost, greaterThan(simpleCost));
      expect(batchedCost, lessThanOrEqualTo(4));
    });

    test('weighted acquire deducts queryCost tokens and records telemetry', () async {
      final now = DateTime.utc(2026, 6, 1, 12, 0);
      final limiter = AnilistRateLimiter(
        limit: 10,
        clock: () => now,
        sleep: (_) async {},
      );
      await limiter.acquire(cost: 3);
      expect(limiter.available, 7);

      final registry = RateLimitRegistry(clock: () => now);
      registry.record(source: 'anilist', limit: 30, remaining: 22);
      registry.record(
        source: 'anilist',
        remaining: 0,
        pausedUntil: now.add(const Duration(seconds: 45)),
        hit429: true,
      );

      final snap = registry.snapshotOf('anilist');
      expect(snap, isNotNull);
      expect(snap!.limit, 30);
      expect(snap.remaining, 0);
      expect(snap.total429s, 1);
      expect(snap.isPausedAt(now), isTrue);
      expect(snap.remainingPauseAt(now), const Duration(seconds: 45));
    });
  });

  group('ConnectivityMonitor', () {
    test('debounces transient offline blips and emits onReconnect immediately', () async {
      final controller = StreamController<List<ConnectivityResult>>.broadcast();
      addTearDown(controller.close);

      final monitor = ConnectivityMonitor(
        stream: controller.stream,
        checkInitial: () async => <ConnectivityResult>[ConnectivityResult.wifi],
        offlineDebounce: const Duration(milliseconds: 80),
      );
      addTearDown(monitor.dispose);

      var reconnectCount = 0;
      final sub = monitor.onReconnect.listen((_) => reconnectCount++);
      addTearDown(sub.cancel);

      await monitor.start();
      expect(monitor.isOffline, isFalse);

      // Brief blip < debounce does not mark offline.
      controller.add(<ConnectivityResult>[ConnectivityResult.none]);
      await Future<void>.delayed(const Duration(milliseconds: 25));
      controller.add(<ConnectivityResult>[ConnectivityResult.mobile]);
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(monitor.isOffline, isFalse);
      expect(reconnectCount, 0);

      // Sustained offline triggers offline state, then online emits onReconnect.
      controller.add(<ConnectivityResult>[ConnectivityResult.none]);
      await Future<void>.delayed(const Duration(milliseconds: 110));
      expect(monitor.isOffline, isTrue);

      controller.add(<ConnectivityResult>[ConnectivityResult.wifi]);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(monitor.isOffline, isFalse);
      expect(reconnectCount, 1);
    });
  });

  group('ScrollChromeController', () {
    testWidgets('hides chrome past threshold on downward scroll and shows on upward scroll',
        (tester) async {
      final chrome = ScrollChromeController(threshold: 30);
      addTearDown(chrome.dispose);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotificationListener<ScrollNotification>(
              onNotification: chrome.handleScrollNotification,
              child: ListView.builder(
                controller: scroll,
                itemCount: 40,
                itemExtent: 60,
                itemBuilder: (_, i) => Text('Item $i'),
              ),
            ),
          ),
        ),
      );

      expect(chrome.isVisible, isTrue);

      // Small scroll below threshold keeps chrome visible.
      scroll.jumpTo(15);
      await tester.pump();
      expect(chrome.isVisible, isTrue);

      // Further downward scroll past 30px hides chrome.
      scroll.jumpTo(120);
      await tester.pump();
      expect(chrome.isVisible, isFalse);

      // Upward scroll past 30px reveals chrome.
      scroll.jumpTo(60);
      await tester.pump();
      expect(chrome.isVisible, isTrue);
    });
  });
}
