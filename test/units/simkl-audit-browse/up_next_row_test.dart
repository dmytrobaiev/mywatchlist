import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/widgets/Simkl/home/simkl_home_sections.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Fake signed-in Simkl that records every write. Never touches a real account.
class _Writes extends http.BaseClient {
  final List<(String, Object?)> posts = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.method == 'POST' && request is http.Request) {
      posts.add((request.url.path, jsonDecode(request.body)));
    }
    return http.StreamedResponse(Stream.value(utf8.encode('{}')), 200,
        headers: {'content-type': 'application/json'});
  }
}

ListEntryView _entry(int id, int progress, DateTime at, {int total = 24}) => ListEntryView(
      id: id,
      category: 'anime',
      title: 'Title $id',
      status: ListEntryStatus.current,
      progress: progress,
      total: total,
      updatedAt: at,
    );

List<SimklEpisode> _episodes(DateTime unaired) => [
      for (var n = 1; n <= 4; n++)
        SimklEpisode(title: 'E$n', season: 1, number: n, date: n <= 3 ? DateTime.utc(2020) : unaired),
    ];

void main() {
  late _Writes writes;
  final t0 = DateTime.utc(2026, 12, 1);

  setUpAll(() async {
    await LanguageBloc.apply('en');
    await initializeDateFormatting();
  });

  setUp(() {
    writes = _Writes();
    final client = SimklClient(
      auth: (send, {idempotent}) async => send(writes, 'token'),
      clientId: () => 'cid',
      appVersion: () async => '1.0.0',
    );
    final unaired = DateTime.now().toUtc().add(const Duration(days: 3));
    for (final k in [SimklKind.anime, SimklKind.tv]) {
      SimklListService.setFor(
        k,
        SimklListService(kind: k, client: client, owner: () => 'me', episodes: (_) async => _episodes(unaired)),
      );
    }
    SimklDetailService.instance = SimklDetailService(
      client: SimklClient(
        auth: (send, {idempotent}) async => null,
        publicGet: (uri, headers) async => http.Response(
          jsonEncode([
            for (final e in _episodes(unaired))
              {'title': e.title, 'season': e.season, 'episode': e.number, 'date': e.date!.toIso8601String()},
          ]),
          200,
          headers: {'content-type': 'application/json'},
        ),
        clientId: () => 'cid',
      ),
    );
  });

  Future<void> pumpRow(WidgetTester tester, Widget row) =>
      tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(height: 260, child: row)))));

  List<Object?> postedEpisodes() => [
        for (final (_, body) in writes.posts)
          for (final show in (body as Map)['shows'] as List)
            for (final e in (show as Map)['episodes'] as List) (e as Map)['number'],
      ];

  testWidgets('a refresh drops the local mark: the tick writes the episode after the new progress', (tester) async {
    await pumpRow(tester, simklUpNextRowForTest([_entry(1, 4, t0)], kinds: const {1: SimklKind.anime}));
    await tester.tap(find.byIcon(Icons.check_rounded));
    await tester.pumpAndSettle();
    expect(writes.posts.map((p) => p.$1), ['/sync/history']);
    expect(postedEpisodes(), [5]);

    // Watched up to 7 elsewhere, then a pull to refresh brings the new list.
    await pumpRow(
      tester,
      simklUpNextRowForTest([_entry(1, 7, t0.add(const Duration(days: 20)))], kinds: const {1: SimklKind.anime}),
    );
    await tester.tap(find.byIcon(Icons.check_rounded));
    await tester.pumpAndSettle();
    expect(writes.posts, hasLength(2));
    expect(postedEpisodes(), [5, 8]);
  });

  testWidgets('an answer older than the mark keeps it: nothing is written twice', (tester) async {
    await pumpRow(tester, simklUpNextRowForTest([_entry(1, 4, t0)], kinds: const {1: SimklKind.anime}));
    await tester.tap(find.byIcon(Icons.check_rounded));
    await tester.pumpAndSettle();
    // A load started before the mark lands with the old progress.
    await pumpRow(tester, simklUpNextRowForTest([_entry(1, 4, t0)], kinds: const {1: SimklKind.anime}));
    await tester.tap(find.byIcon(Icons.check_rounded));
    await tester.pumpAndSettle();
    expect(postedEpisodes(), [5, 6]);
  });

  testWidgets('a show keeps its S/E label after a mark, and an unaired next episode cannot be marked', (tester) async {
    final ep3 = const SimklEpisode(title: 'E3', season: 1, number: 3);
    await pumpRow(
      tester,
      simklUpNextRowForTest([_entry(9, 2, t0)], kinds: const {9: SimklKind.tv}, nextEpisodes: {9: ep3}),
    );
    expect(find.text('S1E3'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.check_rounded));
    await tester.pumpAndSettle();
    expect(writes.posts, hasLength(1));
    // Episode 4 airs in three days: its label and countdown show, the tick is gone.
    expect(find.textContaining('S1E4'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
  });

  test('the episode lists are asked only for shows Simkl does not name the next episode of', () async {
    final asked = <int>[];
    final shown = [_entry(1, 0, t0), _entry(2, 1, t0), _entry(3, 2, t0)];
    final codes = await simklUpNextEpisodes(
      shown,
      nextToWatch: (id) => id == 1 ? const SimklNextToWatch(season: 1, episode: 1) : null,
      episodes: (id) async {
        asked.add(id);
        if (id == 3) throw StateError('offline');
        return _episodes(DateTime.utc(2030));
      },
    );
    expect(asked, unorderedEquals([2, 3]));
    expect(codes.keys, [2]);
    expect(codes[2]!.number, 2);
  });

  test('a local mark survives only an answer older than it', () {
    final mark = _entry(1, 5, t0);
    expect(simklKeepsLocalMark(mark, null), isFalse);
    expect(simklKeepsLocalMark(mark, _entry(1, 7, t0.add(const Duration(days: 1)))), isFalse);
    expect(simklKeepsLocalMark(mark, _entry(1, 5, t0)), isFalse);
    expect(simklKeepsLocalMark(mark, _entry(1, 4, t0.subtract(const Duration(days: 1)))), isTrue);
    expect(simklKeepsLocalMark(mark, _entry(1, 3, t0.add(const Duration(days: 1)))), isFalse);
  });
}
