import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_session.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../user-list-mal/fixtures.dart';

/// The fake tracker, able to list the entries last updated first like MAL.
class _Tracker extends FakeListAdapter {
  _Tracker(super.all);

  @override
  String? changesSort(String category) => 'list_updated_at';

  @override
  Future<ListPage> fetch({
    required String category,
    required ListEntryStatus? status,
    required int offset,
    required int limit,
    String? apiSort,
  }) {
    if (apiSort == 'list_updated_at') {
      all = [...all]..sort((a, b) => (b.updatedAt ?? DateTime(0)).compareTo(a.updatedAt ?? DateTime(0)));
    }
    return super.fetch(category: category, status: status, offset: offset, limit: limit, apiSort: apiSort);
  }
}

final _old = DateTime.utc(2026, 1, 1);

List<ListEntryView> _list(int n, {DateTime? from}) => [
      for (var i = 1; i <= n; i++)
        entry(i,
            title: 'T$i',
            status: i.isEven ? ListEntryStatus.current : ListEntryStatus.completed,
            updatedAt: (from ?? _old).subtract(Duration(hours: i))),
    ];

void main() {
  setUpAll(() => S.load(const Locale('en')));

  group('changedSince', () {
    test('reads a small page and stops at the first entry already known', () async {
      final t = _Tracker(_list(50));
      t.all = [
        ...t.all,
        entry(100, status: ListEntryStatus.dropped, updatedAt: _old.add(const Duration(days: 3))),
      ];
      final changed = await t.changedSince('anime', _old);
      expect(changed!.map((e) => e.id), [100]);
      expect(t.calls.map((c) => (c.status, c.offset, c.limit, c.sort)), [(null, 0, 10, 'list_updated_at')]);
    });

    test('a first page of changes only asks bigger pages, too many changes give up', () async {
      final t = _Tracker(_list(300, from: _old.add(const Duration(days: 30))));
      final some = await t.changedSince('anime', _old.add(const Duration(days: 30, hours: -15)));
      expect(some, hasLength(14));
      expect(t.calls.map((c) => c.limit), [10, 100]);
      t.calls.clear();
      expect(await t.changedSince('anime', _old), isNull);
    });

    test('a tracker without the sort, a missing date or a failure cannot tell', () async {
      final plain = FakeListAdapter(_list(5));
      expect(await plain.changedSince('anime', _old), isNull);
      final t = _Tracker([entry(1, updatedAt: null)]);
      expect(await t.changedSince('anime', _old), isNull);
      final failing = _Tracker(_list(5))..error = Exception('offline');
      expect(await failing.changedSince('anime', _old), isNull);
    });
  });

  group('ListSession', () {
    const list = 'myanimelist|me|anime';
    test('patch moves an entry between the kept tabs, checked brings them up to date', () {
      final s = ListSession();
      final now = DateTime(2026, 12, 10, 12);
      final x = entry(7, status: ListEntryStatus.current);
      s.write('$list|current|whole', entries: [x], hasMore: false, loadedAt: now);
      s.write('$list|dropped|whole', entries: const [], hasMore: false, loadedAt: now);
      s.write('$list|all|paged:list_updated_at', entries: [entry(1), x], hasMore: true, loadedAt: now);
      s.write('myanimelist|me|manga|current|whole', entries: [entry(7, category: 'manga')], hasMore: false, loadedAt: now);
      s.loaded(list, now);
      expect(s.mark(list), now.subtract(ListSession.clockMargin));

      final dropped = x.copyWith(status: ListEntryStatus.dropped);
      s.patch(list, dropped);
      expect(s.read('$list|current|whole')!.entries, isEmpty);
      expect(s.read('$list|dropped|whole')!.entries.single.status, ListEntryStatus.dropped);
      expect(s.read('$list|all|paged:list_updated_at')!.entries.map((e) => e.id), [1, 7]);
      expect(s.read('$list|all|paged:list_updated_at')!.entries[1].status, ListEntryStatus.dropped);
      expect(s.read('myanimelist|me|manga|current|whole')!.entries, hasLength(1), reason: 'another list');

      final cache = ListStatusCache(saveDelay: const Duration(days: 1));
      s.follow(cache);
      cache.put(9, const CachedListStatus(status: 'watching', score: 0, progress: 0));
      final kept = s.read('$list|dropped|whole')!;
      expect(s.needsCheck(list, kept, now), isTrue, reason: 'the status cache changed');
      final newest = DateTime.utc(2026, 12, 10, 11);
      s.checked(list, now, newest: newest);
      expect(s.needsCheck(list, s.read('$list|dropped|whole')!, now), isFalse);
      expect(s.mark(list), newest);
      expect(s.needsCheck(list, kept, now.add(const Duration(minutes: 2))), isTrue);
      expect(s.needsReload(kept, now.add(const Duration(hours: 1))), isTrue);
      final upToDate = s.read('$list|dropped|whole')!;
      final later = now.add(const Duration(minutes: 3));
      expect(s.needsCheck(list, upToDate, later, follows: false), isFalse,
          reason: 'a tracker without changes reads its tabs every 5 min, as before');
      expect(s.needsCheck(list, upToDate, now.add(const Duration(minutes: 5)), follows: false), isTrue);
      s.writeCounts(list, {ListEntryStatus.current: 3}, now, loaded: true);
      expect(s.countsOf(list, later)!.stale, isFalse);
      expect(s.countsOf(list, now.add(const Duration(minutes: 5)), follows: false)!.stale, isTrue);
      expect(s.countsOf(list, now.add(const Duration(minutes: 5)))!.stale, isFalse);
      cache.dispose();
    });

    test('the mark is the newest change read, and entries already read are known', () {
      final s = ListSession();
      final now = DateTime(2026, 12, 10, 12);
      final recent = now.subtract(const Duration(hours: 2));
      final x = entry(7, status: ListEntryStatus.current, updatedAt: recent);
      s.write('$list|all|paged:list_updated_at', entries: [x], hasMore: true, loadedAt: now);
      s.loaded(list, now, newest: recent);
      expect(s.mark(list), recent);
      s.loaded(list, now, newest: DateTime(2020));
      expect(s.mark(list), recent, reason: 'never lowered');
      expect(s.knows(list, x), isTrue);
      expect(s.knows(list, x.copyWith(status: ListEntryStatus.dropped)), isFalse);
      expect(s.knows(list, x.copyWith(updatedAt: now)), isFalse);
      expect(s.knows(list, entry(8, updatedAt: recent)), isFalse);
    });
  });

  testWidgets('an entry dropped elsewhere moves to Dropped with one small request', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cache = ListStatusCache(saveDelay: const Duration(days: 1));
    await tester.runAsync(cache.ensureLoaded);
    final session = ListSession();
    final tracker = _Tracker([
      entry(1, title: 'Frieren', status: ListEntryStatus.current, updatedAt: _old),
      entry(2, title: 'Mushishi', status: ListEntryStatus.dropped, updatedAt: _old),
      entry(3, title: 'Monster', status: ListEntryStatus.completed, updatedAt: _old),
    ]);
    Widget app(bool shown) => MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          home: Scaffold(
            body: shown
                ? UserListView(
                    adapter: tracker,
                    cache: cache,
                    session: session,
                    titleBuilder: (context, categorySwitch) => categorySwitch,
                  )
                : const SizedBox(),
          ),
        );
    Future<void> openTab(String label) async {
      await tester.tap(find.textContaining(label).first);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    await openTab('Watching');
    await openTab('Dropped');
    expect(find.text('Frieren'), findsNothing);
    await openTab('Watching');
    expect(find.text('Frieren'), findsOneWidget);

    // Leave My List; Frieren is dropped from another app, Monster rated on its detail page.
    await tester.pumpWidget(app(false));
    tracker.all = [
      tracker.all[0].copyWith(status: ListEntryStatus.dropped, updatedAt: DateTime.now().toUtc()),
      tracker.all[1],
      tracker.all[2].copyWith(score: 9, updatedAt: DateTime.now().toUtc()),
    ];
    cache.put(3, const CachedListStatus(status: 'completed', score: 9, progress: 0));
    tracker.calls.clear();

    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    expect(tracker.calls.map((c) => (c.status, c.limit, c.sort)), [(null, 10, 'list_updated_at')],
        reason: 'one small request, no tab read again');
    expect(find.text('Frieren'), findsNothing, reason: 'gone from Watching');
    await openTab('Dropped');
    expect(find.text('Frieren'), findsOneWidget);
    expect(find.text('Mushishi'), findsOneWidget);
    expect(tracker.calls, hasLength(1), reason: 'the kept Dropped tab was brought up to date');
    expect(cache.statusOf(1, tracker: AccountType.myanimelist), 'dropped');

    // Within the check interval and nothing changed: no request at all.
    await tester.pumpWidget(app(false));
    tracker.calls.clear();
    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    expect(tracker.calls, isEmpty);
    cache.dispose();
  });
}
