import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/ui/core/widgets/common/select/select_option.dart';

const _genres = ListFilterFacet(
  key: 'genre',
  label: 'Genres',
  allowExclude: true,
  matchAll: true,
  picker: true,
  options: [
    SelectOption('1', 'Action'),
    SelectOption('2', 'Adventure'),
    SelectOption('3', 'Comedy'),
    SelectOption('4', 'Drama'),
    SelectOption('5', 'Fantasy'),
    SelectOption('6', 'Horror'),
    SelectOption('7', 'Mystery'),
    SelectOption('8', 'Romance'),
    SelectOption('9', 'Sports'),
  ],
);

const _media = ListFilterFacet(
  key: 'media',
  label: 'Format',
  options: [SelectOption('tv', 'TV'), SelectOption('movie', 'Movie')],
);

void main() {
  setUpAll(() => S.load(const Locale('en')));

  test('remove drops one value, included or excluded', () {
    final f = ListFilter.none
        .toggle('genre', '1')
        .toggle('genre', '2')
        .toggle('genre', '2', allowExclude: true);
    expect(f.includedOf('genre'), {'1'});
    expect(f.excludedOf('genre'), {'2'});
    final g = f.remove('genre', '2').remove('genre', '1');
    expect(g.isEmpty, isTrue);
  });

  Future<void> open(
    WidgetTester tester, {
    required List<ListFilterFacet> facets,
    void Function(ListViewSettings?)? onResult,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [S.delegate],
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            final res = await showListSortFilterSheet(
              context,
              settings: const ListViewSettings(sortKey: 'title'),
              options: ListSortFilterOptions(
                sorts: const [ListSortOption('title', 'Title')],
                facets: facets,
                displayTypes: const [],
              ),
              initialTab: ListSortFilterTab.filter,
            );
            onResult?.call(res);
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('all facets default to Any; Format expands inline and Genres opens inline sub-view',
      (tester) async {
    await open(tester, facets: const [_media, _genres]);
    expect(find.text(S.current.Upv2_Filter_Any), findsNWidgets(2));
    expect(find.text('TV'), findsNothing);
    expect(find.text('Action'), findsNothing);

    await tester.tap(find.text('Format'));
    await tester.pumpAndSettle();
    expect(find.text('TV'), findsOneWidget);
    expect(find.text('Movie'), findsOneWidget);
  });

  testWidgets('picker facet transitions inline (no double sheet) and cycles include/exclude',
      (tester) async {
    await open(tester, facets: const [_media, _genres]);
    await tester.tap(find.text('Genres'));
    await tester.pumpAndSettle();

    // Still a single ListSortFilterSheet, no second modal sheet pushed.
    expect(find.byType(ListSortFilterSheet), findsOneWidget);
    expect(find.text('Drama'), findsOneWidget);

    // First tap includes Drama.
    await tester.tap(find.text('Drama'));
    await tester.pumpAndSettle();
    // Back button returns to main sheet showing Drama in the Genres summary.
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Drama'), findsOneWidget);

    // Re-enter Genres and tap Drama again to exclude it.
    await tester.tap(find.text('Genres'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Drama'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();
    expect(find.text('−Drama'), findsOneWidget);
  });

  testWidgets('Apply returns the picked values from the inline sub-view', (tester) async {
    ListViewSettings? applied;
    await open(tester, facets: const [_genres], onResult: (r) => applied = r);
    await tester.tap(find.text('Genres'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Action'));
    await tester.tap(find.text('Horror'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.current.UserList_Apply));
    await tester.pumpAndSettle();
    expect(applied?.filter.includedOf('genre'), {'1', '6'});
  });

  testWidgets('returning from a picker sub-view restores main Filters scroll offset',
      (tester) async {
    final manyFacets = <ListFilterFacet>[
      for (var i = 0; i < 12; i++)
        ListFilterFacet(
          key: 'f$i',
          label: 'Filter $i',
          options: const [SelectOption('a', 'Alpha')],
        ),
      _genres,
    ];
    await open(tester, facets: manyFacets);

    // Scroll down to reveal Genres near the bottom of the filter list.
    final genresFinder = find.text('Genres');
    await tester.scrollUntilVisible(
      genresFinder,
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    final mainScrollable = tester.state<ScrollableState>(find.byType(Scrollable).last);
    final offsetBeforeOpen = mainScrollable.position.pixels;
    expect(offsetBeforeOpen, greaterThan(40));

    // Open Genres sub-view (starts at top 0).
    await tester.tap(genresFinder);
    await tester.pumpAndSettle();
    expect(find.text('Action'), findsOneWidget);

    // Navigate back to main Filters view -> scroll position is restored.
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();
    expect(mainScrollable.position.pixels, closeTo(offsetBeforeOpen, 2.0));
  });
}
