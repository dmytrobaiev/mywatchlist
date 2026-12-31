import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_connect.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/data/repositories/private_notes/private_notes_store.dart';
import 'package:mywatchlist/ui/features/library/widgets/contenteditwidget.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_fields.dart'
    show ExpressiveSegmentedRow;
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_rules.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures.dart';

/// In-memory tracker: answers like MAL (the whole entry after each write).
class _FakeService implements ListEntryService {
  _FakeService(this.json, {required this.isAnime});

  Map<String, dynamic> json;
  final bool isAnime;
  bool editable = true;
  Object? loadError;
  Object? updateError;
  Completer<void>? updateGate;
  Object? deleteError;
  Completer<void>? deleteGate;
  int loads = 0;
  int deletes = 0;
  final patches = <EntryPatch>[];

  @override
  bool get canEdit => editable;

  @override
  Future<EditableContent> load(int id, {required bool isAnime}) async {
    loads++;
    if (loadError != null) throw loadError!;
    return EditableContent.fromMalJson(json, isAnime: isAnime);
  }

  @override
  Future<EntryUpdate> update(int id,
      {required bool isAnime,
      required EntryPatch patch,
      ListEntry? previous}) async {
    patches.add(patch);
    if (updateGate != null) await updateGate!.future;
    if (updateError != null) throw updateError!;
    final p = previous ?? ListEntry(status: patch.status ?? '');
    final entry = ListEntry(
      status: patch.status ?? p.status,
      score: patch.score ?? p.score,
      progress: patch.progress ?? p.progress,
      volumes: patch.volumes ?? p.volumes,
      isRepeating: patch.isRepeating ?? p.isRepeating,
      timesRepeated: patch.timesRepeated ?? p.timesRepeated,
      repeatValue: patch.repeatValue ?? p.repeatValue,
      priority: patch.priority ?? p.priority,
      startDate: patch.clearStartDate ? null : (patch.startDate ?? p.startDate),
      finishDate: patch.clearFinishDate ? null : (patch.finishDate ?? p.finishDate),
      tags: patch.tags?.split(',') ?? p.tags,
      comments: patch.comments ?? p.comments,
    );
    return EntryUpdate(entry, entry);
  }

  @override
  Future<void> delete(int id, {required bool isAnime}) async {
    deletes++;
    if (deleteGate != null) await deleteGate!.future;
    if (deleteError != null) throw deleteError!;
  }
}

final _now = DateTime(2026, 10, 27, 15);

Future<void> _pump(
  WidgetTester tester,
  _FakeService service, {
  String category = 'anime',
  PreferencesBloc? prefs,
  Locale locale = const Locale('en'),
  PrivateNotesStore? notes,
}) async {
  await S.load(locale);
  Widget sheet = ContentEditWidget(
    id: 5114,
    category: category,
    service: service,
    notesStore: notes,
    clock: () => _now,
  );
  final app = MaterialApp(
    locale: locale,
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.delegate.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: sheet)),
  );
  await tester.pumpWidget(
      prefs == null ? app : BlocProvider.value(value: prefs, child: app));
  await tester.pumpAndSettle();
}

Future<PreferencesBloc> _prefsBloc(
    AppPreferences Function(AppPreferences) edit) async {
  SharedPreferences.setMockInitialValues({});
  final store = PreferencesStore(await SharedPreferences.getInstance());
  await store.write(edit(const AppPreferences()));
  final bloc = PreferencesBloc(store: store);
  addTearDown(bloc.close);
  return bloc;
}

Future<void> _openAdvanced(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('edit-handle')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'a completed anime shows its real status, score, progress, dates, note and tags',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final service = _FakeService(completedAnimeJson(), isAnime: true);
    await _pump(tester, service);

    expect(find.text('Completed'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('edit-score-value'))).data,
      '10',
    );
    expect(find.text('Clear'), findsOneWidget);
    expect(find.text('/64'), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-progress')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-score')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-delete')), findsOneWidget);

    // Started, Finished, and Rewatches sit on the bottom row of the first state.
    expect(find.text('5-Jan-2019'), findsOneWidget);
    expect(find.text('2019-03'), findsOneWidget,
        reason: 'partial date as on MAL');
    expect(find.text('2×'), findsOneWidget);

    // Expanded state is flat: Priority, Note, and Tags chips are directly visible.
    await _openAdvanced(tester);
    expect(find.text('High'), findsWidgets);
    expect(find.text('Great\nshow "FMA"'), findsOneWidget);
    expect(find.text('Tap to edit'), findsOneWidget);
    expect(find.text('shounen'), findsOneWidget);
    expect(find.text('Tom & Jerry'), findsOneWidget);
    expect(find.text('2/20'), findsOneWidget);
    expect(find.textContaining('Your own words'), findsNothing);
    expect(find.byKey(const ValueKey('edit-updated-at')), findsOneWidget);

    // Tapping Rewatches switches the sheet content to the Rewatch sub-view
    // with a standalone back icon button and separate title outside the button.
    await tester.tap(find.byKey(const ValueKey('edit-rewatch-trigger')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edit-rewatch-view')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-subview-back')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-subview-title')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('edit-subview-back')),
        matching: find.byKey(const ValueKey('edit-subview-title')),
      ),
      findsNothing,
    );
    expect(find.text('2'), findsWidgets);
    expect(find.text('High'), findsWidgets);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('edit-repeat-value')),
        matching: find.byType(ExpressiveSegmentedRow<int>),
      ),
      findsNWidgets(2),
    );
  });

  testWidgets('a manga shows its chapters and volumes', (tester) async {
    final service = _FakeService(readingMangaJson(), isAnime: false);
    await _pump(tester, service, category: 'manga');

    expect(find.text('Reading'), findsOneWidget);
    final chapters = tester.widget<TextField>(find.descendant(
        of: find.byKey(const ValueKey('edit-progress')),
        matching: find.byType(TextField)));
    final volumes = tester.widget<TextField>(find.descendant(
        of: find.byKey(const ValueKey('edit-volumes')),
        matching: find.byType(TextField)));
    expect(chapters.controller!.text, '112');
    expect(volumes.controller!.text, '12');
  });

  testWidgets('the last episode completes with a finish date, start date kept',
      (tester) async {
    final json = completedAnimeJson();
    (json['my_list_status'] as Map)
      ..['status'] = 'watching'
      ..['num_episodes_watched'] = 63
      ..remove('finish_date');
    final service = _FakeService(json, isAnime: true);
    await _pump(tester, service);

    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('edit-progress')),
      matching: find.byTooltip('Increase'),
    ));
    await tester.pumpAndSettle();
    expect(service.patches, isEmpty, reason: 'edits are staged until Save');
    expect(find.text('Completed'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('edit-save')));
    await tester.pumpAndSettle();

    final patch = service.patches.single;
    expect(patch.progress, 64);
    expect(patch.status, 'completed');
    expect(patch.finishDate, '2026-10-27');
    expect(patch.startDate, isNull);
    expect(find.text('Completed'), findsOneWidget);
  });

  testWidgets('auto dates off: completing sends no date', (tester) async {
    final prefs = await _prefsBloc((p) =>
        p.copyWith(general: p.general.copyWith(autoAddStartEndDate: false)));
    final json = completedAnimeJson();
    (json['my_list_status'] as Map)
      ..['status'] = 'watching'
      ..remove('finish_date');
    final service = _FakeService(json, isAnime: true);
    await _pump(tester, service, prefs: prefs);

    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('edit-status-row')),
      matching: find.byTooltip('Completed'),
    ));
    await tester.pumpAndSettle();
    expect(service.patches, isEmpty);
    await tester.tap(find.byKey(const ValueKey('edit-save')));
    await tester.pumpAndSettle();
    expect(service.patches.single.status, 'completed');
    expect(service.patches.single.finishDate, isNull);
  });

  testWidgets('unlisted title opens full sheet with default status ready to Save',
      (tester) async {
    final prefs = await _prefsBloc((p) => p.copyWith(
        content: p.content.copyWith(defaultAnimeAddStatus: 'plan_to_watch')));
    final json = completedAnimeJson()..remove('my_list_status');
    final service = _FakeService(json, isAnime: true);
    await _pump(tester, service, prefs: prefs);

    expect(find.text('Add to List'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('edit-save')),
        matching: find.text('Add'),
      ),
      findsOneWidget,
    );
    expect(find.text('Save'), findsNothing);
    expect(find.byKey(const ValueKey('edit-delete')), findsNothing);
    expect(find.text('Plan to watch'), findsOneWidget);
    expect(find.text('Tap or drag'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('edit-save')));
    await tester.pumpAndSettle();
    expect(service.patches.single.status, 'plan_to_watch');
    expect(find.text('Plan to watch'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('score block bar supports tap, clear and Cancel discards edits',
      (tester) async {
    final service = _FakeService(completedAnimeJson(), isAnime: true);
    await _pump(tester, service);

    await tester.tap(find.byKey(const ValueKey('edit-score-cell-5')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('edit-score-value'))).data,
      '5',
    );
    expect(service.patches, isEmpty);

    // Vertical drag across the score bar (e.g. scrolling the sheet) must not
    // accidentally overwrite the score.
    await tester.drag(
      find.byKey(const ValueKey('edit-score-cell-2')),
      const Offset(0, 80),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('edit-score-value'))).data,
      '5',
    );

    await tester.tap(find.byKey(const ValueKey('edit-score-clear')));
    await tester.pumpAndSettle();
    expect(find.text('Tap or drag'), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-score-value')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('edit-cancel')));
    await tester.pumpAndSettle();
    expect(service.patches, isEmpty);
  });

  testWidgets('Rewatches trigger is hidden for non-Completed statuses',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final watchingJson = completedAnimeJson();
    (watchingJson['my_list_status'] as Map)['status'] = 'watching';
    final watchingService = _FakeService(watchingJson, isAnime: true);
    await _pump(tester, watchingService);

    expect(find.byKey(const ValueKey('edit-start-date')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-finish-date')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-rewatch-trigger')), findsNothing);
  });

  testWidgets('Note opens in-sheet and predictive back returns to the main sheet',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final service = _FakeService(completedAnimeJson(), isAnime: true);
    await _pump(tester, service);
    await _openAdvanced(tester);

    await tester.tap(find.byKey(const ValueKey('edit-comments')));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byKey(const ValueKey('edit-note-view')), findsOneWidget);
    final noteBoxFinder = find.byKey(const ValueKey('edit-note-input-box'));
    expect(noteBoxFinder, findsOneWidget);
    final noteBoxDecoration =
        tester.widget<Container>(noteBoxFinder).decoration as BoxDecoration?;
    expect(noteBoxDecoration?.color, isNotNull);
    final editorFinder = find.byKey(const ValueKey('edit-note-editor'));
    expect(editorFinder, findsOneWidget);
    final editorWidget = tester.widget<TextField>(editorFinder);
    expect(editorWidget.autofocus, isFalse);
    expect(editorWidget.decoration?.border, InputBorder.none);
    expect(editorWidget.decoration?.filled, isFalse);
    expect(find.byIcon(Icons.notes_rounded), findsOneWidget);
    await tester.enterText(
      editorFinder,
      'Updated in-sheet note',
    );
    await tester.pump();

    // Predictive back intercepts route pop and returns to main sheet.
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    await nav.maybePop();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('edit-main-view')), findsOneWidget);
    expect(find.text('Updated in-sheet note'), findsOneWidget);
  });

  testWidgets('rewatch toggle is active for Completed and clears on status change',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final completedJson = completedAnimeJson();
    (completedJson['my_list_status'] as Map)['is_rewatching'] = true;
    final completedService = _FakeService(completedJson, isAnime: true);
    await _pump(tester, completedService);

    expect(find.text('Rewatching'), findsOneWidget);

    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('edit-status-row')),
      matching: find.byTooltip('Watching'),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-save')));
    await tester.pumpAndSettle();
    expect(completedService.patches.single.status, 'watching');
    expect(completedService.patches.single.isRepeating, isFalse);
  });

  testWidgets(
      'Rewatches in-sheet shows inline progress stepper and Finish rewatch (+1) when rewatching',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final service = _FakeService(completedAnimeJson(), isAnime: true);
    await _pump(tester, service);

    await tester.tap(find.byKey(const ValueKey('edit-rewatch-trigger')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('edit-rewatch-view')), findsOneWidget);
    // Not rewatching yet: inline progress & Finish button stay collapsed.
    expect(find.byKey(const ValueKey('edit-finish-repeat')), findsNothing);

    // Turn Rewatching ON -> resets progress to 0 and reveals inline stepper + Finish button.
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('edit-rewatch-progress')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-finish-repeat')), findsOneWidget);

    // Step rewatch progress inline (+1 episode).
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('edit-rewatch-progress')),
      matching: find.byTooltip('Increase'),
    ));
    await tester.pump();
    final progressField = tester.widget<TextField>(find.descendant(
      of: find.byKey(const ValueKey('edit-rewatch-progress')),
      matching: find.byType(TextField),
    ));
    expect(progressField.controller?.text, '1');

    // One-tap Finish rewatch (+1): turns off rewatching, increments count 2 -> 3, restores 64 eps.
    await tester.tap(find.byKey(const ValueKey('edit-finish-repeat')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('edit-finish-repeat')), findsNothing);
    final timesField = tester.widget<TextField>(find.descendant(
      of: find.byKey(const ValueKey('edit-times-repeated')),
      matching: find.byType(TextField),
    ));
    expect(timesField.controller?.text, '3');

    await tester.tap(find.byKey(const ValueKey('edit-save')));
    await tester.pumpAndSettle();
    expect(service.patches.single.timesRepeated, 3);
    expect(service.patches.single.isRepeating, isNull);
    expect(service.patches.single.progress, isNull);
  });

  testWidgets('a load error shows a retry, never an endless spinner',
      (tester) async {
    final service = _FakeService(completedAnimeJson(), isAnime: true)
      ..loadError = const EntryLoadFailed('HTTP 500');
    await _pump(tester, service);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text("Couldn't load your list entry."), findsOneWidget);

    service.loadError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(service.loads, 2);
    expect(find.text('Completed'), findsOneWidget);
  });

  testWidgets('an expired MAL session says so', (tester) async {
    final service = _FakeService(completedAnimeJson(), isAnime: true)
      ..loadError = const MalSessionExpired();
    await _pump(tester, service);
    expect(find.textContaining('session has expired'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a write on a dead session switches to the expired state',
      (tester) async {
    final service = _FakeService(completedAnimeJson(), isAnime: true);
    await _pump(tester, service);
    service.updateError = const MalSessionExpired();
    await tester.tap(find.byKey(const ValueKey('edit-score-cell-5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('session has expired'), findsWidgets);
  });

  testWidgets('another tracker selected: explains instead of loading',
      (tester) async {
    final service = _FakeService(completedAnimeJson(), isAnime: true)
      ..editable = false;
    await _pump(tester, service);
    expect(service.loads, 0);
    expect(find.textContaining('MyAnimeList account'), findsOneWidget);
  });

  testWidgets('the private note is shown with the preference and saved',
      (tester) async {
    final prefs = await _prefsBloc(
        (p) => p.copyWith(content: p.content.copyWith(showPrivateNotes: true)));
    final notes = PrivateNotesStore();
    await notes.write(5114, 'anime', 'Watch the dub');
    final service = _FakeService(completedAnimeJson(), isAnime: true);
    await _pump(tester, service, prefs: prefs, notes: notes);
    await _openAdvanced(tester);

    final card = find.byKey(const ValueKey('edit-private-note'));
    await tester.ensureVisible(card);
    expect(find.text('Watch the dub'), findsOneWidget);
    await tester.tap(card);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    final editor = find.byKey(const ValueKey('edit-private-note-editor'));
    expect(editor, findsOneWidget);
    await tester.enterText(editor, 'Watch the sub');
    await tester.tap(find.byKey(const ValueKey('edit-private-note-done')));
    await tester.pumpAndSettle();
    expect(await notes.read(5114, 'anime'), 'Watch the sub');
  });

  testWidgets('no private note without the preference', (tester) async {
    final service = _FakeService(completedAnimeJson(), isAnime: true);
    await _pump(tester, service);
    await _openAdvanced(tester);
    expect(find.byKey(const ValueKey('edit-private-note')), findsNothing);
  });

  testWidgets('inline Tags editor adds and removes chips and saves patch',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final service = _FakeService(completedAnimeJson(), isAnime: true);
    await _pump(tester, service);

    await _openAdvanced(tester);
    expect(find.text('2/20'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('edit-tags-input')),
      'classic',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('edit-tags-add')));
    await tester.pumpAndSettle();
    expect(find.text('classic'), findsOneWidget);
    expect(find.text('3/20'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('edit-tag-remove-0')));
    await tester.pumpAndSettle();
    expect(find.text('shounen'), findsNothing);
    expect(find.text('2/20'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('edit-save')));
    await tester.pumpAndSettle();
    expect(service.patches.single.tags, 'Tom & Jerry,classic');
  });

  testWidgets('date picker dialog has Clear button inside and clears date',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final service = _FakeService(completedAnimeJson(), isAnime: true);
    await _pump(tester, service);

    await tester.tap(find.byKey(const ValueKey('edit-start-date')));
    await tester.pumpAndSettle();

    final clearBtn = find.byKey(const ValueKey('edit-date-clear'));
    expect(clearBtn, findsOneWidget);
    await tester.tap(clearBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-save')));
    await tester.pumpAndSettle();

    expect(service.patches.single.clearStartDate, isTrue);
  });

  testWidgets('the sheet is fully French in French', (tester) async {
    final service = _FakeService(completedAnimeJson(), isAnime: true);
    await _pump(tester, service, locale: const Locale('fr', 'FR'));
    await tester.tap(find.byKey(const ValueKey('edit-handle')));
    await tester.pumpAndSettle();
    expect(find.text('Terminé'), findsWidgets);
    expect(find.text('sur 64'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('edit-score')),
        matching: find.text(S.current.Score),
      ),
      findsOneWidget,
    );
    expect(find.text('Revisionnages'), findsOneWidget);
    for (final english in [
      'Completed',
      'More options',
      'Fewer options',
      'Rewatch',
      'Your score',
      'Rewatches',
      'of 64',
      'Episodes',
    ]) {
      expect(find.text(english), findsNothing, reason: english);
    }
    await S.load(const Locale('en'));
  });

  testWidgets('rewatching badge omits icon and toggling resets/restores episodes',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final service = _FakeService(completedAnimeJson(), isAnime: true);
    await _pump(tester, service);

    await tester.tap(find.byKey(const ValueKey('edit-rewatch-trigger')));
    await tester.pumpAndSettle();

    // Toggling Rewatching ON resets episodes from 64 to 0.
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-subview-back')));
    await tester.pumpAndSettle();
    expect(find.text('Rewatching'), findsOneWidget);
    expect(find.byIcon(Icons.replay_rounded), findsNothing);
    final epField = tester.widget<TextField>(find.descendant(
      of: find.byKey(const ValueKey('edit-progress')),
      matching: find.byType(TextField),
    ));
    expect(epField.controller!.text, '0');

    // Toggling Rewatching OFF restores the completed 64 episodes.
    await tester.tap(find.byKey(const ValueKey('edit-rewatch-trigger')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-subview-back')));
    await tester.pumpAndSettle();
    expect(epField.controller!.text, '64');
  });

  testWidgets('modal Quick Edit saves optimistically and rolls back on failure',
      (tester) async {
    await S.load(const Locale('en'));
    final gate = Completer<void>();
    final service = _FakeService(completedAnimeJson(), isAnime: true)
      ..updateGate = gate
      ..updateError = Exception('offline');
    var dismissed = 0;
    var rolledBack = 0;
    Object? optimisticStatus;

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          child: ContentEditWidget(
            id: 5114,
            category: 'anime',
            service: service,
            clock: () => _now,
            onDismiss: () => dismissed++,
            onListStatusChange: (s) => optimisticStatus = s,
            onSaveRollback: () => rolledBack++,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('edit-score-cell-7')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('edit-save')));
    await tester.pump();

    // Sheet dismissed immediately without waiting for network commit.
    expect(dismissed, 1);
    expect(optimisticStatus, isNotNull);
    expect(rolledBack, 0);

    // Network commit fails -> rollback callback fires cleanly.
    gate.complete();
    await tester.pumpAndSettle();
    expect(rolledBack, 1);
  });

  testWidgets('delete uses inline "Tap again to remove" confirmation with timeout',
      (tester) async {
    final service = _FakeService(completedAnimeJson(), isAnime: true);
    await _pump(tester, service);

    final deleteBtn = find.byKey(const ValueKey('edit-delete'));
    expect(find.text('Delete from List'), findsOneWidget);
    expect(find.text('Tap again to remove'), findsNothing);

    // First tap arms the button inline without opening an AlertDialog.
    await tester.tap(deleteBtn);
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Tap again to remove'), findsOneWidget);
    expect(service.deletes, 0);

    // After timeout, button disarms back to "Delete from List".
    await tester.pump(const Duration(milliseconds: 3600));
    expect(find.text('Delete from List'), findsOneWidget);
    expect(find.text('Tap again to remove'), findsNothing);
    expect(service.deletes, 0);

    // Tap twice within timeout -> deletes immediately with no dialog.
    await tester.tap(deleteBtn);
    await tester.pump();
    expect(find.text('Tap again to remove'), findsOneWidget);
    await tester.tap(deleteBtn);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(service.deletes, 1);
  });

  testWidgets('modal Quick Edit deletes optimistically and rolls back on failure',
      (tester) async {
    await S.load(const Locale('en'));
    final gate = Completer<void>();
    final service = _FakeService(completedAnimeJson(), isAnime: true)
      ..deleteGate = gate
      ..deleteError = Exception('offline');
    var dismissed = 0;
    var deleted = 0;
    var rolledBack = 0;

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          child: ContentEditWidget(
            id: 5114,
            category: 'anime',
            service: service,
            clock: () => _now,
            onDismiss: () => dismissed++,
            onDelete: () => deleted++,
            onDeleteRollback: () => rolledBack++,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final deleteBtn = find.byKey(const ValueKey('edit-delete'));
    await tester.tap(deleteBtn);
    await tester.pump();
    expect(find.text('Tap again to remove'), findsOneWidget);
    expect(dismissed, 0);

    await tester.tap(deleteBtn);
    await tester.pump();

    // Sheet closes and notifies caller immediately without waiting for network.
    expect(dismissed, 1);
    expect(deleted, 1);
    expect(rolledBack, 0);

    // Network delete fails -> rollback fires.
    gate.complete();
    await tester.pumpAndSettle();
    expect(rolledBack, 1);
  });
}
