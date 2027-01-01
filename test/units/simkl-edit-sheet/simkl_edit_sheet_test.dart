import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/apps/simkl/simkl_preferences_page.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/user/Simkl/simkl_quick_add.dart';
import 'package:mywatchlist/widgets/Simkl/edit/simkl_entry_actions.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_edit_sheet.dart';
import 'package:mywatchlist/widgets/common/tracker_add_status.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

/// One request the fake Simkl server saw.
class _Seen {
  final String method;
  final String path;
  final Object? body;
  _Seen(this.method, this.path, this.body);
}

/// A Simkl client that never leaves the test: [status] is the HTTP status of every answer.
class _FakeSimkl {
  _FakeSimkl([this.status = 200]);

  final int status;
  final List<_Seen> seen = [];

  late final SimklClient client = SimklClient(
    auth: (send, {idempotent}) async => send(
      MockClient((r) async {
        seen.add(_Seen(r.method, r.url.path, r.body.isEmpty ? null : jsonDecode(r.body)));
        return http.Response(jsonEncode({}), status, headers: {'content-type': 'application/json'});
      }),
      'test-token',
    ),
    publicGet: (uri, headers) async {
      seen.add(_Seen('GET', uri.path, null));
      return http.Response(jsonEncode({}), status);
    },
    clientId: () => 'client-id',
  );

  List<String> get paths => [for (final s in seen) s.path];

  Map item(int i) {
    final body = seen[i].body as Map;
    return (body.values.first as List).first as Map;
  }

  SimklListService service([SimklKind kind = SimklKind.anime]) =>
      SimklListService(kind: kind, client: client, owner: () => 'me');
}

const _show = ListEntryView(
  id: 9,
  category: 'anime',
  title: 'My show',
  status: ListEntryStatus.current,
  progress: 3,
  total: 12,
  releaseState: ReleaseState.finished,
);

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TrackerAddStatus.resetAll();
    SimklQuickAdd.reset();
  });

  Future<void> pumpHost(WidgetTester tester, Future<void> Function(BuildContext context) onOpen) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(onPressed: () => onOpen(context), child: const Text('open')),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // A direct add draws no frame while it waits (the client's app version lookup times out
    // after 2 s in tests): let it finish.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  /// Opens the sheet of [entry]; the returned getter gives what the sheet answered once closed.
  Future<ListEditResult? Function()> openSheet(
    WidgetTester tester,
    _FakeSimkl fake,
    ListEntryView entry, {
    SimklKind kind = SimklKind.anime,
  }) async {
    ListEditResult? result;
    await pumpHost(tester, (context) async {
      result = await showSimklEditSheet(context, entry, service: fake.service(kind));
    });
    return () => result;
  }

  FilledButton saveButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byKey(const ValueKey('simkl-edit-save')));

  group('the Simkl edit sheet (MAL Quick Edit layout)', () {
    testWidgets('has the Quick Edit header, status circles, episodes, score and delete', (tester) async {
      final fake = _FakeSimkl();
      await openSheet(tester, fake, _show);
      expect(find.byKey(const ValueKey('simkl-edit-handle')), findsOneWidget);
      expect(find.byKey(const ValueKey('simkl-edit-cancel')), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
      for (final s in ListEntryStatus.values) {
        expect(find.byKey(ValueKey('simkl-edit-status-${s.name}')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('simkl-edit-progress')), findsOneWidget);
      expect(find.text('/12'), findsOneWidget);
      expect(find.byKey(const ValueKey('simkl-edit-score-cell-10')), findsOneWidget);
      expect(find.byKey(const ValueKey('simkl-edit-delete')), findsOneWidget);
      expect(fake.seen, isEmpty, reason: 'opening the sheet asks nothing');
    });

    testWidgets('Save stays off until something changes, then sends only the episodes', (tester) async {
      final fake = _FakeSimkl();
      final result = await openSheet(tester, fake, _show);
      expect(saveButton(tester).onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('simkl-edit-plus')));
      await tester.pump();
      expect(find.widgetWithText(TextField, '4'), findsOneWidget);
      expect(saveButton(tester).onPressed, isNotNull);

      await tester.tap(find.byKey(const ValueKey('simkl-edit-save')));
      await tester.pumpAndSettle();
      expect(fake.paths, ['/sync/history']);
      expect(find.byKey(const ValueKey('simkl-edit-save')), findsNothing, reason: 'the sheet closed');
      final saved = result();
      expect(saved, isA<ListEditUpdated>());
      expect((saved as ListEditUpdated).entry.progress, 4);
    });

    testWidgets('episodes go first, then the status and the score in one call', (tester) async {
      final fake = _FakeSimkl();
      final result = await openSheet(tester, fake, _show);
      await tester.tap(find.byKey(const ValueKey('simkl-edit-plus')));
      await tester.tap(find.byKey(const ValueKey('simkl-edit-status-dropped')));
      await tester.tap(find.byKey(const ValueKey('simkl-edit-score-cell-8')));
      await tester.pump();
      expect(find.byKey(const ValueKey('simkl-edit-score-value')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('simkl-edit-save')));
      await tester.pumpAndSettle();
      expect(fake.paths, ['/sync/history', '/sync/add-to-list']);
      expect(fake.item(1)['to'], 'dropped');
      expect(fake.item(1)['rating'], 8);
      final saved = (result()) as ListEditUpdated;
      expect(saved.entry.status, ListEntryStatus.dropped);
      expect(saved.entry.score, 8);
    });

    testWidgets('the last episode of a finished planned show completes it', (tester) async {
      final fake = _FakeSimkl();
      const planned = ListEntryView(
          id: 3, category: 'anime', title: 'P', status: ListEntryStatus.planned, progress: 11, total: 12,
          releaseState: ReleaseState.finished);
      await openSheet(tester, fake, planned);
      await tester.tap(find.byKey(const ValueKey('simkl-edit-plus')));
      await tester.pumpAndSettle();
      expect(find.text('Completed'), findsWidgets);
      final plus = tester.widget<InkWell>(find.byKey(const ValueKey('simkl-edit-plus')));
      expect(plus.onTap, isNull, reason: 'the known total is the maximum');
    });

    testWidgets('a failed save stays open with the reason', (tester) async {
      final fake = _FakeSimkl(500);
      await openSheet(tester, fake, _show);
      await tester.tap(find.byKey(const ValueKey('simkl-edit-plus')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('simkl-edit-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('simkl-edit-error')), findsOneWidget);
      expect(find.textContaining("Couldn't save"), findsOneWidget);
      expect(find.byKey(const ValueKey('simkl-edit-save')), findsOneWidget);
    });

    testWidgets('removing asks for a second tap', (tester) async {
      final fake = _FakeSimkl();
      final result = await openSheet(tester, fake, _show);
      await tester.tap(find.byKey(const ValueKey('simkl-edit-delete')));
      await tester.pump();
      expect(fake.seen, isEmpty);
      expect(find.text('Tap again to remove'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('simkl-edit-delete')));
      await tester.pumpAndSettle();
      expect(fake.paths, ['/sync/remove-from-list']);
      expect(result(), isA<ListEditRemoved>());
    });

    testWidgets('Cancel closes with nothing changed', (tester) async {
      final fake = _FakeSimkl();
      final result = await openSheet(tester, fake, _show);
      await tester.tap(find.byKey(const ValueKey('simkl-edit-cancel')));
      await tester.pumpAndSettle();
      expect(result(), isA<ListEditUnchanged>());
      expect(fake.seen, isEmpty);
    });

    testWidgets('a title off the list opens on the Simkl add status; Add creates it', (tester) async {
      TrackerAddStatus.notifier(AccountType.simkl, anime: true).value = ListEntryStatus.current;
      final fake = _FakeSimkl();
      await openSheet(tester, fake, const ListEntryView(id: 5, category: 'anime', title: 'New one'));
      expect(find.byKey(const ValueKey('simkl-edit-delete')), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Add'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('simkl-edit-save')));
      await tester.pumpAndSettle();
      expect(fake.paths, ['/sync/add-to-list']);
      expect(fake.item(0)['to'], 'watching');
    });

    testWidgets('a movie has no episodes and three statuses', (tester) async {
      TrackerAddStatus.notifier(AccountType.simkl, anime: true).value = ListEntryStatus.current;
      final fake = _FakeSimkl();
      await openSheet(tester, fake, const ListEntryView(id: 7, category: 'movie', title: 'Film', total: 1),
              kind: SimklKind.movie);
      expect(find.byKey(const ValueKey('simkl-edit-progress')), findsNothing);
      expect(find.byKey(const ValueKey('simkl-edit-status-current')), findsNothing);
      expect(find.byKey(const ValueKey('simkl-edit-status-onHold')), findsNothing);
      for (final s in simklMovieStatuses) {
        expect(find.byKey(ValueKey('simkl-edit-status-${s.name}')), findsOneWidget);
      }
      // "Watching" does not exist for movies: the sheet opens on Plan to watch.
      await tester.tap(find.byKey(const ValueKey('simkl-edit-save')));
      await tester.pumpAndSettle();
      expect(fake.paths, ['/sync/add-to-list']);
      expect(fake.item(0)['to'], 'plantowatch');
    });
  });

  group('"+" follows Simkl\'s own Add to list action', () {
    testWidgets('direct: one add with the Simkl add status, no sheet', (tester) async {
      TrackerAddStatus.notifier(AccountType.simkl, anime: true).value = ListEntryStatus.completed;
      final fake = _FakeSimkl();
      ListEditResult? result;
      await pumpHost(tester, (context) async {
        result = await simklAddOrEdit(context, const ListEntryView(id: 5, category: 'anime', title: 'N'),
            service: fake.service());
      });
      expect(find.byKey(const ValueKey('simkl-edit-save')), findsNothing);
      expect(fake.paths, ['/sync/add-to-list']);
      expect(fake.item(0)['to'], 'completed');
      expect((result as ListEditUpdated).entry.status, ListEntryStatus.completed);
    });

    testWidgets('open sheet: the sheet opens and nothing is sent', (tester) async {
      SharedPreferences.setMockInitialValues({SimklQuickAdd.prefKey: 'openSheet'});
      final fake = _FakeSimkl();
      await pumpHost(tester, (context) async {
        await simklAddOrEdit(context, const ListEntryView(id: 5, category: 'anime', title: 'N'),
            service: fake.service());
      });
      expect(find.byKey(const ValueKey('simkl-edit-save')), findsOneWidget);
      expect(fake.seen, isEmpty);
    });

    testWidgets('a title on the list always opens the sheet', (tester) async {
      final fake = _FakeSimkl();
      await pumpHost(tester, (context) async {
        await simklAddOrEdit(context, _show, service: fake.service());
      });
      expect(find.byKey(const ValueKey('simkl-edit-save')), findsOneWidget);
      expect(fake.seen, isEmpty);
    });

    testWidgets('a failed direct add says so', (tester) async {
      final fake = _FakeSimkl(500);
      ListEditResult? result;
      await pumpHost(tester, (context) async {
        result = await simklAddOrEdit(context, const ListEntryView(id: 5, category: 'anime', title: 'N'),
            service: fake.service());
      });
      expect(result, isA<ListEditUnchanged>());
      expect(find.textContaining("Couldn't save"), findsOneWidget);
    });

    test('the cards send an unlisted "+" to onQuickAdd, a listed one and long press to onEdit', () {
      void edit(ListEntryView _) {}
      void add(ListEntryView _) {}
      final actions = SimklEntryActions(
        onOpen: (_) {},
        onEdit: edit,
        onQuickAdd: add,
        onStep: null,
        canStep: (_) => false,
        busy: EntryActions.idleBusy,
      );
      expect(actions.primaryStatusAction(const ListEntryView(id: 1, category: 'anime', title: 'T')), add);
      expect(actions.primaryStatusAction(_show), edit);
    });
  });

  group('the Simkl setting', () {
    test('is saved under its own key and read back', () async {
      expect(await SimklQuickAdd.load(), SimklQuickAddAction.addToList);
      SimklQuickAdd.set(SimklQuickAddAction.openSheet);
      await Future<void>.delayed(Duration.zero);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('simkl_quick_add_action'), 'openSheet');
      SimklQuickAdd.reset();
      expect(await SimklQuickAdd.load(), SimklQuickAddAction.openSheet);
    });

    testWidgets('the settings row picks it with the shared select sheet', (tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.delegate.supportedLocales,
        home: const Scaffold(body: SimklQuickAddTile()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Add to list action'), findsOneWidget);
      expect(find.text('Add to list'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('simkl-quick-add-action')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open edit sheet').last);
      await tester.pumpAndSettle();
      expect(SimklQuickAdd.current, SimklQuickAddAction.openSheet);
      expect(find.text('Open edit sheet'), findsOneWidget);
    });
  });
}
