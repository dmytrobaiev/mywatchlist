import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart' show DisplaySubType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/shell/home_screen.dart' show ShellBackScope;
import 'package:mywatchlist/ui/features/search/views/general_search_screen.dart';
import 'package:mywatchlist/ui/features/search/views/search_filter_panel.dart';
import 'package:mywatchlist/ui/features/search/views/search_filters.dart';
import 'package:mywatchlist/ui/core/widgets/common/scroll_chrome.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/cards/entry_cards.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/cards/entry_parts.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import '../../helpers/pump_app.dart';

ListEntryView _entry({
  ListEntryStatus? status = ListEntryStatus.current,
  int progress = 5,
  int total = 12,
  int score = 8,
}) =>
    ListEntryView(
      id: 1,
      category: 'anime',
      title: 'Sousou no Frieren',
      imageUrl: '',
      status: status,
      progress: progress,
      total: total,
      score: score,
      meanScore: 9.2,
      mediaType: 'tv',
    );

EntryActions _actions({
  bool canStep = true,
  ValueNotifier<Set<int>>? busy,
}) =>
    EntryActions(
      onOpen: (_) {},
      onEdit: (_) {},
      onStep: canStep ? (_, __) {} : null,
      canStep: (_) => canStep,
      busy: busy ?? ValueNotifier(const {}),
    );

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  group('List layout redesign', () {
    testWidgets('omits status badge in all list densities and puts score in a pill',
        (tester) async {
      final busy = ValueNotifier<Set<int>>(const {});
      addTearDown(busy.dispose);
      final entry = _entry(status: ListEntryStatus.current, score: 9);

      for (final subType in const [
        DisplaySubType.compact,
        DisplaySubType.comfortable,
        DisplaySubType.spacious,
      ]) {
        await pumpInApp(
          tester,
          SizedBox(
            width: 390,
            height: listRowExtent(subType),
            child: EntryListTile(
              entry: entry,
              subType: subType,
              actions: _actions(busy: busy),
              style: const EntryCardStyle(showStatus: true),
              now: DateTime(2026, 12, 15),
              locale: 'en',
            ),
          ),
        );

        expect(find.byType(StatusPill), findsNothing, reason: subType.name);
        if (subType == DisplaySubType.compact) {
          expect(find.byType(MyScorePill), findsNothing, reason: subType.name);
        } else {
          expect(find.byType(MyScorePill), findsOneWidget, reason: subType.name);
        }
        expect(find.text('9'), findsOneWidget, reason: subType.name);
      }
    });

    testWidgets('other-user profile colors MyScorePill by entry status', (tester) async {
      final busy = ValueNotifier<Set<int>>(const {});
      addTearDown(busy.dispose);
      final entry = _entry(status: ListEntryStatus.completed, progress: 12, total: 12, score: 10);

      await pumpInApp(
        tester,
        SizedBox(
          width: 390,
          height: listRowExtent(DisplaySubType.comfortable),
          child: EntryListTile(
            entry: entry,
            subType: DisplaySubType.comfortable,
            actions: _actions(canStep: false, busy: busy),
            style: const EntryCardStyle(showStatus: true, colorScoreByStatus: true),
            now: DateTime(2026, 12, 15),
            locale: 'en',
          ),
        ),
      );

      final ctx = tester.element(find.byType(MyScorePill));
      final pill = tester.widget<DecoratedBox>(
        find.descendant(of: find.byType(MyScorePill), matching: find.byType(DecoratedBox)).first,
      );
      final expectedBg = entry.effectiveStatusColors(ctx)!.container;
      expect((pill.decoration as BoxDecoration).color, expectedBg);
    });

    testWidgets(
        'compact list stacks circular +1 above status button on the trailing edge and centers status when +1 is hidden',
        (tester) async {
      final busy = ValueNotifier<Set<int>>(const {});
      addTearDown(busy.dispose);
      var stepped = 0;
      var edited = 0;
      final entry = _entry(status: ListEntryStatus.current, progress: 3, total: 12, score: 8);

      await pumpInApp(
        tester,
        SizedBox(
          width: 390,
          height: listRowExtent(DisplaySubType.compact),
          child: EntryListTile(
            entry: entry,
            subType: DisplaySubType.compact,
            actions: EntryActions(
              onOpen: (_) {},
              onEdit: (_) => edited++,
              onStep: (_, d) => stepped += d,
              canStep: (_) => true,
              busy: busy,
            ),
            style: const EntryCardStyle(showStatus: true),
            now: DateTime(2026, 12, 15),
            locale: 'en',
          ),
        ),
      );

      expect(find.byType(EntryCompactSplitAction), findsNothing);
      expect(find.byType(EntryStatusButton), findsNothing);
      expect(find.byType(EntryPlusOnePill), findsNothing);
      expect(find.byType(EntryCompactSquareActions), findsOneWidget);
      final plusOneFinder = find.byKey(const ValueKey('compact-plus-one'));
      final statusFinder = find.byKey(const ValueKey('compact-status-button'));
      expect(plusOneFinder, findsOneWidget);
      expect(statusFinder, findsOneWidget);
      expect(tester.widget<Material>(plusOneFinder).shape, isA<CircleBorder>());
      expect(tester.widget<Material>(statusFinder).shape, isA<CircleBorder>());
      expect(find.text('+1'), findsOneWidget);
      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
      expect(find.text('9.20'), findsOneWidget);

      // Both trailing buttons are 32x32 circles with +1 stacked above status,
      // matching the 68dp poster height.
      final plusRect = tester.getRect(plusOneFinder);
      final statusRect = tester.getRect(statusFinder);
      expect(plusRect.width, closeTo(32.0, 0.5));
      expect(plusRect.height, closeTo(32.0, 0.5));
      expect(statusRect.width, closeTo(32.0, 0.5));
      expect(statusRect.height, closeTo(32.0, 0.5));
      expect(plusRect.bottom, lessThan(statusRect.top));
      expect(statusRect.bottom - plusRect.top, closeTo(68.0, 0.5));
      expect(plusRect.left, greaterThan(tester.getRect(find.text('Sousou no Frieren')).left));

      // Title allows wrapping to 2 lines, episode count is omitted, and user
      // score sits inline on the same metadata row as avg score.
      final titleWidget = tester.widget<Text>(find.text('Sousou no Frieren'));
      expect(titleWidget.maxLines, 2);
      expect(find.byType(ProgressText), findsNothing);
      final titleY = tester.getTopLeft(find.text('Sousou no Frieren')).dy;
      final meanY = tester.getTopLeft(find.text('9.20')).dy;
      final userScoreY = tester.getTopLeft(find.text('8')).dy;
      expect(titleY, lessThan(meanY));
      expect((userScoreY - meanY).abs(), lessThan(8.0));

      await tester.tap(plusOneFinder);
      await tester.pump();
      expect(stepped, 1);

      await tester.tap(statusFinder);
      await tester.pump();
      expect(edited, 1);

      await tester.longPress(find.text('Sousou no Frieren'));
      await tester.pump();
      expect(edited, 2);

      // Completed row hides +1 and keeps the 32x32 circular status button vertically centered.
      final completed = _entry(
        status: ListEntryStatus.completed,
        progress: 12,
        total: 12,
        score: 10,
      );
      await pumpInApp(
        tester,
        SizedBox(
          width: 390,
          height: listRowExtent(DisplaySubType.compact),
          child: EntryListTile(
            entry: completed,
            subType: DisplaySubType.compact,
            actions: _actions(canStep: false, busy: busy),
            style: const EntryCardStyle(showStatus: true),
            now: DateTime(2026, 12, 15),
            locale: 'en',
          ),
        ),
      );
      expect(find.byKey(const ValueKey('compact-plus-one')), findsNothing);
      expect(find.text('+1'), findsNothing);
      expect(statusFinder, findsOneWidget);
      expect(tester.widget<Material>(statusFinder).shape, isA<CircleBorder>());
      final actionsRect = tester.getRect(find.byType(EntryCompactSquareActions));
      final centeredStatusRect = tester.getRect(statusFinder);
      expect(centeredStatusRect.width, closeTo(32.0, 0.5));
      expect(centeredStatusRect.height, closeTo(32.0, 0.5));
      expect(centeredStatusRect.center.dy, closeTo(actionsRect.center.dy, 0.5));
      expect(find.text('10'), findsOneWidget);
    });
  });

  group('ScrollChromeController hysteresis', () {
    ScrollUpdateNotification makeUpdate({required double pixels, required double delta}) {
      return ScrollUpdateNotification(
        metrics: FixedScrollMetrics(
          minScrollExtent: 0,
          maxScrollExtent: 1000,
          pixels: pixels,
          viewportDimension: 600,
          axisDirection: AxisDirection.down,
          devicePixelRatio: 1,
        ),
        context: _FakeBuildContext(),
        scrollDelta: delta,
      );
    }

    test('hides on downward scroll and waits for deliberate upward scroll to reveal', () {
      final chrome = ScrollChromeController(hideThreshold: 28, revealThreshold: 56);
      addTearDown(chrome.dispose);
      expect(chrome.visible, isTrue);

      // Small downward drag below threshold keeps chrome visible.
      chrome.handleNotification(makeUpdate(pixels: 30, delta: 20));
      expect(chrome.visible, isTrue);

      // Exceeding hideThreshold collapses chrome.
      chrome.handleNotification(makeUpdate(pixels: 45, delta: 15));
      expect(chrome.visible, isFalse);

      // Tiny upward scroll does NOT immediately reveal chrome.
      chrome.handleNotification(makeUpdate(pixels: 25, delta: -20));
      expect(chrome.visible, isFalse);

      // Continuing upward past revealThreshold reveals chrome.
      chrome.handleNotification(makeUpdate(pixels: 12, delta: -40));
      expect(chrome.visible, isTrue);
    });
  });

  group('Search defaults and Filters predictive back', () {
    test('SearchDisplay defaults to comfortable layout', () {
      expect(SearchDisplay.defaults.subType, DisplaySubType.comfortable);
    });

    testWidgets('Back gesture closes Search Filters without calling goHome', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final sidebarOpen = ValueNotifier<bool>(false);
      addTearDown(sidebarOpen.dispose);
      var goHomeCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: ShellBackScope(
            sidebarOpen: sidebarOpen,
            closeSidebar: () {},
            onHomeTab: false,
            goHome: () => goHomeCalls++,
            child: const GeneralSearchScreen(
              category: SearchCategory.anime,
              showBackButton: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Filters panel.
      await tester.tap(find.byTooltip(S.current.Srch_Tab_Filter));
      await tester.pumpAndSettle();
      expect(find.byType(SearchFilterPanel), findsOneWidget);

      // Simulate Android system/predictive back gesture.
      final dynamic widgetsAppState = tester.state(find.byType(WidgetsApp));
      await widgetsAppState.didPopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(SearchFilterPanel), findsNothing);
      expect(goHomeCalls, 0);

      // Second back gesture (now that Filters is closed) returns to Home tab.
      await widgetsAppState.didPopRoute();
      await tester.pumpAndSettle();
      expect(goHomeCalls, 1);
    });

    testWidgets('Special # query page replaces searchbar with title + back button', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        const MaterialApp(
          home: GeneralSearchScreen(
            searchQuery: '#airing',
            category: SearchCategory.anime,
            showBackButton: false,
          ),
        ),
      );
      await tester.pump();

      // Searchbar TextField is hidden on #special pages; localized title & BackButtonIcon appear.
      expect(find.byType(TextField), findsNothing);
      expect(find.text(S.current.Top_Airing_Anime), findsOneWidget);
      expect(find.byType(BackButtonIcon), findsOneWidget);

      // Inside Search tab (showBackButton: false), tapping Back clears back to Search home.
      await tester.tap(find.byType(BackButtonIcon));
      await tester.pumpAndSettle();
      // Drain the 3s offline-check timer started by the rejected network call.
      await tester.pump(const Duration(seconds: 4));
      expect(find.byType(TextField), findsOneWidget);
    });
  });
}

class _FakeBuildContext extends Fake implements BuildContext {}
