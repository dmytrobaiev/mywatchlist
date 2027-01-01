import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/Simkl/edit/simkl_bulk_edit.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_user_list_adapter.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../simkl-pages/fakes.dart';

// Fakes only: every Simkl call is answered in memory, nothing reaches Simkl or an account.

const _a1 = ListEntryView(id: 1, category: 'anime', title: 'Frieren', status: ListEntryStatus.current, score: 8);
const _a2 = ListEntryView(id: 2, category: 'anime', title: 'Monster', status: ListEntryStatus.planned);
const _a3 = ListEntryView(id: 3, category: 'anime', title: 'Mushishi', status: ListEntryStatus.onHold, score: 6);
const _m1 = ListEntryView(id: 10, category: 'movie', title: 'Akira', status: ListEntryStatus.planned);
const _m2 = ListEntryView(id: 11, category: 'movie', title: 'Perfect Blue', status: ListEntryStatus.dropped);

List<SeenRequest> _posts(FakeSimkl fake) => [for (final r in fake.seen) if (r.method == 'POST') r];

/// The Simkl ids of a write body's [key] list.
List<int> _ids(SeenRequest r, String key) => [
      for (final item in (r.body as Map)[key] as List) ((item as Map)['ids'] as Map)['simkl'] as int,
    ];

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: home,
    );

/// Lets the fake Simkl answer (real async) and the frames run.
Future<void> _drain(WidgetTester tester, [int rounds = 6]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await LanguageBloc.apply('en');
    await initializeDateFormatting();
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// An adapter whose every kind is served by [fake].
  SimklUserListAdapter adapter(
    FakeSimkl fake, {
    bool signedIn = true,
    SimklBulkInput? input,
  }) {
    final services = {
      for (final k in SimklKind.values) k: SimklListService(kind: k, client: fake.client, owner: () => 'me'),
    };
    return SimklUserListAdapter(
      serviceOf: (k) => services[k]!,
      owner: () => 'me',
      signedIn: () => signedIn,
      bulkSheet: (context, count, statuses) async => input,
    );
  }

  Future<BuildContext> host(WidgetTester tester) async {
    await tester.pumpWidget(_app(const Scaffold(body: SizedBox())));
    return tester.element(find.byType(SizedBox));
  }

  group('list view', () {
    late ListStatusCache cache;
    setUp(() => cache = ListStatusCache(saveDelay: const Duration(days: 1)));
    tearDown(() => cache.dispose());

    FakeSimkl listFake() => FakeSimkl((r) {
          if (r.method == 'GET') {
            return FakeSimkl.json({
              'anime': [
                simklItem(id: 1, title: 'Frieren', watched: 3, total: 28, poster: false),
                simklItem(id: 2, title: 'Monster', status: 'completed', watched: 74, total: 74, rating: 9, poster: false),
                simklItem(id: 3, title: 'Planned', status: 'plantowatch', total: 0, poster: false),
              ],
            });
          }
          return FakeSimkl.json({'added': {'anime': 3}});
        });

    Future<void> pumpList(WidgetTester tester, SimklUserListAdapter a) async {
      await tester.pumpWidget(_app(Scaffold(
        body: UserListView(adapter: a, cache: cache, titleBuilder: (context, s) => s),
      )));
      await tester.pumpAndSettle();
    }

    testWidgets('select all, Edit: one add-to-list with every title, rows and cache follow', (tester) async {
      final fake = listFake();
      await pumpList(tester, adapter(fake, input: const SimklBulkInput(status: ListEntryStatus.onHold)));

      await tester.tap(find.byTooltip(S.current.Bulk_Select));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.current.Bulk_Select_All));
      await tester.pumpAndSettle();
      expect(find.text(S.current.Bulk_Count(3)), findsOneWidget);
      await tester.tap(find.text(S.current.Bulk_Edit));
      await tester.pumpAndSettle();

      final posts = _posts(fake);
      expect(posts, hasLength(1));
      expect(posts.single.url.path, '/sync/add-to-list');
      expect(_ids(posts.single, 'anime').toSet(), {1, 2, 3});
      expect({for (final i in (posts.single.body as Map)['anime'] as List) (i as Map)['to']}, {'hold'});
      for (final id in [1, 2, 3]) {
        expect(cache.statusOf(id, tracker: AccountType.simkl), 'on_hold');
      }
      expect(find.text(S.current.Bulk_Done(3)), findsOneWidget);
      // Selection mode ended.
      expect(find.text(S.current.Bulk_Select_All), findsNothing);
      cache.resetForTest();
    });

    testWidgets('not signed in: no selection', (tester) async {
      final fake = listFake();
      final a = adapter(fake, signedIn: false);
      expect(a.selectable, isFalse);
      await pumpList(tester, a);
      expect(find.byTooltip(S.current.Bulk_Select), findsNothing);
      // And the hooks refuse to write.
      final context = tester.element(find.byType(UserListView));
      await a.bulkEdit(context, const [_a1], onSaved: (_, __) {});
      await a.bulkRemove(context, const [_a1], onRemoved: (_) {});
      expect(_posts(fake), isEmpty);
      cache.resetForTest();
    });
  });

  group('bulk edit', () {
    testWidgets('one request per kind, every picked title in it', (tester) async {
      final fake = FakeSimkl((r) => FakeSimkl.json({}));
      final a = adapter(fake, input: const SimklBulkInput(status: ListEntryStatus.completed, score: 7));
      final context = await host(tester);
      final saved = <int, ListEntryView>{};
      await tester.runAsync(() => a.bulkEdit(context, const [_a1, _m1, _a2, _m2],
          onSaved: (old, e) => saved[old.id] = e));
      await tester.pumpAndSettle();

      final posts = _posts(fake);
      expect(posts, hasLength(2));
      expect(posts.map((p) => p.url.path).toSet(), {'/sync/add-to-list'});
      final anime = posts.firstWhere((p) => (p.body as Map).containsKey('anime'));
      final movies = posts.firstWhere((p) => (p.body as Map).containsKey('movies'));
      expect(_ids(anime, 'anime'), [1, 2]);
      expect(_ids(movies, 'movies'), [10, 11]);
      for (final item in [...(anime.body as Map)['anime'] as List, ...(movies.body as Map)['movies'] as List]) {
        expect(item, containsPair('to', 'completed'));
        expect(item, containsPair('rating', 7));
      }
      expect(saved.keys.toSet(), {1, 2, 10, 11});
      expect(saved.values.map((e) => (e.status, e.score)).toSet(), {(ListEntryStatus.completed, 7)});
    });

    testWidgets('a movie list never gets watching or on hold', (tester) async {
      final fake = FakeSimkl((r) => FakeSimkl.json({}));
      Set<ListEntryStatus>? offered;
      final services = {
        for (final k in SimklKind.values) k: SimklListService(kind: k, client: fake.client, owner: () => 'me'),
      };
      final a = SimklUserListAdapter(
        serviceOf: (k) => services[k]!,
        owner: () => 'me',
        signedIn: () => true,
        bulkSheet: (context, count, statuses) async {
          offered = statuses;
          return null;
        },
      );
      final context = await host(tester);
      await tester.runAsync(() => a.bulkEdit(context, const [_m1, _m2], onSaved: (_, __) {}));
      expect(offered, simklMovieStatuses);
      expect(_posts(fake), isEmpty);
    });

    testWidgets('clearing the score alone: one ratings/remove with the rated titles', (tester) async {
      final fake = FakeSimkl((r) => FakeSimkl.json({}));
      final a = adapter(fake, input: const SimklBulkInput(score: 0));
      final context = await host(tester);
      final saved = <int, ListEntryView>{};
      await tester.runAsync(() => a.bulkEdit(context, const [_a1, _a2, _a3],
          onSaved: (old, e) => saved[old.id] = e));
      await tester.pumpAndSettle();

      final posts = _posts(fake);
      expect(posts, hasLength(1));
      expect(posts.single.url.path, '/sync/ratings/remove');
      expect(_ids(posts.single, 'shows'), [1, 3]);
      expect(saved.keys.toSet(), {1, 3});
      expect(saved.values.map((e) => (e.status, e.score)).toSet(),
          {(ListEntryStatus.current, 0), (ListEntryStatus.onHold, 0)});
    });

    testWidgets('a title Simkl did not find is named; the others stay saved', (tester) async {
      final fake = FakeSimkl((r) => r.url.path == '/sync/add-to-list'
          ? FakeSimkl.json({
              'added': {'anime': 2},
              'not_found': {
                'anime': [
                  {
                    'ids': {'simkl': 2}
                  }
                ],
              },
            })
          : FakeSimkl.json({}));
      final a = adapter(fake, input: const SimklBulkInput(status: ListEntryStatus.dropped));
      final context = await host(tester);
      final saved = <int>[];
      await tester.runAsync(() => a.bulkEdit(context, const [_a1, _a2, _a3], onSaved: (old, e) => saved.add(old.id)));
      await tester.pumpAndSettle();

      expect(_posts(fake), hasLength(1));
      expect(saved, [1, 3]);
      expect(find.textContaining(S.current.Bulk_Partial(2, 1)), findsOneWidget);
      expect(find.textContaining(S.current.Skb_Failed_Titles('Monster')), findsOneWidget);
    });

    testWidgets('a failed request fails its kind only', (tester) async {
      final fake = FakeSimkl((r) =>
          (r.body as Map).containsKey('movies') ? FakeSimkl.json({'error': 'boom'}, 500) : FakeSimkl.json({}));
      final a = adapter(fake, input: const SimklBulkInput(status: ListEntryStatus.planned));
      final context = await host(tester);
      final saved = <int>[];
      await tester.runAsync(() => a.bulkEdit(context, const [_a1, _m1, _m2], onSaved: (old, e) => saved.add(old.id)));
      await tester.pumpAndSettle();

      expect(saved, [1]);
      expect(find.textContaining(S.current.Skb_Failed_Titles('Akira, Perfect Blue')), findsOneWidget);
    });
  });

  group('bulk remove', () {
    testWidgets('asks first, then one remove-from-list per kind', (tester) async {
      final fake = FakeSimkl((r) => FakeSimkl.json({'deleted': {'anime': 3}}));
      final a = adapter(fake);
      final context = await host(tester);
      final removed = <int>[];
      final done = a.bulkRemove(context, const [_a1, _a2, _a3], onRemoved: (e) => removed.add(e.id));
      await tester.pumpAndSettle();
      expect(find.text(S.current.Bulk_Remove_Confirm(3)), findsOneWidget);
      expect(find.text(S.current.Skb_Remove_Desc), findsOneWidget);
      expect(_posts(fake), isEmpty);

      await tester.tap(find.byKey(const ValueKey('simkl-bulk-remove-confirm')));
      await _drain(tester);
      await tester.pumpAndSettle();
      await done;

      final posts = _posts(fake);
      expect(posts, hasLength(1));
      expect(posts.single.url.path, '/sync/remove-from-list');
      expect(_ids(posts.single, 'anime'), [1, 2, 3]);
      expect(removed, [1, 2, 3]);
    });

    testWidgets('cancel sends nothing', (tester) async {
      final fake = FakeSimkl((r) => FakeSimkl.json({}));
      final a = adapter(fake);
      final context = await host(tester);
      final removed = <int>[];
      final done = a.bulkRemove(context, const [_a1, _m1], onRemoved: (e) => removed.add(e.id));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.current.Cancel));
      await _drain(tester);
      await tester.pumpAndSettle();
      await done;
      expect(_posts(fake), isEmpty);
      expect(removed, isEmpty);
    });

    testWidgets('a failure keeps the rest removed and names the titles left', (tester) async {
      final fake = FakeSimkl((r) =>
          (r.body as Map).containsKey('movies') ? FakeSimkl.json({}, 503) : FakeSimkl.json({'deleted': {'anime': 1}}));
      final a = adapter(fake);
      final context = await host(tester);
      final removed = <int>[];
      final done = a.bulkRemove(context, const [_a1, _m1], onRemoved: (e) => removed.add(e.id));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('simkl-bulk-remove-confirm')));
      await _drain(tester);
      await tester.pumpAndSettle();
      await done;

      expect(_posts(fake).where((p) => p.url.path == '/sync/remove-from-list'), hasLength(2));
      expect(removed, [1]);
      expect(find.textContaining(S.current.Skb_Failed_Titles('Akira')), findsOneWidget);
    });
  });

  group('service', () {
    test('saveMany and removeMany count as writes of ours (the next read asks Simkl)', () async {
      var activities = 0;
      final fake = FakeSimkl((r) {
        if (r.url.path == '/sync/activities') {
          activities++;
          return FakeSimkl.json({
            'anime': {'all': '2026-12-0${activities}T00:00:00Z', 'removed_from_list': '2026-11-01T00:00:00Z'}
          });
        }
        if (r.method == 'GET') return FakeSimkl.json({'anime': <Object>[]});
        return FakeSimkl.json({});
      });
      final service = SimklListService(client: fake.client, owner: () => 'me');
      await service.entries();
      final before = service.fullPulls + service.deltaPulls;
      final result = await service.saveMany(const [_a1, _a2], status: ListEntryStatus.completed);
      expect(result.saved.map((e) => e.id), [1, 2]);
      expect(result.failed, isEmpty);
      await service.entries();
      expect(service.fullPulls + service.deltaPulls, before + 1);

      await service.removeMany(const [_a1]);
      final full = service.fullPulls;
      await service.entries();
      // A removal downloads the list again.
      expect(service.fullPulls, full + 1);
    });

    test('nothing to change sends nothing', () async {
      final fake = FakeSimkl((r) => FakeSimkl.json({}));
      final service = SimklListService(client: fake.client, owner: () => 'me');
      expect((await service.saveMany(const [_a1])).saved, isEmpty);
      expect((await service.saveMany(const [])).saved, isEmpty);
      expect((await service.removeMany(const [])).saved, isEmpty);
      expect(fake.seen, isEmpty);
    });
  });

  test('the Simkl bulk edit uses no MyAnimeList or AniList code', () {
    for (final path in [
      'lib/widgets/Simkl/simkl_user_list_adapter.dart',
      'lib/widgets/Simkl/edit/simkl_bulk_edit.dart',
      'lib/services/api/SimKl/simkl_list_service.dart',
    ]) {
      final source = File(path).readAsStringSync();
      for (final import in RegExp(r"^import '([^']+)'", multiLine: true).allMatches(source)) {
        final target = import.group(1)!;
        expect(target, isNot(matches(RegExp(r'/(MAL|Anilist|Jikan)/|/bulk/list_bulk\.dart'))), reason: '$path imports $target');
      }
    }
  });
}
