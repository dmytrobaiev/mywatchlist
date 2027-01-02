import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_user_list_adapter.dart';
import 'package:mywatchlist/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/list_query.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;

import 'fakes.dart';

void main() {
  setUpAll(() async {
    await S.load(const Locale('en'));
    await initializeDateFormatting();
  });

  FakeSimkl server() => FakeSimkl((r) {
        if (r.method == 'GET' && r.url.path == '/sync/all-items/anime') {
          return FakeSimkl.json({
            'anime': [
              simklItem(id: 1, status: 'watching', lastWatched: '2026-10-01T00:00:00Z'),
              simklItem(id: 2, status: 'watching', lastWatched: '2026-10-05T00:00:00Z'),
              simklItem(id: 3, status: 'completed'),
              simklItem(id: 4, status: 'plantowatch'),
            ],
          });
        }
        return FakeSimkl.json({});
      });

  group('SimklUserListAdapter', () {
    late FakeSimkl fake;
    late SimklUserListAdapter adapter;

    setUp(() {
      fake = server();
      adapter = SimklUserListAdapter(
        service: SimklListService(client: fake.client, owner: () => 'me'),
        owner: () => 'me',
      );
    });

    test('is the Simkl tracker with no server sort', () {
      expect(adapter.tracker, AccountType.simkl);
      expect(adapter.owner, 'me');
      expect(adapter.apiSort('anime', ListSortKeys.updated, SortDirection.descending), isNull);
      final keys = adapter.sortOptions('anime').map((o) => o.key);
      expect(keys.first, ListSortKeys.updated);
      expect(keys, isNot(contains(ListSortKeys.priority)));
      expect(keys, isNot(contains(ListSortKeys.popularity)));
    });

    test('a status tab holds its entries, most recently watched first', () async {
      final page = await adapter.fetch(
          category: 'anime', status: ListEntryStatus.current, offset: 0, limit: adapter.maxPageSize);
      expect(page.entries.map((e) => e.id), [2, 1]);
      expect(page.hasMore, isFalse);
      final all = await adapter.fetch(category: 'anime', status: null, offset: 0, limit: 2);
      expect(all.entries, hasLength(2));
      expect(all.hasMore, isTrue);
    });

    test('there is no manga: that category is empty and asks for nothing', () async {
      final page = await adapter.fetch(category: 'manga', status: null, offset: 0, limit: 100);
      expect(page.entries, isEmpty);
      final counts = await adapter.statusCounts('manga');
      expect(counts!.values.every((c) => c == 0), isTrue);
      expect(fake.seen, isEmpty);
    });

    test('status counts come from the same fetch', () async {
      final counts = await adapter.statusCounts('anime');
      expect(counts![ListEntryStatus.current], 2);
      expect(counts[ListEntryStatus.planned], 1);
      expect(fake.seen.where((r) => r.url.path == '/sync/all-items/anime'), hasLength(1));
    });

    test('a failed list reports no counts, and a dead session is recognised', () async {
      final broken = SimklUserListAdapter(
        service: SimklListService(client: FakeSimkl((_) => FakeSimkl.json({}, 500)).client),
      );
      expect(await broken.statusCounts('anime'), isNull);
      expect(broken.isSessionExpired(const SimklSessionExpired()), isTrue);
      expect(broken.isSessionExpired(const SimklHttpError(500)), isFalse);
    });

    test('quick steps work on titles that are on the list only', () async {
      const onList = ListEntryView(id: 1, category: 'anime', title: 'T', status: ListEntryStatus.current, total: 12);
      expect(adapter.canStep(onList), isTrue);
      expect(adapter.canStep(const ListEntryView(id: 1, category: 'anime', title: 'T')), isFalse);
      final stepped = await adapter.step(onList, 1);
      expect(stepped.progress, 1);
      expect(fake.seen.last.url.path, '/sync/history');
    });
  });
  // The edit sheet itself is tested in test/units/simkl-edit-sheet.
}
