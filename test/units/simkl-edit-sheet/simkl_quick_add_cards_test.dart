import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/relations/simkl_related_grid_screen.dart';
import 'package:mywatchlist/widgets/Simkl/detail/simkl_detail_widgets.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

import '../../helpers/no_network.dart';

const _off = ListEntryView(id: 1, category: 'anime', title: 'Off the list');
const _on = ListEntryView(id: 2, category: 'anime', title: 'On the list', status: ListEntryStatus.current);

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(body: child),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the detail rows: "+" of a title off the list quick-adds, long press edits', (tester) async {
    final added = <int>[];
    final edited = <int>[];
    await pump(
      tester,
      SimklEntryCardRow(entries: const [_off, _on], onOpen: (_) {}, onEdit: edited.add, onQuickAdd: added.add),
    );
    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pump();
    expect(added, [0]);
    expect(edited, isEmpty);

    await tester.longPress(find.text('Off the list'), warnIfMissed: false); // the card's ink covers its text
    await tester.pump();
    expect(edited, [0]);
    expect(added, [0], reason: 'a long press never adds');
  });

  testWidgets('the related grid: same split', (tester) async {
    var added = 0;
    var edited = 0;
    await pump(
      tester,
      SimklRelatedGridScreen(items: [
        SimklRelatedGridItem(
          relation: 'sequel',
          label: 'Sequel',
          view: _off,
          onOpen: () {},
          onEdit: () => edited++,
          onQuickAdd: () => added++,
        ),
      ]),
    );
    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pump();
    expect((added, edited), (1, 0));
    await tester.longPress(find.text('Off the list').first, warnIfMissed: false);
    await tester.pump();
    expect((added, edited), (1, 1));
  });
}
