import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/draft_repository.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/data/services/connectivity_monitor.dart';
import 'package:mywatchlist/data/services/rate_limit_registry.dart';
import 'package:mywatchlist/domain/capabilities/entry_patch.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/use_cases/list_mutation_bridge.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/settings/views/diagnostics_screen.dart';
import 'package:mywatchlist/ui/core/shell/offline_bar.dart';
import 'package:mywatchlist/ui/core/shell/sync_toast.dart';
import 'package:mywatchlist/ui/core/shell/unified_app_shell.dart';
import 'package:mywatchlist/ui/features/social/widgets/anilist/social/anilist_composer.dart';
import 'package:mywatchlist/ui/features/profile/widgets/profile_comments.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeWriteExecutor implements EntryWriteExecutor {
  final List<(AccountType, String, EntryPatch)> writes = <(AccountType, String, EntryPatch)>[];

  @override
  Future<void> write({
    required AccountType provider,
    required String externalId,
    required MediaKind kind,
    required EntryPatch patch,
    int? malId,
  }) async {
    writes.add((provider, externalId, patch));
  }

  @override
  Future<void> delete({
    required AccountType provider,
    required String externalId,
    required MediaKind kind,
    int? malId,
  }) async {}

  @override
  Future<String?> resolveExternalId({
    required AccountType target,
    required MediaKind kind,
    required WorkRecord work,
  }) async =>
      null;
}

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    await S.load(const Locale('en'));
  });

  group('UnifiedAppShell & Global Overlays', () {
    testWidgets('OfflineBar shows banner only when ConnectivityMonitor is offline', (tester) async {
      final monitor = ConnectivityMonitor();
      addTearDown(monitor.dispose);

      await tester.pumpWidget(_wrap(Scaffold(body: OfflineBar(monitor: monitor))));
      expect(find.text(S.current.Ash_Offline_Banner), findsNothing);

      monitor.setOfflineForTest(true);
      await tester.pumpAndSettle();
      expect(find.text(S.current.Ash_Offline_Banner), findsOneWidget);

      monitor.setOfflineForTest(false);
      await tester.pumpAndSettle();
      expect(find.text(S.current.Ash_Offline_Banner), findsNothing);
    });

    testWidgets('SyncToastOverlay announces completed drain events', (tester) async {
      late AppDatabase db;
      late WorkIdentityRepository identity;
      late EntryWriteQueueRepository queue;

      await tester.runAsync(() async {
        db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
        identity = WorkIdentityRepository(database: db);
        queue = EntryWriteQueueRepository(
          database: db,
          identity: identity,
          executor: _FakeWriteExecutor(),
        );
      });

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: SyncToastOverlay(
              queue: queue,
              displayDuration: const Duration(seconds: 5),
            ),
          ),
        ),
      );

      await tester.runAsync(() async {
        final workId = await identity.ensureWork(
          AccountType.myanimelist,
          MediaKind.anime,
          '5114',
        );
        await queue.enqueue(
          provider: AccountType.myanimelist,
          workId: workId,
          externalId: '5114',
          kind: MediaKind.anime,
          patch: const EntryPatch(progress: 3),
        );
        await queue.drainProvider(AccountType.myanimelist);
      });
      await tester.pump();

      expect(find.text(S.current.Ash_Sync_Saved(1)), findsOneWidget);

      await tester.pump(const Duration(seconds: 6));
      expect(find.text(S.current.Ash_Sync_Saved(1)), findsNothing);

      await tester.runAsync(() async {
        await queue.dispose();
        await db.close();
      });
    });

    testWidgets('UnifiedAppShell hosts all 4 trackers inside one unified 5-tab shell',
        (tester) async {
      final monitor = ConnectivityMonitor();
      final navVisible = ValueNotifier<bool>(true);
      final sidebarOpen = ValueNotifier<bool>(false);
      addTearDown(monitor.dispose);
      addTearDown(navVisible.dispose);
      addTearDown(sidebarOpen.dispose);

      var selectedTab = 0;
      for (final tracker in const [
        AccountType.myanimelist,
        AccountType.anilist,
        AccountType.kitsu,
        AccountType.simkl,
      ]) {
        await tester.pumpWidget(
          _wrap(
            UnifiedAppShell(
              tracker: tracker,
              pageIndex: selectedTab,
              onTabSelected: (i) => selectedTab = i,
              onGoHome: () => selectedTab = 0,
              navVisible: navVisible,
              sidebarOpen: sidebarOpen,
              connectivityMonitor: monitor,
              tabBuilder: (t, idx) => Center(child: Text('${t.name}:$idx')),
            ),
          ),
        );
        expect(find.text('${tracker.name}:$selectedTab'), findsOneWidget);
        expect(find.byType(OfflineBar), findsOneWidget);
        expect(find.byType(SyncToastOverlay), findsOneWidget);
      }
    });

    testWidgets('UnifiedAppShell strips duplicate top MediaQuery padding while OfflineBar is visible',
        (tester) async {
      final monitor = ConnectivityMonitor();
      final navVisible = ValueNotifier<bool>(true);
      final sidebarOpen = ValueNotifier<bool>(false);
      addTearDown(monitor.dispose);
      addTearDown(navVisible.dispose);
      addTearDown(sidebarOpen.dispose);

      double? childTopPadding;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: const EdgeInsets.only(top: 44),
              viewPadding: const EdgeInsets.only(top: 44),
            ),
            child: child!,
          ),
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: UnifiedAppShell(
            tracker: AccountType.myanimelist,
            pageIndex: 0,
            onTabSelected: (_) {},
            onGoHome: () {},
            navVisible: navVisible,
            sidebarOpen: sidebarOpen,
            connectivityMonitor: monitor,
            tabBuilder: (_, __) => Builder(
              builder: (ctx) {
                childTopPadding = MediaQuery.paddingOf(ctx).top;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );

      expect(childTopPadding, 44.0, reason: 'online tab keeps normal status-bar inset');

      monitor.setOfflineForTest(true);
      await tester.pumpAndSettle();
      expect(find.text(S.current.Ash_Offline_Banner), findsOneWidget);
      expect(
        childTopPadding,
        0.0,
        reason: 'OfflineBar already consumes top safe area; tab body avoids double margin',
      );

      monitor.setOfflineForTest(false);
      await tester.pumpAndSettle();
      expect(childTopPadding, 44.0);
    });
  });

  group('ListMutationBridge secondary mirror fan-out', () {
    test('mirrors primary edit to enabled secondary tracker with capability adaptation', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final identity = WorkIdentityRepository(database: db);
      final exec = _FakeWriteExecutor();
      final queue = EntryWriteQueueRepository(
        database: db,
        identity: identity,
        executor: exec,
      );
      addTearDown(queue.dispose);

      final workId = await identity.ensureWork(
        AccountType.myanimelist,
        MediaKind.anime,
        '5114',
      );
      await identity.link(
        workId: workId,
        site: AccountType.anilist,
        kind: MediaKind.anime,
        siteId: '5114',
        origin: LinkOrigin.manual,
      );
      await queue.setMirrorEnabled(
        AccountType.myanimelist,
        AccountType.anilist,
        true,
      );

      final mirrored = await ListMutationBridge.mirrorAfterPrimaryWrite(
        activeTracker: AccountType.myanimelist,
        kind: MediaKind.anime,
        siteId: '5114',
        patch: const EntryPatch(
          progress: 12,
          score: 9,
          priority: 2,
          rewatchValue: 5,
        ),
        queue: queue,
        identity: identity,
        isConnected: (t) => t == AccountType.anilist,
      );

      expect(mirrored, <AccountType>[AccountType.anilist]);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(exec.writes, hasLength(1));
      expect(exec.writes.single.$1, AccountType.anilist);
      expect(exec.writes.single.$3.progress, 12);
      expect(exec.writes.single.$3.priority, isNull);
      expect(exec.writes.single.$3.rewatchValue, isNull);
    });
  });

  group('DraftRepository composer wiring', () {
    testWidgets('AnilistComposer restores saved draft and clears it on send', (tester) async {
      late AppDatabase db;
      late DraftRepository drafts;

      await tester.runAsync(() async {
        db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
        drafts = DraftRepository(database: db);
        await drafts.saveDraft(
          DraftScope.forumReply,
          'test-reply',
          <String, Object?>{'text': 'Saved draft markdown'},
        );
      });

      String? submitted;
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: AnilistComposer(
              title: 'Reply',
              draftKey: 'test-reply',
              drafts: drafts,
              submit: (md) async {
                submitted = md;
                return true;
              },
            ),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(find.text('Saved draft markdown'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(submitted, 'Saved draft markdown');
      final remaining = await tester.runAsync(
        () => drafts.readDraft(DraftScope.forumReply, 'test-reply'),
      );
      expect(remaining, isNull);

      await tester.runAsync(() async {
        drafts.dispose();
        await db.close();
      });
    });

    testWidgets('ProfileCommentComposer restores saved draft and clears on send', (tester) async {
      late AppDatabase db;
      late DraftRepository drafts;

      await tester.runAsync(() async {
        db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
        drafts = DraftRepository(database: db);
        await drafts.saveDraft(
          DraftScope.forumReply,
          'profile:alice',
          <String, Object?>{'text': 'Nice profile!'},
        );
      });

      String? sent;
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: ProfileCommentComposer(
              draftKey: 'profile:alice',
              drafts: drafts,
              onSend: (text) async {
                sent = text;
                return true;
              },
            ),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(find.text('Nice profile!'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(sent, 'Nice profile!');
      final remaining = await tester.runAsync(
        () => drafts.readDraft(DraftScope.forumReply, 'profile:alice'),
      );
      expect(remaining, isNull);

      await tester.runAsync(() async {
        drafts.dispose();
        await db.close();
      });
    });
  });

  group('DiagnosticsScreen RateLimitRegistry telemetry', () {
    testWidgets('displays recorded per-source rate-limit budgets and 429 counts', (tester) async {
      late AppDatabase db;
      late QueryCache cache;
      final registry = RateLimitRegistry();
      addTearDown(registry.dispose);

      await tester.runAsync(() async {
        db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
        cache = QueryCache(database: db);
      });
      registry.record(source: 'anilist', limit: 30, remaining: 18, hit429: true);

      await tester.pumpWidget(
        _wrap(
          DiagnosticsScreen(
            database: db,
            queryCache: cache,
            rateLimits: registry,
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text(S.current.Ash_Diag_Rate_Limits),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text(S.current.Ash_Diag_Rate_Limits), findsOneWidget);
      expect(find.text('anilist'), findsOneWidget);
      expect(find.text('18 / 30'), findsOneWidget);
      expect(find.text('429s: 1'), findsOneWidget);

      await tester.runAsync(() async {
        await db.close();
      });
    });
  });
}
