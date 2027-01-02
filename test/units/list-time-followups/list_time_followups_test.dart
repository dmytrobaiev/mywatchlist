import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/list_query.dart';
import 'package:shared_preferences/shared_preferences.dart';


ListEntryView _anime(
  int id, {
  ListEntryStatus status = ListEntryStatus.current,
  int progress = 0,
  int total = 12,
  int seconds = 1440,
  int rewatched = 0,
  bool repeating = false,
  String? season,
  int? year,
  List<String> studios = const [],
  String? rating,
  String title = 'T',
}) =>
    ListEntryView(
      id: id,
      malId: id,
      category: 'anime',
      title: title,
      status: status,
      progress: progress,
      total: total,
      episodeSeconds: seconds,
      timesRewatched: rewatched,
      repeating: repeating,
      startSeason: season,
      startSeasonYear: year,
      studios: studios,
      ageRating: rating,
      mediaType: 'tv',
      releaseState: ReleaseState.finished,
    );

Widget _app(Widget child) => MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(body: child),
    );

final _actions = EntryActions(
  onOpen: (_) {},
  onEdit: (_) {},
  onStep: null,
  canStep: (_) => false,
  busy: ValueNotifier(const <int>{}),
);

void main() {
  setUpAll(() => S.load(const Locale('en')));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('filters', () {
    final list = [
      _anime(1, season: 'spring', year: 2024, studios: ['Bones'], rating: 'pg_13'),
      _anime(2, season: 'fall', year: 2023, studios: ['Madhouse', 'MAPPA'], rating: 'r'),
      _anime(3),
    ];
    final manga = [
      const ListEntryView(id: 7, category: 'manga', title: 'M', authors: ['Eiichiro Oda']),
      const ListEntryView(id: 8, category: 'manga', title: 'N', authors: ['Naoki Urasawa']),
    ];

    List<int> ids(List<ListEntryView> from, ListFilter f) =>
        filterEntries(from, f).map((e) => e.id).toList();

    test('facets list the values the entries have', () {
      final facets = {for (final f in facetsFor(list, isAnime: true)) f.key: f};
      expect(facets[ListFacetKeys.studio]!.options.map((o) => o.value), ['Bones', 'Madhouse', 'MAPPA']);
      expect(facets.containsKey(ListFacetKeys.season), isFalse);
      expect(facets[ListFacetKeys.rating]!.options.map((o) => o.value), ['pg_13', 'r']);
      expect(facets.containsKey(ListFacetKeys.unseen), isTrue);
      expect(facets.containsKey(ListFacetKeys.repeating), isFalse, reason: 'nobody is rewatching');
      expect(facets.containsKey(ListFacetKeys.author), isFalse);
      final mangaFacets = facetsFor(manga, isAnime: false).map((f) => f.key);
      expect(mangaFacets, contains(ListFacetKeys.author));
      expect(mangaFacets, isNot(contains(ListFacetKeys.studio)));
    });

    test('season narrows the list', () {
      expect(ids(list, ListFilter.none.toggle(ListFacetKeys.season, '2024:spring')), [1]);
      final excluded = ListFilter.none
          .toggle(ListFacetKeys.season, '2024:spring', allowExclude: true)
          .toggle(ListFacetKeys.season, '2024:spring', allowExclude: true);
      expect(ids(list, excluded), [2, 3]);
    });

    test('studio narrows the list', () {
      expect(ids(list, ListFilter.none.toggle(ListFacetKeys.studio, 'MAPPA')), [2]);
      expect(
          ids(list,
              ListFilter.none.toggle(ListFacetKeys.studio, 'Bones').toggle(ListFacetKeys.studio, 'MAPPA')),
          [1, 2]);
    });

    test('author narrows the list', () {
      expect(ids(manga, ListFilter.none.toggle(ListFacetKeys.author, 'Naoki Urasawa')), [8]);
    });

    test('rating narrows the list', () {
      expect(ids(list, ListFilter.none.toggle(ListFacetKeys.rating, 'r')), [2]);
    });
  });

  group('rewatch badge', () {
    Future<void> pumpRow(WidgetTester tester, ListEntryView entry) => tester.pumpWidget(_app(
          SizedBox(
            height: listRowExtent(DisplaySubType.comfortable),
            child: EntryListTile(
              entry: entry,
              subType: DisplaySubType.comfortable,
              actions: _actions,
              style: const EntryCardStyle(),
              now: DateTime(2026, 10, 29),
              locale: 'en',
            ),
          ),
        ));

    testWidgets('shows compact "×N" with replay icon and full semantics when N > 0', (tester) async {
      await pumpRow(tester, _anime(1, rewatched: 2));
      expect(find.text('×2'), findsOneWidget);
      expect(find.byIcon(Icons.replay_rounded), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Rewatched ×2')), findsOneWidget);
    });

    testWidgets('shows nothing when never rewatched', (tester) async {
      await pumpRow(tester, _anime(1));
      expect(find.textContaining('Rewatched'), findsNothing);
      expect(find.byIcon(Icons.replay_rounded), findsNothing);
    });

    testWidgets('manga uses compact "×N" with "Reread" semantics', (tester) async {
      await tester.pumpWidget(_app(const RewatchPill(
          entry: ListEntryView(id: 1, category: 'manga', title: 'M', timesRewatched: 3))));
      expect(find.text('×3'), findsOneWidget);
      expect(find.bySemanticsLabel('Reread ×3'), findsOneWidget);
      await tester.pumpWidget(_app(RewatchPill(entry: _anime(1, rewatched: 3), short: true)));
      expect(find.text('×3'), findsOneWidget);
      expect(find.bySemanticsLabel('Rewatched ×3'), findsOneWidget);
    });
  });

}
