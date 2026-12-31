import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/app_storage_repository.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/domain/capabilities/entry_patch.dart';
import 'package:mywatchlist/domain/capabilities/tracker_capabilities.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/use_cases/plan_entry_write.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _RecordingExecutor implements EntryWriteExecutor {
  final List<EntryPatch> writtenPatches = <EntryPatch>[];
  int deletes = 0;

  @override
  Future<void> write({
    required AccountType provider,
    required String externalId,
    required MediaKind kind,
    required EntryPatch patch,
    int? malId,
  }) async {
    writtenPatches.add(patch);
  }

  @override
  Future<void> delete({
    required AccountType provider,
    required String externalId,
    required MediaKind kind,
    int? malId,
  }) async {
    deletes++;
  }

  @override
  Future<String?> resolveExternalId({
    required AccountType target,
    required MediaKind kind,
    required WorkRecord work,
  }) async =>
      null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
  });

  group('EntryPatch MAL fidelity', () {
    test('preserves isRewatching, priority, rewatchValue through merge and JSON', () {
      const first = EntryPatch(
        status: 'watching',
        isRewatching: true,
        priority: 2,
        rewatchValue: 4,
      );
      expect(
        first.touchedFields,
        containsAll(<EntryField>[
          EntryField.status,
          EntryField.isRewatching,
          EntryField.priority,
          EntryField.rewatchValue,
        ]),
      );

      final roundTripped = EntryPatch.fromJson(first.toJson());
      expect(roundTripped, equals(first));
      expect(roundTripped.hashCode, equals(first.hashCode));

      final merged = first.merge(
        const EntryPatch(
          priority: 1,
          clearedFields: <EntryField>{EntryField.rewatchValue},
        ),
      );
      expect(merged.isRewatching, isTrue);
      expect(merged.priority, 1);
      expect(merged.rewatchValue, isNull);
      expect(merged.clearedFields, contains(EntryField.rewatchValue));
    });

    test('PlanEntryWrite keeps MAL-only fields for MAL and skips them on AniList', () {
      const planner = PlanEntryWrite();
      const patch = EntryPatch(
        score: 8,
        isRewatching: true,
        priority: 2,
        rewatchValue: 5,
      );

      final malPlan = planner(
        target: AccountType.myanimelist,
        kind: MediaKind.anime,
        patch: patch,
      );
      expect(malPlan.skipped, isEmpty);
      expect(malPlan.adaptedPatch.isRewatching, isTrue);
      expect(malPlan.adaptedPatch.priority, 2);
      expect(malPlan.adaptedPatch.rewatchValue, 5);

      final anilistPlan = planner(
        target: AccountType.anilist,
        kind: MediaKind.anime,
        patch: patch,
      );
      expect(anilistPlan.adaptedPatch.score, 8);
      expect(anilistPlan.adaptedPatch.priority, isNull);
      expect(anilistPlan.adaptedPatch.rewatchValue, isNull);
      expect(
        anilistPlan.skipped.map((n) => n.field),
        containsAll(<EntryField>[EntryField.priority, EntryField.rewatchValue]),
      );
    });
  });

  group('AppStorageRepository', () {
    test('supports typed values, JSON maps, prefix lookup, and removal in memory', () async {
      final storage = AppStorageRepository.inMemory();
      await storage.setString('pref.theme', 'dark');
      await storage.setBool('pref.haptics', true);
      await storage.setInt('pref.limit', 42);
      await storage.setStringList('pref.tags', <String>['a', 'b']);
      await storage.setJsonMap('pref.meta', <String, Object?>{'version': 2});

      expect(storage.getString('pref.theme'), 'dark');
      expect(storage.getBool('pref.haptics'), isTrue);
      expect(storage.getInt('pref.limit'), 42);
      expect(storage.getStringList('pref.tags'), <String>['a', 'b']);
      expect(storage.getJsonMap('pref.meta'), <String, Object?>{'version': 2});
      expect(storage.keysWithPrefix('pref.').length, 5);

      await storage.remove('pref.theme');
      expect(storage.getString('pref.theme'), isNull);
    });
  });

  group('EntryWriteQueueRepository DrainEvent stream', () {
    test('emits DrainEvent with succeeded count when draining MAL fidelity patch', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final identity = WorkIdentityRepository(database: db);
      final exec = _RecordingExecutor();
      final queue = EntryWriteQueueRepository(
        database: db,
        identity: identity,
        executor: exec,
      );
      addTearDown(queue.dispose);

      final events = <DrainEvent>[];
      final sub = queue.drainEvents.listen(events.add);
      addTearDown(sub.cancel);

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
        patch: const EntryPatch(
          status: 'watching',
          priority: 2,
          rewatchValue: 4,
          isRewatching: true,
        ),
      );

      final summary = await queue.drainProvider(AccountType.myanimelist);
      await Future<void>.delayed(Duration.zero);

      expect(summary.succeeded, 1);
      expect(exec.writtenPatches.single.priority, 2);
      expect(exec.writtenPatches.single.rewatchValue, 4);
      expect(exec.writtenPatches.single.isRewatching, isTrue);
      expect(events, hasLength(1));
      expect(events.single.provider, AccountType.myanimelist);
      expect(events.single.hadWork, isTrue);
      expect(events.single.summary.succeeded, 1);
    });
  });
}
