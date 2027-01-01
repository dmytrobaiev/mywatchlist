import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_stats_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_user.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_user_prof.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_history_section.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_profile_view.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Counts every call the profile makes; nothing reaches Simkl.
class Calls {
  int count = 0;
}

class FakeUser extends SimklUser {
  FakeUser(this.calls, this.account);
  final Calls calls;
  final UserProfSimkl account;

  @override
  Future<UserProfSimkl> getUserInfo() async {
    calls.count++;
    return account;
  }
}

class FakeList extends SimklListService {
  FakeList(this.calls, this.items, SimklKind kind) : super(kind: kind, owner: () => 'me');
  final Calls calls;
  final List<ListEntryView> items;
  final forced = <bool>[];

  @override
  Future<List<ListEntryView>> entries({bool force = false}) async {
    calls.count++;
    forced.add(force);
    return items;
  }
}

class FakeStats extends SimklStatsService {
  FakeStats(this.calls, {this.lists = const []});
  final Calls calls;
  final List<SimklCustomList> lists;
  int itemCalls = 0;

  @override
  Future<Map<SimklKind, SimklWatchStats>> watchStatsByKind(int accountId) async {
    calls.count++;
    return {
      SimklKind.tv: const SimklWatchStats(totalMins: 600),
      SimklKind.anime: const SimklWatchStats(totalMins: 1500, leftEpisodes: 3, leftMins: 70),
    };
  }

  @override
  Future<SimklNowWatching?> nowWatching(int accountId) async {
    calls.count++;
    return const SimklNowWatching(simklId: 9, title: 'Frieren', coverUrl: '');
  }

  @override
  Future<List<SimklCustomList>> customLists(int accountId) async {
    calls.count++;
    return lists;
  }

  @override
  Future<List<SimklMedia>> listItems(int listId) async {
    itemCalls++;
    return const [SimklMedia(simklId: 77, title: 'In my list')];
  }
}

ListEntryView entry(
  int id,
  String category, {
  ListEntryStatus status = ListEntryStatus.completed,
  int score = 0,
  int progress = 0,
  double? mean,
  List<String> genres = const [],
  String? type,
  DateTime? at,
}) =>
    ListEntryView(
      id: id,
      category: category,
      title: 'Title $id',
      status: status,
      score: score,
      progress: progress,
      meanScore: mean,
      genres: genres,
      mediaType: type,
      updatedAt: at,
    );

void main() {
  setUpAll(() async {
    await S.load(const Locale('en'));
    await initializeDateFormatting();
  });

  setUp(() {
    SimklProfileView.resetLastTab();
    SimklCatalogue.instance.reset(SimklKind.anime);
  });

  group('numbers computed from the lists', () {
    test('genres and media types count entries and the mean of the scored ones', () {
      final list = [
        entry(1, 'anime', score: 8, genres: ['Action', 'Drama'], type: 'tv'),
        entry(2, 'anime', score: 6, genres: ['Action'], type: 'tv'),
        entry(3, 'anime', status: ListEntryStatus.planned, genres: ['Drama', 'Drama'], type: 'movie'),
      ];
      final genres = simklBreakdown(list, SimklBreakdown.genre);
      expect([for (final g in genres) (g.name, g.count, g.mean)], [('Drama', 2, 8.0), ('Action', 2, 7.0)], reason: 'same count: best mean first');
      final best = simklBreakdown([...list, entry(5, 'anime', score: 10, genres: ['Comedy'])], SimklBreakdown.genre, byMean: true);
      expect(best.first.name, 'Comedy', reason: 'by mean: the best mean first, whatever the count');
      final planned = simklBreakdown(list, SimklBreakdown.genre, status: ListEntryStatus.planned);
      expect([for (final g in planned) (g.name, g.count, g.mean)], [('Drama', 1, 0.0)]);
      final types = simklBreakdown(list, SimklBreakdown.mediaType);
      expect([for (final t in types) (t.name, t.count)], [('tv', 2), ('movie', 1)]);
    });

    test('above the community keeps the scores higher than Simkl, widest gap first', () {
      final above = simklAboveMean([
        entry(1, 'tv', score: 9, mean: 8.5),
        entry(2, 'tv', score: 10, mean: 7.0),
        entry(3, 'tv', score: 6, mean: 7.0),
        entry(4, 'tv', score: 9),
      ]);
      expect([for (final e in above) e.id], [2, 1]);
    });

    test('history merges every catalogue, latest first; top rated stays per catalogue', () {
      final tv = [entry(1, 'tv', score: 10, at: DateTime.utc(2026, 12, 1))];
      final anime = [entry(2, 'anime', score: 9, at: DateTime.utc(2026, 12, 3)), entry(3, 'anime')];
      final movies = [entry(4, 'movie', score: 7, at: DateTime.utc(2026, 12, 2))];
      final data = SimklProfileData(
        null,
        SimklListStats.from(anime),
        byKind: {
          SimklKind.tv: SimklKindProfile.of(tv, null),
          SimklKind.anime: SimklKindProfile.of(anime, null),
          SimklKind.movie: SimklKindProfile.of(movies, null),
        },
      );
      expect(data.kinds, [SimklKind.tv, SimklKind.anime, SimklKind.movie]);
      expect([for (final e in data.history) e.id], [2, 4, 1]);
      expect(data.topRatedByKind.keys, [SimklKind.tv, SimklKind.anime]);
    });

    test('history days read Today, Yesterday, then the date', () {
      final now = DateTime(2026, 12, 31, 12);
      expect(simklHistoryDay(DateTime(2026, 12, 31, 8), now: now), 'Today');
      expect(simklHistoryDay(DateTime(2026, 12, 30, 23), now: now), 'Yesterday');
      expect(simklHistoryDay(DateTime(2026, 12, 20, 9), now: now), isNot(anyOf('Today', 'Yesterday')));
    });

    test('the loader computes each catalogue from its own list and asks the extras once', () async {
      final calls = Calls();
      final lists = {
        SimklKind.tv: FakeList(calls, [entry(1, 'tv', progress: 10, score: 8)], SimklKind.tv),
        SimklKind.anime: FakeList(
            calls,
            [entry(2, 'anime', progress: 12, score: 10), entry(3, 'anime', status: ListEntryStatus.current, progress: 4)],
            SimklKind.anime),
        SimklKind.movie: FakeList(calls, [entry(4, 'movie', progress: 1)], SimklKind.movie),
      };
      final data = await loadSimklProfile(
        user: FakeUser(calls, UserProfSimkl(name: 'Hailey', accountId: 5, accountType: 'free')),
        listsOf: (k) => lists[k]!,
        extras: FakeStats(calls),
      );
      expect(data.of(SimklKind.anime).stats.entries, 2);
      expect(data.of(SimklKind.anime).stats.episodesWatched, 16);
      expect(data.of(SimklKind.anime).stats.byStatus[ListEntryStatus.current], 1);
      expect(data.of(SimklKind.tv).stats.meanScore, 8);
      expect(data.of(SimklKind.movie).stats.byStatus[ListEntryStatus.completed], 1);
      expect(data.of(SimklKind.anime).watch?.totalMins, 1500);
      expect(data.of(SimklKind.anime).topRated.map((e) => e.id), [2]);
      expect(data.nowWatching?.title, 'Frieren');
      expect(data.lists, isEmpty, reason: 'a free account has no custom lists to ask');
      // 1 settings + 3 lists + stats + now watching.
      expect(calls.count, 6);
    });
  });

  group('the profile page', () {
    late PreferencesBloc bloc;

    Future<void> pump(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.delegate.supportedLocales,
        home: BlocProvider.value(value: bloc, child: child),
      ));
      await tester.pumpAndSettle();
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      bloc = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    });
    tearDown(() => bloc.close());

    ({Calls calls, Future<SimklProfileData> Function({bool force}) loader, List<FakeList> lists, FakeStats stats})
        fakes({String plan = 'vip', List<SimklCustomList> custom = const []}) {
      final calls = Calls();
      final lists = [
        FakeList(calls, [entry(1, 'tv', score: 9, genres: ['Drama'], at: DateTime.utc(2026, 12, 30))], SimklKind.tv),
        FakeList(
            calls,
            [
              entry(2, 'anime', score: 10, progress: 12, genres: ['Action'], at: DateTime.utc(2026, 12, 29)),
              entry(3, 'anime', status: ListEntryStatus.current, progress: 3),
            ],
            SimklKind.anime),
        FakeList(calls, [entry(4, 'movie', progress: 1)], SimklKind.movie),
      ];
      final stats = FakeStats(calls, lists: custom);
      return (
        calls: calls,
        lists: lists,
        stats: stats,
        loader: ({bool force = false}) => loadSimklProfile(
              force: force,
              user: FakeUser(calls, UserProfSimkl(name: 'Hailey', accountId: 5, accountType: plan)),
              listsOf: (k) => lists[k.index],
              extras: stats,
            ),
      );
    }

    testWidgets("the menu has no banner options: the banner is Simkl's, MAL's stays on MAL", (tester) async {
      final f = fakes();
      await pump(tester, SimklProfileView(loader: f.loader));
      await tester.tap(find.byType(AppBarMenu));
      await tester.pumpAndSettle();
      expect(find.text(S.current.Prof_Edit_Profile), findsOneWidget);
      expect(find.text(S.current.Prof_Banner_Change), findsNothing);
      expect(find.text(S.current.Prof_Banner_Remove), findsNothing);
    });

    testWidgets('has MAL\'s four tabs: Stats, Lists, Top rated, History', (tester) async {
      final f = fakes();
      await pump(tester, SimklProfileView(loader: f.loader));
      expect(find.text('Stats'), findsOneWidget, reason: 'the selected tab shows its label');
      for (final icon in [
        Icons.stacked_bar_chart_rounded,
        Icons.collections_bookmark_rounded,
        Icons.favorite_rounded,
        Icons.history_rounded,
      ]) {
        expect(find.byIcon(icon), findsOneWidget);
      }
      // Stats: the anime catalogue (picked on the home), watch time, the genre breakdown.
      expect(find.text('Watch time'), findsOneWidget);
      expect(find.text('1d 1h'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Genres'),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const PageStorageKey<String>('simkl_profile_overview')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Genres'), findsOneWidget);
      expect(find.text('Action'), findsOneWidget);
      expect(find.text('VIP'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.favorite_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Title 1'), findsOneWidget);
      expect(find.text('Title 2'), findsOneWidget);
      expect(find.text('★ 10'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.history_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Title 1'), findsOneWidget);
      expect(find.text('Title 3'), findsNothing, reason: 'no date of activity');
    });

    testWidgets('a free account is told custom lists come with PRO and VIP', (tester) async {
      final f = fakes(plan: 'free');
      await pump(tester, SimklProfileView(loader: f.loader));
      await tester.tap(find.byIcon(Icons.collections_bookmark_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Custom lists come with Simkl PRO and VIP.'), findsOneWidget);
    });

    testWidgets('a custom list opens its titles, kept for the session', (tester) async {
      final f = fakes(custom: const [SimklCustomList(id: 31, name: 'Cozy', count: 1)]);
      final memo = SimklProfileMemo();
      await pump(tester, SimklProfileView(loader: f.loader, memo: memo, listService: f.stats));
      await tester.tap(find.byIcon(Icons.collections_bookmark_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cozy'));
      await tester.pumpAndSettle();
      expect(find.text('In my list'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cozy'));
      await tester.pumpAndSettle();
      expect(find.text('In my list'), findsOneWidget);
      expect(f.stats.itemCalls, 1);
    });

    testWidgets('coming back within 30 minutes asks nothing and opens the tab left last', (tester) async {
      final f = fakes();
      final memo = SimklProfileMemo();
      await pump(tester, SimklProfileView(loader: f.loader, memo: memo));
      final first = f.calls.count;
      expect(first, greaterThan(0));
      await tester.tap(find.byIcon(Icons.history_rounded));
      await tester.pumpAndSettle();

      await pump(tester, const SizedBox());
      await pump(tester, SimklProfileView(loader: f.loader, memo: memo));
      expect(f.calls.count, first, reason: 'the memo answers, no request');
      expect(find.text('History'), findsOneWidget, reason: 'the tab left last is open');
      expect(find.text('Title 1'), findsOneWidget);
    });

    testWidgets('pull to refresh asks Simkl again, forcing the lists', (tester) async {
      final f = fakes();
      final memo = SimklProfileMemo();
      await pump(tester, SimklProfileView(loader: f.loader, memo: memo));
      final first = f.calls.count;
      await tester.fling(find.text('Watch time'), const Offset(0, 600), 1500);
      await tester.pumpAndSettle();
      expect(f.calls.count, greaterThan(first));
      expect(f.lists[SimklKind.anime.index].forced.last, isTrue);
    });

    test('the memo forgets a profile after 30 minutes', () {
      var now = DateTime(2026, 12, 31, 10);
      final memo = SimklProfileMemo(clock: () => now);
      memo.putProfile('me', SimklProfileData(null, SimklListStats.from(const [])));
      now = now.add(const Duration(minutes: 29));
      expect(memo.profile('me'), isNotNull);
      now = now.add(const Duration(minutes: 2));
      expect(memo.profile('me'), isNull);
    });
  });

  test('the Simkl profile imports no MAL, Jikan, Tenrai or AniList code', () {
    final files = [
      File('lib/widgets/Simkl/simkl_profile_view.dart'),
      File('lib/pages/Simkl/simkl_user_profile_page.dart'),
      ...Directory('lib/widgets/Simkl/profile').listSync().whereType<File>(),
    ];
    final banned = RegExp(
      r"""import\s+'package:mywatchlist/(services/api/(MAL|Jikan|Anilist|Kitsu)|widgets/MAL|pages/MAL|screens/MAL|screens/user_profile|widgets/user/profile|user/user_mal|user/MAL|.*tenrai)""",
      caseSensitive: false,
    );
    for (final f in files) {
      final hits = banned.allMatches(f.readAsStringSync()).map((m) => m.group(0)).toList();
      expect(hits, isEmpty, reason: f.path);
    }
  });
}
