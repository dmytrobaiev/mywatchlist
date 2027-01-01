import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuRatingSystem;
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind;
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_list_service.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_user_list_adapter.dart';
import 'package:mywatchlist/widgets/Kitsu/list/kitsu_bulk_edit.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_entry_sheet.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/no_network.dart';
import '../kitsu-rework-foundation/fakes.dart';

/// A fake Kitsu library: [rows] is what Kitsu holds (media id → entry). Answers the whole
/// read, the delta (`filter[since]`), the counts, the airing media, single and bulk writes;
/// every request is recorded. Nothing reaches Kitsu.
class _FakeLibrary {
  _FakeLibrary(int n) {
    for (var i = 1; i <= n; i++) {
      rows[i] = {
        'id': '${1000 + i}',
        'status': i.isEven ? 'completed' : 'current',
        'progress': i % 12,
        'ratingTwenty': i.isEven ? 16 : null,
        'updatedAt': DateTime.utc(2026, 12, 1).add(Duration(minutes: i)).toIso8601String(),
      };
    }
  }

  final Map<int, Map<String, dynamic>> rows = {};
  final List<http.Request> requests = [];
  String? nextRelease;
  bool failWrites = false;

  Iterable<http.Request> where(String method, String pathEnd) =>
      requests.where((r) => r.method == method && r.url.path.endsWith(pathEnd));

  Map<String, dynamic> _doc(List<MapEntry<int, Map<String, dynamic>>> page, {bool next = false, int? count}) => {
        'data': [
          for (final e in page)
            {
              'id': e.value['id'],
              'type': 'libraryEntries',
              'attributes': {for (final a in e.value.entries) if (a.key != 'id') a.key: a.value},
              'relationships': {
                'anime': {
                  'data': {'type': 'anime', 'id': '${e.key}'}
                },
              },
            },
        ],
        'included': [
          for (final e in page)
            {
              'id': '${e.key}',
              'type': 'anime',
              'attributes': {
                'canonicalTitle': 'Title ${e.key}',
                'episodeCount': 12,
                'episodeLength': 24,
                'status': e.key == 1 ? 'current' : 'finished',
                if (e.key == 1 && nextRelease != null) 'nextRelease': nextRelease,
              },
            },
        ],
        'meta': {
          'count': count ?? rows.length,
          'statusCounts': {
            'current': rows.values.where((r) => r['status'] == 'current').length,
            'completed': rows.values.where((r) => r['status'] == 'completed').length,
          },
        },
        'links': {if (next) 'next': 'x'},
      };

  late final MockClient client = MockClient((r) async {
    requests.add(r);
    final q = r.url.queryParameters;
    final path = r.url.path;
    http.Response json(Object body, [int code = 200]) =>
        http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});
    if (r.method != 'GET' && failWrites) return json({}, 500);
    if (path.endsWith('/library-entries/_bulk')) {
      final ids = q['filter[id]']!.split(',');
      if (r.method == 'DELETE') {
        rows.removeWhere((_, v) => ids.contains(v['id']));
        return http.Response('', 204);
      }
      final status = (jsonDecode(r.body) as Map)['data']['attributes']['status'];
      for (final v in rows.values) {
        if (ids.contains(v['id'])) v['status'] = status;
      }
      return json({'data': []});
    }
    if (r.method == 'PATCH') {
      final attrs = (jsonDecode(r.body) as Map)['data']['attributes'] as Map<String, dynamic>;
      return json({
        'data': {'id': path.split('/').last, 'type': 'libraryEntries', 'attributes': attrs}
      });
    }
    if (path.endsWith('/anime')) {
      return json({
        'data': [
          for (final id in q['filter[id]']!.split(','))
            {'id': id, 'type': 'anime', 'attributes': {'status': 'current', 'nextRelease': nextRelease}},
        ]
      });
    }
    if (path.endsWith('/library-entries')) {
      final all = rows.entries.toList();
      if (q['page[limit]'] == '1') return json({'data': [], ..._doc(const [])});
      final since = q['filter[since]'];
      if (since != null) {
        final t = DateTime.parse(since);
        final changed = all.where((e) => !DateTime.parse(e.value['updatedAt']).isBefore(t)).toList();
        return json(_doc(changed, count: changed.length));
      }
      final limit = int.parse(q['page[limit]']!);
      final offset = int.parse(q['page[offset]'] ?? '0');
      final page = all.skip(offset).take(limit).toList();
      return json(_doc(page, next: offset + limit < all.length));
    }
    return json({}, 404);
  });

  KitsuHttp get kitsu => KitsuHttp(publicClient: client, auth: (send, {idempotent}) => send(client, 't'));

  KitsuLibrary library() => KitsuLibrary(http: kitsu, owner: () => 'me', viewer: kitsuTestViewer('42'));
}

void main() {
  setUpAll(() async {
    forbidNetwork();
    sqfliteFfiInit();
    await S.load(const Locale('en'));
  });

  late AppDatabase db;
  late DateTime now;
  late KitsuDiskCache disk;
  late _FakeLibrary kitsu;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
    now = DateTime.utc(2027, 1, 1, 12);
    disk = KitsuDiskCache(cache: QueryCache(database: db, clock: () => now), clock: () => now);
    kitsu = _FakeLibrary(650);
  });

  tearDown(() async {
    await KitsuDiskCache.flush();
    await db.close();
  });

  KitsuListService service() => KitsuListService(
        http: kitsu.kitsu,
        viewer: kitsuTestViewer('42'),
        disk: disk,
        statuses: ListStatusCache(saveDelay: const Duration(days: 1)),
        owner: () => 'me',
        clock: () => now,
        titleLang: () => 'en',
      );

  group('KitsuListService', () {
    test('a whole read: pages of 500 with only the row fields, saved in parts of 300', () async {
      final lists = service();
      final all = await lists.all('anime');
      expect(all, hasLength(650));
      final reads = kitsu.where('GET', '/library-entries').toList();
      expect(reads, hasLength(2));
      final q = reads.first.url.queryParameters;
      expect(q['page[limit]'], '500');
      expect(q['include'], 'anime,mediaReaction');
      expect(q['fields[anime]'], contains('nextRelease'));
      expect(q['fields[anime]'], isNot(contains('synopsis')));
      expect(q['fields[libraryEntries]'], contains('volumesOwned'));
      await lists.settled;
      final keys = [for (final r in await db.raw.query('query_cache')) '${r['cache_key']}'];
      expect(keys, containsAll(['kt:list:me|anime', 'kt:list:me|anime#0', 'kt:list:me|anime#1', 'kt:list:me|anime#2']));
      expect(keys, isNot(contains('kt:list:me|anime#3')));
    });

    test('coming back to the tab sends nothing', () async {
      final lists = service();
      await lists.all('anime');
      final before = kitsu.requests.length;
      now = now.add(const Duration(minutes: 2));
      expect(await lists.all('anime'), hasLength(650));
      expect(kitsu.requests.length, before);
    });

    test('a cold start shows the saved list with no request (younger than keepFor)', () async {
      final first = service();
      await first.all('anime');
      await first.settled;
      kitsu.requests.clear();
      final cold = service();
      final all = await cold.all('anime');
      expect(all, hasLength(650));
      expect(kitsu.requests, isEmpty);
      expect(cold.fullReads, 0);
      expect(cold.detailOf('anime', 2)?.ratingTwenty, 16);
    });

    test('an older saved list shows at once, then a delta (no whole read) brings it up to date', () async {
      final first = service();
      await first.all('anime');
      await first.settled;
      kitsu.requests.clear();
      now = now.add(const Duration(hours: 1));
      kitsu.rows[3]!
        ..['status'] = 'completed'
        ..['updatedAt'] = DateTime.utc(2026, 12, 31).toIso8601String();
      final cold = service();
      final moved = cold.revision.value;
      final shown = await cold.all('anime');
      expect(shown.firstWhere((e) => e.id == 3).status, ListEntryStatus.current, reason: 'the saved copy first');
      await cold.settled;
      expect(cold.fullReads, 0);
      expect(cold.revision.value, moved + 1);
      expect(cold.keptEntries('anime')!.firstWhere((e) => e.id == 3).status, ListEntryStatus.completed);
      final since = kitsu.requests.where((r) => r.url.queryParameters.containsKey('filter[since]'));
      expect(since, hasLength(1));
      expect(kitsu.requests, hasLength(2), reason: 'the changes and the counts');
    });

    test('an entry removed elsewhere (counts differ) reads the whole list again', () async {
      final first = service();
      await first.all('anime');
      await first.settled;
      kitsu.rows.remove(5);
      now = now.add(const Duration(hours: 1));
      final cold = service();
      await cold.all('anime');
      await cold.settled;
      expect(cold.fullReads, 1);
      expect(cold.keptEntries('anime'), hasLength(649));
    });

    test('a pull to refresh reads the whole list', () async {
      final lists = service();
      await lists.all('anime');
      await lists.all('anime', force: true);
      expect(lists.fullReads, 2);
    });

    test('an airing anime whose next date passed has it read again in the delta', () async {
      kitsu.nextRelease = '2026-12-30T15:00:00.000Z';
      final first = service();
      await first.all('anime');
      await first.settled;
      expect(first.keptEntries('anime')!.firstWhere((e) => e.id == 1).ownSchedule, isTrue);
      kitsu.nextRelease = '2027-01-06T15:00:00.000Z';
      now = now.add(const Duration(hours: 1));
      final cold = service();
      await cold.all('anime');
      await cold.settled;
      expect(kitsu.where('GET', '/anime'), hasLength(1));
      final one = cold.keptEntries('anime')!.firstWhere((e) => e.id == 1);
      expect(one.nextAiringAt, DateTime.utc(2027, 1, 6, 15));
      expect(one.upcomingAiring(now), DateTime.utc(2027, 1, 6, 15));
    });

    test('a write updates the saved copy', () async {
      final lists = service();
      await lists.all('anime');
      lists.put('anime', 1, attributes: {'progress': 9, 'ratingTwenty': 20});
      await lists.settled;
      kitsu.requests.clear();
      final cold = service();
      final one = (await cold.all('anime')).firstWhere((e) => e.id == 1);
      expect(one.progress, 9);
      expect(cold.detailOf('anime', 1)?.ratingTwenty, 20);
      expect(kitsu.requests, isEmpty);
    });

    test('parts never pass 300 entries', () {
      final rows = [for (var i = 0; i < 700; i++) {'e': {'id': '$i'}, 'm': {'id': '$i'}}];
      final parts = encodeChunks((rows, 'w', KitsuListService.chunkEntries, KitsuListService.chunkBytes));
      expect(parts, hasLength(3));
      expect((jsonDecode(parts.first)['rows'] as List), hasLength(300));
    });
  });

  group('KitsuUserListAdapter', () {
    late KitsuListService lists;
    late KitsuUserListAdapter adapter;

    setUp(() {
      kitsu = _FakeLibrary(4);
      lists = service();
      adapter = KitsuUserListAdapter(library: kitsu.library(), lists: lists, owner: () => 'me', clock: () => now);
    });

    test('tabs and counts come from the one whole read', () async {
      final watching = await adapter.fetch(category: 'anime', status: ListEntryStatus.current, offset: 0, limit: 50);
      final counts = await adapter.statusCounts('anime');
      expect(watching.entries.map((e) => e.id), unorderedEquals([1, 3]));
      expect(counts![ListEntryStatus.completed], 2);
      expect(kitsu.where('GET', '/library-entries'), hasLength(1));
      expect(adapter.selectable, isTrue);
    });

    test('bulk status: ONE request for the picked titles', () async {
      final all = (await adapter.fetch(category: 'anime', status: null, offset: 0, limit: 50)).entries;
      final saved = <int>[];
      final out = await adapter.applyBulkEdit(all, const KitsuBulkInput(status: ListEntryStatus.onHold),
          onSaved: (_, e) => saved.add(e.id));
      final writes = kitsu.requests.where((r) => r.method != 'GET').toList();
      expect(writes, hasLength(1));
      expect(writes.single.method, 'PATCH');
      expect(writes.single.url.path, endsWith('/library-entries/_bulk'));
      expect(writes.single.url.queryParameters['filter[id]']!.split(','), unorderedEquals(['1001', '1002', '1003', '1004']));
      expect(out.done, 4);
      expect(saved, hasLength(4));
      expect(lists.keptEntries('anime')!.every((e) => e.status == ListEntryStatus.onHold), isTrue);
    });

    test('bulk rating: one PATCH per title, failures named', () async {
      final all = (await adapter.fetch(category: 'anime', status: null, offset: 0, limit: 50)).entries;
      kitsu.failWrites = true;
      final out = await adapter.applyBulkEdit(all.take(2).toList(), const KitsuBulkInput(rating: 14), onSaved: (_, __) {});
      expect(kitsu.requests.where((r) => r.method == 'PATCH'), hasLength(2));
      expect(out.failed, hasLength(2));
      expect(kitsuFailedTitles(out.failed), contains('Title'));
    });

    test('a failed bulk status is not sent again', () async {
      final all = (await adapter.fetch(category: 'anime', status: null, offset: 0, limit: 50)).entries;
      kitsu.failWrites = true;
      final out = await adapter.applyBulkEdit(all, const KitsuBulkInput(status: ListEntryStatus.dropped, rating: 4),
          onSaved: (_, __) {});
      expect(kitsu.requests.where((r) => r.method != 'GET'), hasLength(1));
      expect(out.done, 0);
    });

    test('bulk remove: ONE request', () async {
      final all = (await adapter.fetch(category: 'anime', status: null, offset: 0, limit: 50)).entries;
      final removed = <int>[];
      await adapter.applyBulkRemove(all.take(3).toList(), onRemoved: (e) => removed.add(e.id));
      final writes = kitsu.requests.where((r) => r.method != 'GET').toList();
      expect(writes, hasLength(1));
      expect(writes.single.method, 'DELETE');
      expect(writes.single.url.path, endsWith('/library-entries/_bulk'));
      expect(removed, hasLength(3));
      expect(lists.keptEntries('anime'), hasLength(1));
      expect(ListStatusCache.instance.entryOf(removed.first, tracker: AccountType.kitsu), isNull);
    });

    test('+1 to the last episode completes with Kitsu attributes, in one PATCH', () async {
      final all = (await adapter.fetch(category: 'anime', status: null, offset: 0, limit: 50)).entries;
      final eleven = all.firstWhere((e) => e.id == 3).copyWith(progress: 11);
      final done = await adapter.step(eleven, 1);
      final patch = kitsu.requests.singleWhere((r) => r.method == 'PATCH');
      final attrs = (jsonDecode(patch.body) as Map)['data']['attributes'] as Map;
      expect(patch.url.path, endsWith('/library-entries/1003'));
      expect(attrs['status'], 'completed');
      expect(attrs['progress'], 12);
      expect(done.status, ListEntryStatus.completed);
    });
  });

  group('edit sheet', () {
    Widget app(Widget child) => MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: Scaffold(body: child),
        );

    testWidgets('Save sends only the fields that changed, in one PATCH', (tester) async {
      kitsu = _FakeLibrary(1);
      final my = KitsuMyLibrary(http: kitsu.kitsu, library: kitsu.library());
      KitsuEntryResult? result;
      await tester.pumpWidget(app(Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showKitsuEntrySheet(
            context,
            kind: KitsuMediaKind.anime,
            mediaId: '1',
            title: 'Title 1',
            total: 12,
            initial: KitsuMyEntry(id: '1001', status: ListEntryStatus.current, progress: 3, rating: 10, notes: 'hi'),
            service: my,
            ratingSystem: KitsuRatingSystem.advanced,
          ),
          child: const Text('open'),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('kitsu-edit-status-onHold')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('kitsu-edit-save')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      final patches = kitsu.requests.where((r) => r.method == 'PATCH').toList();
      expect(patches, hasLength(1));
      final attrs = (jsonDecode(patches.single.body) as Map)['data']['attributes'] as Map;
      expect(attrs, {'status': 'on_hold'});
      expect(result, isA<KitsuEntrySaved>());
      final saved = (result! as KitsuEntrySaved).entry;
      expect(saved.status, ListEntryStatus.onHold);
      expect(saved.notes, 'hi');
      expect(saved.rating, 10);
    });

    testWidgets('a failed Save stays open with the error and sends nothing more', (tester) async {
      kitsu = _FakeLibrary(1)..failWrites = true;
      final my = KitsuMyLibrary(http: kitsu.kitsu, library: kitsu.library());
      await tester.pumpWidget(app(Builder(
        builder: (context) => TextButton(
          onPressed: () => showKitsuEntrySheet(
            context,
            kind: KitsuMediaKind.manga,
            mediaId: '1',
            title: 'Title 1',
            initial: const KitsuMyEntry(id: '1001', status: ListEntryStatus.current, volumesOwned: 2),
            service: my,
          ),
          child: const Text('open'),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kitsu-edit-volumes')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('kitsu-edit-status-dropped')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('kitsu-edit-save')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kitsu-edit-error')), findsOneWidget);
      expect(kitsu.requests.where((r) => r.method == 'PATCH'), hasLength(1));
    });
  });
}
