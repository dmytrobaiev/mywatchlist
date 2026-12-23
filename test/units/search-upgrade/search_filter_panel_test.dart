import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType, DisplayType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/search/search_filter_panel.dart';
import 'package:mywatchlist/screens/search/search_filters.dart';

SearchPanelResult? _applied;

Future<void> _pump(WidgetTester tester, {String category = SearchCategory.all}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await S.load(const Locale('en'));
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SearchFilterPanel(
        category: category,
        filters: SearchFilters.empty,
        display: SearchDisplay.defaults,
        onApply: (r) => _applied = r,
        onClose: () {},
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<SearchPanelResult> _apply(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, S.current.Srch_Apply));
  await tester.pump();
  return _applied!;
}

void main() {
  setUp(() => _applied = null);

  testWidgets('categories open in an inline sub-view without All', (tester) async {
    await _pump(tester, category: SearchCategory.anime);

    expect(find.byType(TabBar), findsNothing);
    expect(find.text(S.current.Srch_Tab_Category), findsOneWidget);

    await tester.tap(find.text(S.current.Srch_Tab_Category));
    await tester.pumpAndSettle();

    expect(find.text(S.current.Srch_Cat_All), findsNothing);
    for (final cat in [
      S.current.Srch_Cat_Anime,
      S.current.Srch_Cat_Manga,
      S.current.Srch_Cat_Forum,
      S.current.Srch_Cat_Character,
      S.current.Srch_Cat_Person,
      S.current.Srch_Cat_User,
      S.current.Srch_Cat_Featured,
      S.current.Srch_Cat_News,
      S.current.Srch_Cat_Club,
      S.current.Srch_Cat_Stack,
    ]) {
      expect(find.text(cat), findsOneWidget);
    }
  });

  testWidgets('picking a category reveals Sort and Display rows and returns on Apply',
      (tester) async {
    await _pump(tester, category: SearchCategory.forum);

    await tester.tap(find.text(S.current.Srch_Tab_Category));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.current.Srch_Cat_Anime));
    await tester.pumpAndSettle();

    expect(find.text(S.current.UserList_Sort), findsOneWidget);
    expect(find.text(S.current.Srch_Tab_Display), findsOneWidget);

    final result = await _apply(tester);
    expect(result.category, SearchCategory.anime);
  });

  testWidgets('display sub-view switches layout, density, and grid columns', (tester) async {
    await _pump(tester, category: SearchCategory.anime);

    expect(find.text('Grid · Comfortable'), findsOneWidget);
    await tester.tap(find.text(S.current.Srch_Tab_Display));
    await tester.pumpAndSettle();

    expect(find.text(S.current.Srch_Display_Grid), findsOneWidget);
    expect(find.text(S.current.Srch_Display_List), findsOneWidget);
    expect(find.text(S.current.Srch_Display_Comfortable), findsOneWidget);
    expect(find.text(S.current.Srch_Display_Compact), findsOneWidget);
    expect(find.text(S.current.Srch_Display_CoverOnly), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);

    await tester.tap(find.text(S.current.Srch_Display_List));
    await tester.pumpAndSettle();
    expect(find.text(S.current.Srch_Display_Spacious), findsOneWidget);
    expect(find.byType(Slider), findsNothing);

    await tester.tap(find.text(S.current.Srch_Display_Spacious));
    await tester.pumpAndSettle();
    final result = await _apply(tester);
    expect(result.display.type, DisplayType.list_vert);
    expect(result.display.subType, DisplaySubType.spacious);
  });

  testWidgets('anime filters expose Year range slider and Score slider with presets',
      (tester) async {
    await _pump(tester, category: SearchCategory.anime);

    await tester.tap(find.text(S.current.Upv2_Filter_Year));
    await tester.pumpAndSettle();
    expect(find.byType(RangeSlider), findsOneWidget);
    await tester.tap(find.text('2010s'));
    await tester.pumpAndSettle();

    final scoreFinder = find.text(S.current.Upv2_Filter_Score);
    await tester.ensureVisible(scoreFinder);
    await tester.pumpAndSettle();
    await tester.tap(scoreFinder);
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
    final preset8 = find.text('8+');
    await tester.ensureVisible(preset8);
    await tester.pumpAndSettle();
    await tester.tap(preset8);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, S.current.Srch_Apply_Count(3)));
    await tester.pump();
    expect(_applied!.filters.text(FilterKey.startDate), '2010-01-01');
    expect(_applied!.filters.text(FilterKey.endDate), '2019-12-31');
    expect(_applied!.filters.integer(FilterKey.score), 8);
  });

  testWidgets('anime Format filter supports selecting multiple formats', (tester) async {
    await _pump(tester, category: SearchCategory.anime);

    await tester.tap(find.text(S.current.Upv2_Filter_Format));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.current.Srch_Type_Tv));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.current.Srch_Type_Movie));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.current.Srch_Type_Ova));
    await tester.pumpAndSettle();

    expect(find.text('TV, Movie +1'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, S.current.Srch_Apply_Count(3)));
    await tester.pump();
    expect(_applied!.filters.types, ['tv', 'movie', 'ova']);
  });
}
