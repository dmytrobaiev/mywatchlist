import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_character_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_home_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_staff_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_studio_page.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/services/cache/session_memo.dart';
import 'package:mywatchlist/user/Anilist/anilist_home_preferences.dart';
import 'package:mywatchlist/user/Anilist/anilist_home_preferences_cubit.dart';
import 'package:mywatchlist/user/Anilist/anilist_quick_add.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/Anilist/cards/anilist_title_card.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_entry_editor.dart';
import 'package:mywatchlist/widgets/Anilist/people/anilist_person_prefs.dart';
import 'package:mywatchlist/widgets/common/tracker_add_status.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart' show HomeSectionCache;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import '../anilist-rework-people/people_fake.dart';

// Every request goes to a fake sender (shapes of AniList's answers); nothing reaches the network.

Map<String, dynamic> _media(int id, {String type = 'ANIME'}) => {
      'id': id,
      'type': type,
      'format': type == 'MANGA' ? 'MANGA' : 'TV',
      'status': 'RELEASING',
      'episodes': 12,
      'weightedScore': 82,
      'popularity': 12000,
      'isAdult': false,
      'title': {'romaji': 'Title $id'},
      'coverImage': {'large': null},
    };

Map<String, dynamic> _entry(int id, {String type = 'ANIME', String status = 'CURRENT', int progress = 3}) => {
      'id': id * 10,
      'status': status,
      'progress': progress,
      'scoreRaw': 0,
      'score': 0,
      'media': {
        ..._media(id, type: type),
        // Airs in two days: the week strip asks its schedule.
        if (type == 'ANIME') 'nextAiringEpisode': {'episode': progress + 1, 'airingAt': 1798934400},
      },
    };

/// One fake AniList: the list of the user, the account's adult option, the single-entry read of
/// the "+" corner, the batched home parts and the mutations. [log] keeps every request.
class _FakeAnilist {
  final List<String> log = [];
  final List<Map<String, dynamic>> writes = [];

  /// The user's entry of a title as AniList holds it (the "+" read).
  Map<String, dynamic>? onList;
  bool failWrites = false;

  late final AnilistGraphql client = AnilistGraphql(
    sender: (body, {required auth}) async => _answer(body),
    mutationSender: (body, {required auth}) async {
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      writes.add(decoded);
      if (failWrites) return http.Response('{"errors":[{"message":"boom","status":500}]}', 500);
      final vars = decoded['variables'] as Map<String, dynamic>;
      return http.Response(
        jsonEncode({
          'data': {
            'SaveMediaListEntry': {
              'id': 999,
              'mediaId': vars['mediaId'],
              'status': vars['status'],
              'progress': 0,
              'scoreRaw': 0,
              'score': 0,
            },
          },
        }),
        200,
      );
    },
  );

  http.Response _answer(String body) {
    final query = (jsonDecode(body) as Map<String, dynamic>)['query'] as String;
    log.add(query);
    Map<String, dynamic> data;
    if (query.contains('MediaListCollection')) {
      final manga = (jsonDecode(body)['variables'] as Map)['type'] == 'MANGA';
      data = {
        'MediaListCollection': {
          'hasNextChunk': false,
          'lists': [
            {
              'entries': manga
                  ? [_entry(501, type: 'MANGA')]
                  : [_entry(1), _entry(2, status: 'PLANNING', progress: 0)],
            },
          ],
        },
      };
    } else if (query.contains('mediaListEntry {') && query.contains('Media(id:')) {
      data = {
        'Media': {'mediaListEntry': onList},
        if (query.contains('Viewer {'))
          'Viewer': {
            'options': {'displayAdultContent': false},
          },
      };
    } else if (query.contains('displayAdultContent')) {
      data = {
        'Viewer': {
          'options': {'displayAdultContent': false},
        },
      };
    } else {
      data = {};
      for (final m in RegExp(r'(p\d+): Page\(perPage: \d+\) \{ (?:pageInfo \{ hasNextPage \} )?(\w+)')
          .allMatches(query)) {
        final field = m.group(2)!;
        final id = 100 + log.length * 10 + data.length;
        // A full row of each kind, as AniList answers (nothing empty: the page does not shrink).
        data[m.group(1)!] = {
          field: switch (field) {
            'media' => [for (var i = 0; i < 6; i++) _media(id * 10 + i)],
            'airingSchedules' => [
                for (var i = 0; i < 6; i++)
                  {'episode': 3, 'airingAt': 1798790400 + i * 3600, 'media': _media(id * 10 + i)},
              ],
            'recommendations' => [
                for (var i = 0; i < 6; i++)
                  {
                    'id': id * 10 + i,
                    'rating': 5,
                    'media': {'id': 1, 'type': 'ANIME', 'title': {'userPreferred': 'From'}},
                    'mediaRecommendation': _media(id * 10 + i),
                  },
              ],
            'threads' => [
                for (var i = 0; i < 5; i++) {'id': id * 10 + i, 'title': 'Thread $i'},
              ],
            'characters' || 'staff' => [
                for (var i = 0; i < 6; i++)
                  {'id': id * 10 + i, 'name': {'userPreferred': 'Person $i'}, 'image': {'medium': null}},
              ],
            _ => <Object>[],
          },
        };
      }
    }
    return http.Response(jsonEncode({'data': data}), 200);
  }
}

/// One line per request: its aliases and fields.
String _summary(String query) => [
      for (final m in RegExp(r'(p\d+): Page\(perPage: \d+\) \{ (?:pageInfo \{ hasNextPage \} )?(\w+)').allMatches(query))
        m.group(2)!,
      if (query.contains('MediaListCollection')) 'MediaListCollection',
      if (query.contains('displayAdultContent')) 'Viewer.options',
    ].join(' + ');

AnilistFeedsService _feeds(_FakeAnilist api) => AnilistFeedsService(
      client: api.client,
      discover: AnilistDiscoverService(client: api.client, signedIn: () => true, appAdult: () => false),
      signedIn: () => true,
      titleLang: () => 'ro',
      userScope: () => 'u:me',
      adultHint: () => false,
    );

AnilistListService _lists(_FakeAnilist api) =>
    AnilistListService(client: api.client, owner: () => 'me', titleLang: () => 'ro');

Widget _app(Widget home, {AnilistCardEnvironment? environment}) => MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale('en'),
      home: AnilistCardScope(
        environment: environment ?? AnilistCardEnvironment(signedIn: () => true),
        child: home,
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
    HomeSectionCache.clear();
    SessionMemo.clearAll();
    ListStatusCache.instance = ListStatusCache();
    AnilistQuickAdd.reset();
    TrackerAddStatus.resetAll();
    AnilistPersonPrefs.grid = true;
  });

  group('home requests', () {
    Future<(AnilistHomePage Function(AnilistFeedsService), AnilistHomePreferencesCubit)> setup(
        _FakeAnilist api) async {
      final prefs = AnilistHomePreferencesCubit();
      await prefs.update(AnilistHomePreferences());
      final lists = _lists(api);
      AnilistHomePage page(AnilistFeedsService feeds) => AnilistHomePage(
            embedded: true,
            service: feeds,
            lists: lists,
            preferences: prefs,
            signedIn: () => true,
            clock: () => DateTime(2027, 1, 1, 10),
          );
      return (page, prefs);
    }

    testWidgets('default layout signed in: cold open, scroll to the bottom, come back', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _FakeAnilist();
      final feeds = _feeds(api);
      final (page, prefs) = await setup(api);

      await tester.pumpWidget(_app(page(feeds)));
      await _settle(tester);
      final cold = api.log.length;
      final lists = api.log.where((q) => q.contains('MediaListCollection')).length;
      final viewer = api.log.where((q) => q.contains('displayAdultContent')).length;
      expect(lists, 1, reason: 'the anime list once, shared by the week, Up next and the corners');
      expect(viewer, 1, reason: 'the account adult option once');
      expect(cold, lessThanOrEqualTo(4), reason: api.log.map(_summary).join('\n'));
      expect(api.log.where((q) => q.contains('mediaId_in: [1, 2]')), hasLength(1),
          reason: 'the week strip asks the schedule of the airing titles of the list');
      // ignore: avoid_print
      print('cold open: ${api.log.map(_summary).join(' | ')}');
      // The list just read feeds the corners of every card.
      expect(ListStatusCache.instance.statusOf(1, tracker: AccountType.anilist), 'watching');

      // Scroll to the bottom with a few flings: the sections that come near together go out in
      // one request.
      for (var i = 0; i < 6; i++) {
        await tester.fling(find.byType(CustomScrollView), const Offset(0, -2000), 4000);
        await _settle(tester);
      }
      final scrolled = api.log.length - cold;
      expect(scrolled, lessThanOrEqualTo(4), reason: api.log.skip(cold).map(_summary).join('\n'));
      final total = api.log.length;

      // Back up: every section comes from the shared cache.
      // Back up, a screen at a time, stopping at the top (further down would pull to refresh).
      final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      expect(position.pixels, greaterThan(2000), reason: 'the flings went down the page');
      while (position.pixels > 0) {
        await tester.drag(find.byType(CustomScrollView), Offset(0, position.pixels.clamp(0, 600).toDouble()));
        await _settle(tester);
      }
      expect(find.text('Trending anime'), findsOneWidget, reason: 'back at the top');
      final back = api.log.length - total;
      expect(back, lessThanOrEqualTo(4), reason: 'only the sections the flings passed without loading');
      // No part of the home was ever asked twice.
      final parts = [
        for (final q in api.log)
          ...q.split(RegExp(r'\bp\d+: ')).skip(1).map((p) => p.replaceAll(RegExp(r'\s+'), ' ').trim()),
      ];
      expect(parts.toSet(), hasLength(parts.length), reason: 'a section asked twice');
      expect(api.log.where((q) => q.contains('MediaListCollection')), hasLength(2),
          reason: 'the anime and the manga list once each');
      final afterBack = api.log.length;

      // Another tab, then back to the home (the page is built again): nothing is asked.
      final total2 = afterBack;
      await tester.pumpWidget(_app(const SizedBox()));
      await tester.pumpWidget(_app(page(feeds)));
      await _settle(tester);
      expect(api.log.length, total2, reason: api.log.skip(total2).map(_summary).join('\n'));

      // Even after the app switch forgot the AniList service memory.
      feeds.clear();
      await tester.pumpWidget(_app(const SizedBox()));
      await tester.pumpWidget(_app(page(feeds)));
      await _settle(tester);
      expect(api.log.length, total2, reason: 'the shared home cache still has every section');

      // ignore: avoid_print
      print('AniList home requests: cold open $cold, flinging to the bottom $scrolled, '
          'scrolling back up $back (sections the flings passed), coming back 0');
      await prefs.close();
    });

    testWidgets('a slow scroll to the bottom asks each section once', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _FakeAnilist();
      final feeds = _feeds(api);
      final (page, prefs) = await setup(api);
      await tester.pumpWidget(_app(page(feeds)));
      await _settle(tester);
      final cold = api.log.length;
      final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      while (position.pixels < position.maxScrollExtent) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
        await _settle(tester);
      }
      final parts = [
        for (final q in api.log)
          ...q.split(RegExp(r'\bp\d+: ')).skip(1).map((p) => p.replaceAll(RegExp(r'\s+'), ' ').trim()),
      ];
      expect(parts.toSet(), hasLength(parts.length), reason: 'a section asked twice');
      // ignore: avoid_print
      print('AniList home requests: slow scroll (half a screen at a time) to the bottom ${api.log.length - cold}');
      await prefs.close();
    });

    testWidgets('pull to refresh asks again', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _FakeAnilist();
      final feeds = _feeds(api);
      final (page, prefs) = await setup(api);
      await tester.pumpWidget(_app(page(feeds)));
      await _settle(tester);
      final before = api.log.length;
      await tester.fling(find.byType(CustomScrollView), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await _settle(tester);
      expect(api.log.length, greaterThan(before));
      await tester.pump(const Duration(seconds: 11));
      await prefs.close();
    });
  });

  group('people pages requests', () {
    testWidgets('a character page opened twice asks once', (tester) async {
      final reads = <Map<String, dynamic>>[];
      final service = fakePeopleService(reads: reads);
      await tester.pumpWidget(_app(AnilistCharacterPage(characterId: 1, service: service)));
      await _settle(tester);
      expect(reads, hasLength(1));
      await tester.pumpWidget(_app(const SizedBox()));
      await tester.pumpWidget(_app(AnilistCharacterPage(characterId: 1, service: service)));
      await _settle(tester);
      expect(reads, hasLength(1), reason: 'the kept first screen');
      expect(find.text('Spike Spiegel'), findsWidgets);
      // ignore: avoid_print
      print('AniList character page requests: open 1, reopen 0');
    });

    testWidgets('staff and studio pages reopened ask nothing', (tester) async {
      final reads = <Map<String, dynamic>>[];
      final service = fakePeopleService(reads: reads);
      for (var i = 0; i < 2; i++) {
        await tester.pumpWidget(_app(AnilistStaffPage(staffId: 95011, service: service)));
        await _settle(tester);
        await tester.pumpWidget(_app(AnilistStudioPage(studioId: 4, service: service)));
        await _settle(tester);
      }
      expect(reads, hasLength(2));
    });

    testWidgets('a favourite toggled drops the kept page', (tester) async {
      final reads = <Map<String, dynamic>>[];
      final service = fakePeopleService(signedIn: true, reads: reads, writes: []);
      await tester.pumpWidget(_app(AnilistStaffPage(staffId: 95011, service: service)));
      await _settle(tester);
      await tester.tap(find.byTooltip('Remove from favourites'));
      await _settle(tester);
      await tester.pumpWidget(_app(const SizedBox()));
      await tester.pumpWidget(_app(AnilistStaffPage(staffId: 95011, service: service)));
      await _settle(tester);
      expect(reads, hasLength(2), reason: 'read again after the change');
    });
  });

  group('title card corner', () {
    final media = AnilistMedia.fromJson(_media(7), titleLang: 'ro');

    Widget card(AnilistCardEnvironment env) => MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.delegate.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(
            body: AnilistCardScope(
              environment: env,
              child: Center(child: SizedBox(width: 140, height: 210, child: AnilistTitleCard.media(media))),
            ),
          ),
        );

    AnilistCardEnvironment env(_FakeAnilist api, {bool signedIn = true, List<String>? edited}) =>
        AnilistCardEnvironment(
          signedIn: () => signedIn,
          client: api.client,
          lists: _lists(api),
          write: AnilistListWrite(client: api.client),
          cache: ListStatusCache.instance,
          editor: edited == null
              ? null
              : (context, entry, detail, options) async {
                  edited.add('${entry.id}:${detail?.status}');
                  return null;
                },
        );

    testWidgets('signed out: no corner', (tester) async {
      final api = _FakeAnilist();
      await tester.pumpWidget(card(env(api, signedIn: false)));
      expect(find.bySemanticsLabel('Add to my list'), findsNothing);
      expect(find.byIcon(Icons.add_rounded), findsNothing);
    });

    testWidgets('the status comes from the cache, with no request, and follows it', (tester) async {
      final api = _FakeAnilist();
      await tester.pumpWidget(card(env(api)));
      expect(find.byIcon(Icons.add_rounded), findsOneWidget);
      ListStatusCache.instance.put(7, const CachedListStatus(status: 'completed'),
          category: 'anime', tracker: AccountType.anilist);
      await tester.pump();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.byIcon(Icons.add_rounded), findsNothing);
      expect(api.log, isEmpty);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('"+" reads the entry, then adds with the status for added titles', (tester) async {
      final api = _FakeAnilist();
      TrackerAddStatus.set(AccountType.anilist, TrackerAddStatus.fallback, anime: true);
      await tester.pumpWidget(card(env(api)));
      await tester.tap(find.byIcon(Icons.add_rounded));
      await _settle(tester);
      expect(api.log.single, contains('mediaListEntry'), reason: 'read first');
      expect(api.writes, hasLength(1));
      expect((api.writes.single['variables'] as Map)['status'], 'PLANNING');
      expect((api.writes.single['variables'] as Map)['mediaId'], 7);
      expect(ListStatusCache.instance.statusOf(7, tracker: AccountType.anilist), 'plan_to_watch');
      expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);
    });

    testWidgets('a title already on the list is only shown, never written', (tester) async {
      final api = _FakeAnilist()..onList = {'id': 70, 'status': 'COMPLETED', 'progress': 12, 'scoreRaw': 90};
      await tester.pumpWidget(card(env(api)));
      await tester.tap(find.byIcon(Icons.add_rounded));
      await _settle(tester);
      expect(api.writes, isEmpty);
      expect(ListStatusCache.instance.statusOf(7, tracker: AccountType.anilist), 'completed');
    });

    testWidgets('a failed add says so and changes nothing', (tester) async {
      final api = _FakeAnilist()..failWrites = true;
      await tester.pumpWidget(card(env(api)));
      await tester.tap(find.byIcon(Icons.add_rounded));
      await _settle(tester);
      expect(api.writes, hasLength(1));
      expect(ListStatusCache.instance.statusOf(7, tracker: AccountType.anilist), isNull);
      expect(find.byIcon(Icons.add_rounded), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('one add at a time per title', (tester) async {
      final api = _FakeAnilist();
      await tester.pumpWidget(card(env(api)));
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.tap(find.byType(AnilistCardStatusButton), warnIfMissed: false);
      await _settle(tester);
      expect(api.writes, hasLength(1));
    });

    testWidgets('"open the editor" preference: no write, the editor opens', (tester) async {
      final api = _FakeAnilist();
      final edited = <String>[];
      AnilistQuickAdd.set(AnilistQuickAddAction.openSheet);
      await tester.pumpWidget(card(env(api, edited: edited)));
      await tester.tap(find.byIcon(Icons.add_rounded));
      await _settle(tester);
      expect(api.writes, isEmpty);
      expect(edited, ['7:null']);
    });

    testWidgets('a listed title opens the editor on AniList\'s own entry', (tester) async {
      final api = _FakeAnilist()..onList = {'id': 70, 'status': 'CURRENT', 'progress': 4};
      final edited = <String>[];
      ListStatusCache.instance.put(7, const CachedListStatus(status: 'watching'),
          category: 'anime', tracker: AccountType.anilist);
      await tester.pumpWidget(card(env(api, edited: edited)));
      await tester.tap(find.byType(AnilistCardStatusButton));
      await _settle(tester);
      expect(edited, ['7:CURRENT']);
      expect(api.writes, isEmpty);
    });

    test('the editor result types are the AniList editor\'s', () {
      expect(const AnilistEditRemoved(), isA<AnilistEditResult>());
    });
  });
}
