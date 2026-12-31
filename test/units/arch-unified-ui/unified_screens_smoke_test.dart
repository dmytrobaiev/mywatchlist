import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/media_detail_repository.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/data/services/connectivity_monitor.dart';
import 'package:mywatchlist/data/services/tracker_sync_service.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/models/media_detail_snapshot.dart';
import 'package:mywatchlist/domain/models/unified_profile_model.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/shell/home_screen.dart' show HomeTab;
import 'package:mywatchlist/ui/core/shell/unified_app_shell.dart';
import 'package:mywatchlist/ui/features/detail/view_models/media_detail_view_model.dart';
import 'package:mywatchlist/ui/features/detail/views/unified_media_detail_screen.dart';
import 'package:mywatchlist/ui/features/detail/widgets/cross_tracker_scores_bar.dart';
import 'package:mywatchlist/ui/features/explore/views/unified_explore_screen.dart';
import 'package:mywatchlist/ui/features/home/views/unified_home_screen.dart';
import 'package:mywatchlist/ui/features/library/views/unified_library_screen.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_rules.dart' as edit_rules;
import 'package:mywatchlist/ui/features/library/widgets/edit/unified_list_entry_service.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_entry.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/tracker_clients.dart';
import 'package:mywatchlist/ui/features/profile/views/unified_profile_screen.dart';
import 'package:mywatchlist/ui/features/search/views/unified_search_screen.dart';
import 'package:mywatchlist/ui/features/settings/views/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Widget _wrap(Widget child) => MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: child,
    );

class _FakeTrackerClient implements TrackerEntryClient {
  _FakeTrackerClient(this.tracker);

  @override
  final AccountType tracker;

  SyncEntry? stored;
  bool deleted = false;

  @override
  bool supports({required bool isAnime}) =>
      tracker != AccountType.simkl || isAnime;

  @override
  Future<String?> findByMalId(int malId, {required bool isAnime}) async =>
      'mapped-$malId';

  @override
  Future<SyncEntry?> read(String mediaId, {required bool isAnime, int? malId}) async =>
      stored;

  @override
  Future<SyncEntry> write(String mediaId, SyncEntry entry,
      {required bool isAnime, int? malId}) async {
    stored = entry;
    return entry;
  }

  @override
  Future<void> delete(String mediaId, {required bool isAnime, int? malId}) async {
    deleted = true;
    stored = null;
  }
}

class _StatefulTabProbe extends StatefulWidget {
  const _StatefulTabProbe({required this.tracker});
  final AccountType tracker;

  @override
  State<_StatefulTabProbe> createState() => _StatefulTabProbeState();
}

class _StatefulTabProbeState extends State<_StatefulTabProbe> {
  static int initCount = 0;

  @override
  void initState() {
    super.initState();
    initCount++;
  }

  @override
  Widget build(BuildContext context) => Center(child: Text('probe:${widget.tracker.name}'));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    await S.load(const Locale('en'));
  });

  group('True Catalogue.moe single-app unification', () {
    test('UnifiedAppShell maps every tracker to the exact same 5 canonical screen types', () {
      for (var tab = 0; tab < HomeTab.count; tab++) {
        final malType = UnifiedAppShell.buildTab(AccountType.myanimelist, tab).runtimeType;
        for (final other in const [
          AccountType.anilist,
          AccountType.kitsu,
          AccountType.simkl,
        ]) {
          expect(
            UnifiedAppShell.buildTab(other, tab).runtimeType,
            malType,
            reason: 'tab $tab must never fork into a separate app for ${other.name}',
          );
        }
      }
    });

    testWidgets('switching Main List keeps mounted tab state alive (no app-swap teardown)',
        (tester) async {
      _StatefulTabProbeState.initCount = 0;
      final monitor = ConnectivityMonitor();
      final navVisible = ValueNotifier<bool>(true);
      final sidebarOpen = ValueNotifier<bool>(false);
      addTearDown(monitor.dispose);
      addTearDown(navVisible.dispose);
      addTearDown(sidebarOpen.dispose);

      Widget buildShell(AccountType tracker) => _wrap(
            UnifiedAppShell(
              tracker: tracker,
              pageIndex: HomeTab.home,
              onTabSelected: (_) {},
              onGoHome: () {},
              navVisible: navVisible,
              sidebarOpen: sidebarOpen,
              connectivityMonitor: monitor,
              tabBuilder: (t, _) => _StatefulTabProbe(tracker: t),
            ),
          );

      await tester.pumpWidget(buildShell(AccountType.myanimelist));
      expect(find.text('probe:myanimelist'), findsOneWidget);
      expect(_StatefulTabProbeState.initCount, 1);

      await tester.pumpWidget(buildShell(AccountType.anilist));
      expect(find.text('probe:anilist'), findsOneWidget);
      expect(
        _StatefulTabProbeState.initCount,
        1,
        reason: 'switching Main List must update in-place without unmounting Home',
      );
    });

    testWidgets('UnifiedHomeScreen renders the same chrome for every Main List', (tester) async {
      for (final tracker in const [
        AccountType.myanimelist,
        AccountType.anilist,
        AccountType.kitsu,
        AccountType.simkl,
      ]) {
        await tester.pumpWidget(
          _wrap(
            UnifiedHomeScreen(
              tracker: tracker,
              bodyOverride: (_, t) => Center(child: Text('home:${t.name}')),
            ),
          ),
        );
        expect(find.text('home:${tracker.name}'), findsOneWidget);
      }
    });

    testWidgets('UnifiedExploreScreen provides Discover/Community switch with source chips',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          UnifiedExploreScreen(
            tracker: AccountType.anilist,
            connectedSourcesOverride: const [
              AccountType.myanimelist,
              AccountType.anilist,
              AccountType.kitsu,
            ],
            bodyOverride: (_, tab, source) => Center(child: Text('$tab:${source.name}')),
          ),
        ),
      );
      expect(find.text('discover:anilist'), findsOneWidget);
      await tester.tap(find.text(S.current.Hw_Tab_Forum));
      await tester.pump();
      expect(find.text('community:anilist'), findsOneWidget);
    });

    testWidgets('UnifiedSearchScreen and UnifiedLibraryScreen include Simkl TV/Movies only when connected',
        (tester) async {
      expect(
        UnifiedLibraryScreen.categoriesFor(
          mainTracker: AccountType.myanimelist,
          simklConnected: false,
        ),
        const ['anime', 'manga'],
      );
      expect(
        UnifiedLibraryScreen.categoriesFor(
          mainTracker: AccountType.myanimelist,
          simklConnected: true,
        ),
        const ['anime', 'manga', 'tv', 'movie'],
      );
      expect(
        UnifiedLibraryScreen.categoriesFor(
          mainTracker: AccountType.simkl,
          simklConnected: true,
        ),
        const ['tv', 'anime', 'movie'],
      );

      await tester.pumpWidget(
        _wrap(
          UnifiedSearchScreen(
            tracker: AccountType.anilist,
            simklConnectedOverride: false,
            bodyOverride: (_, t, scope) => Center(child: Text('${t.name}:$scope')),
          ),
        ),
      );
      expect(find.text('anilist:catalog'), findsOneWidget);
      expect(find.text('${S.current.Skm_Shows} & ${S.current.Skm_Movies}'), findsNothing);

      await tester.pumpWidget(
        _wrap(
          UnifiedSearchScreen(
            tracker: AccountType.anilist,
            simklConnectedOverride: true,
            bodyOverride: (_, t, scope) => Center(child: Text('${t.name}:$scope')),
          ),
        ),
      );
      expect(find.text('${S.current.Skm_Shows} & ${S.current.Skm_Movies}'), findsOneWidget);
      await tester.tap(find.text('${S.current.Skm_Shows} & ${S.current.Skm_Movies}'));
      await tester.pump();
      expect(find.text('anilist:tv_movies'), findsOneWidget);
    });

    testWidgets('UnifiedProfileScreen renders identical Stats/Favorites/Activity/About UI across trackers',
        (tester) async {
      for (final tracker in const [
        AccountType.myanimelist,
        AccountType.anilist,
        AccountType.kitsu,
        AccountType.simkl,
      ]) {
        await tester.pumpWidget(
          _wrap(
            UnifiedProfileScreen(
              tracker: tracker,
              connectedSourcesOverride: [tracker],
              snapshotOverride: UnifiedProfileSnapshot(
                source: tracker,
                username: 'user_${tracker.name}',
                statBuckets: const [
                  UnifiedMediaStatBucket(
                    key: 'anime',
                    label: 'Anime',
                    totalEntries: 42,
                    current: 5,
                    completed: 30,
                    onHold: 2,
                    dropped: 1,
                    planned: 4,
                    unitsConsumed: 612,
                    days: 10.5,
                    meanScore: 8.2,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('user_${tracker.name}'), findsWidgets);
        expect(find.text('Anime'), findsOneWidget);
        expect(find.text('42'), findsOneWidget);
      }
    });

    testWidgets('Unified SettingsPage renders identical hub with live Main List summary',
        (tester) async {
      await tester.pumpWidget(_wrap(const SettingsPage(trackerOverride: AccountType.anilist)));
      expect(find.textContaining('Main list: AniList'), findsOneWidget);

      await tester.pumpWidget(_wrap(const SettingsPage(trackerOverride: AccountType.kitsu)));
      expect(find.textContaining('Main list: Kitsu'), findsOneWidget);

      await tester.pumpWidget(_wrap(const SettingsPage(trackerOverride: AccountType.simkl)));
      expect(find.textContaining('Main list: Simkl'), findsOneWidget);
    });
  });

  group('UnifiedListEntryService (tracker-agnostic Detail & Quick Edit writes)', () {
    test('loads, saves, and deletes entries on AniList Main List via canonical MAL id', () async {
      SharedPreferences.setMockInitialValues({});
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final identity = WorkIdentityRepository(database: db);
      final fakeClient = _FakeTrackerClient(AccountType.anilist)
        ..stored = const SyncEntry(status: 'watching', progress: 4, score: 8);
      final sync = TrackerSyncService(
        clients: {AccountType.anilist: fakeClient},
        identity: identity,
      );
      final cache = ListStatusCache.instance..resetForTest();
      final service = UnifiedListEntryService(
        activeTrackerOverride: AccountType.anilist,
        syncService: sync,
        cache: cache,
        isAuthenticated: (t) => t == AccountType.anilist,
      );

      expect(service.canEdit, isTrue);

      final loaded = await service.load(52991, isAnime: true);
      expect(loaded.entry?.status, 'watching');
      expect(loaded.entry?.progress, 4);
      expect(loaded.entry?.score, 8);

      final updated = await service.update(
        52991,
        isAnime: true,
        patch: const edit_rules.EntryPatch(status: 'watching', progress: 5, score: 9),
        previous: loaded.entry,
      );
      expect(updated.entry.progress, 5);
      expect(updated.entry.score, 9);
      expect(fakeClient.stored?.progress, 5);
      expect(cache.statusOf(52991, category: 'anime'), 'watching');

      await service.delete(52991, isAnime: true);
      expect(fakeClient.deleted, isTrue);
      expect(cache.statusOf(52991, category: 'anime'), isNull);
    });
  });

  group('UnifiedMediaDetailScreen & multi-source enrichment', () {
    testWidgets('renders primary snapshot enriched with secondary cross-tracker scores',
        (tester) async {
      late AppDatabase db;
      late QueryCache cache;
      late WorkIdentityRepository identity;
      late MediaDetailRepository repo;
      late MediaDetailViewModel vm;

      await tester.runAsync(() async {
        db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
        cache = QueryCache(database: db);
        identity = WorkIdentityRepository(database: db);
        final workId = await identity.ensureWork(
          AccountType.myanimelist,
          MediaKind.anime,
          '52991',
        );
        await identity.link(
          workId: workId,
          site: AccountType.anilist,
          kind: MediaKind.anime,
          siteId: '154587',
          origin: LinkOrigin.manual,
        );
        repo = MediaDetailRepository(cache: cache, identity: identity);
        vm = MediaDetailViewModel(
          repository: repo,
          primaryTracker: AccountType.myanimelist,
          kind: MediaKind.anime,
          primarySiteId: '52991',
          primaryFetcher: () async => const MediaDetailSnapshot(
            source: AccountType.myanimelist,
            kind: MediaKind.anime,
            siteId: '52991',
            title: 'Sousou no Frieren',
            englishTitle: "Frieren: Beyond Journey's End",
            synopsis: 'After the party of heroes defeated the Demon King...',
            meanScore: 9.31,
            rank: 1,
            totalUnits: 28,
            genres: ['Adventure', 'Drama', 'Fantasy'],
          ),
          secondaryFetchers: {
            AccountType.anilist: (_) async => const MediaDetailSnapshot(
                  source: AccountType.anilist,
                  kind: MediaKind.anime,
                  siteId: '154587',
                  title: 'Sousou no Frieren',
                  meanScore: 9.10,
                  tags: ['Elves', 'Magic'],
                ),
          },
        );
        vm.load();
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (vm.detail == null && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });

      await tester.pumpWidget(_wrap(UnifiedMediaDetailScreen(viewModel: vm)));
      await tester.pump();

      expect(find.text('Sousou no Frieren'), findsOneWidget);
      expect(find.byType(CrossTrackerScoresBar), findsOneWidget);
      expect(find.text('MAL'), findsOneWidget);
      expect(find.text('AniList'), findsOneWidget);
      expect(find.text('9.31'), findsWidgets);
      expect(find.text('9.10'), findsOneWidget);
      expect(find.text('Adventure'), findsOneWidget);
      expect(find.text('Elves'), findsOneWidget);

      vm.dispose();
      await tester.runAsync(() => db.close());
    });
  });
}
