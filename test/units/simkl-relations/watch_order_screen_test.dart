import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/relations/simkl_related_grid_screen.dart';
import 'package:mywatchlist/screens/Simkl/relations/simkl_relation_graph_screen.dart';
import 'package:mywatchlist/screens/Simkl/relations/simkl_relations_routes.dart';
import 'package:mywatchlist/screens/Simkl/relations/simkl_watch_order_screen.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_relations_service.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart' show EntryGridCard;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import 'fakes.dart';

ListEntryView listed(int id, ListEntryStatus status, {int progress = 0}) =>
    ListEntryView(id: id, category: 'anime', title: '$id', status: status, progress: progress);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
  });

  final myList = [
    listed(39687, ListEntryStatus.completed, progress: 25),
    listed(439744, ListEntryStatus.completed, progress: 12),
    listed(694485, ListEntryStatus.current, progress: 4),
  ];

  Future<void> pump(WidgetTester tester, Widget page) async {
    SharedPreferences.setMockInitialValues({});
    await LanguageBloc.apply('en');
    final prefs = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    addTearDown(prefs.close);
    tester.view.physicalSize = const Size(400, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(BlocProvider.value(
      value: prefs,
      child: MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: page,
      ),
    ));
    await tester.pumpAndSettle();
  }

  test('progress from the Simkl list', () async {
    final graph = (await relationsService(FakeRelationsSimkl()).load(39687, SimklKind.anime))!;
    final order = graph.orderFor(SimklKind.anime, now: DateTime(2026, 12, 31));
    final lists = SimklListStatuses({SimklKind.anime: {for (final e in myList) e.id: e}});
    final p = computeSimklProgress(order, statusOf: lists.of);
    expect(p.completedMain, 2);
    expect(p.totalMain, 7);
    expect(p.upNext?.id, 694485);
    expect(p.upNextIsWatching, isTrue);
    expect(p.watchedUnits, 25 + 12 + 4);
  });

  test('a collection movie without Simkl id matches the list by its looked-up id, never by title', () {
    const entry = SimklRelationEntry(
      id: -10138,
      tmdbId: 10138,
      kind: SimklKind.movie,
      title: 'Iron Man 2',
      format: 'MOVIE',
      date: SimklRelationDate(year: 2010),
    );
    final mine = ListEntryView(id: 63500, category: 'movie', title: 'Iron Man 2', releaseStart: '2010', status: ListEntryStatus.completed);
    final lists = SimklListStatuses({SimklKind.movie: {63500: mine}});
    expect(lists.of(entry), isNull);
    final looked = SimklListStatuses({SimklKind.movie: {63500: mine}}, tmdbToSimkl: {10138: 63500});
    expect(looked.of(entry)?.id, 63500);
  });

  testWidgets('watch order: timeline, progress, then the graph without a new request', (tester) async {
    final simkl = FakeRelationsSimkl(pictures: false);
    final service = relationsService(simkl);
    final links = SimklRelationsLinks(service: service, signedIn: () => true, list: (kind) async => myList);
    await pump(tester, SimklWatchOrderScreen(simklId: 39687, kind: SimklKind.anime, title: 'AoT', links: links));

    expect(find.text('Watch order'), findsWidgets);
    expect(find.text('2 of 7 main entries'), findsOneWidget);
    expect(find.text('Continue watching'), findsOneWidget);
    expect(find.text('Shingeki no Kyojin Season 2'), findsOneWidget);
    expect(find.byType(SimklWatchOrderScreen), findsOneWidget);
    final asked = simkl.calls.length;
    expect(asked, 13);

    await tester.tap(find.byTooltip('Relation graph'));
    await tester.pumpAndSettle();
    expect(find.byType(SimklRelationGraphScreen), findsOneWidget);
    expect(find.text('13 titles'), findsOneWidget);
    expect(simkl.calls.length, asked, reason: 'the graph reuses the walked titles');
  });

  testWidgets('related grid: one tab per relation', (tester) async {
    var opened = 0;
    SimklRelatedGridItem item(int id, String rel, String label) => SimklRelatedGridItem(
          relation: rel,
          label: label,
          view: ListEntryView(id: id, category: 'anime', title: 'T$id'),
          onOpen: () => opened++,
        );
    await pump(
      tester,
      SimklRelatedGridScreen(items: [
        item(1, 'sequel', 'Sequel'),
        item(2, 'summary', 'Summary'),
        item(3, 'summary', 'Summary'),
      ]),
    );
    expect(find.text('All (3)'), findsOneWidget);
    expect(find.text('Sequel (1)'), findsOneWidget);
    expect(find.text('Summary (2)'), findsOneWidget);
    await tester.tap(find.byType(EntryGridCard).first);
    expect(opened, 1);
  });
}
