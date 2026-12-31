import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/domain/capabilities/entry_patch.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/use_cases/record_list_edit.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/user/sync/sync_errors.dart';
import 'package:mywatchlist/widgets/user/sync/sync_queue_cubit.dart';
import 'package:mywatchlist/widgets/user/sync/sync_queue_drawer.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/pump_app.dart';

class _RecordedCall {
  final AccountType provider;
  final String externalId;
  final MediaKind kind;
  final EntryPatch? patch;
  final bool isDelete;

  const _RecordedCall({
    required this.provider,
    required this.externalId,
    required this.kind,
    this.patch,
    this.isDelete = false,
  });
}

class _FakeExecutor implements EntryWriteExecutor {
  final List<_RecordedCall> calls = <_RecordedCall>[];
  final Map<AccountType, Object?> errors = <AccountType, Object?>{};
  final Map<AccountType, String?> resolvedIds = <AccountType, String?>{};
  Future<void> Function(AccountType provider)? onWriteStart;
  int lookupCount = 0;

  @override
  Future<void> write({
    required AccountType provider,
    required String externalId,
    required MediaKind kind,
    required EntryPatch patch,
    int? malId,
  }) async {
    if (onWriteStart != null) await onWriteStart!(provider);
    final err = errors[provider];
    if (err != null) throw err;
    calls.add(_RecordedCall(
      provider: provider,
      externalId: externalId,
      kind: kind,
      patch: patch,
    ));
  }

  @override
  Future<void> delete({
    required AccountType provider,
    required String externalId,
    required MediaKind kind,
    int? malId,
  }) async {
    final err = errors[provider];
    if (err != null) throw err;
    calls.add(_RecordedCall(
      provider: provider,
      externalId: externalId,
      kind: kind,
      isDelete: true,
    ));
  }

  @override
  Future<String?> resolveExternalId({
    required AccountType target,
    required MediaKind kind,
    required WorkRecord work,
  }) async {
    lookupCount++;
    return resolvedIds[target];
  }

  /// The tracker's own last change of an entry (another device, the website).
  final Map<AccountType, DateTime?> remoteChanges = <AccountType, DateTime?>{};
  int remoteChecks = 0;

  @override
  Future<DateTime?> remoteUpdatedAt({
    required AccountType provider,
    required String externalId,
    required MediaKind kind,
  }) async {
    remoteChecks++;
    return remoteChanges[provider];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    await S.load(const Locale('en'));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('EntryWriteQueueRepository', () {
    test('an edit that waited is held back when the tracker changed since, and Retry sends it',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      var now = DateTime(2026, 12, 31, 12);
      final identity = WorkIdentityRepository(database: db, clock: () => now);
      final exec = _FakeExecutor();
      final queue = EntryWriteQueueRepository(
        database: db,
        identity: identity,
        executor: exec,
        clock: () => now,
      );
      addTearDown(queue.dispose);
      final work = await identity.ensureWork(AccountType.myanimelist, MediaKind.anime, '5114');
      await queue.enqueue(
        provider: AccountType.myanimelist,
        workId: work,
        externalId: '5114',
        kind: MediaKind.anime,
        patch: const EntryPatch(progress: 3),
      );

      // Sent at once: no check.
      // (Drained two minutes later instead, after an edit on the website.)
      exec.remoteChanges[AccountType.myanimelist] = now.add(const Duration(minutes: 1));
      now = now.add(const Duration(minutes: 2));
      final held = await queue.drainProvider(AccountType.myanimelist);
      expect(held.failed, 1);
      expect(exec.calls, isEmpty);
      final item = (await queue.listAll()).single;
      expect(item.state, PendingWriteState.failed);
      expect(item.lastError, EntryWriteQueueRepository.conflictError);

      await queue.retryOne(AccountType.myanimelist, work);
      final sent = await queue.drainProvider(AccountType.myanimelist);
      expect(sent.succeeded, 1);
      expect(exec.calls.single.patch?.progress, 3);
    });

    test('an edit sent right away is not checked against the tracker', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final now = DateTime(2026, 12, 31, 12);
      final identity = WorkIdentityRepository(database: db, clock: () => now);
      final exec = _FakeExecutor()..remoteChanges[AccountType.myanimelist] = now.add(const Duration(hours: 1));
      final queue = EntryWriteQueueRepository(database: db, identity: identity, executor: exec, clock: () => now);
      addTearDown(queue.dispose);
      final work = await identity.ensureWork(AccountType.myanimelist, MediaKind.anime, '1');
      await queue.enqueue(
        provider: AccountType.myanimelist,
        workId: work,
        externalId: '1',
        kind: MediaKind.anime,
        patch: const EntryPatch(score: 8),
      );
      final summary = await queue.drainProvider(AccountType.myanimelist);
      expect(summary.succeeded, 1);
      expect(exec.remoteChecks, 0);
    });

    test('coalesces rapid edits into one write and cancels offline add+delete', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final identity = WorkIdentityRepository(database: db);
      final exec = _FakeExecutor();
      final queue = EntryWriteQueueRepository(
        database: db,
        identity: identity,
        executor: exec,
      );
      addTearDown(queue.dispose);

      final w1 = await identity.ensureWork(AccountType.myanimelist, MediaKind.anime, '5114');
      await queue.enqueue(
        provider: AccountType.myanimelist,
        workId: w1,
        externalId: '5114',
        kind: MediaKind.anime,
        patch: const EntryPatch(progress: 1, status: 'watching'),
        isAdd: true,
      );
      await queue.enqueue(
        provider: AccountType.myanimelist,
        workId: w1,
        externalId: '5114',
        kind: MediaKind.anime,
        patch: const EntryPatch(progress: 2, score: 9.0),
      );

      final items = await queue.listAll();
      expect(items, hasLength(1));
      expect(items.single.isAdd, isTrue);
      expect(items.single.patch.progress, equals(2));
      expect(items.single.patch.score, equals(9.0));
      expect(items.single.patch.status, equals('watching'));

      // Deleting an item that was only added offline cancels the pending write completely.
      final afterDelete = await queue.enqueue(
        provider: AccountType.myanimelist,
        workId: w1,
        externalId: '5114',
        kind: MediaKind.anime,
        patch: EntryPatch.empty,
        isDelete: true,
      );
      expect(afterDelete, isNull);
      expect(await queue.countPending(), equals(0));
    });

    test('persists queued writes across database close and reopen', () async {
      final tempDir = await Directory.systemTemp.createTemp('mwl_outbox_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final dbPath = p.join(tempDir.path, 'outbox.db');

      final db1 = await AppDatabase.open(pathOverride: dbPath, factory: databaseFactoryFfi);
      final id1 = WorkIdentityRepository(database: db1);
      final q1 = EntryWriteQueueRepository(
        database: db1,
        identity: id1,
        executor: _FakeExecutor(),
      );
      final w = await id1.ensureWork(AccountType.anilist, MediaKind.anime, '21');
      await q1.enqueue(
        provider: AccountType.anilist,
        workId: w,
        externalId: '21',
        kind: MediaKind.anime,
        patch: const EntryPatch(progress: 100),
      );
      await q1.dispose();
      await db1.close();

      final db2 = await AppDatabase.open(pathOverride: dbPath, factory: databaseFactoryFfi);
      addTearDown(db2.close);
      final id2 = WorkIdentityRepository(database: db2);
      final exec2 = _FakeExecutor();
      final q2 = EntryWriteQueueRepository(database: db2, identity: id2, executor: exec2);
      addTearDown(q2.dispose);

      expect(await q2.countPending(), equals(1));
      final summary = await q2.drainProvider(AccountType.anilist);
      expect(summary.succeeded, equals(1));
      expect(await q2.countPending(), equals(0));
      expect(exec2.calls.single.patch?.progress, equals(100));
    });

    test('preserves newer edit coalesced while an earlier drain is in flight', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      var now = DateTime.utc(2026, 2, 1, 12, 0, 0);
      final identity = WorkIdentityRepository(database: db, clock: () => now);
      final exec = _FakeExecutor();
      final queue = EntryWriteQueueRepository(
        database: db,
        identity: identity,
        executor: exec,
        clock: () => now,
      );
      addTearDown(queue.dispose);

      final w = await identity.ensureWork(AccountType.myanimelist, MediaKind.anime, '1');
      await queue.enqueue(
        provider: AccountType.myanimelist,
        workId: w,
        externalId: '1',
        kind: MediaKind.anime,
        patch: const EntryPatch(progress: 5),
      );

      var injected = false;
      exec.onWriteStart = (_) async {
        if (injected) return;
        injected = true;
        now = now.add(const Duration(seconds: 2));
        await queue.enqueue(
          provider: AccountType.myanimelist,
          workId: w,
          externalId: '1',
          kind: MediaKind.anime,
          patch: const EntryPatch(progress: 6),
        );
      };

      final summary = await queue.drainProvider(AccountType.myanimelist);
      expect(summary.succeeded, equals(2));
      expect(exec.calls.map((c) => c.patch?.progress).toList(), equals([5, 6]));
      expect(await queue.countPending(), equals(0));
    });

    test('handles 429 rate-limit pause, 401 auth pause + resume, and exponential backoff',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      var now = DateTime.utc(2026, 3, 1, 10, 0, 0);
      final identity = WorkIdentityRepository(database: db, clock: () => now);
      final exec = _FakeExecutor();
      final queue = EntryWriteQueueRepository(
        database: db,
        identity: identity,
        executor: exec,
        clock: () => now,
        maxAutoRetries: 2,
      );
      addTearDown(queue.dispose);

      final w = await identity.ensureWork(AccountType.anilist, MediaKind.anime, '10');
      await queue.enqueue(
        provider: AccountType.anilist,
        workId: w,
        externalId: '10',
        kind: MediaKind.anime,
        patch: const EntryPatch(progress: 3),
      );

      // 429 pauses until Retry-After elapses.
      exec.errors[AccountType.anilist] = const SyncRateLimitedException(
        AccountType.anilist,
        retryAfter: Duration(seconds: 45),
      );
      final rateRes = await queue.drainProvider(AccountType.anilist);
      expect(rateRes.paused, equals(1));
      expect((await queue.listAll()).single.state, equals(PendingWriteState.pausedRate));

      // Drain before retryAfter does nothing.
      now = now.add(const Duration(seconds: 20));
      expect((await queue.drainProvider(AccountType.anilist)).succeeded, equals(0));

      // Advance past retryAfter -> now hit 401.
      now = now.add(const Duration(seconds: 30));
      exec.errors[AccountType.anilist] = const SyncAuthRequired(AccountType.anilist);
      final authRes = await queue.drainProvider(AccountType.anilist);
      expect(authRes.paused, equals(1));
      expect((await queue.listAll()).single.state, equals(PendingWriteState.pausedAuth));

      // Auth recovers -> resumeAfterAuth drains successfully.
      exec.errors.remove(AccountType.anilist);
      await queue.resumeAfterAuth(AccountType.anilist);
      // Give unawaited drain a microtask tick to finish.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await queue.countPending(), equals(0));
      expect(exec.calls, hasLength(1));

      // Transient failures escalate to `failed` after maxAutoRetries.
      await queue.enqueue(
        provider: AccountType.anilist,
        workId: w,
        externalId: '10',
        kind: MediaKind.anime,
        patch: const EntryPatch(progress: 4),
      );
      exec.errors[AccountType.anilist] = const SyncRequestFailed(AccountType.anilist, 503);
      final firstFail = await queue.drainProvider(AccountType.anilist);
      expect(firstFail.deferred, equals(1));
      expect((await queue.listAll()).single.state, equals(PendingWriteState.pending));

      now = now.add(const Duration(minutes: 1));
      final secondFail = await queue.drainProvider(AccountType.anilist);
      expect(secondFail.failed, equals(1));
      expect((await queue.listAll()).single.state, equals(PendingWriteState.failed));
    });
  });

  group('RecordListEdit secondary fan-out', () {
    test('optimistically updates cache, queues primary + opted-in secondary with auto-link and miss cache',
        () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final identity = WorkIdentityRepository(database: db);
      final exec = _FakeExecutor()
        ..resolvedIds[AccountType.anilist] = '5114'
        ..resolvedIds[AccountType.kitsu] = null; // Unmapped -> link_misses
      final queue = EntryWriteQueueRepository(
        database: db,
        identity: identity,
        executor: exec,
      );
      addTearDown(queue.dispose);

      // Enable mirroring MAL -> AniList and MAL -> Kitsu (not Simkl).
      await queue.setMirrorEnabled(AccountType.myanimelist, AccountType.anilist, true);
      await queue.setMirrorEnabled(AccountType.myanimelist, AccountType.kitsu, true);

      final cache = ListStatusCache();
      addTearDown(cache.dispose);

      final recordEdit = RecordListEdit(
        queue: queue,
        identity: identity,
        statusCache: cache,
        isConnected: (t) => t != AccountType.simkl,
      );

      final res = await recordEdit(
        activeTracker: AccountType.myanimelist,
        kind: MediaKind.anime,
        siteId: '5114',
        patch: const EntryPatch(status: 'watching', progress: 12, score: 8.6),
        optimisticStatus: const CachedListStatus(
          status: 'watching',
          score: 9,
          progress: 12,
        ),
        drainImmediately: false,
      );

      // Optimistic cache updated immediately.
      expect(cache.entryOf(5114)?.progress, equals(12));
      expect(res.primaryQueued, isTrue);
      expect(res.mirroredTargets, containsAll(<AccountType>[
        AccountType.anilist,
        AccountType.kitsu,
      ]));

      // Drain resolves AniList (5114) and writes rounded/exact scores per capability,
      // while Kitsu returns null and records a negative cache miss.
      await queue.drainAll();
      expect(await queue.countPending(), equals(0));
      expect(exec.calls.map((c) => c.provider),
          containsAll(<AccountType>[AccountType.myanimelist, AccountType.anilist]));
      expect(
        exec.calls.firstWhere((c) => c.provider == AccountType.myanimelist).patch?.score,
        equals(9.0),
      );
      expect(
        exec.calls.firstWhere((c) => c.provider == AccountType.anilist).patch?.score,
        equals(8.6),
      );
      expect(await identity.linkMissCount(), equals(1));

      // Next edit skips Kitsu completely because link_misses is active.
      final res2 = await recordEdit(
        activeTracker: AccountType.myanimelist,
        kind: MediaKind.anime,
        siteId: '5114',
        patch: const EntryPatch(progress: 13),
        drainImmediately: false,
      );
      expect(res2.mirroredTargets, equals(<AccountType>[AccountType.anilist]));
    });
  });

  group('SyncQueueCubit & SyncQueueDrawer', () {
    testWidgets('shows pill and drawer with retry and discard controls', (tester) async {
      late AppDatabase db;
      late EntryWriteQueueRepository queue;
      late SyncQueueCubit cubit;

      await tester.runAsync(() async {
        db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
        final identity = WorkIdentityRepository(database: db);
        final exec = _FakeExecutor()
          ..errors[AccountType.anilist] = const SyncRequestFailed(AccountType.anilist, 500);
        queue = EntryWriteQueueRepository(
          database: db,
          identity: identity,
          executor: exec,
          maxAutoRetries: 1,
        );
        final w = await identity.ensureWork(AccountType.anilist, MediaKind.anime, '21');
        await queue.enqueue(
          provider: AccountType.anilist,
          workId: w,
          externalId: '21',
          kind: MediaKind.anime,
          patch: const EntryPatch(progress: 7),
        );
        await queue.drainProvider(AccountType.anilist);
        cubit = SyncQueueCubit(repository: queue);
        await cubit.refresh();
      });

      await pumpInApp(tester, SyncQueuePill(cubit: cubit));
      await tester.pump();

      expect(find.byType(SyncQueuePill), findsOneWidget);
      await tester.tap(find.byType(SyncQueuePill));
      await tester.pumpAndSettle();

      expect(find.byType(SyncQueueDrawer), findsOneWidget);
      await tester.tap(find.text(S.current.Asq_Discard));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      final remaining = await tester.runAsync(() => queue.countPending());
      expect(remaining, equals(0));

      await tester.runAsync(() async {
        await cubit.close();
        await queue.dispose();
        await db.close();
      });
    });
  });
}
