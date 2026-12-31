import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/domain/capabilities/entry_patch.dart';
import 'package:mywatchlist/domain/capabilities/tracker_capabilities.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/use_cases/plan_entry_write.dart';

void main() {
  const planner = PlanEntryWrite();

  group('EntryPatch.merge & JSON', () {
    test('coalesces distinct field edits and handles explicit clears', () {
      const first = EntryPatch(progress: 3, score: 8.5, notes: 'great');
      const second = EntryPatch(progress: 5, status: 'watching');
      final coalesced = first.merge(second);

      expect(coalesced.progress, equals(5));
      expect(coalesced.score, equals(8.5));
      expect(coalesced.notes, equals('great'));
      expect(coalesced.status, equals('watching'));

      // Explicit clear removes the value and records clearedFields.
      const clearNotes = EntryPatch(clearedFields: {EntryField.notes});
      final afterClear = coalesced.merge(clearNotes);
      expect(afterClear.notes, isNull);
      expect(afterClear.clearedFields, contains(EntryField.notes));

      // Re-setting a previously cleared field removes it from clearedFields.
      final afterReset = afterClear.merge(const EntryPatch(notes: 'updated'));
      expect(afterReset.notes, equals('updated'));
      expect(afterReset.clearedFields, isNot(contains(EntryField.notes)));

      // JSON round-trip preserves all fields and cleared mask.
      final roundTrip = EntryPatch.fromJson(afterClear.toJson());
      expect(roundTrip, equals(afterClear));
    });
  });

  group('PlanEntryWrite', () {
    test('MyAnimeList rounds decimal scores and skips private/customLists', () {
      final planned = planner(
        target: AccountType.myanimelist,
        kind: MediaKind.anime,
        patch: const EntryPatch(
          status: 'watching',
          score: 8.6,
          progress: 7,
          volumes: 2, // anime cannot have volumes
          isPrivate: true,
          customLists: {'Favorites': true},
          tags: ['mecha'],
        ),
      );

      expect(planned.canExecute, isTrue);
      expect(planned.adaptedPatch.score, equals(9.0));
      expect(planned.adaptedPatch.progress, equals(7));
      expect(planned.adaptedPatch.tags, equals(['mecha']));
      expect(planned.adaptedPatch.volumes, isNull);
      expect(planned.adaptedPatch.isPrivate, isNull);
      expect(planned.adaptedPatch.customLists, isNull);
      expect(planned.transforms.map((n) => n.field), contains(EntryField.score));
      expect(
        planned.skipped.map((n) => n.field),
        containsAll(<EntryField>[
          EntryField.volumes,
          EntryField.isPrivate,
          EntryField.customLists,
        ]),
      );
    });

    test('AniList preserves decimals, private, customLists, volumes on manga; skips tags',
        () {
      final planned = planner(
        target: AccountType.anilist,
        kind: MediaKind.manga,
        patch: const EntryPatch(
          status: 'reading',
          score: 8.7,
          progress: 42,
          volumes: 6,
          isPrivate: true,
          customLists: {'Shonen': true},
          tags: ['classic'],
        ),
      );

      expect(planned.canExecute, isTrue);
      expect(planned.adaptedPatch.score, equals(8.7));
      expect(planned.adaptedPatch.volumes, equals(6));
      expect(planned.adaptedPatch.isPrivate, isTrue);
      expect(planned.adaptedPatch.customLists, equals({'Shonen': true}));
      expect(planned.adaptedPatch.tags, isNull);
      expect(planned.transforms, isEmpty);
      expect(planned.skipped.map((n) => n.field), equals([EntryField.tags]));
    });

    test('Kitsu snaps score to half-points, expands partial dates, skips volumes & tags',
        () {
      final planned = planner(
        target: AccountType.kitsu,
        kind: MediaKind.manga,
        patch: const EntryPatch(
          score: 7.7,
          volumes: 3,
          startDate: '2025-04',
          finishDate: '2026',
          rewatches: 1,
          tags: ['action'],
        ),
      );

      expect(planned.canExecute, isTrue);
      expect(planned.adaptedPatch.score, equals(7.5));
      expect(planned.adaptedPatch.startDate, equals('2025-04-01'));
      expect(planned.adaptedPatch.finishDate, equals('2026-01-01'));
      expect(planned.adaptedPatch.volumes, isNull);
      expect(planned.adaptedPatch.tags, isNull);
      expect(
        planned.transforms.map((n) => n.field),
        containsAll(<EntryField>[
          EntryField.score,
          EntryField.startDate,
          EntryField.finishDate,
          EntryField.rewatches,
        ]),
      );
      expect(
        planned.skipped.map((n) => n.field),
        containsAll(<EntryField>[EntryField.volumes, EntryField.tags]),
      );
    });

    test('Simkl rejects manga completely and keeps only status & whole score for anime',
        () {
      final mangaPlan = planner(
        target: AccountType.simkl,
        kind: MediaKind.manga,
        patch: const EntryPatch(status: 'reading', progress: 10),
      );
      expect(mangaPlan.canExecute, isFalse);
      expect(mangaPlan.adaptedPatch.isEmpty, isTrue);
      expect(mangaPlan.skipped, isNotEmpty);

      final animePlan = planner(
        target: AccountType.simkl,
        kind: MediaKind.anime,
        patch: const EntryPatch(
          status: 'watching',
          score: 8.3,
          progress: 4,
          notes: 'fun',
        ),
      );
      expect(animePlan.canExecute, isTrue);
      expect(animePlan.adaptedPatch.status, equals('watching'));
      expect(animePlan.adaptedPatch.score, equals(8.0));
      expect(animePlan.adaptedPatch.progress, isNull);
      expect(animePlan.adaptedPatch.notes, isNull);
      expect(
        animePlan.skipped.map((n) => n.field),
        containsAll(<EntryField>[EntryField.progress, EntryField.notes]),
      );
    });
  });
}
