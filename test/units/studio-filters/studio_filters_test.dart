import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/studio_page.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/ui/features/explore/views/studios/studio_filters.dart';
import 'package:mywatchlist/ui/features/explore/views/studios/studio_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _a = StudioAnime(
  id: 1,
  title: 'Beta',
  score: 8.2,
  members: 100,
  startDate: 20200101,
  type: StudioAnimeType.tv,
  genres: [1, 4],
);
const _b = StudioAnime(
  id: 2,
  title: 'Alpha',
  score: 9.1,
  members: 50,
  startDate: 20100101,
  type: StudioAnimeType.movie,
  genres: [4],
);
const _c = StudioAnime(
  id: 3,
  title: 'Gamma',
  score: 7.0,
  members: 300,
  startDate: 20200501,
  type: StudioAnimeType.tv,
  genres: [1, 4, 8],
);

void main() {
  setUpAll(() => S.load(const Locale('en')));

  test('the parser reads the genres of each anime (data-genre)', () {
    final page = parseStudioPage(
      (File('test/units/studio-page/fixtures/kyoto_animation.html').readAsStringSync(), 2),
    )!;
    expect(page.anime.first.genres, isNotEmpty);
  });

  test('facets match My List parity: grouped genres, format, year range, score range, my list', () {
    final facets = StudioFilters.facets([_a, _b, _c]);
    expect(
      facets.map((f) => f.key),
      [StudioFilters.genre, StudioFilters.format, StudioFilters.year, StudioFilters.score],
    );
    expect(facets.first.options.map((o) => o.label), ['Action', 'Comedy', 'Drama']);
    expect(facets.first.groups, isNotNull);
    expect(facets.first.icon, isNotNull);
    expect(facets[2].isRange, isTrue, reason: 'year uses range slider with decade presets');
    expect(facets[3].isRange, isTrue, reason: 'score uses range slider');

    final withList = StudioFilters.facets(
      [_a, _b, _c],
      statusOf: (id) => id == 1 ? 'watching' : null,
    );
    final mine = withList.firstWhere((f) => f.key == StudioFilters.myList);
    expect(mine.options.map((o) => o.label), ['Watching', 'Not on my list']);
  });

  test('genres, ranges (year/score), format chip sync, search query, and sorts apply accurately', () {
    var settings = StudioFilters.initial.copyWith(
      filter: const ListFilter(included: {'genre': {'1', '4'}}),
    );
    expect(
      StudioFilters.apply([_a, _b, _c], settings).map((a) => a.id),
      [1, 3],
      reason: 'score high to low',
    );

    settings = StudioFilters.initial.copyWith(
      sortKey: StudioFilters.sortTitle,
      direction: SortDirection.ascending,
      filter: const ListFilter(excluded: {'genre': {'8'}}),
    );
    expect(StudioFilters.apply([_a, _b, _c], settings).map((a) => a.title), ['Alpha', 'Beta']);

    settings = StudioFilters.initial.copyWith(
      filter: const ListFilter(included: {'my_list': {'none'}}),
    );
    expect(
      StudioFilters.apply([_a, _b, _c], settings, statusOf: (id) => id == 1 ? 'watching' : null)
          .map((a) => a.id),
      [2, 3],
    );

    // Year and Score ranges
    settings = StudioFilters.initial.copyWith(
      filter: const ListFilter(
        ranges: {
          StudioFilters.year: ListRangeFilter(min: 2020),
          StudioFilters.score: ListRangeFilter(min: 8.0),
        },
      ),
    );
    expect(StudioFilters.apply([_a, _b, _c], settings).map((a) => a.id), [1]);

    // Quick format chip sync
    final movieFilter = StudioFilters.withFormatChip(ListFilter.none, StudioAnimeType.movie);
    expect(StudioFilters.selectedFormatChip(movieFilter), StudioAnimeType.movie);
    expect(
      StudioFilters.apply([_a, _b, _c], StudioFilters.initial.copyWith(filter: movieFilter))
          .map((a) => a.id),
      [2],
    );

    // In-studio title search query
    expect(
      StudioFilters.apply([_a, _b, _c], StudioFilters.initial, query: 'gam').map((a) => a.id),
      [3],
    );
  });

  testWidgets('the studio bar opens My List\'s 3-tab Sort / Filter / Display sheet', (tester) async {
    SharedPreferences.setMockInitialValues({});
    ListStatusCache.instance.resetForTest();
    StudioPages.reset();
    StudioPages.source = (_) async => StudioPage(id: 2, name: 'Studio', anime: const [_a, _b, _c]);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [S.delegate],
      home: const StudioScreen(id: 2, name: 'Studio'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('studio-search')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('studio-sort')));
    await tester.pumpAndSettle();
    expect(find.byType(ListSortFilterSheet), findsOneWidget);
    expect(find.text(S.current.UserList_Display), findsOneWidget);
  });
}
