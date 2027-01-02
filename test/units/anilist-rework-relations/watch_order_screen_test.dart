import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/relations/anilist_relation_graph_screen.dart';
import 'package:mywatchlist/screens/Anilist/relations/anilist_relations_routes.dart';
import 'package:mywatchlist/screens/Anilist/relations/anilist_watch_order_screen.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_relations_service.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_entry_editor.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import 'fakes.dart';

ListEntryView listed(int id, ListEntryStatus status, {int progress = 0, String category = 'anime'}) =>
    ListEntryView(id: id, category: category, title: '$id', status: status, progress: progress);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
  });

  Map<String, List<ListEntryView>> myList() => {
        'anime': [listed(1, ListEntryStatus.completed, progress: 25), listed(2, ListEntryStatus.current, progress: 4)],
      };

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

  test('progress from the AniList list', () async {
    final graph = (await relationsService(FakeAnilist()).load(1))!;
    final order = graph.orderFor(AnilistRelationKind.anime, now: DateTime(2026, 12, 31));
    final lists = AnilistListStatuses({
      AnilistRelationKind.anime: {for (final e in myList()['anime']!) e.id: e},
    });
    final p = computeAnilistProgress(order, statusOf: lists.of);
    expect(p.completedMain, 1);
    expect(p.totalMain, 3);
    expect(p.upNext?.id, 2);
    expect(p.upNextIsWatching, isTrue);
  });

  test('the shared text lists the main story and the AniList page', () async {
    await LanguageBloc.apply('en');
    final graph = (await relationsService(FakeAnilist()).load(1))!;
    final text = anilistWatchOrderText(graph.orderFor(AnilistRelationKind.anime), url: 'https://anilist.co/anime/1');
    expect(text, contains('1. Show ('));
    expect(text, contains('3. Show 3 ('));
    expect(text.trim().split('\n').last, 'https://anilist.co/anime/1');
  });

  testWidgets('watch order: timeline, tabs, then the graph without a new request', (tester) async {
    final anilist = FakeAnilist();
    final service = relationsService(anilist);
    final links = AnilistRelationsLinks(service: service, signedIn: () => true, lists: FakeLists(myList()));
    await pump(tester, AnilistWatchOrderScreen(mediaId: 1, title: 'Show', links: links));

    expect(find.text('Watch order'), findsWidgets);
    expect(find.text('1 of 3 main entries'), findsOneWidget);
    expect(find.text('Show 2'), findsWidgets);
    expect(find.text('Continue watching'), findsOneWidget);
    expect(find.text('Manga'), findsOneWidget, reason: 'the source manga has its tab');
    expect(anilist.requests, hasLength(2));

    await tester.tap(find.byTooltip('Relation graph'));
    await tester.pumpAndSettle();
    expect(find.byType(AnilistRelationGraphScreen), findsOneWidget);
    expect(find.text('6 titles'), findsOneWidget);
    expect(anilist.requests, hasLength(2), reason: 'the graph reuses the walk');
  });

  testWidgets('the manga tab lists the source', (tester) async {
    final links = AnilistRelationsLinks(service: relationsService(FakeAnilist()), signedIn: () => false);
    await pump(tester, AnilistWatchOrderScreen(mediaId: 1, title: 'Show', links: links));
    await tester.tap(find.text('Manga'));
    await tester.pumpAndSettle();
    expect(find.text('Romaji 100'), findsWidgets);
    expect(find.textContaining('Source'), findsWidgets);
  });

  testWidgets('the editor never opens blind: an unreadable list opens nothing', (tester) async {
    var opened = 0;
    final lists = FakeLists(myList(), fail: true);
    late BuildContext ctx;
    await pump(tester, Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }));
    final links = AnilistRelationsLinks(
      service: relationsService(FakeAnilist()),
      signedIn: () => true,
      lists: lists,
      editor: (context, view, detail, options) async {
        opened++;
        return null;
      },
    );
    const entry = AnilistRelationEntry(id: 2, kind: AnilistRelationKind.anime, title: 'Show 2', format: 'TV');
    expect(await links.edit(ctx, entry, null), isNull);
    expect(opened, 0);

    // Readable: the entry on the list opens with AniList's fields and the saved row is kept.
    lists.fail = false;
    AnilistListEntry? seen;
    final saving = AnilistRelationsLinks(
      service: relationsService(FakeAnilist()),
      signedIn: () => true,
      lists: lists,
      editor: (context, view, detail, options) async {
        seen = detail;
        return AnilistEditSaved(AnilistListEntry(
          entryId: detail!.entryId,
          mediaId: 2,
          category: 'anime',
          status: 'COMPLETED',
          progress: 12,
        ));
      },
    );
    final edit = await saving.edit(ctx, entry, null);
    expect(seen?.entryId, 9002);
    expect(edit?.saved?.status, ListEntryStatus.completed);
    expect(lists.puts.single.id, 2);
  });
}
