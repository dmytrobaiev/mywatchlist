import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar_logic.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

import '../../helpers/no_network.dart';
import '../simkl-redesign/fakes.dart';

final _now = DateTime(2026, 10, 29, 12);

/// A calendar file that counts how many times it is walked through.
class _Counted extends ListBase<SimklMedia> {
  _Counted(this._items);
  final List<SimklMedia> _items;
  int walks = 0;

  @override
  int get length => _items.length;
  @override
  set length(int v) => throw UnsupportedError('fixed');
  @override
  SimklMedia operator [](int i) => _items[i];
  @override
  void operator []=(int i, SimklMedia v) => throw UnsupportedError('fixed');
  @override
  Iterator<SimklMedia> get iterator {
    walks++;
    return _items.iterator;
  }
}

class _Discover extends SimklDiscoverService {
  _Discover(this.file, FakeSimkl fake) : super(client: fake.client, cdn: fake.cdn, signedIn: () => false);
  final List<SimklMedia> file;

  @override
  Future<List<SimklMedia>> calendar({SimklKind kind = SimklKind.anime}) async => file;
}

FakeSimkl _fake() => FakeSimkl(api: {
      '/sync/activities': (_) => {},
      '/sync/all-items/anime': (_) => {
            'anime': [listItem(id: 1, watched: 0), listItem(id: 3, watched: 1)],
          },
      '/ratings/anime': (_) => [],
      '/sync/history': (_) => {'added': {}},
    });

SimklMedia _m(int id, String title, Duration from, int episode) =>
    SimklMedia(simklId: id, title: title, episode: episode, airDate: _now.add(from).toUtc());

void main() {
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
    await S.load(const Locale('en'));
  });

  setUp(() {
    SimklCatalogue.instance.reset(SimklKind.anime);
    SimklCalendarLayoutStore.instance.reset();
  });

  testWidgets('the calendar is grouped by day once, not again on a day tap or a tab switch (H2)',
      (tester) async {
    final file = _Counted([
      _m(1, 'Mine', const Duration(hours: 2), 1),
      _m(3, 'Past', const Duration(hours: -3), 4),
      _m(2, 'Other', const Duration(hours: 26), 5),
    ]);
    final fake = _fake();
    await pumpPage(
      tester,
      SimklCalendarPage(
        service: _Discover(file, fake),
        listService: SimklListService(client: fake.client, owner: () => 'me'),
        statusCache: ListStatusCache(saveDelay: Duration.zero),
        now: () => _now,
      ),
      height: 1400,
    );
    final first = file.walks;
    expect(first, greaterThan(0));
    await tester.tap(find.text('30').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Upcoming'));
    await tester.pumpAndSettle();
    expect(file.walks, first, reason: 'nothing the grouping reads changed');

    // A filter change does group again.
    await tester.tap(find.byKey(const ValueKey('simkl-calendar-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All anime').last);
    await tester.pumpAndSettle();
    expect(file.walks, greaterThan(first));
  });

  testWidgets('the search waits for a pause in the typing (H2)', (tester) async {
    final file = _Counted([
      _m(1, 'Mine', const Duration(hours: 2), 1),
      _m(3, 'Past', const Duration(hours: -3), 4),
    ]);
    final fake = _fake();
    await pumpPage(
      tester,
      SimklCalendarPage(
        service: _Discover(file, fake),
        listService: SimklListService(client: fake.client, owner: () => 'me'),
        now: () => _now,
      ),
      height: 1400,
    );
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    final before = file.walks;
    await tester.enterText(find.byType(TextField), 'p');
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'pa');
    await tester.pump();
    expect(file.walks, before);
    expect(find.text('Mine'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(file.walks, before + 1);
    expect(find.text('Mine'), findsNothing);
    expect(find.text('Past'), findsOneWidget);
  });

  testWidgets('marking an episode watched records it for the list tab and the badges (M2)',
      (tester) async {
    final fake = _fake();
    final cache = ListStatusCache(saveDelay: Duration.zero);
    await pumpPage(
      tester,
      SimklCalendarPage(
        service: _Discover([_m(3, 'Past', const Duration(hours: -3), 4)], fake),
        listService: SimklListService(client: fake.client, owner: () => 'me'),
        statusCache: cache,
        now: () => _now,
      ),
      height: 1400,
    );
    await tester.longPress(find.text('Past'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark Ep. 4 watched'));
    await tester.pumpAndSettle();
    expect(fake.writes().map((r) => r.url.path), ['/sync/history']);
    final cached = cache.entryOf(3, category: 'anime', tracker: AccountType.simkl);
    expect(cached?.progress, 4);
    expect(cached?.status, 'watching');
  });

  testWidgets('the week layout builds only the poster rows on screen (M8)', (tester) async {
    final fake = _fake();
    await pumpPage(
      tester,
      SimklCalendarPage(
        service: _Discover([for (var i = 0; i < 300; i++) _m(1000 + i, 'T$i', const Duration(hours: 1), 1)], fake),
        listService: SimklListService(client: fake.client, owner: () => 'me'),
        now: () => _now,
      ),
      height: 1400,
    );
    await tester.tap(find.byKey(const ValueKey('simkl-calendar-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All anime').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('October'));
    await tester.pumpAndSettle();
    final built = find.byType(AppImage).evaluate().length;
    expect(built, greaterThan(0));
    expect(built, lessThan(100), reason: '300 titles air today; only the visible rows are built');
  });
}
