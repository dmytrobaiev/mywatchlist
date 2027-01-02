import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_user_list_adapter.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_edit_fields.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_entry_editor.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

// Fakes only: every AniList call is answered in memory, nothing reaches AniList and no
// account is written.

final _now = DateTime.utc(2026, 10, 29, 12);

Map<String, dynamic> _media(int id, {String status = 'FINISHED', Map<String, dynamic>? next}) => {
      'id': id,
      'idMal': 100 + id,
      'type': 'ANIME',
      'format': 'TV',
      'status': status,
      'episodes': 12,
      'duration': 24,
      'genres': ['Drama'],
      'weightedScore': 80,
      'popularity': 10,
      'title': {'romaji': 'Title $id'},
      'nextAiringEpisode': next,
    };

Map<String, dynamic> _row(int id, String status,
        {int progress = 3, Map<String, dynamic>? media, bool hidden = false}) =>
    {
      'id': 900 + id,
      'status': status,
      'scoreRaw': 75,
      'score': 7.5,
      'progress': progress,
      'progressVolumes': 0,
      'repeat': 0,
      'priority': 0,
      'private': false,
      'hiddenFromStatusLists': hidden,
      'notes': '',
      'customLists': const [],
      'advancedScores': const {},
      'updatedAt': 1700000100 + id,
      'createdAt': 1700000000 + id,
      'startedAt': {'year': 2026, 'month': 1, 'day': 2},
      'completedAt': {'year': null, 'month': null, 'day': null},
      'media': media ?? _media(id),
    };

Map<String, dynamic> _options(String format) => {
      'scoreFormat': format,
      'animeList': {
        'customLists': ['Favourites'],
        'advancedScoring': ['Story', 'Visuals'],
        'advancedScoringEnabled': true,
      },
      'mangaList': <String, Object>{},
    };

http.Response _ok(Object data) => http.Response(jsonEncode({'data': data}), 200);

AnilistGraphql _gql(
  List<Map<String, dynamic>> rows, {
  String format = 'POINT_10',
  List<Map<String, dynamic>>? writes,
  Object? Function(Map<String, dynamic> body)? onWrite,
}) =>
    AnilistGraphql(
      sender: (body, {required auth}) async => _ok({
        'MediaListCollection': {
          'hasNextChunk': false,
          'user': {'mediaListOptions': _options(format)},
          'lists': [
            {'entries': rows},
          ],
        },
      }),
      mutationSender: (body, {required auth}) async {
        final decoded = jsonDecode(body) as Map<String, dynamic>;
        writes?.add(decoded);
        final answer = onWrite?.call(decoded);
        if (answer is http.Response) return answer;
        return _ok(answer ?? const {});
      },
    );

AnilistListService _service(AnilistGraphql gql) =>
    AnilistListService(client: gql, owner: () => 'me', titleLang: () => 'ro');

Widget _app(Widget home, {double textScale = 1}) => MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: home,
    );

Future<void> _drain(WidgetTester tester, [int rounds = 4]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Opens the edit sheet of [entry] from a button; answers a getter of what it popped.
Future<AnilistEditResult? Function()> _openEditor(
  WidgetTester tester, {
  required ListEntryView entry,
  required AnilistListEntry? detail,
  required AnilistListOptions options,
  required AnilistListWrite write,
  double textScale = 1,
}) async {
  AnilistEditResult? popped;
  await tester.pumpWidget(_app(
    Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async => popped = await showAnilistEntryEditor(
              context,
              entry: entry,
              detail: detail,
              options: options,
              write: write,
              clock: () => _now,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
    textScale: textScale,
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => popped;
}

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('airing', () {
    test('an AniList row carries its own next episode: no LiveChart for it', () async {
      final at = _now.add(const Duration(days: 2, hours: 3));
      final service = _service(_gql([
        _row(1, 'CURRENT',
            progress: 6,
            media: _media(1, status: 'RELEASING', next: {
              'episode': 8,
              'airingAt': at.millisecondsSinceEpoch ~/ 1000,
            })),
      ]));
      final row = (await service.all('anime')).single;
      expect(row.ownSchedule, isTrue);
      expect(row.upcomingAiring(_now), at);
      expect(row.releasedCount(_now), 7);
      expect(row.unseenCount(_now), 1);
      // An edit keeps the airing of the row.
      final kept = anilistApplyDetail(row, service.detailOf('anime', 1)!);
      expect(kept.ownSchedule, isTrue);
      expect(kept.nextAiringAt, at);
    });
  });

  group('edit sheet', () {
    const entry = ListEntryView(
        id: 1, category: 'anime', title: 'One', status: ListEntryStatus.current, total: 12, progress: 3);

    AnilistListEntry detail() =>
        AnilistListEntry.fromJson(_row(1, 'CURRENT'), category: 'anime', mediaId: 1);

    testWidgets('every score format fits 360 dp, large text included', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final format in AnilistScoreFormat.values) {
        final options = AnilistListOptions.fromJson(_options(format.value), isAnime: true);
        await _openEditor(tester,
            entry: entry,
            detail: detail(),
            options: options,
            write: AnilistListWrite(client: _gql(const [])),
            textScale: 1.3);
        expect(tester.takeException(), isNull, reason: format.value);
        expect(find.byKey(const ValueKey('al-edit-status-REPEATING')), findsOneWidget);
        expect(find.byKey(const ValueKey('al-edit-score')), findsOneWidget);
        switch (format) {
          case AnilistScoreFormat.point10:
            expect(find.byKey(const ValueKey('al-edit-score-blocks')), findsOneWidget);
          case AnilistScoreFormat.point5:
            expect(find.byIcon(Icons.star_rounded), findsWidgets);
          case AnilistScoreFormat.point3:
            expect(find.byKey(const ValueKey('al-edit-score-symbol-3')), findsOneWidget);
          case AnilistScoreFormat.point100:
          case AnilistScoreFormat.point10Decimal:
            expect(
                find.descendant(
                    of: find.byKey(const ValueKey('al-edit-score')),
                    matching: find.byKey(const ValueKey('al-edit-score-slider'))),
                findsOneWidget);
        }
        await tester.tap(find.byKey(const ValueKey('al-edit-cancel')));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('stars write the raw score; Rewatching and the date go in the same save',
        (tester) async {
      final writes = <Map<String, dynamic>>[];
      final gql = _gql(const [], writes: writes, onWrite: (_) => {
            'SaveMediaListEntry': {'id': 901, 'status': 'REPEATING', 'scoreRaw': 80}
          });
      final popped = await _openEditor(tester,
          entry: entry,
          detail: detail(),
          options: AnilistListOptions.fromJson(_options('POINT_5'), isAnime: true),
          write: AnilistListWrite(client: gql));
      // 75 shows as 4 stars: a tap on the 5th gives 100.
      await tester.tap(find.byKey(const ValueKey('al-edit-score-symbol-5')));
      await tester.tap(find.byKey(const ValueKey('al-edit-status-REPEATING')));
      await tester.pump();
      expect(writes, isEmpty, reason: 'nothing is written before Save');
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('al-edit-save')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      final vars = writes.single['variables'] as Map;
      expect(vars['scoreRaw'], 100);
      expect(vars['status'], 'REPEATING');
      expect(vars['startedAt'], {'year': 2026, 'month': 1, 'day': 2}, reason: 'kept, not today');
      expect(popped(), isA<AnilistEditSaved>());
      expect((popped() as AnilistEditSaved).detail.isRepeating, isTrue);
    });

    testWidgets('a failed save keeps the sheet open, says why and sends nothing again',
        (tester) async {
      final writes = <Map<String, dynamic>>[];
      final gql = _gql(const [], writes: writes, onWrite: (_) => http.Response('{}', 500));
      final popped = await _openEditor(tester,
          entry: entry,
          detail: detail(),
          options: AnilistListOptions.fromJson(_options('POINT_10'), isAnime: true),
          write: AnilistListWrite(client: gql));
      await tester.tap(find.byKey(const ValueKey('al-edit-status-PAUSED')));
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('al-edit-save')));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('al-edit-error')), findsOneWidget);
      expect(popped(), isNull);
      expect(writes, hasLength(1), reason: 'never replayed');
    });

    testWidgets('delete asks for a second tap, then deletes the entry id', (tester) async {
      final writes = <Map<String, dynamic>>[];
      final gql = _gql(const [], writes: writes, onWrite: (_) => {
            'DeleteMediaListEntry': {'deleted': true}
          });
      final popped = await _openEditor(tester,
          entry: entry,
          detail: detail(),
          options: AnilistListOptions.fromJson(_options('POINT_10'), isAnime: true),
          write: AnilistListWrite(client: gql));
      final delete = find.byKey(const ValueKey('al-edit-delete'));
      await tester.ensureVisible(delete);
      await tester.tap(delete);
      await tester.pump();
      expect(writes, isEmpty);
      expect(find.text(S.current.Qer_Tap_Again_To_Remove), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(delete);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect((writes.single['variables'] as Map)['id'], 901);
      expect(popped(), isA<AnilistEditRemoved>());
    });

    testWidgets('a title off the list is added with Add, no delete button', (tester) async {
      await _openEditor(tester,
          entry: const ListEntryView(id: 5, category: 'manga', title: 'Five', total: 40, totalVolumes: 4),
          detail: null,
          options: const AnilistListOptions(),
          write: AnilistListWrite(client: _gql(const [])));
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('al-edit-save')), matching: find.text(S.current.Add)),
          findsOneWidget);
      expect(find.byKey(const ValueKey('al-edit-delete')), findsNothing);
      expect(find.byKey(const ValueKey('al-edit-volumes')), findsOneWidget, reason: 'manga volumes');
      final save = tester.widget<FilledButton>(find.byKey(const ValueKey('al-edit-save')));
      expect(save.onPressed, isNotNull);
    });
  });

  group('status row', () {
    testWidgets('a tap on the picked status clears it when the caller allows', (tester) async {
      String? status = 'CURRENT';
      await tester.pumpWidget(_app(Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => AnilistStatusRow(
            status: status,
            isAnime: true,
            onChanged: (s) => setState(() => status = s),
            onCleared: () => setState(() => status = null),
          ),
        ),
      )));
      await tester.tap(find.byKey(const ValueKey('al-edit-status-CURRENT')));
      await tester.pump();
      expect(status, isNull);
      await tester.tap(find.byKey(const ValueKey('al-edit-status-DROPPED')));
      await tester.pump();
      expect(status, 'DROPPED');
    });
  });

  group('selection', () {
    testWidgets('the AniList list can be selected', (tester) async {
      final service = _service(_gql([_row(1, 'CURRENT'), _row(2, 'PLANNING')]));
      final adapter = AnilistUserListAdapter(service: service);
      expect(adapter.selectable, isTrue);
      await tester.pumpWidget(_app(Scaffold(
        body: UserListView(
          adapter: adapter,
          cache: ListStatusCache(),
          titleBuilder: (context, s) => s,
          headerBuilder: (context, s, actions) => Row(children: [s, ...actions]),
        ),
      )));
      await _drain(tester, 6);
      expect(find.byTooltip(S.current.Bulk_Select), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('bulk edit: one UpdateMediaListEntries, each saved row reported', (tester) async {
      final writes = <Map<String, dynamic>>[];
      final gql = _gql([_row(1, 'CURRENT'), _row(2, 'PLANNING')], writes: writes,
          onWrite: (body) => {
                'UpdateMediaListEntries': [
                  for (final id in (body['variables'] as Map)['ids'] as List)
                    {'id': id, 'status': 'PAUSED', 'priority': 3},
                ]
              });
      final service = _service(gql);
      final adapter = AnilistUserListAdapter(
        service: service,
        write: AnilistListWrite(client: gql),
        bulkSheet: (context, count, isAnime, options) async =>
            const AnilistBulkInput(status: 'PAUSED', priority: 3),
      );
      await tester.pumpWidget(_app(const Scaffold(body: SizedBox())));
      final context = tester.element(find.byType(SizedBox));
      final rows = (await tester.runAsync(() => service.all('anime')))!;
      final saved = <(int, ListEntryStatus?)>[];
      final done = adapter.bulkEdit(context, rows, onSaved: (old, e) => saved.add((old.id, e.status)));
      await _drain(tester);
      await tester.runAsync(() => done);
      await tester.pumpAndSettle();
      expect(writes, hasLength(1));
      expect(((writes.single['variables'] as Map)['ids'] as List).toSet(), {901, 902});
      expect(saved.toSet(), {(1, ListEntryStatus.onHold), (2, ListEntryStatus.onHold)});
      expect(service.detailOf('anime', 2)!.priority, 3);
    });

    testWidgets('bulk remove: asks, then deletes each entry once', (tester) async {
      final writes = <Map<String, dynamic>>[];
      final gql = _gql([_row(1, 'CURRENT'), _row(2, 'PLANNING')], writes: writes,
          onWrite: (_) => {
                'DeleteMediaListEntry': {'deleted': true}
              });
      final service = _service(gql);
      final adapter = AnilistUserListAdapter(service: service, write: AnilistListWrite(client: gql));
      await tester.pumpWidget(_app(const Scaffold(body: SizedBox())));
      final context = tester.element(find.byType(SizedBox));
      final rows = (await tester.runAsync(() => service.all('anime')))!;
      final removed = <int>[];
      final done = adapter.bulkRemove(context, rows, onRemoved: (e) => removed.add(e.id));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, S.current.Bulk_Remove));
      await _drain(tester, 6);
      await tester.runAsync(() => done);
      await tester.pumpAndSettle();
      expect([for (final w in writes) (w['variables'] as Map)['id']], [901, 902]);
      expect(removed, [1, 2]);
      expect(service.keptEntries('anime'), isEmpty);
    });
  });

  test('the AniList list files use no MyAnimeList, Simkl or Kitsu code', () {
    final files = [
      'lib/pages/Anilist/anilist_user_page.dart',
      'lib/widgets/Anilist/anilist_user_list_adapter.dart',
      'lib/services/api/Anilist/anilist_list_service.dart',
      'lib/services/api/Anilist/anilist_list_write.dart',
      for (final f in Directory('lib/widgets/Anilist/list').listSync())
        if (f.path.endsWith('.dart')) f.path,
    ];
    for (final path in files) {
      final source = File(path).readAsStringSync();
      for (final banned in [
        '/MAL/',
        '/SimKl/',
        '/Simkl/',
        '/Kitsu/',
        'jikan',
        'mwl_api',
        'mal_user_list_adapter',
        'homeappbar',
      ]) {
        expect(source.contains(banned), isFalse, reason: '$path imports $banned');
      }
    }
  });
}
