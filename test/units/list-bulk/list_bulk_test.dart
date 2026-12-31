import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_rules.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry_service.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/bulk/list_bulk.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';

/// Records the writes; [failing] ids throw like a refused MAL request.
class _FakeService implements ListEntryService {
  final List<(int, EntryPatch)> updates = [];
  final List<int> deletes = [];
  final Set<int> failing;

  _FakeService({this.failing = const {}});

  @override
  bool get canEdit => true;

  @override
  Future<EditableContent> load(int id, {required bool isAnime}) => throw UnimplementedError();

  @override
  Future<EntryUpdate> update(int id, {required bool isAnime, required EntryPatch patch, ListEntry? previous}) async {
    if (failing.contains(id)) throw Exception('refused');
    updates.add((id, patch));
    return EntryUpdate(
      ListEntry(
        status: patch.status ?? previous?.status ?? 'watching',
        score: 7,
        progress: patch.progress ?? 0,
        startDate: patch.startDate,
        finishDate: patch.finishDate,
      ),
      Object(),
    );
  }

  @override
  Future<void> delete(int id, {required bool isAnime}) async {
    if (failing.contains(id)) throw Exception('refused');
    deletes.add(id);
  }
}

ListEntryView _entry(
  int id, {
  int total = 12,
  ListEntryStatus? status = ListEntryStatus.current,
  String? startDate,
  String? finishDate,
}) =>
    ListEntryView(
      id: id,
      malId: id,
      category: 'anime',
      title: 'T$id',
      total: total,
      status: status,
      listStartDate: startDate,
      listFinishDate: finishDate,
    );

void main() {
  setUpAll(() => S.load(const Locale('en')));

  test('selection: start with a pick, toggle, all / none, keep only what is listed', () {
    final s = ListSelection();
    s.start(1);
    expect(s.active, isTrue);
    expect(s.ids, {1});
    s.toggle(2);
    s.toggle(1);
    expect(s.ids, {2});
    s.toggleAll([1, 2, 3]);
    expect(s.ids, {1, 2, 3});
    s.toggleAll([1, 2, 3]);
    expect(s.ids, isEmpty);
    s.toggleAll([4, 5]);
    s.retain([5]);
    expect(s.ids, {5});
    s.stop();
    expect(s.active, isFalse);
    expect(s.ids, isEmpty);
  });

  test('bulk status: every title written, completed gets its episodes, the cache follows', () async {
    final service = _FakeService(failing: {3});
    final cache = ListStatusCache(saveDelay: const Duration(days: 1));
    final saved = <int>[];
    final progress = <int>[];
    final result = await MalBulkWriter(service: service, cache: cache).setStatus(
      [_entry(1), _entry(2, total: 0), _entry(3)],
      ListEntryStatus.completed,
      onProgress: progress.add,
      onSaved: (old, entry) => saved.add(entry.id),
    );
    expect(result.done, 2);
    expect(result.failed, 1);
    expect(progress, [1, 2, 3]);
    expect(saved, [1, 2]);
    expect(service.updates.map((u) => (u.$1, u.$2.status, u.$2.progress)), [
      (1, 'completed', 12),
      // No known total: the progress is left as it is.
      (2, 'completed', null),
    ]);
    expect(cache.entryOf(1, category: 'anime')!.status, 'completed');
    expect(cache.entryOf(1, category: 'anime')!.score, 7);
    expect(cache.entryOf(3, category: 'anime'), isNull);
  });

  test('bulk remove: deleted on MAL and forgotten by the cache', () async {
    final service = _FakeService();
    final cache = ListStatusCache(saveDelay: const Duration(days: 1));
    cache.put(1, const CachedListStatus(status: 'watching'));
    final removed = <int>[];
    final result = await MalBulkWriter(service: service, cache: cache)
        .remove([_entry(1)], onRemoved: (e) => removed.add(e.id));
    expect(result.done, 1);
    expect(service.deletes, [1]);
    expect(removed, [1]);
    expect(cache.entryOf(1, category: 'anime'), isNull);
  });

  testWidgets('a card in selection mode toggles instead of opening', (tester) async {
    final selection = ListSelection();
    var opened = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SelectableEntry(
          selection: selection,
          id: 7,
          child: SizedBox(
            width: 120,
            height: 180,
            child: InkWell(onTap: () => opened++, child: const Text('card')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('card'));
    expect(opened, 1);
    expect(find.byIcon(Icons.check_rounded), findsNothing);

    selection.start();
    await tester.pump();
    await tester.tap(find.text('card'));
    await tester.pump();
    expect(opened, 1);
    expect(selection.ids, {7});
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
  });

  test('formatBulkSelectionSummary formats 1, 2, and 3+ titles cleanly', () {
    expect(formatBulkSelectionSummary([_entry(1)]), '1 title - T1');
    expect(formatBulkSelectionSummary([_entry(1), _entry(2)]), '2 titles - T1, T2');
    expect(
      formatBulkSelectionSummary([_entry(1), _entry(2), _entry(3), _entry(4)]),
      '4 titles - T1, T2, and 2 more',
    );
  });

  test('bulk applyEdit overwrites existing dates on setDate and clears on clear',
      () async {
    final service = _FakeService();
    final cache = ListStatusCache(saveDelay: const Duration(days: 1));
    final saved = <ListEntryView>[];
    final result = await MalBulkWriter(service: service, cache: cache).applyEdit(
      [
        _entry(1, startDate: '2025-01-01', finishDate: '2025-02-01'),
        _entry(2, startDate: null, finishDate: '2025-06-01'),
        _entry(3, startDate: '2024-01-01', finishDate: null),
      ],
      const BulkEditPatch(
        startDate: BulkDateChange.setDate('2026-03-01'),
        finishDate: BulkDateChange.clear(),
      ),
      onSaved: (_, next) => saved.add(next),
    );
    expect(result.done, 3);
    expect(result.failed, 0);
    // Start date overwrites ALL entries (including existing ones); clearFinishDate
    // runs on entries that had a finish date.
    expect(
      service.updates.map((u) => (u.$1, u.$2.startDate, u.$2.clearFinishDate)),
      [
        (1, '2026-03-01', true),
        (2, '2026-03-01', true),
        (3, '2026-03-01', false),
      ],
    );
    expect(saved.length, 3);
    expect(saved[0].listStartDate, '2026-03-01');
    expect(saved[0].listFinishDate, isNull);
    expect(saved[1].listStartDate, '2026-03-01');
    expect(saved[1].listFinishDate, isNull);
    expect(saved[2].listStartDate, '2026-03-01');
  });

  testWidgets(
      'showBulkEditSheet shows title list, dropdown date actions, warning, and status toggle',
      (tester) async {
    BulkEditPatch? result;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [S.delegate],
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await showBulkEditSheet(
                context,
                entries: [
                  _entry(1, startDate: '2025-01-01'),
                  _entry(2, startDate: '2025-02-01'),
                  _entry(3),
                  _entry(4),
                ],
                isAnime: true,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('4 titles - T1, T2, and 2 more'), findsOneWidget);
    // Save is disabled until a field is chosen.
    final saveFinder = find.byKey(const ValueKey('bulk-edit-save'));
    expect(tester.widget<FilledButton>(saveFinder).onPressed, isNull);
    expect(find.byKey(const ValueKey('bulk-edit-clear-warning')), findsNothing);

    // Open Started dropdown and pick "Clear date" -> enables Save and shows warning.
    await tester.tap(find.byKey(const ValueKey('bulk-edit-start-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.current.Bulk_Date_Clear).last);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(saveFinder).onPressed, isNotNull);
    expect(find.byKey(const ValueKey('bulk-edit-clear-warning')), findsOneWidget);

    // Switch Started back to "No change" -> disables Save and hides warning.
    await tester.tap(find.byKey(const ValueKey('bulk-edit-start-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.current.Bulk_Date_No_Change).last);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(saveFinder).onPressed, isNull);
    expect(find.byKey(const ValueKey('bulk-edit-clear-warning')), findsNothing);

    // Tap Completed status -> Save becomes enabled; tapping again deselects it.
    await tester.tap(find.byIcon(Icons.check_rounded));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(saveFinder).onPressed, isNotNull);

    await tester.tap(find.byIcon(Icons.check_rounded));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(saveFinder).onPressed, isNull);

    // Re-select Completed and tap Save.
    await tester.tap(find.byIcon(Icons.check_rounded));
    await tester.pumpAndSettle();
    await tester.tap(saveFinder);
    await tester.pumpAndSettle();
    expect(result?.status, ListEntryStatus.completed);
    expect(result?.startDate, const BulkDateChange.noChange());
    expect(result?.finishDate, const BulkDateChange.noChange());
  });
}
