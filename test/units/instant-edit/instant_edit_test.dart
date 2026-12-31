import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_fab.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/ui/features/library/widgets/contenteditwidget.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_rules.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_sections.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _json({String status = 'watching', int score = 0, int watched = 3}) => {
      'id': 1,
      'title': 'Cowboy Bebop',
      'num_episodes': 26,
      'status': 'finished_airing',
      'my_list_status': {
        'status': status,
        'score': score,
        'num_episodes_watched': watched,
        'is_rewatching': false,
        'updated_at': '2026-10-01T00:00:00+00:00',
      },
    };

/// The tracker: its load answers when the test says so.
class _Service implements ListEntryService {
  _Service(this.answer);

  Map<String, dynamic> answer;
  Completer<void> gate = Completer<void>();
  int loads = 0;
  final patches = <EntryPatch>[];

  @override
  bool get canEdit => true;

  @override
  Future<EditableContent> load(int id, {required bool isAnime}) async {
    loads++;
    await gate.future;
    return EditableContent.fromMalJson(answer, isAnime: isAnime);
  }

  @override
  Future<EntryUpdate> update(int id,
      {required bool isAnime, required EntryPatch patch, ListEntry? previous}) async {
    patches.add(patch);
    final p = previous ?? const ListEntry(status: 'watching');
    final entry = ListEntry(
      status: patch.status ?? p.status,
      score: patch.score ?? p.score,
      progress: patch.progress ?? p.progress,
    );
    return EntryUpdate(entry, entry);
  }

  @override
  Future<void> delete(int id, {required bool isAnime}) async {}
}

Future<void> _pump(WidgetTester tester, _Service service, {EditableContent? initial}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: ContentEditWidget(id: 1, category: 'anime', service: service, initial: initial),
      ),
    ),
  ));
}

void main() {
  setUpAll(() => S.load(const Locale('en')));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('with the page\'s entry the editor opens at once, without the skeleton',
      (tester) async {
    final service = _Service(_json());
    await _pump(tester, service,
        initial: EditableContent.fromMalJson(MalAnime.fromJson(_json()).toJson(), isAnime: true));
    await tester.pump();
    expect(find.byType(EditSkeleton), findsNothing);
    expect(find.text('3'), findsWidgets, reason: 'the episodes of the page');
    expect(service.loads, 1, reason: 'checked quietly behind');
    service.gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(EditSkeleton), findsNothing);
  });

  testWidgets('the quiet check corrects an entry changed elsewhere', (tester) async {
    final service = _Service(_json(watched: 21));
    await _pump(tester, service,
        initial: EditableContent.fromMalJson(_json(watched: 13), isAnime: true));
    await tester.pump();
    String progressText() => tester
        .widget<TextField>(find.descendant(
          of: find.byKey(const ValueKey('edit-progress')),
          matching: find.byType(TextField),
        ))
        .controller!
        .text;
    expect(progressText(), '13');
    service.gate.complete();
    await tester.pumpAndSettle();
    expect(progressText(), '21');
  });

  testWidgets('without the page\'s entry the skeleton shows until the tracker answers',
      (tester) async {
    final service = _Service(_json());
    await _pump(tester, service);
    await tester.pump();
    expect(find.byType(EditSkeleton), findsOneWidget);
    expect(
      find.descendant(of: find.byType(EditSkeleton), matching: find.byType(Divider)),
      findsOneWidget,
    );
    service.gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(EditSkeleton), findsNothing);
  });

  group('edit button', () {
    Future<void> fab(WidgetTester tester, Map<String, dynamic> json) async {
      final data = DetailData(
          id: 1, category: 'anime', content: MalAnime.fromJson(json), state: DetailLoadState.loaded);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(floatingActionButton: buildDetailFab(data: data, editOpen: false, onPressed: () {})),
      ));
    }

    testWidgets('a scored non-completed title shows its status and the score with a star', (tester) async {
      await fab(tester, _json(status: 'watching', score: 8));
      expect(find.text('8'), findsOneWidget);
      expect(find.byIcon(Icons.star_rounded), findsOneWidget);
      expect(find.byIcon(Icons.edit), findsNothing);
    });

    testWidgets('a completed title hides the score in the FAB', (tester) async {
      await fab(tester, _json(status: 'completed', score: 10));
      expect(find.text('10'), findsNothing);
      expect(find.byIcon(Icons.star_rounded), findsNothing);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    });

    testWidgets('an unscored title shows the status icon instead of edit', (tester) async {
      await fab(tester, _json());
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      expect(find.byIcon(Icons.edit), findsNothing);
      expect(find.byIcon(Icons.star_rounded), findsNothing);
    });

    testWidgets('an unlisted title stays collapsed as circular add button', (tester) async {
      final unlisted = _json()..remove('my_list_status');
      await fab(tester, unlisted);
      expect(find.byIcon(Icons.add_rounded), findsOneWidget);
      final fabSize = tester.getSize(find.byType(FloatingActionButton));
      expect(fabSize.width, closeTo(56, 1));
      expect(fabSize.height, closeTo(56, 1));
    });

    testWidgets('opening the edit sheet never swaps the FAB into a close button', (tester) async {
      final data = DetailData(
        id: 1,
        category: 'anime',
        content: MalAnime.fromJson(_json(status: 'watching')),
        state: DetailLoadState.loaded,
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          floatingActionButton: buildDetailFab(data: data, editOpen: true, onPressed: () {}),
        ),
      ));
      expect(find.byIcon(Icons.close), findsNothing);
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    });
  });
}
