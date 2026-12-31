import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/ui/core/widgets/common/locked_refresh_indicator.dart';

void main() {
  testWidgets(
      'NestedScrollView pull past threshold and reverse does not collapse header or scroll',
      (tester) async {
    final lock = RefreshLockController();
    final outerController = ScrollController();
    addTearDown(outerController.dispose);
    var refreshCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RefreshLockScope(
            controller: lock,
            child: NestedScrollView(
              controller: outerController,
              floatHeaderSlivers: true,
              physics: RefreshLockScrollPhysics(
                controller: lock,
                parent: const ClampingScrollPhysics(),
              ),
              headerSliverBuilder: (context, _) => const [
                SliverAppBar(
                  pinned: true,
                  floating: true,
                  expandedHeight: 160,
                  title: Text('Header'),
                ),
              ],
              body: LockedRefreshIndicator(
                onRefresh: () async {
                  refreshCount++;
                },
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverList.builder(
                      itemCount: 40,
                      itemBuilder: (_, i) => ListTile(title: Text('Item $i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final start = tester.getCenter(find.text('Item 2'));
    final gesture = await tester.startGesture(start);

    // Small pull below half-way keeps the refresh badge hidden (opacity 0).
    await gesture.moveBy(const Offset(0, 25));
    await tester.pump();
    final earlyOpacity = tester.widget<Opacity>(
      find.ancestor(
        of: find.byKey(const ValueKey('playful-refresh-icon')),
        matching: find.byType(Opacity),
      ).first,
    );
    expect(earlyOpacity.opacity, 0.0);

    // Pull down past the refresh threshold: content interactively shifts down
    // and reveals the progressive swipe-refresh glyph.
    await gesture.moveBy(const Offset(0, 155));
    await tester.pump();
    expect(lock.pullLocked, isTrue);
    expect(outerController.offset, 0.0);
    expect(tester.getCenter(find.text('Item 2')).dy, greaterThan(start.dy + 40));
    expect(find.byKey(const ValueKey('playful-refresh-icon')), findsOneWidget);
    final armedOpacity = tester.widget<Opacity>(
      find.ancestor(
        of: find.byKey(const ValueKey('playful-refresh-icon')),
        matching: find.byType(Opacity),
      ).first,
    );
    expect(armedOpacity.opacity, 1.0);

    // Reverse drag upward to cancel the pull without lifting the finger.
    await gesture.moveBy(const Offset(0, -180));
    await tester.pump();
    expect(outerController.offset, 0.0);

    await gesture.up();
    await tester.pumpAndSettle();

    expect(lock.pullLocked, isFalse);
    expect(refreshCount, 0);
    expect(outerController.offset, 0.0);
    expect(tester.getCenter(find.text('Item 2')).dy, closeTo(start.dy, 1.0));
  });

  testWidgets('scrolling remains enabled while refresh callback is running',
      (tester) async {
    final lock = RefreshLockController();
    final outerController = ScrollController();
    addTearDown(outerController.dispose);
    final refreshCompleter = Completer<void>();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RefreshLockScope(
            controller: lock,
            child: NestedScrollView(
              controller: outerController,
              floatHeaderSlivers: true,
              physics: RefreshLockScrollPhysics(
                controller: lock,
                parent: const ClampingScrollPhysics(),
              ),
              headerSliverBuilder: (context, _) => const [
                SliverAppBar(
                  pinned: true,
                  floating: true,
                  expandedHeight: 160,
                  title: Text('Header'),
                ),
              ],
              body: LockedRefreshIndicator(
                onRefresh: () => refreshCompleter.future,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverList.builder(
                      itemCount: 40,
                      itemBuilder: (_, i) => ListTile(title: Text('Item $i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // Trigger refresh and release while the Future is still pending.
    await tester.drag(find.text('Item 2'), const Offset(0, 260));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(lock.pullLocked, isFalse);

    // Scroll down while refresh is still in progress: must NOT be frozen.
    await tester.drag(find.text('Item 2'), const Offset(0, -240));
    await tester.pump();
    expect(outerController.offset, greaterThan(0.0));

    refreshCompleter.complete();
    await tester.pumpAndSettle();
  });

  test('Constants OAuth getters read live dotenv values', () {
    dotenv.testLoad(
      fileInput: '''
MAL_CLIENT_ID=mal_id_1
ANILIST_CLIENT_ID=al_id_1
ANILIST_CLIENT_SECRET=al_secret_1
SIMKL_CLIENT_ID=simkl_id_1
''',
    );
    expect(Constants.malclientId, 'mal_id_1');
    expect(Constants.anilistClientId, 'al_id_1');
    expect(Constants.anilistClientSecret, 'al_secret_1');
    expect(Constants.simklClientId, 'simkl_id_1');

    dotenv.testLoad(
      fileInput: '''
ANILIST_CLIENT_ID=al_id_2
ANILIST_CLIENT_SECRET=al_secret_2
''',
    );
    expect(Constants.anilistClientId, 'al_id_2');
    expect(Constants.anilistClientSecret, 'al_secret_2');
  });
}
