import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType, DisplayType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/search/search_catalog.dart';
import 'package:mywatchlist/screens/search/search_filter_panel.dart';
import 'package:mywatchlist/screens/search/search_filters.dart';
import 'package:mywatchlist/screens/search/search_service.dart';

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
    expect(find.text(S.current.Upv2_New_Comfortable_Grid), findsOneWidget);
    expect(find.text(S.current.Upv2_New_Badge), findsOneWidget);
    final naturalPos = tester.getTopLeft(find.text(S.current.Upv2_New_Comfortable_Grid));
    final comfortablePos = tester.getTopLeft(find.text(S.current.Srch_Display_Comfortable));
    expect(
      naturalPos.dy < comfortablePos.dy ||
          (naturalPos.dy == comfortablePos.dy && naturalPos.dx < comfortablePos.dx),
      isTrue,
    );
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.text(S.current.Srch_Display_Compact), findsOneWidget);
    expect(find.text(S.current.Srch_Display_CoverOnly), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);

    await tester.tap(find.text(S.current.Srch_Display_List));
    await tester.pumpAndSettle();
    expect(find.text(S.current.Upv2_New_Comfortable_Grid), findsNothing);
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
    expect(find.text('1940'), findsNothing);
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

  testWidgets('Status, Age rating, Studio, and Starts with support multi-select and unified letter chip style',
      (tester) async {
    await _pump(tester, category: SearchCategory.anime);

    Future<void> tapVisible(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    // Status multi-select
    await tapVisible(find.text(S.current.Upv2_Filter_Status));
    await tapVisible(find.text(S.current.Srch_Status_Airing));
    await tapVisible(find.text(S.current.Srch_Status_Upcoming));

    // Age rating multi-select
    await tapVisible(find.text(S.current.Ltf_Facet_Rating));
    await tapVisible(find.text(S.current.Srch_Rated_G));
    await tapVisible(find.text(S.current.Srch_Rated_Pg13));

    // Starts with multi-select + theme-colored FilterSheetPillChip selected color
    await tapVisible(find.text(S.current.Srch_F_Letter));
    await tapVisible(find.text('A'));
    await tapVisible(find.text('B'));

    final aMaterial = tester.widget<Material>(
      find.ancestor(of: find.text('A'), matching: find.byType(Material)).first,
    );
    final scheme = Theme.of(tester.element(find.text('A'))).colorScheme;
    expect(aMaterial.color, scheme.primary.withValues(alpha: 0.16));
    expect(
      aMaterial.shape,
      StadiumBorder(side: BorderSide(color: scheme.primary, width: 1.4)),
    );

    // Studio multi-select via sub-view
    await tapVisible(find.text(S.current.Srch_F_Studio));
    final studio1 = SearchCatalog.producers[0];
    final studio2 = SearchCatalog.producers[1];
    await tapVisible(find.text(studio1.value));
    await tapVisible(find.text(studio2.value));
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, S.current.Srch_Apply_Count(8)));
    await tester.pump();
    expect(_applied!.filters.statuses, ['airing', 'upcoming']);
    expect(_applied!.filters.ratings, ['g', 'pg13']);
    expect(_applied!.filters.letters, ['A', 'B']);
    expect(_applied!.filters.producers, [studio1.key, studio2.key]);
    expect(_applied!.filters.activeCount, 8);
  });

  test('expandMultiSelectBranches expands multi-select filters into single-value API queries', () {
    final f = SearchFilters.empty
        .toggleProducer(11)
        .toggleProducer(569)
        .toggleStatus('airing')
        .toggleStatus('upcoming');
    final branches = SearchService.expandMultiSelectBranches(f);
    expect(branches, hasLength(4));
    expect(branches.every((b) => b.integer(FilterKey.producer) != null), isTrue);
    expect(branches.every((b) => b.text(FilterKey.status) != null), isTrue);
  });

  test('expandMultiSelectBranches splits statuses first and stays within the cap', () {
    final f = SearchFilters.empty
        .toggleRating('g')
        .toggleRating('pg')
        .toggleLetter('A')
        .toggleLetter('B')
        .toggleStatus('airing')
        .toggleStatus('complete')
        .toggleStatus('upcoming');
    final branches = SearchService.expandMultiSelectBranches(f);
    expect(branches, hasLength(6));
    expect(branches.every((b) => b.statuses.length == 1), isTrue);
    expect(branches.every((b) => b.ratings.length == 2), isTrue);
  });

  test('expandMultiSelectBranches leaves an axis over the cap whole', () {
    var f = SearchFilters.empty;
    for (var id = 1; id <= 20; id++) {
      f = f.toggleProducer(id);
    }
    final branches = SearchService.expandMultiSelectBranches(f);
    expect(branches, hasLength(1));
    expect(branches.single.producers, hasLength(20));
  });

  test('SearchFilters supports negative (excluded) tags for Genres & Studio/Magazine only', () {
    var f = SearchFilters.empty
        .toggleType('tv')
        .toggleType('tv')
        .toggleStatus('upcoming')
        .toggleStatus('upcoming')
        .toggleRating('g')
        .toggleRating('g')
        .toggleLetter('Z')
        .toggleLetter('Z')
        .cycleGenre(1)
        .cycleGenre(1)
        .cycleProducer(11)
        .cycleProducer(11)
        .cycleMagazine(83)
        .cycleMagazine(83);
    // Format, Status, Rating, and Starts with toggle cleanly on/off (no negative tags).
    expect(f.types, isEmpty);
    expect(f.statuses, isEmpty);
    expect(f.ratings, isEmpty);
    expect(f.letters, isEmpty);
    // Genres, Studio, and Magazine support negative (excluded) tags.
    expect(f.genresOut, [1]);
    expect(f.producersOut, [11]);
    expect(f.magazinesOut, [83]);
    expect(f.activeCount, 3);
    expect(f.toApiMap().containsKey(FilterKey.producersOut), isFalse);
    expect(f.toApiMap().containsKey(FilterKey.magazinesOut), isFalse);

    // Third tap clears the excluded tag.
    f = f.cycleProducer(11).cycleMagazine(83);
    expect(f.producersOut, isEmpty);
    expect(f.magazinesOut, isEmpty);
  });
}
