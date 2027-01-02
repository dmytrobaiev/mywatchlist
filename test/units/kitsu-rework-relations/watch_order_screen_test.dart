import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/relations/kitsu_relation_graph_screen.dart';
import 'package:mywatchlist/screens/Kitsu/relations/kitsu_relations_routes.dart';
import 'package:mywatchlist/screens/Kitsu/relations/kitsu_watch_order_screen.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_my_library.dart' show KitsuMyEntry;
import 'package:mywatchlist/services/api/Kitsu/kitsu_relations_service.dart';
import 'package:mywatchlist/user/Kitsu/kitsu_list_statuses.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_entry_sheet.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
  });
  setUp(KitsuRelationsLinks.resetChecked);

  ListStatusCache cacheWith() {
    final cache = ListStatusCache(saveDelay: const Duration(days: 1));
    addTearDown(cache.dispose);
    KitsuListStatuses.put(1, category: 'anime', status: ListEntryStatus.completed, progress: 12, cache: cache);
    KitsuListStatuses.put(2, category: 'anime', status: ListEntryStatus.current, progress: 4, cache: cache);
    return cache;
  }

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

  test('the shared text lists the main story and the Kitsu page', () async {
    await LanguageBloc.apply('en');
    final graph = (await relationsService(FakeKitsu(smallFranchise())).load(anime(1)))!;
    final text = kitsuWatchOrderText(graph.orderFor(KitsuRelationKind.anime), url: 'https://kitsu.app/anime/1');
    expect(text, contains('1. Show ('));
    expect(text, contains('3. Show Movie ('));
    expect(text.trim().split('\n').last, 'https://kitsu.app/anime/1');
  });

  test('statuses: the list status cache, then one request for the titles it does not know', () async {
    final graph = (await relationsService(FakeKitsu(smallFranchise())).load(anime(1)))!;
    final cache = cacheWith();
    final asked = <List<int>>[];
    final links = KitsuRelationsLinks(
      signedIn: () => true,
      cache: cache,
      library: (ids) async {
        asked.add(ids);
        return {anime(3): const KitsuMyEntry(id: 'e3', status: ListEntryStatus.planned)};
      },
    );
    final statuses = await links.statuses(graph);
    expect(asked, hasLength(1));
    expect(asked.single.toSet(), {anime(4), anime(5), manga(10)}.union({anime(3)}));
    expect(statuses.of(graph.nodes[anime(1)]!)?.status, ListEntryStatus.completed);
    expect(statuses.of(graph.nodes[anime(3)]!)?.status, ListEntryStatus.planned);
    expect(cache.entryOf(3, category: 'anime', tracker: AccountType.kitsu)?.status, 'plan_to_watch');
    await links.statuses(graph);
    expect(asked, hasLength(1), reason: 'titles asked once per session');
    SessionScopedCaches.clearFor(AccountType.kitsu, keepDisk: true);
    await links.statuses(graph);
    expect(asked, hasLength(2), reason: 'another account asks its own entries');
    expect(await KitsuRelationsLinks(signedIn: () => false).statuses(graph), same(KitsuRelationStatuses.empty));
  });

  testWidgets('watch order: timeline, tabs, then the graph without a new request', (tester) async {
    final kitsu = FakeKitsu(smallFranchise());
    final links = KitsuRelationsLinks(
      service: relationsService(kitsu),
      signedIn: () => true,
      cache: cacheWith(),
      library: (ids) async => const {},
    );
    await pump(tester, KitsuWatchOrderScreen(mediaId: anime(1), title: 'Show', links: links));

    expect(find.text('Watch order'), findsWidgets);
    expect(find.text('1 of 3 main entries'), findsOneWidget);
    expect(find.text('Show 2'), findsWidgets);
    expect(find.text('Continue watching'), findsOneWidget);
    expect(find.text('Manga'), findsOneWidget, reason: 'the source manga has its tab');
    final sent = kitsu.requests.length;

    await tester.tap(find.byTooltip('Relation graph'));
    await tester.pumpAndSettle();
    expect(find.byType(KitsuRelationGraphScreen), findsOneWidget);
    expect(kitsu.requests, hasLength(sent), reason: 'the graph reuses the walk');
  });

  testWidgets('the manga tab lists the source', (tester) async {
    final links = KitsuRelationsLinks(service: relationsService(FakeKitsu(smallFranchise())), signedIn: () => false);
    await pump(tester, KitsuWatchOrderScreen(mediaId: anime(1), title: 'Show', links: links));
    await tester.tap(find.text('Manga'));
    await tester.pumpAndSettle();
    expect(find.text('Show Manga'), findsWidgets);
    expect(find.textContaining('Source'), findsWidgets);
  });

  testWidgets('a manga opens as a reading order', (tester) async {
    final links = KitsuRelationsLinks(service: relationsService(FakeKitsu(smallFranchise())), signedIn: () => false);
    await pump(tester, KitsuWatchOrderScreen(mediaId: manga(10), title: 'Show Manga', links: links, manga: true));
    expect(find.text('Reading order'), findsWidgets);
  });

  testWidgets('openKitsuWatchOrder opens the watch order, or the graph', (tester) async {
    final links = KitsuRelationsLinks(service: relationsService(FakeKitsu(smallFranchise())), signedIn: () => false);
    late BuildContext ctx;
    await pump(tester, Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }));
    openKitsuWatchOrder(ctx, mediaId: '1', kind: 'anime', title: 'Show', links: links);
    await tester.pumpAndSettle();
    expect(find.byType(KitsuWatchOrderScreen), findsOneWidget);
    Navigator.of(ctx).pop();
    await tester.pumpAndSettle();
    openKitsuWatchOrder(ctx, mediaId: '1', kind: 'anime', title: 'Show', graph: true, links: links);
    await tester.pumpAndSettle();
    expect(find.byType(KitsuRelationGraphScreen), findsOneWidget);
  });

  testWidgets('the edit sheet is the only writer: a save is kept, a dismiss changes nothing', (tester) async {
    late BuildContext ctx;
    await pump(tester, Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }));
    final cache = cacheWith();
    const entry = KitsuRelationEntry(id: 6, mediaId: '3', kind: KitsuRelationKind.anime, title: 'Show Movie', format: 'MOVIE');
    final dismissed = KitsuRelationsLinks(signedIn: () => true, cache: cache, editor: (_, __) async => null);
    expect(await dismissed.edit(ctx, entry), isNull);
    expect(cache.entryOf(3, category: 'anime', tracker: AccountType.kitsu), isNull);

    final saving = KitsuRelationsLinks(
      signedIn: () => true,
      cache: cache,
      editor: (_, e) async => const KitsuEntrySaved(KitsuMyEntry(id: 'e3', status: ListEntryStatus.completed, progress: 1)),
    );
    final edit = await saving.edit(ctx, entry);
    expect(edit?.saved?.status, ListEntryStatus.completed);
    expect(cache.entryOf(3, category: 'anime', tracker: AccountType.kitsu)?.status, 'completed');

    final signedOut = KitsuRelationsLinks(signedIn: () => false, cache: cache, editor: (_, __) async => fail('opened'));
    expect(await signedOut.edit(ctx, entry), isNull);
  });
}
