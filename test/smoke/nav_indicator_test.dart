import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/common/bottomnavbar.dart';
import 'package:mywatchlist/widgets/common/nav_indicator.dart';

import '../helpers/pump_app.dart';

void main() {
  setUpAll(() => S.load(const Locale('en')));

  testWidgets('NavItemContainer shows its child and forwards taps', (tester) async {
    var taps = 0;
    await pumpInApp(
      tester,
      NavItemContainer(
        isSelected: true,
        activeColor: Colors.blue,
        onTap: () => taps++,
        child: const Icon(Icons.home),
      ),
    );

    expect(find.byIcon(Icons.home), findsOneWidget);
    await tester.tap(find.byType(NavItemContainer));
    expect(taps, 1);
  });

  testWidgets('BottomNavBar uses shifting style with five tabs and no active pill',
      (tester) async {
    final changes = <int>[];
    await pumpInApp(tester, BottomNavBar(startIndex: 0, onChanged: changes.add));
    await tester.pumpAndSettle();

    final bar = tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar));
    expect(bar.type, BottomNavigationBarType.shifting);
    expect(bar.items.length, 5);
    expect(bar.showSelectedLabels, isFalse);
    expect(bar.showUnselectedLabels, isFalse);
    expect(bar.currentIndex, 0);

    await tester.tap(find.byTooltip(S.current.Hw_Tab_List));
    await tester.pumpAndSettle();
    expect(changes, [2]);
    expect(
      tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar)).currentIndex,
      2,
    );
  });
}
