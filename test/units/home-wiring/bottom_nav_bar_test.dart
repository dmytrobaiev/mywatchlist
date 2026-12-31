import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/services/user/language/language_bloc.dart';
import 'package:mywatchlist/ui/core/widgets/common/bottomnavbar.dart';

/// Index of the tab currently selected in the Material [BottomNavigationBar].
int _selectedTab(WidgetTester tester) =>
    tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar)).currentIndex;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('follows startIndex when the shell changes tab from code', (tester) async {
    await LanguageBloc.apply('en');
    final index = ValueNotifier<int>(0);
    final taps = <int>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: ValueListenableBuilder<int>(
          valueListenable: index,
          builder: (_, value, __) => BottomNavBar(startIndex: value, onChanged: taps.add),
        ),
      ),
    ));
    expect(_selectedTab(tester), 0);

    index.value = 3;
    await tester.pump();
    expect(_selectedTab(tester), 3);

    index.value = 0;
    await tester.pump();
    expect(_selectedTab(tester), 0);
    expect(taps, isEmpty, reason: 'a change from code is not a tap');
  });

  testWidgets('a tap selects the tab and reports it once', (tester) async {
    await LanguageBloc.apply('en');
    final taps = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(bottomNavigationBar: BottomNavBar(onChanged: taps.add)),
    ));

    await tester.tap(find.byTooltip('Explore'));
    await tester.pump();
    expect(taps, [3]);
    expect(_selectedTab(tester), 3);
  });

  testWidgets('tab names are translated', (tester) async {
    await LanguageBloc.apply('fr_FR');
    expect(BottomNavBar.labels(), ['Accueil', 'Recherche', 'Ma liste', 'Explorer', 'Profil']);
    await LanguageBloc.apply('en');
  });
}
