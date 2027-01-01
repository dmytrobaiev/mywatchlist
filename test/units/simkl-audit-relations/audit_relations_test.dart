import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/relations/simkl_relations_routes.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_season_watch.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_relations_service.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_lookup.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/screens/Simkl/relations/simkl_related_grid_screen.dart';
import 'package:mywatchlist/screens/Simkl/relations/simkl_relation_graph_screen.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/relations/simkl_graph_node.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart' show EntryGridCard;
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart' show ListEditUpdated;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import '../simkl-relations/fakes.dart';

/// Fake signed-in Simkl: answers by path and keeps every request with its JSON body.
class _Account {
  final List<({String path, Object? body})> calls = [];

  late final SimklClient client = SimklClient(
    auth: (send, {idempotent}) async => send(_Http(this), 'token'),
    clientId: () => 'cid',
    appVersion: () async => '1.0.0',
  );

  List<({String path, Object? body})> writes() => [
        for (final c in calls)
          if (c.body != null) c,
      ];
}

class _Http extends http.BaseClient {
  _Http(this.account);
  final _Account account;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final text = request is http.Request ? request.body : '';
    account.calls.add((path: request.url.path, body: text.isEmpty ? null : jsonDecode(text)));
    final bytes = utf8.encode(jsonEncode({}));
    return http.StreamedResponse(Stream.value(bytes), 200, headers: {'content-type': 'application/json'});
  }
}

/// Simkl's `/search/id` answer for a TMDB id, without a request.
class _Lookup extends SimklTmdbLookup {
  _Lookup(this.ids);
  final Map<int, int> ids;
  int asks = 0;

  @override
  Future<SimklMedia?> find(int tmdbId, {required bool isTv}) async {
    asks++;
    final id = ids[tmdbId];
    return id == null ? null : SimklMedia(simklId: id, kind: SimklKind.movie, title: 'x');
  }
}

List<SimklEpisode> _episodes({int seasons = 2, int perSeason = 10}) => [
      for (var s = 1; s <= seasons; s++)
        for (var n = 1; n <= perSeason; n++) SimklEpisode(title: 'S${s}E$n', season: s, number: n),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
  });

  // A collection part Simkl's franchises do not list: TMDB id only, TMDB title in French.
  const part = SimklRelationEntry(
    id: -10138,
    tmdbId: 10138,
    kind: SimklKind.movie,
    title: 'Iron Man 2 (FR)',
    format: 'MOVIE',
    date: SimklRelationDate(year: 2010),
  );

  group('H1: the "+" never overwrites a title already on the list', () {
    Future<BuildContext> host(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      await LanguageBloc.apply('en');
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: Scaffold(body: Builder(builder: (c) {
          ctx = c;
          return const SizedBox();
        })),
      ));
      return ctx;
    }

    late _Account account;
    setUp(() {
      account = _Account();
      SimklListService.setFor(SimklKind.movie, SimklListService(kind: SimklKind.movie, client: account.client));
    });

    testWidgets('a part already completed opens the editor, nothing is written', (tester) async {
      final ctx = await host(tester);
      final mine = ListEntryView(id: 63500, category: 'movie', title: 'Iron Man 2', status: ListEntryStatus.completed);
      final links = SimklRelationsLinks(
        signedIn: () => true,
        list: (_) async => [mine],
        lookup: _Lookup({10138: 63500}),
      );
      unawaited(links.edit(ctx, part, null, quickAdd: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(account.writes(), isEmpty);
      expect(find.byType(BottomSheet), findsOneWidget, reason: 'the editor of the real entry');
    });

    testWidgets('a part off the list is added once, under its looked-up Simkl id', (tester) async {
      final ctx = await host(tester);
      final links = SimklRelationsLinks(
        signedIn: () => true,
        list: (_) async => const [],
        lookup: _Lookup({10138: 63500}),
      );
      final edit = await tester.runAsync(() => links.edit(ctx, part, null, quickAdd: true));
      final writes = account.writes();
      expect(writes, hasLength(1));
      expect(writes.single.path, '/sync/add-to-list');
      expect(jsonEncode(writes.single.body), contains('"simkl":63500'));
      expect(edit?.simklId, 63500);
    });

    testWidgets('the list cannot be read: nothing is written', (tester) async {
      final ctx = await host(tester);
      final links = SimklRelationsLinks(
        signedIn: () => true,
        list: (_) async => throw Exception('offline'),
        lookup: _Lookup({10138: 63500}),
      );
      final edit = await tester.runAsync(() => links.edit(ctx, part, null, quickAdd: true));
      expect(edit, isNull);
      expect(account.calls, isEmpty);
    });

    test('statuses look the parts up by TMDB id, never by title', () async {
      final mine = ListEntryView(id: 63500, category: 'movie', title: 'Iron Man 2', status: ListEntryStatus.completed);
      final lookup = _Lookup({10138: 63500});
      final links = SimklRelationsLinks(signedIn: () => true, list: (_) async => [mine], lookup: lookup);
      final lists = await links.statuses([SimklKind.movie], unresolved: [part]);
      expect(lists.of(part)?.status, ListEntryStatus.completed);
      expect(lookup.asks, 1);
      // A same-titled entry without the id link is not a match.
      expect(SimklListStatuses({SimklKind.movie: {63500: mine}}).of(part), isNull);
    });
  });

  group('H2: unmarking one episode takes only that one off the history', () {
    late _Account account;
    late SimklSeasonWatch watch;
    setUp(() {
      account = _Account();
      final lists = SimklListService(kind: SimklKind.tv, client: account.client, episodes: (_) async => _episodes());
      watch = SimklSeasonWatch(simklId: 7, kind: SimklKind.tv, lists: lists, signedIn: () => true)
        ..seed(
          entry: const ListEntryView(
            id: 7,
            category: 'tv',
            title: 'Show',
            status: ListEntryStatus.current,
            progress: 12,
            total: 20,
          ),
          episodes: _episodes(),
        );
    });

    Map<String, Object?> single(String path) {
      final w = account.writes();
      expect(w, hasLength(1));
      expect(w.single.path, path);
      return (w.single.body! as Map).cast<String, Object?>();
    }

    test('an early episode leaves a gap, the later ones stay watched', () async {
      await watch.toggle(1, 4);
      final body = single('/sync/history/remove');
      expect(body['shows'], [
        {
          'ids': {'simkl': 7},
          'seasons': [
            {
              'number': 1,
              'episodes': [
                {'number': 4},
              ],
            },
          ],
        },
      ]);
      expect(watch.isWatched(1, 4), isFalse);
      expect(watch.isWatched(1, 5), isTrue);
      expect(watch.isWatched(2, 2), isTrue);
      expect(watch.entry!.progress, 11);
      expect(watch.watchedIn(1, 10), 9);
      expect(watch.changed, isTrue);

      // Marked again: that episode alone is added back.
      account.calls.clear();
      await watch.toggle(1, 4);
      final again = single('/sync/history');
      expect(jsonEncode(again), contains('"episodes":[{"number":4}]'));
      expect(watch.isWatched(1, 4), isTrue);
      expect(watch.entry!.progress, 12);
    });

    test('the last watched episode: the progress steps back by one', () async {
      await watch.toggle(2, 2);
      final body = single('/sync/history/remove');
      expect(jsonEncode(body), contains('"seasons":[{"number":2,"episodes":[{"number":2}]}]'));
      expect(watch.entry!.progress, 11);
      expect(watch.isNext(2, 2), isTrue);
    });

    test('marking past the last watched adds the run up to it, once', () async {
      await watch.toggle(2, 4);
      final body = single('/sync/history');
      expect(jsonEncode(body), contains('"seasons":[{"number":2,"episodes":[{"number":3},{"number":4}]}]'));
      expect(watch.entry!.progress, 14);
    });
  });

  group('the franchise walk', () {
    const aot = 39687;

    test('H3: a network error leaves a partial franchise, never kept nor aliased', () async {
      final store = MemoryRelationsStore();
      final simkl = FakeRelationsSimkl();
      final service = SimklRelationsService(
        fetch: (id, kind) => id == 439744 ? Future.error(Exception('socket')) : simkl.fetch(id, kind),
        peek: (_, __) => null,
        tmdbTitle: FakeTmdb().title,
        store: store,
        language: () => 'en',
      );
      final graph = (await service.load(aot, SimklKind.anime))!;
      expect(graph.failed, isTrue);
      expect(graph.complete, isFalse);
      expect(graph.nodes.containsKey(439744), isFalse);
      expect(store.writes, 0);
      expect(service.peek(694485, SimklKind.anime), isNull, reason: 'not aliased');
    });

    test('M1: a partial franchise is walked again after a minute', () async {
      var now = DateTime(2027, 1, 1, 12);
      final simkl = FakeRelationsSimkl(rateLimitedIds: {439744});
      final service = SimklRelationsService(
        fetch: simkl.fetch,
        peek: (_, __) => null,
        tmdbTitle: FakeTmdb().title,
        store: MemoryRelationsStore(),
        language: () => 'en',
        now: () => now,
      );
      final graph = (await service.load(aot, SimklKind.anime))!;
      expect(graph.rateLimited, isTrue);
      expect(service.peek(aot, SimklKind.anime), same(graph));
      now = now.add(const Duration(minutes: 2));
      expect(service.peek(aot, SimklKind.anime), isNull);
    });

    test('M3: an anime film walks its Simkl relations, not the TMDB collection', () async {
      final tmdb = FakeTmdb();
      final graph = (await relationsService(FakeRelationsSimkl(), tmdb: tmdb).load(49394, SimklKind.anime))!;
      expect(tmdb.asks, 0);
      expect(graph.source, SimklFranchiseSource.relations);
      expect(graph.nodes.containsKey(aot), isTrue);
    });

    test('L1: another title of a franchise walked last session opens from disk', () async {
      final store = MemoryRelationsStore();
      await relationsService(FakeRelationsSimkl(), store: store).load(aot, SimklKind.anime);
      final simkl = FakeRelationsSimkl();
      final graph = (await relationsService(simkl, store: store).load(694485, SimklKind.anime))!;
      expect(simkl.calls, isEmpty);
      expect(graph.rootId, aot);
    });

    test('L2: another title language is another franchise', () async {
      var lang = 'english.en';
      final service = SimklRelationsService(
        fetch: FakeRelationsSimkl().fetch,
        peek: (_, __) => null,
        tmdbTitle: FakeTmdb().title,
        store: MemoryRelationsStore(),
        language: () => lang,
      );
      await service.load(aot, SimklKind.anime);
      expect(service.peek(aot, SimklKind.anime), isNotNull);
      lang = 'romaji.fr';
      expect(service.peek(aot, SimklKind.anime), isNull);
      expect(service.cachedTitle(aot, SimklKind.anime), isNull);
    });

    test('M9: the walk keeps a bounded number of records', () async {
      final service = SimklRelationsService(
        fetch: FakeRelationsSimkl().fetch,
        peek: (_, __) => null,
        tmdbTitle: FakeTmdb().title,
        store: MemoryRelationsStore(),
        language: () => 'en',
        maxTitles: 5,
      );
      await service.load(aot, SimklKind.anime);
      final kept = [
        for (final id in [39687, 439744, 49394, 1358719, 513950, 38688, 694485, 931899, 1120029, 1579947])
          if (service.cachedTitle(id, SimklKind.anime) != null) id,
      ];
      expect(kept.length, lessThanOrEqualTo(5));
    });
  });

  group('screens', () {
    Future<void> pump(WidgetTester tester, Widget page) async {
      SharedPreferences.setMockInitialValues({});
      await LanguageBloc.apply('en');
      final prefs = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
      addTearDown(prefs.close);
      tester.view.physicalSize = const Size(400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(BlocProvider.value(
        value: prefs,
        child: MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: page,
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('M6: the related grid shows the status an edit saved', (tester) async {
      const view = ListEntryView(id: 1, category: 'anime', title: 'T1');
      await pump(
        tester,
        SimklRelatedGridScreen(items: [
          SimklRelatedGridItem(
            relation: 'sequel',
            label: 'Sequel',
            view: view,
            onOpen: () {},
            onEdit: () {},
            onQuickAdd: () async => ListEditUpdated(view.copyWith(status: ListEntryStatus.planned)),
          ),
        ]),
      );
      EntryGridCard card() => tester.widget<EntryGridCard>(find.byType(EntryGridCard));
      expect(card().entry.status, isNull);
      card().actions.onQuickAdd!(card().entry);
      await tester.pumpAndSettle();
      expect(card().entry.status, ListEntryStatus.planned);
    });

    testWidgets('L4 + M2: every walked title is drawn; opened from a sibling, it is the current one',
        (tester) async {
      final service = relationsService(FakeRelationsSimkl(pictures: false));
      final graph = (await tester.runAsync(() => service.load(39687, SimklKind.anime)))!;
      final links = SimklRelationsLinks(service: service, signedIn: () => false);
      await pump(tester, SimklRelationGraphScreen(simklId: 694485, kind: SimklKind.anime, links: links));
      expect(find.byType(SimklGraphNode), findsNWidgets(graph.nodes.length));
      final node = tester.widget<SimklGraphNode>(
          find.byWidgetPredicate((w) => w is SimklGraphNode && w.node.id == 694485));
      expect(node.selectedId.value, 694485);
    });
  });
}
