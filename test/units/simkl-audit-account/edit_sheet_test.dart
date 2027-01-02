import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/user/Simkl/simkl_quick_add.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_edit_sheet.dart';
import 'package:mywatchlist/widgets/common/tracker_add_status.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

/// A Simkl client that never leaves the test; [fail] paths answer 500 while they are in it.
class _Fake {
  final Set<String> fail = {};
  final List<(String, Object?)> seen = [];

  late final SimklClient client = SimklClient(
    auth: (send, {idempotent}) async => send(
      MockClient((r) async {
        seen.add((r.url.path, r.body.isEmpty ? null : jsonDecode(r.body)));
        final status = fail.contains(r.url.path) ? 500 : 200;
        return http.Response(jsonEncode({}), status, headers: {'content-type': 'application/json'});
      }),
      'test-token',
    ),
    publicGet: (uri, headers) async => http.Response('{}', 200),
    clientId: () => 'client-id',
  );

  List<String> get paths => [for (final s in seen) s.$1];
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

  Future<ListEditResult? Function()> open(WidgetTester tester, _Fake fake, ListEntryView entry) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    ListEditResult? result;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showSimklEditSheet(context, entry,
                service: SimklListService(client: fake.client, owner: () => 'me')),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return () => result;
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('simkl-edit-save')));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  group('edit sheet, a save that fails halfway (M1)', () {
    testWidgets('a retry sends only what is left, never the episodes again', (tester) async {
      final fake = _Fake()..fail.add('/sync/add-to-list');
      final result = await open(tester, fake, _show);
      await tester.tap(find.byKey(const ValueKey('simkl-edit-plus')));
      await tester.tap(find.byKey(const ValueKey('simkl-edit-status-dropped')));
      await tester.pump();
      await save(tester);
      expect(fake.paths, ['/sync/history', '/sync/add-to-list']);
      expect(find.byKey(const ValueKey('simkl-edit-error')), findsOneWidget);

      fake.fail.clear();
      await save(tester);
      expect(fake.paths, ['/sync/history', '/sync/add-to-list', '/sync/add-to-list'],
          reason: 'the history write is sent once');
      final saved = result() as ListEditUpdated;
      expect(saved.entry.progress, 4);
      expect(saved.entry.status, ListEntryStatus.dropped);
    });

    testWidgets('Cancel then reports what Simkl already has', (tester) async {
      final fake = _Fake()..fail.add('/sync/add-to-list');
      final result = await open(tester, fake, _show);
      await tester.tap(find.byKey(const ValueKey('simkl-edit-plus')));
      await tester.tap(find.byKey(const ValueKey('simkl-edit-status-dropped')));
      await tester.pump();
      await save(tester);
      await tester.tap(find.byKey(const ValueKey('simkl-edit-cancel')));
      await tester.pumpAndSettle();
      final closed = result();
      expect(closed, isA<ListEditUpdated>());
      expect((closed as ListEditUpdated).entry.progress, 4);
      expect(closed.entry.status, ListEntryStatus.current);
      expect(fake.paths, ['/sync/history', '/sync/add-to-list'], reason: 'Cancel writes nothing');
    });

    testWidgets('Cancel with nothing saved is still unchanged', (tester) async {
      final fake = _Fake();
      final result = await open(tester, fake, _show);
      await tester.tap(find.byKey(const ValueKey('simkl-edit-cancel')));
      await tester.pumpAndSettle();
      expect(result(), isA<ListEditUnchanged>());
      expect(fake.seen, isEmpty);
    });
  });

  group('edit sheet, Completed (L3)', () {
    testWidgets('on a finished title it watches the episodes left, in one history write', (tester) async {
      final fake = _Fake();
      final result = await open(tester, fake, _show);
      await tester.tap(find.byKey(const ValueKey('simkl-edit-status-completed')));
      await tester.pump();
      expect(find.widgetWithText(TextField, '12'), findsOneWidget);
      await save(tester);
      expect(fake.paths, ['/sync/history'], reason: 'the history write completes it; no second call');
      final episodes = ((fake.seen.single.$2 as Map)['shows'] as List).first['episodes'] as List;
      expect([for (final e in episodes) e['number']], [for (var n = 4; n <= 12; n++) n]);
      final saved = result() as ListEditUpdated;
      expect(saved.entry.progress, 12);
      expect(saved.entry.status, ListEntryStatus.completed);
    });

    testWidgets('on an airing title it keeps the episodes', (tester) async {
      final fake = _Fake();
      await open(
        tester,
        fake,
        const ListEntryView(id: 9, category: 'anime', title: 'A', status: ListEntryStatus.current, progress: 3,
            total: 12, releaseState: ReleaseState.releasing),
      );
      await tester.tap(find.byKey(const ValueKey('simkl-edit-status-completed')));
      await tester.pump();
      expect(find.widgetWithText(TextField, '3'), findsOneWidget);
      await save(tester);
      expect(fake.paths, ['/sync/add-to-list']);
    });
  });
}
