import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/capabilities/tracker_capabilities.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/ui/core/sheets/filter_sheet/filter_subview_host.dart';
import 'package:mywatchlist/ui/core/sheets/filter_sheet/unified_filter_sheet.dart';
import 'package:mywatchlist/ui/core/sheets/quick_edit/unified_quick_edit_sheet.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/quick_edit_sheet.dart';

void main() {
  group('FilterSubViewHost & UnifiedFilterSheet (Items 2 & 4)', () {
    testWidgets('preserves main scroll offset across sub-view navigation with zero reset flicker',
        (tester) async {
      final mainScroll = ScrollController();
      addTearDown(mainScroll.dispose);
      ScrollController? activeController;
      String? subViewId;
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return SizedBox(
                  height: 300,
                  child: FilterSubViewHost(
                    activeSubViewId: subViewId,
                    mainScrollController: mainScroll,
                    onActiveScrollControllerChanged: (c) => activeController = c,
                    mainChild: Column(
                      children: [
                        for (var i = 0; i < 30; i++)
                          SizedBox(height: 40, child: Text('Filter Row $i')),
                      ],
                    ),
                    subViewChild: Column(
                      children: [
                        for (var i = 0; i < 20; i++)
                          SizedBox(height: 40, child: Text('Genre $i')),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

      expect(activeController, same(mainScroll));

      // Scroll main filter list down to 220px.
      mainScroll.jumpTo(220);
      await tester.pump();
      expect(mainScroll.offset, 220);

      // Open Genres sub-view: main controller stays untouched at 220; active
      // controller switches to a fresh sub-view controller at offset 0.
      setHostState(() => subViewId = 'genres');
      await tester.pump();
      expect(mainScroll.offset, 220);
      expect(activeController, isNot(same(mainScroll)));
      expect(activeController!.offset, 0);

      // Return to main view: main scroll offset is STILL 220 immediately on the
      // very first frame (no jump to 0 or post-frame restore flicker).
      setHostState(() => subViewId = null);
      await tester.pump();
      expect(mainScroll.offset, 220);
      expect(activeController, same(mainScroll));
    });

    testWidgets('UnifiedFilterSheet opens declared sub-views and fires onApply', (tester) async {
      var applied = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UnifiedFilterSheet(
              title: 'Filters',
              ctaLabel: 'Apply',
              onApply: () => applied = true,
              mainBodyBuilder: (_, openSubView) => Column(
                children: [
                  ListTile(
                    title: const Text('Genres'),
                    onTap: () => openSubView('genres'),
                  ),
                ],
              ),
              subViews: {
                'genres': UnifiedFilterSubView(
                  id: 'genres',
                  title: 'Genres',
                  builder: (_) => const Text('Action Genre Chip'),
                ),
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Genres'));
      await tester.pump();
      expect(find.text('Action Genre Chip'), findsOneWidget);

      await tester.tap(find.text('Apply'));
      await tester.pump();
      expect(applied, isTrue);
    });
  });

  group('QuickEditSheet input lock & UnifiedQuickEditConfig (Items 3 & 4)', () {
    testWidgets('locks sheet state transitions while input is active (Notes sub-view)',
        (tester) async {
      late QuickEditSheetControls capturedControls;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showUnifiedQuickEditSheet<void>(
                    context: context,
                    builder: (_, scrollController, controls) {
                      capturedControls = controls;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        controls.reportHeights(
                          collapsedHeight: 360,
                          expandedHeight: 680,
                        );
                      });
                      return Material(
                        child: ListView(
                          controller: scrollController,
                          children: const [
                            SizedBox(height: 200, child: Text('Notes Editor')),
                          ],
                        ),
                      );
                    },
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Notes Editor'), findsOneWidget);
      expect(capturedControls.isExpanded.value, isFalse);

      // Activate input lock (as Notes input focus / Notes sub-view does).
      capturedControls.setInputActive?.call(true);
      await tester.pump();

      // Calling toggleSnap or vertical dragging while input is active must NOT
      // switch the sheet into expanded state or dismiss it.
      capturedControls.toggleSnap();
      await tester.pumpAndSettle();
      expect(capturedControls.isExpanded.value, isFalse);
      expect(find.text('Notes Editor'), findsOneWidget);

      // Deactivating input lock restores normal snap toggling.
      capturedControls.setInputActive?.call(false);
      await tester.pump();
      capturedControls.toggleSnap();
      await tester.pumpAndSettle();
      expect(capturedControls.isExpanded.value, isTrue);
    });

    testWidgets('Notes sub-view animates monotonically without shake as keyboard viewInsets grow',
        (tester) async {
      late QuickEditSheetControls capturedControls;
      final insets = ValueNotifier<double>(0);
      addTearDown(insets.dispose);

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => ValueListenableBuilder<double>(
            valueListenable: insets,
            builder: (context, kb, _) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                viewInsets: EdgeInsets.only(bottom: kb),
              ),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () {
                  showUnifiedQuickEditSheet<void>(
                    context: ctx,
                    builder: (_, scrollController, controls) {
                      capturedControls = controls;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        controls.reportHeights(
                          collapsedHeight: 420,
                          expandedHeight: 700,
                        );
                      });
                      return Material(
                        key: const ValueKey('notes-sheet-surface'),
                        child: ListView(
                          controller: scrollController,
                          children: const [
                            SizedBox(height: 220, child: Text('Notes Body')),
                          ],
                        ),
                      );
                    },
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      capturedControls.setSheetLocked?.call(true);
      capturedControls.reportSubViewHeight?.call(260);
      capturedControls.setInputActive?.call(true);
      await tester.pumpAndSettle();

      final tops = <double>[];
      for (final kb in const [0.0, 60.0, 120.0, 180.0, 240.0, 300.0]) {
        insets.value = kb;
        await tester.pump();
        tops.add(tester.getTopLeft(find.byKey(const ValueKey('notes-sheet-surface'))).dy);
      }
      // Top coordinate should only stay flat or move upward (decreasing dy),
      // never oscillating up-and-down across keyboard frames.
      for (var i = 1; i < tops.length; i++) {
        expect(
          tops[i],
          lessThanOrEqualTo(tops[i - 1] + 0.5),
          reason: 'sheet top must never bounce downward while keyboard opens ($tops)',
        );
      }
    });

    test('UnifiedQuickEditConfig exposes tracker capabilities declaratively', () {
      const malConfig = UnifiedQuickEditConfig(
        tracker: AccountType.myanimelist,
        kind: MediaKind.anime,
        siteId: '5114',
        title: 'Fullmetal Alchemist: Brotherhood',
      );
      const anilistConfig = UnifiedQuickEditConfig(
        tracker: AccountType.anilist,
        kind: MediaKind.anime,
        siteId: '5114',
        title: 'Fullmetal Alchemist: Brotherhood',
      );

      expect(malConfig.supportsField(EntryField.priority), isTrue);
      expect(malConfig.supportsField(EntryField.rewatchValue), isTrue);
      expect(anilistConfig.supportsField(EntryField.priority), isFalse);
      expect(anilistConfig.supportsField(EntryField.isPrivate), isTrue);
    });
  });
}
