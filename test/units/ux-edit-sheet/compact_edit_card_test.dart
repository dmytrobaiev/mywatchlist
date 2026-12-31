import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/tracker_sync_service.dart';
import 'package:mywatchlist/ui/features/library/widgets/contenteditwidget.dart';
import 'package:mywatchlist/ui/features/library/widgets/cross_tracker_widget.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_rules.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry_service.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/quick_edit_sheet.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_entry.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../edit-sheet/fixtures.dart';
import '../sync-dialog/fakes.dart';

/// In-memory MAL list: nothing leaves the test.
class _FakeEntries implements ListEntryService {
  _FakeEntries({this.onList = true});

  final bool onList;
  final patches = <EntryPatch>[];

  @override
  bool get canEdit => true;

  @override
  Future<EditableContent> load(int id, {required bool isAnime}) async {
    final json = completedAnimeJson();
    if (!onList) json.remove('my_list_status');
    return EditableContent.fromMalJson(json, isAnime: isAnime);
  }

  @override
  Future<EntryUpdate> update(int id,
      {required bool isAnime,
      required EntryPatch patch,
      ListEntry? previous}) async {
    patches.add(patch);
    final entry = ListEntry(
      status: patch.status ?? previous?.status ?? '',
      score: patch.score ?? previous?.score ?? 0,
      progress: patch.progress ?? previous?.progress ?? 0,
    );
    return EntryUpdate(entry, entry);
  }

  @override
  Future<void> delete(int id, {required bool isAnime}) async {}
}

/// A tracker client counting its reads; never reaches a tracker.
class _CountingClient extends FakeClient {
  _CountingClient() : super(const SyncEntry(status: 'watching', progress: 3), found: '77');
  int reads = 0;

  @override
  Future<SyncEntry?> read(String mediaId,
      {required bool isAnime, int? malId}) {
    reads++;
    return super.read(mediaId, isAnime: isAnime, malId: malId);
  }
}

const _fab = ValueKey('close-fab');

/// The tonal icon-only delete button.
final _deleteButton = find.byKey(const ValueKey('edit-delete'));

/// The detail screen's layout: the panel floats 70 px above the bottom, the
/// close FAB sits at the end, the phone has a gesture bar.
Future<void> _pump(
  WidgetTester tester, {
  required _FakeEntries entries,
  required TrackerSyncService sync,
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  tester.view.viewPadding = const FakeViewPadding(bottom: 132);
  tester.view.padding = const FakeViewPadding(bottom: 132);
  addTearDown(tester.view.reset);
  await S.load(locale);
  await tester.pumpWidget(MaterialApp(
    locale: locale,
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.delegate.supportedLocales,
    home: Builder(
      builder: (context) => Scaffold(
        floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
        floatingActionButton: FloatingActionButton(
          key: _fab,
          onPressed: () {},
          child: const Icon(Icons.close),
        ),
        body: Stack(
          children: [
            const SizedBox.expand(),
            Positioned(
              left: 0,
              right: 0,
              bottom: 70,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.6),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ContentEditWidget(
                        id: 5114,
                        category: 'anime',
                        service: entries,
                      ),
                      CrossTrackerWidget(
                        malId: 5114,
                        title: 'Fullmetal Alchemist: Brotherhood',
                        category: 'anime',
                        malStatus: 'completed',
                        malScore: 10,
                        malProgress: 64,
                        service: sync,
                        trackers: const [AccountType.anilist],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

TrackerSyncService _sync(_CountingClient client) => TrackerSyncService(
    clients: {AccountType.anilist: client}, mal: FakeMal(null));

void _expectClearOfFab(WidgetTester tester, Finder target) {
  final fab = tester.getRect(find.byKey(_fab));
  final rect = tester.getRect(target);
  expect(rect.overlaps(fab), isFalse,
      reason: 'the close FAB $fab covers $rect');
}

Future<void> _scrollToEnd(WidgetTester tester) async {
  final scrollable = find.byType(Scrollable).first;
  final state = tester.state<ScrollableState>(scrollable);
  state.position.jumpTo(state.position.maxScrollExtent);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => S.load(const Locale('en')));

  testWidgets('one compact card: other trackers only behind More options',
      (tester) async {
    final client = _CountingClient();
    await _pump(tester, entries: _FakeEntries(), sync: _sync(client));

    expect(find.text('Completed'), findsOneWidget);
    expect(_deleteButton, findsOneWidget);
    expect(find.byTooltip('Delete from List'), findsOneWidget);
    expect(find.text('Other trackers'), findsNothing);
    expect(find.byKey(const ValueKey('cross-tracker-card')), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(client.finds + client.reads, 0, reason: 'nothing loads on open');

    await tester.tap(find.byKey(const ValueKey('edit-handle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edit-other-trackers')), findsOneWidget);
    expect(client.finds + client.reads, 0,
        reason: 'the section loads only once opened');

    final header = find.text('Other trackers');
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(client.reads, 1);
    expect(find.text('Sync'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    // The summary line of the old panel is gone.
    expect(find.textContaining('MyAnimeList ·'), findsNothing);

    await _scrollToEnd(tester);
    _expectClearOfFab(tester, _deleteButton);
    await tester.ensureVisible(find.text('Sync'));
    await tester.pumpAndSettle();
    _expectClearOfFab(tester, find.text('Sync'));
  });

  testWidgets('closed sheet: the FAB never covers its bottom row',
      (tester) async {
    await _pump(tester,
        entries: _FakeEntries(), sync: _sync(_CountingClient()));
    await _scrollToEnd(tester);
    _expectClearOfFab(tester, _deleteButton);
  });

  testWidgets(
      'not on the list: opens main edit sheet without delete, trackers inside More options',
      (tester) async {
    final client = _CountingClient();
    await _pump(tester,
        entries: _FakeEntries(onList: false), sync: _sync(client));

    expect(find.text('Add to List'), findsNothing);
    expect(_deleteButton, findsNothing);
    expect(find.byKey(const ValueKey('edit-save')), findsOneWidget);
    expect(find.byKey(const ValueKey('cross-tracker-card')), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(client.finds + client.reads, 0);

    await tester.tap(find.byKey(const ValueKey('edit-handle')));
    await tester.pumpAndSettle();
    final header = find.text('Other trackers');
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(client.reads, 1);
    await _scrollToEnd(tester);
    _expectClearOfFab(tester, find.text('Sync'));
  });

  testWidgets('sync, edit and the section title are in French',
      (tester) async {
    await _pump(tester,
        entries: _FakeEntries(),
        sync: _sync(_CountingClient()),
        locale: const Locale('fr', 'FR'));
    await tester.tap(find.byKey(const ValueKey('edit-handle')));
    await tester.pumpAndSettle();
    final header = find.text('Autres services de suivi');
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(find.text('Synchroniser'), findsOneWidget);
    expect(find.byTooltip('Supprimer de la liste'), findsOneWidget);
    for (final english in ['Other trackers', 'Sync', 'Delete from List']) {
      expect(find.text(english), findsNothing, reason: english);
    }
  });

  testWidgets(
      'draggable Quick Edit sheet omits collapsed gap spacer and locks in-sheet sub-views to first state',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await S.load(const Locale('en'));
    final isExpanded = ValueNotifier<bool>(false);
    final scrollController = ScrollController();
    addTearDown(isExpanded.dispose);
    addTearDown(scrollController.dispose);

    double? collapsedH;
    double? expandedH;
    final lockEvents = <bool>[];
    final controls = QuickEditSheetControls(
      dismiss: () {},
      toggleSnap: () => isExpanded.value = !isExpanded.value,
      setSheetLocked: (locked) {
        lockEvents.add(locked);
        if (locked) isExpanded.value = false;
      },
      onHeaderDragStart: () {},
      onHeaderDragUpdate: (_) {},
      onHeaderDragEnd: (_) {},
      reportHeights: ({required double collapsedHeight, required double expandedHeight}) {
        collapsedH = collapsedHeight;
        expandedH = expandedHeight;
      },
      isExpanded: isExpanded,
    );

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            height: 700,
            child: ContentEditWidget(
              id: 5114,
              category: 'anime',
              service: _FakeEntries(),
              scrollController: scrollController,
              sheetControls: controls,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('edit-collapsed-bottom-spacer')), findsNothing);
    final initialCollapsedH = collapsedH!;
    final initialExpandedH = expandedH!;
    expect(initialExpandedH, greaterThan(initialCollapsedH));

    await tester.tap(find.byKey(const ValueKey('edit-rewatch-trigger')));
    await tester.pumpAndSettle();
    expect(lockEvents, [true]);
    expect(isExpanded.value, isFalse);
    expect(find.byKey(const ValueKey('edit-rewatch-view')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('edit-subview-back')));
    await tester.pumpAndSettle();
    expect(lockEvents, [true, false]);
    expect(find.byKey(const ValueKey('edit-main-view')), findsOneWidget);
  });

  testWidgets(
      'deleting a note while keyboard is open preserves collapsed snap point after returning',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await S.load(const Locale('en'));
    tester.view.physicalSize = const Size(1080, 2000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final keyboardInset = ValueNotifier<double>(0);
    addTearDown(keyboardInset.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        builder: (context, child) => ValueListenableBuilder<double>(
          valueListenable: keyboardInset,
          builder: (context, inset, _) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(viewInsets: EdgeInsets.only(bottom: inset)),
              child: child!,
            );
          },
        ),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () {
                showQuickEditModalSheet<void>(
                  context: ctx,
                  builder: (sheetCtx, scrollController, controls) =>
                      ContentEditWidget(
                    id: 5114,
                    category: 'anime',
                    service: _FakeEntries(),
                    scrollController: scrollController,
                    sheetControls: controls,
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final sheetFinder = find.byType(DraggableScrollableSheet);
    final initialSheetBefore =
        tester.widget<DraggableScrollableSheet>(sheetFinder).initialChildSize;

    // Expand to second state and open Notes in-sheet.
    await tester.tap(find.byKey(const ValueKey('edit-handle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-comments')));
    await tester.pumpAndSettle();

    // Simulate keyboard opening while editing, clearing the note, and tapping Back
    // before the keyboard finishes dismissing.
    keyboardInset.value = 300;
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('edit-note-editor')), '');
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('edit-subview-back')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Now keyboard finishes dismissing.
    keyboardInset.value = 0;
    await tester.pumpAndSettle();

    final sheetAfter = tester.widget<DraggableScrollableSheet>(sheetFinder);
    expect(sheetAfter.initialChildSize, closeTo(initialSheetBefore, 0.02));
    expect(sheetAfter.snapSizes, isNotNull);
    expect(sheetAfter.snapSizes!.first, closeTo(initialSheetBefore, 0.02));
  });
}
