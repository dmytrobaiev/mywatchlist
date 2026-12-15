import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/home_screen.dart' show ShellBackScope;
import 'package:mywatchlist/screens/search/general_search_screen.dart';
import 'package:mywatchlist/screens/search/search_filter_panel.dart';
import 'package:mywatchlist/screens/search/search_filters.dart';
import 'package:mywatchlist/widgets/common/scroll_chrome.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart';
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
        expect(find.byType(MyScorePill), findsOneWidget, reason: subType.name);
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

    testWidgets('compact list combines +1 (first) with status button (second)', (tester) async {
      final busy = ValueNotifier<Set<int>>(const {});
      addTearDown(busy.dispose);
      final entry = _entry(status: ListEntryStatus.current, progress: 3, total: 12);

      await pumpInApp(
        tester,
        SizedBox(
          width: 390,
          height: listRowExtent(DisplaySubType.compact),
          child: EntryListTile(
            entry: entry,
            subType: DisplaySubType.compact,
            actions: _actions(canStep: true, busy: busy),
            style: const EntryCardStyle(showStatus: true),
            now: DateTime(2026, 12, 15),
            locale: 'en',
          ),
        ),
      );

      expect(find.byType(EntryCompactSplitAction), findsOneWidget);
      final plusRect = tester.getRect(find.text('+1'));
      final statusRect = tester.getRect(find.byIcon(Icons.play_arrow_rounded));
      expect(plusRect.right, lessThan(statusRect.left));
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
  });
}

class _FakeBuildContext extends Fake implements BuildContext {}
