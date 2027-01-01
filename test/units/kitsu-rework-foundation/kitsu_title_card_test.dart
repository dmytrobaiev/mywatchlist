import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:mywatchlist/user/Kitsu/kitsu_quick_add.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_entry_sheet.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart';
import 'package:mywatchlist/widgets/common/tracker_add_status.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import 'fakes.dart';

/// Kitsu's GraphQL for the card corner: the user's entry of title 7, and the add mutation.
class _FakeKitsu {
  Map<String, dynamic>? onList;
  bool failAdd = false;
  final List<String> log = [];
  final List<Map<String, dynamic>> adds = [];

  late final MockClient client = MockClient((r) async {
    final body = jsonDecode(r.body) as Map<String, dynamic>;
    final query = body['query'] as String;
    log.add(query);
    if (query.contains('mutation Add')) {
      if (failAdd) return http.Response('{}', 500);
      adds.add((body['variables'] as Map)['input'] as Map<String, dynamic>);
      final input = adds.last;
      return _ok({
        'libraryEntry': {
          'create': {
            'errors': [],
            'libraryEntry': {'id': '900', 'status': input['status'], 'progress': 0},
          }
        }
      });
    }
    if (query.contains('MyEntry')) {
      return _ok({
        'findAnimeById': {'id': '7', 'myLibraryEntry': onList},
      });
    }
    return http.Response('{}', 404);
  });

  static http.Response _ok(Object data) =>
      http.Response(jsonEncode({'data': data}), 200, headers: {'content-type': 'application/json'});

  KitsuMyLibrary get library =>
      KitsuMyLibrary(graphql: KitsuGraphql(client: client, auth: (send, {idempotent}) => send(client, 'tok')));
}

const _media = KitsuMedia(id: 7, isAnime: true, title: 'Frieren', meanScore: 8.8, userCount: 1200, total: 28);

Widget _card(KitsuCardEnvironment env, {Widget? child}) => MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(
        body: KitsuCardScope(
          environment: env,
          child: Center(child: SizedBox(width: 140, height: 210, child: child ?? KitsuTitleCard.media(_media))),
        ),
      ),
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting('en');
    await S.load(const Locale('en'));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ListStatusCache.instance = ListStatusCache();
    KitsuQuickAdd.reset();
    TrackerAddStatus.resetAll();
  });

  KitsuCardEnvironment env(_FakeKitsu api,
          {bool signedIn = true, KitsuQuickAddAction action = KitsuQuickAddAction.addToList, List<String>? edited}) =>
      KitsuCardEnvironment(
        signedIn: () => signedIn,
        library: api.library,
        cache: ListStatusCache.instance,
        quickAdd: () async => action,
        editor: edited == null
            ? null
            : (context, title, entry) async {
                edited.add('${title.id}:${entry?.status.name}');
                return null;
              },
      );

  testWidgets('signed out: no corner', (tester) async {
    await tester.pumpWidget(_card(env(_FakeKitsu(), signedIn: false)));
    expect(find.byIcon(Icons.add_rounded), findsNothing);
    expect(find.text('Frieren'), findsOneWidget);
  });

  testWidgets("Kitsu's approval and members on the cover", (tester) async {
    await tester.pumpWidget(_card(env(_FakeKitsu())));
    expect(find.text('88%'), findsOneWidget);
    expect(find.text('1.2K'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
  });

  testWidgets('the status comes from the cache, with no request, and follows it', (tester) async {
    final api = _FakeKitsu();
    await tester.pumpWidget(_card(env(api)));
    expect(find.byIcon(Icons.add_rounded), findsOneWidget);
    expect(find.bySemanticsLabel('Add to library'), findsOneWidget);
    ListStatusCache.instance
        .put(7, const CachedListStatus(status: 'completed'), category: 'anime', tracker: AccountType.kitsu);
    await tester.pump();
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.byIcon(Icons.add_rounded), findsNothing);
    expect(api.log, isEmpty);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('"+" reads the entry first, then adds with the status for added titles', (tester) async {
    final api = _FakeKitsu();
    TrackerAddStatus.set(AccountType.kitsu, ListEntryStatus.current, anime: true);
    await tester.pumpWidget(_card(env(api)));
    await tester.tap(find.byIcon(Icons.add_rounded));
    await _settle(tester);
    expect(api.log, hasLength(2));
    expect(api.log.first, contains('myLibraryEntry'), reason: 'read first');
    expect(api.adds.single, {'mediaId': '7', 'mediaType': 'ANIME', 'status': 'CURRENT'});
    expect(ListStatusCache.instance.statusOf(7, tracker: AccountType.kitsu), 'watching');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a title already in the library is only shown, never written', (tester) async {
    final api = _FakeKitsu()..onList = {'id': '900', 'status': 'COMPLETED', 'progress': 28, 'rating': 18};
    await tester.pumpWidget(_card(env(api)));
    await tester.tap(find.byIcon(Icons.add_rounded));
    await _settle(tester);
    expect(api.adds, isEmpty);
    final entry = ListStatusCache.instance.entryOf(7, tracker: AccountType.kitsu);
    expect(entry?.status, 'completed');
    expect(entry?.score, 9);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a failed add says so and leaves the card as it was', (tester) async {
    final api = _FakeKitsu()..failAdd = true;
    await tester.pumpWidget(_card(env(api)));
    await tester.tap(find.byIcon(Icons.add_rounded));
    await _settle(tester);
    expect(ListStatusCache.instance.entryOf(7, tracker: AccountType.kitsu), isNull);
    expect(find.byIcon(Icons.add_rounded), findsOneWidget);
    expect(find.text(S.current.Kr_Save_Failed), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('"open the sheet" opens the Kitsu sheet on what Kitsu holds; nothing written', (tester) async {
    final api = _FakeKitsu();
    final edited = <String>[];
    await tester.pumpWidget(_card(env(api, action: KitsuQuickAddAction.openSheet, edited: edited)));
    await tester.tap(find.byIcon(Icons.add_rounded));
    await _settle(tester);
    expect(edited, ['7:null']);
    expect(api.adds, isEmpty);
    expect(api.log, hasLength(1));
  });

  testWidgets('a title in the library opens the sheet with its entry', (tester) async {
    final api = _FakeKitsu()..onList = {'id': '900', 'status': 'ON_HOLD', 'progress': 3};
    ListStatusCache.instance
        .put(7, const CachedListStatus(status: 'on_hold'), category: 'anime', tracker: AccountType.kitsu);
    final edited = <String>[];
    await tester.pumpWidget(_card(env(api, edited: edited)));
    await tester.pump();
    await tester.tap(find.byType(KitsuCardStatusButton));
    await _settle(tester);
    expect(edited, ['7:onHold']);
    expect(api.adds, isEmpty);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('one action at a time per title', (tester) async {
    final api = _FakeKitsu();
    await tester.pumpWidget(_card(env(api)));
    final context = tester.element(find.byType(KitsuTitleCard));
    const t = KitsuCardTitle(id: 7, category: 'anime', title: 'Frieren');
    final e = env(api);
    final first = kitsuAddOrEdit(context, t, environment: e);
    final second = kitsuAddOrEdit(context, t, environment: e);
    await _settle(tester);
    await Future.wait([first, second]);
    expect(api.adds, hasLength(1));
    expect(api.log, hasLength(2));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the factories carry the Kitsu title', (tester) async {
    final ref = KitsuMediaRef.parse({
      '__typename': 'Manga',
      'id': '12',
      'titles': {'canonical': 'Berserk'},
      'posterImage': null,
    })!;
    final card = KitsuTitleCard.ref(ref);
    expect((card.title.id, card.title.category, card.title.title), (12, 'manga', 'Berserk'));
    final entry = KitsuTitleCard.entry(const ListEntryView(
        id: 3, category: 'anime', title: 'Mob', meanScore: 7.5, members: 10, status: ListEntryStatus.dropped));
    expect((entry.score, entry.popularity, entry.listStatus), (75, 10, ListEntryStatus.dropped));
    // The status the query brought shows until the cache knows the title.
    await tester.pumpWidget(_card(env(_FakeKitsu()), child: entry));
    expect(find.byIcon(Icons.add_rounded), findsNothing);
  });

  group('the library feeds the card statuses', () {
    Map<String, dynamic> page(List<(int, String)> rows) => {
          'data': [
            for (final (id, status) in rows)
              {
                'id': 'e$id',
                'type': 'libraryEntries',
                'attributes': {'status': status, 'progress': 1, 'ratingTwenty': 14},
                'relationships': {
                  'anime': {
                    'data': {'type': 'anime', 'id': '$id'}
                  }
                },
              }
          ],
          'included': [
            for (final (id, _) in rows)
              {'id': '$id', 'type': 'anime', 'attributes': {'canonicalTitle': 'T$id'}},
          ],
        };

    test('a page puts its statuses; a whole status replaces the old ones', () async {
      var rows = [(1, 'current'), (2, 'current')];
      final client = MockClient((r) async => http.Response(jsonEncode(page(rows)), 200));
      final cache = ListStatusCache(saveDelay: const Duration(days: 1));
      final library = KitsuLibrary(
        http: KitsuHttp(publicClient: client, auth: (send, {idempotent}) => send(client, 't')),
        viewer: kitsuTestViewer('42'),
        statuses: cache,
        owner: () => 'me',
      );
      await library.page(isAnime: true, status: ListEntryStatus.current, offset: 0, limit: 50);
      expect(cache.entryOf(1, tracker: AccountType.kitsu)?.status, 'watching');
      expect(cache.entryOf(2, tracker: AccountType.kitsu)?.score, 7);
      rows = [(1, 'current')];
      await library.page(isAnime: true, status: ListEntryStatus.current, offset: 0, limit: 50);
      expect(cache.entryOf(2, tracker: AccountType.kitsu), isNull, reason: 'left Watching');
      expect(cache.entryOf(1, tracker: AccountType.kitsu)?.status, 'watching');
    });
  });

  test('the edit sheet result type is what the card editor returns', () {
    // The card's default editor is the Kitsu edit sheet.
    KitsuCardEditor editor = (context, title, entry) async => const KitsuEntryRemoved();
    expect(editor, isNotNull);
  });
}
