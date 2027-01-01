import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_user_prof.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_profile_view.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _list = [
  ListEntryView(
      id: 1,
      category: 'anime',
      title: 'First',
      status: ListEntryStatus.completed,
      score: 9,
      meanScore: 7,
      genres: const ['Drama'],
      mediaType: 'tv',
      updatedAt: DateTime.utc(2026, 10, 1)),
  ListEntryView(
      id: 2,
      category: 'tv',
      title: 'Second',
      status: ListEntryStatus.current,
      genres: const ['Drama', 'Comedy'],
      updatedAt: DateTime.utc(2026, 10, 2)),
];

SimklProfileData _data() => SimklProfileData(
      UserProfSimkl(name: 'Hailey'),
      SimklListStats.from(_list),
      byKind: {
        SimklKind.anime: SimklKindProfile.of([_list[0]], null),
        SimklKind.tv: SimklKindProfile.of([_list[1]], null),
      },
    );

void main() {
  setUpAll(() async {
    await S.load(const Locale('en'));
    await initializeDateFormatting();
  });

  group('profile aggregates are computed once (M7)', () {
    test('above-mean titles and breakdowns per list and choice', () {
      final entries = [..._list];
      expect(identical(simklAboveMeanOf(entries), simklAboveMeanOf(entries)), isTrue);
      expect(simklAboveMeanOf(entries).single.id, 1);
      final a = simklBreakdownOf(entries, SimklBreakdown.genre);
      expect(identical(a, simklBreakdownOf(entries, SimklBreakdown.genre)), isTrue);
      expect(a.first.name, 'Drama');
      final byMean = simklBreakdownOf(entries, SimklBreakdown.genre, byMean: true);
      expect(identical(a, byMean), isFalse, reason: 'another choice is its own result');
      expect(simklBreakdownOf(entries, SimklBreakdown.genre, status: ListEntryStatus.current).length, 2);
    });

    test('the history of a profile', () {
      final data = _data();
      expect(identical(data.history, data.history), isTrue);
      expect([for (final e in data.history) e.id], [2, 1]);
    });
  });

  testWidgets('a list edit reloads the profile quietly while it is on screen (M6)', (tester) async {
    SimklProfileView.resetLastTab();
    SharedPreferences.setMockInitialValues({});
    final bloc = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    addTearDown(bloc.close);
    final cache = ListStatusCache(saveDelay: Duration.zero);
    await tester.runAsync(cache.ensureLoaded); // as at app start
    final loads = <bool>[];
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      home: BlocProvider.value(
        value: bloc,
        child: SimklProfileView(
          statusCache: cache,
          loader: ({bool force = false}) async {
            loads.add(force);
            return _data();
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(loads, [false]);

    cache.put(1, const CachedListStatus(status: 'completed', score: 10, progress: 12),
        tracker: AccountType.simkl);
    await tester.pumpAndSettle();
    expect(loads, [false, false], reason: 'one quiet reload, not forced');
  });

  hiddenTab();
}

void hiddenTab() {
  testWidgets('a hidden profile waits to be shown before reloading (M6)', (tester) async {
    SimklProfileView.resetLastTab();
    SharedPreferences.setMockInitialValues({});
    final bloc = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    addTearDown(bloc.close);
    final cache = ListStatusCache(saveDelay: Duration.zero);
    await tester.runAsync(cache.ensureLoaded);
    final loads = <bool>[];
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      home: BlocProvider.value(
        value: bloc,
        child: ValueListenableBuilder<bool>(
          valueListenable: shown,
          builder: (context, on, child) => TickerMode(enabled: on, child: child!),
          child: SimklProfileView(
            statusCache: cache,
            loader: ({bool force = false}) async {
              loads.add(force);
              return _data();
            },
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    shown.value = false;
    await tester.pump();
    cache.put(2, const CachedListStatus(status: 'dropped'), category: 'tv', tracker: AccountType.simkl);
    await tester.pump();
    expect(loads, [false], reason: 'nothing is asked while the tab is hidden');
    shown.value = true;
    await tester.pumpAndSettle();
    expect(loads, [false, false]);
  });
}
