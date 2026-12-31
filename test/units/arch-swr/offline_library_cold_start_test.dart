import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/domain/capabilities/entry_patch.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/ui/core/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_query.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_session.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeOfflineAdapter extends UserListAdapter {
  _FakeOfflineAdapter({
    required this.entries,
    this.offline = false,
  });

  final List<ListEntryView> entries;
  bool offline;

  @override
  AccountType get tracker => AccountType.myanimelist;

  @override
  String? get owner => 'tester';

  @override
  int get maxPageSize => 300;

  @override
  List<ListSortOption> sortOptions(String category) =>
      standardSortOptions(isAnime: category == 'anime');

  @override
  String? apiSort(String category, String sortKey, SortDirection direction) =>
      sortKey == ListSortKeys.updated ? 'list_updated_at' : null;

  @override
  Future<ListPage> fetch({
    required String category,
    required ListEntryStatus? status,
    required int offset,
    required int limit,
    String? apiSort,
  }) async {
    if (offline) throw const SocketException('Offline');
    return ListPage(entries, hasMore: false);
  }

  @override
  Future<Map<ListEntryStatus, int>?> statusCounts(String category) async =>
      offline ? null : const {ListEntryStatus.current: 2};

  @override
  void open(BuildContext context, ListEntryView entry) {}

  @override
  Future<ListEditResult> edit(BuildContext context, ListEntryView entry) async =>
      const ListEditUnchanged();

  @override
  bool canStep(ListEntryView entry) => true;

  @override
  Future<ListEntryView> step(ListEntryView entry, int delta) async => entry;

  @override
  bool isSessionExpired(Object error) => false;

  @override
  Future<void> signInAgain(BuildContext context) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('Offline library restores cached entries, tab counts, and pending outbox edits after app restart',
      () async {
    final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
    addTearDown(db.close);
    final identity = WorkIdentityRepository(database: db);
    final queue = EntryWriteQueueRepository(database: db, identity: identity);
    addTearDown(queue.dispose);

    final sampleEntries = <ListEntryView>[
      const ListEntryView(
        id: 5114,
        malId: 5114,
        category: 'anime',
        title: 'Fullmetal Alchemist: Brotherhood',
        status: ListEntryStatus.current,
        score: 8,
        progress: 10,
        total: 64,
        genres: ['Action', 'Adventure'],
      ),
      const ListEntryView(
        id: 1,
        malId: 1,
        category: 'anime',
        title: 'Cowboy Bebop',
        status: ListEntryStatus.current,
        score: 9,
        progress: 5,
        total: 26,
      ),
    ];

    // 1. First app session (online): load list & write tab counts.
    final cache1 = QueryCache(database: db);
    final session1 = ListSession(queryCache: cache1, writeQueue: queue);
    final adapter1 = _FakeOfflineAdapter(entries: sampleEntries, offline: false);
    final controller1 = UserListTabController(
      adapter: adapter1,
      category: 'anime',
      status: ListEntryStatus.current,
      settings: const ListViewSettings(sortKey: ListSortKeys.updated),
      cache: ListStatusCache(),
      session: session1,
    );
    addTearDown(controller1.dispose);

    controller1.activate();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(controller1.entries, hasLength(2));

    final listKey = ListSession.listKeyOf(AccountType.myanimelist, 'tester', 'anime');
    session1.writeCounts(
      listKey,
      const {ListEntryStatus.current: 2, ListEntryStatus.completed: 14},
      DateTime.now(),
      loaded: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));

    // Queue an offline progress+score edit on 5114 and an offline delete on 1.
    final w5114 = await identity.ensureWork(AccountType.myanimelist, MediaKind.anime, '5114');
    final w1 = await identity.ensureWork(AccountType.myanimelist, MediaKind.anime, '1');
    await queue.enqueue(
      provider: AccountType.myanimelist,
      workId: w5114,
      externalId: '5114',
      kind: MediaKind.anime,
      patch: const EntryPatch(progress: 11, score: 10),
    );
    await queue.enqueue(
      provider: AccountType.myanimelist,
      workId: w1,
      externalId: '1',
      kind: MediaKind.anime,
      patch: EntryPatch.empty,
      isDelete: true,
    );

    // 2. Simulate full app close & cold restart while 100% offline:
    // brand new QueryCache + brand new ListSession (empty RAM) + offline adapter.
    final cache2 = QueryCache(database: db);
    final session2 = ListSession(queryCache: cache2, writeQueue: queue);
    final adapter2 = _FakeOfflineAdapter(entries: const [], offline: true);
    final controller2 = UserListTabController(
      adapter: adapter2,
      category: 'anime',
      status: ListEntryStatus.current,
      settings: const ListViewSettings(sortKey: ListSortKeys.updated),
      cache: ListStatusCache(),
      session: session2,
    );
    addTearDown(controller2.dispose);

    controller2.activate();
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(controller2.error, isNull);
    expect(controller2.isLoading, isFalse);
    expect(controller2.entries, hasLength(1));
    expect(controller2.entries.single.id, 5114);
    expect(controller2.entries.single.title, 'Fullmetal Alchemist: Brotherhood');
    expect(controller2.entries.single.progress, 11);
    expect(controller2.entries.single.score, 10);

    final restoredCounts = await session2.readDiskCounts(listKey);
    expect(restoredCounts?[ListEntryStatus.current], 2);
    expect(restoredCounts?[ListEntryStatus.completed], 14);
  });
}
