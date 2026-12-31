import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/ui/core/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_query.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_session.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../user-list-mal/fixtures.dart';

const _byUpdate = ListViewSettings(sortKey: ListSortKeys.updated);
const _byTitle = ListViewSettings(sortKey: ListSortKeys.title);

List<ListEntryView> _many(int n) => [
      for (var i = 1; i <= n; i++)
        entry(i, title: 'T$i', updatedAt: DateTime(2026, 1, 1).add(Duration(days: n - i))),
    ];

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUpAll(() => S.load(const Locale('en')));
  late ListStatusCache cache;
  late ListSession session;
  late DateTime now;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    cache = ListStatusCache(saveDelay: const Duration(days: 1));
    await cache.ensureLoaded();
    session = ListSession();
    now = DateTime(2026, 12, 9, 12);
  });
  tearDown(() => cache.dispose());

  UserListTabController tab(FakeListAdapter adapter, {ListViewSettings settings = _byUpdate}) =>
      UserListTabController(
        adapter: adapter,
        category: 'anime',
        status: null,
        settings: settings,
        pageSize: 3,
        cache: cache,
        session: session,
        clock: () => now,
      );

  test('coming back to the tab shows the loaded pages without a request', () async {
    final adapter = FakeListAdapter(_many(7));
    final first = tab(adapter)..activate();
    await _settle();
    await first.loadMore();
    first.dispose();
    expect(adapter.calls, hasLength(2));

    final again = tab(adapter)..activate();
    expect(again.isLoading, isFalse);
    expect(again.entries.map((e) => e.id), [1, 2, 3, 4, 5, 6]);
    expect(again.hasMore, isTrue);
    await _settle();
    expect(adapter.calls, hasLength(2), reason: 'still fresh: nothing asked');
    again.dispose();
  });

  test('an old snapshot is shown, then checked quietly, keeping the later pages', () async {
    final adapter = FakeListAdapter(_many(7));
    final first = tab(adapter)..activate();
    await _settle();
    await first.loadMore();
    first.dispose();

    now = now.add(const Duration(minutes: 6));
    adapter.all = [entry(99, title: 'New', updatedAt: DateTime(2027)), ..._many(7)];
    final again = tab(adapter)..activate();
    expect(again.entries.first.id, 1, reason: 'the kept list is shown at once');
    expect(again.isLoading, isFalse);
    await _settle();
    expect(adapter.calls, hasLength(3));
    expect(again.entries.map((e) => e.id), [99, 1, 2, 3, 4, 5, 6]);
    expect(again.hasMore, isTrue);
    again.dispose();
  });

  test('a quiet check that fails keeps the list on screen', () async {
    final adapter = FakeListAdapter(_many(4), pageLimit: 10);
    final first = tab(adapter, settings: _byTitle)..activate();
    await _settle();
    first.dispose();

    now = now.add(const Duration(minutes: 6));
    adapter.error = Exception('offline');
    final again = tab(adapter, settings: _byTitle)..activate();
    await _settle();
    expect(again.error, isNull);
    expect(again.entries, hasLength(4));
    again.dispose();
  });

  test('a pull to refresh still reads the tracker', () async {
    final adapter = FakeListAdapter(_many(2), pageLimit: 10);
    final first = tab(adapter, settings: _byTitle)..activate();
    await _settle();
    await first.refresh();
    expect(adapter.calls, hasLength(2));
    first.dispose();
  });

  test('an edit is kept with the list', () async {
    final adapter = FakeListAdapter(_many(3), pageLimit: 10);
    final first = tab(adapter, settings: _byTitle)..activate();
    await _settle();
    first.removeEntry(2);
    first.dispose();

    final again = tab(adapter, settings: _byTitle)..activate();
    expect(again.entries.map((e) => e.id), unorderedEquals([1, 3]));
    again.dispose();
  });

  test('an edit made elsewhere makes the kept list checked again at once', () async {
    final adapter = FakeListAdapter(_many(3), pageLimit: 10);
    final first = tab(adapter, settings: _byTitle)..activate();
    await _settle();
    first.dispose();
    expect(adapter.calls, hasLength(1));

    // A detail page saves a new progress.
    cache.put(2, const CachedListStatus(status: 'watching', score: 0, progress: 9));
    final again = tab(adapter, settings: _byTitle)..activate();
    expect(again.entries, hasLength(3), reason: 'shown at once');
    await _settle();
    expect(adapter.calls, hasLength(2));
    again.dispose();
    cache.resetForTest();
  });

  test('binding the same owner again keeps the kept list fresh', () async {
    final adapter = FakeListAdapter(_many(3), pageLimit: 10);
    cache.bindOwner(adapter.tracker, 'tester');
    final first = tab(adapter, settings: _byTitle)..activate();
    await _settle();
    first.dispose();
    cache.bindOwner(adapter.tracker, 'tester');
    final again = tab(adapter, settings: _byTitle)..activate();
    await _settle();
    expect(adapter.calls, hasLength(1));
    again.dispose();
  });
}
