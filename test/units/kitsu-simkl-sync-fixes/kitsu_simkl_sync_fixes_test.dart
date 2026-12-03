import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_home_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_home_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_api.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media_detail.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_social.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_api.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/auth/simkl_authresp.dart';
import 'package:mywatchlist/services/tracker_sync_service.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_feed_list.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_profile_view.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_entry_sheet.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_paged_tab.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_edit_sheet.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_home_rows.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart' show HomeSectionCache;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart';
import 'package:mywatchlist/widgets/user/sync/mal_side.dart';
import 'package:mywatchlist/widgets/user/sync/sync_entry.dart';
import 'package:mywatchlist/widgets/user/sync/sync_errors.dart';
import 'package:mywatchlist/widgets/user/sync/tracker_clients.dart';
import 'package:mywatchlist/widgets/user/sync/tracker_entry_editor.dart';

AuthSender _senderFor(
  Future<http.Response> Function(http.Request) handler,
) {
  final client = MockClient(handler);
  return (send, {idempotent}) async => send(client, 'token');
}

http.Response _json200(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Widget _app(Widget child) => MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(body: child),
    );

class _RetryKitsuLibrary extends KitsuMyLibrary {
  int addCalls = 0;
  int updateCalls = 0;
  bool failNextUpdate = true;

  @override
  Future<KitsuMyEntry> add(
    KitsuMediaKind kind,
    String mediaId,
    ListEntryStatus status, {
    int? progress,
  }) async {
    addCalls++;
    return KitsuMyEntry(
      id: 'created-42',
      status: status,
      progress: progress ?? 0,
    );
  }

  @override
  Future<KitsuMyEntry> update(
    String entryId, {
    ListEntryStatus? status,
    int? progress,
    int? rating,
    int? reconsumeCount,
    bool? reconsuming,
    bool? private,
    String? notes,
    DateTime? startedAt,
    DateTime? finishedAt,
  }) async {
    updateCalls++;
    if (failNextUpdate) {
      failNextUpdate = false;
      throw const KitsuHttpError(500);
    }
    return KitsuMyEntry(
      id: entryId,
      status: status ?? ListEntryStatus.current,
      progress: progress ?? 0,
      rating: rating,
      reconsumeCount: reconsumeCount ?? 0,
      private: private ?? false,
      notes: notes,
    );
  }
}

class _FakeUnsupportedClient implements TrackerEntryClient {
  bool deleteCalled = false;

  @override
  AccountType get tracker => AccountType.simkl;

  @override
  bool supports({required bool isAnime}) => isAnime;

  @override
  Future<SyncEntry?> read(String mediaId, {required bool isAnime, int? malId}) async => null;

  @override
  Future<SyncEntry> write(String mediaId, SyncEntry entry, {required bool isAnime, int? malId}) async => entry;

  @override
  Future<void> delete(String mediaId, {required bool isAnime, int? malId}) async {
    deleteCalled = true;
  }

  @override
  Future<String?> findByMalId(int malId, {required bool isAnime}) async => null;
}

class _StubMal implements MalEntrySide {
  @override
  bool get connected => true;

  @override
  Future<SyncEntry?> read(int malId, {required bool isAnime}) async => null;

  @override
  Future<SyncEntry> write(int malId, SyncEntry entry, {required bool isAnime}) async => entry;
}

class _FakeKitsuGraphql extends KitsuGraphql {
  int ratingsCalls = 0;

  @override
  Future<KitsuRatingFrequencies> ratingFrequencies(
    KitsuMediaKind kind,
    String id,
  ) async {
    ratingsCalls++;
    return const KitsuRatingFrequencies({20: 1});
  }
}

void main() {
  setUpAll(() async {
    await S.load(const Locale('en'));
    await initializeDateFormatting('en');
    dotenv.testLoad(
      fileInput: 'SIMKL_CLIENT_ID=v1_public_id\nSIMKL_V2_CLIENT_ID=v2_session_id',
    );
  });

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SessionScopedCaches.resetForTest();
    HomeSectionCache.clear();
  });

  tearDown(() {
    UserSimklV2.instance.clear();
    SessionScopedCaches.resetForTest();
    HomeSectionCache.clear();
  });

  group('F-21: AniList REPEATING round-trip & Remove visibility', () {
    test('StatusMaps and AnilistEntryClient round-trip REPEATING', () async {
      expect(
        StatusMaps.fromTracker('REPEATING', AccountType.anilist, true),
        'watching',
      );
      expect(
        StatusMaps.fromTracker('REPEATING', AccountType.anilist, false),
        'reading',
      );
      expect(
        StatusMaps.toTracker('watching', AccountType.anilist, repeating: true),
        'REPEATING',
      );
      expect(
        StatusMaps.toTracker('reading', AccountType.anilist, repeating: true),
        'REPEATING',
      );
      expect(
        StatusMaps.toTracker('watching', AccountType.anilist),
        'CURRENT',
      );

      Map<String, dynamic>? sentVars;
      final client = AnilistEntryClient(
        auth: _senderFor((r) async {
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          final query = body['query'] as String;
          if (query.contains('SaveMediaListEntry')) {
            sentVars = body['variables'] as Map<String, dynamic>;
            return _json200({
              'data': {
                'SaveMediaListEntry': {
                  'id': 99,
                  'status': sentVars!['status'],
                  'score': 9.0,
                  'progress': 6,
                }
              }
            });
          }
          return _json200({
            'data': {
              'Media': {
                'mediaListEntry': {
                  'id': 99,
                  'status': 'REPEATING',
                  'score': 8.0,
                  'progress': 5,
                }
              }
            }
          });
        }),
      );

      final read = (await client.read('101', isAnime: true))!;
      expect(read.status, 'watching');
      expect(read.repeating, isTrue);

      final written = await client.write(
        '101',
        read.copyWith(score: 9.0, progress: 6),
        isAnime: true,
      );
      expect(sentVars!['status'], 'REPEATING');
      expect(written.status, 'watching');
      expect(written.repeating, isTrue);
    });

    testWidgets('TrackerEntryEditor shows Remove and preserves REPEATING on Save',
        (tester) async {
      Map<String, dynamic>? savedVars;
      final client = AnilistEntryClient(
        auth: _senderFor((r) async {
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          savedVars = body['variables'] as Map<String, dynamic>;
          return _json200({
            'data': {
              'SaveMediaListEntry': {
                'id': 99,
                'status': savedVars!['status'],
                'score': 8.0,
                'progress': 5,
              }
            }
          });
        }),
      );
      final initial = AnilistEntryClient.parseEntry({
        'id': 99,
        'status': 'REPEATING',
        'score': 8.0,
        'progress': 5,
      }, true);
      final service = TrackerSyncService(
        clients: {AccountType.anilist: client},
        mal: _StubMal(),
      );

      await tester.pumpWidget(_app(TrackerEntryEditor(
        service: service,
        tracker: AccountType.anilist,
        trackerId: '101',
        malId: 1,
        category: 'anime',
        initial: initial,
      )));
      await tester.pumpAndSettle();

      expect(find.text(S.current.Sync_Remove_Title), findsOneWidget);

      await tester.tap(find.text(S.current.Sync_Save));
      await tester.pumpAndSettle();

      expect(savedVars, isNotNull);
      expect(savedVars!['status'], 'REPEATING');
    });
  });

  group('F-27: SimklClient.getPublic() V1 ID & unified sessionClient', () {
    test('SimklApi.sessionClient is unified with SimklClient.instance', () {
      expect(identical(SimklApi.sessionClient, SimklClient.instance), isTrue);
    });

    test('SimklClient.getPublic() sends V1 ID on transient V2 failure', () async {
      UserSimklV2.instance.setAuthResponse(SimklAuthResponse(
        accessToken: 'simkl_at_v2token',
        refreshToken: 'simkl_rt_v2refresh',
        expiresIn: 3600,
        createdTime: DateTime.now(),
      ));
      Uri? publicUri;
      Map<String, String>? publicHeaders;
      final client = SimklClient(
        auth: (send, {idempotent}) async {
          final mock = MockClient((_) async => http.Response('{}', 401));
          return send(mock, 'simkl_at_v2token');
        },
        publicGet: (uri, headers) async {
          publicUri = uri;
          publicHeaders = headers;
          return _json200([
            {'title': 'Frieren'}
          ]);
        },
        appVersion: () async => '1.0.0',
      );
      final api = SimklApi(client: client, signedIn: () => true);

      final items = await api.searchAnime('frieren');
      expect(items, hasLength(1));
      expect(publicUri?.queryParameters['client_id'], 'v1_public_id');
      expect(publicHeaders?['simkl-api-key'], 'v1_public_id');
      expect(publicHeaders?.containsKey('Authorization'), isFalse);
    });
  });

  group('F-28: SimklEntryClient.write rating removal & progress POST', () {
    test('calls /sync/ratings/remove when score == 0 and /sync/history for progress',
        () async {
      final calls = <(String path, Object? body)>[];
      final client = SimklEntryClient(
        auth: _senderFor((r) async {
          final body = r.body.isEmpty ? null : jsonDecode(r.body);
          calls.add((r.url.path, body));
          if (r.url.path == '/sync/all-items/anime') {
            return _json200({
              'anime': [
                {
                  'status': 'watching',
                  'user_rating': null,
                  'watched_episodes_count': 4,
                  'show': {
                    'ids': {'simkl': 11, 'mal': 5114}
                  }
                }
              ]
            });
          }
          return _json200({'ok': true});
        }),
      );

      await client.write(
        'mal:5114',
        const SyncEntry(status: 'watching', score: 0, progress: 4),
        isAnime: true,
      );

      final paths = [for (final c in calls) c.$1];
      expect(paths, contains('/sync/ratings/remove'));
      expect(paths, contains('/sync/history'));
      final ratingRemove =
          calls.firstWhere((c) => c.$1 == '/sync/ratings/remove').$2 as Map;
      expect(ratingRemove['shows'], [
        {
          'ids': {'mal': 5114}
        }
      ]);
      final history = calls.firstWhere((c) => c.$1 == '/sync/history').$2 as Map;
      expect(history['shows'], [
        {
          'ids': {'mal': 5114},
          'episodes': [
            {'number': 1},
            {'number': 2},
            {'number': 3},
            {'number': 4},
          ],
        }
      ]);
    });

    test('calls /sync/history/remove when progress decreases from cached value',
        () async {
      final calls = <(String path, Object? body)>[];
      final client = SimklEntryClient(
        auth: _senderFor((r) async {
          final body = r.body.isEmpty ? null : jsonDecode(r.body);
          calls.add((r.url.path, body));
          if (r.url.path == '/sync/all-items/anime') {
            return _json200({
              'anime': [
                {
                  'status': 'watching',
                  'user_rating': 8,
                  'watched_episodes_count': 5,
                  'show': {
                    'ids': {'simkl': 11, 'mal': 5114}
                  }
                }
              ]
            });
          }
          return _json200({'ok': true});
        }),
      );

      await client.read('mal:5114', isAnime: true);
      calls.clear();

      await client.write(
        'mal:5114',
        const SyncEntry(status: 'watching', progress: 3),
        isAnime: true,
      );

      final remove =
          calls.firstWhere((c) => c.$1 == '/sync/history/remove').$2 as Map;
      expect(remove['shows'], [
        {
          'ids': {'mal': 5114},
          'episodes': [
            {'number': 4},
            {'number': 5},
          ],
        }
      ]);
    });
  });

  group('F-29: KitsuApi UTF-8 & safe casts & KitsuEntrySheet retry', () {
    test('KitsuApi decodes UTF-8 non-ASCII titles without charset header', () async {
      const title = '進撃の巨人: Shimetsu Kaiyū';
      final api = KitsuApi(
        client: MockClient((_) async => http.Response.bytes(
              utf8.encode(jsonEncode({
                'data': [
                  {
                    'id': '7442',
                    'type': 'anime',
                    'attributes': {'canonicalTitle': title},
                  }
                ]
              })),
              200,
              headers: {'content-type': 'application/vnd.api+json'},
            )),
      );

      final resp = await api.searchAnime(query: 'shingeki');
      final rows = KitsuApi.flattenCollection(resp);
      expect(rows.single['canonicalTitle'], title);
    });

    test('KitsuApi flattenResource handles missing attributes safely', () {
      final flat = KitsuApi.flattenResource({'id': '1', 'type': 'anime'});
      expect(flat['id'], '1');
      expect(flat['type'], 'anime');
      expect(KitsuApi.flattenCollection({'data': null}), isEmpty);
    });

    testWidgets('KitsuEntrySheet retry after failed update() does not re-call add()',
        (tester) async {
      final lib = _RetryKitsuLibrary();
      await tester.pumpWidget(_app(KitsuEntrySheet(
        kind: KitsuMediaKind.anime,
        mediaId: '10',
        title: 'Frieren',
        total: 28,
        initial: null,
        load: false,
        service: lib,
      )));
      await tester.pumpAndSettle();

      // First save: add() succeeds, update() fails.
      await tester.tap(find.text(S.current.Kr_Add));
      await tester.pumpAndSettle();
      expect(lib.addCalls, 1);
      expect(lib.updateCalls, 1);
      expect(find.text(S.current.Kr_Save_Failed), findsOneWidget);

      // Second save (retry): must NOT call add() again; only update().
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(lib.addCalls, 1);
      expect(lib.updateCalls, 2);
    });
  });

  group('F-22b: SessionScopedCaches, username scoping & KitsuMediaDetailService cap', () {
    test('KitsuEntryClient scopes userId by username and clears via SessionScopedCaches',
        () async {
      var who = 'alice';
      var selfFetches = 0;
      final client = KitsuEntryClient(
        owner: () => who,
        auth: _senderFor((r) async {
          if (r.url.path.endsWith('/users')) {
            selfFetches++;
            return _json200({
              'data': [
                {'id': 'user-$selfFetches'}
              ]
            });
          }
          return _json200({'data': []});
        }),
      );

      await client.read('5', isAnime: true);
      await client.read('5', isAnime: true);
      expect(selfFetches, 1);

      // Switching username forces a fresh /users lookup.
      who = 'bob';
      await client.read('5', isAnime: true);
      expect(selfFetches, 2);

      // SessionScopedCaches.clearFor(kitsu) also clears cached _userId.
      SessionScopedCaches.clearFor(AccountType.kitsu);
      await client.read('5', isAnime: true);
      expect(selfFetches, 3);
    });

    test('SimklEntryClient & SimklListService scope by username and clear via SessionScopedCaches',
        () async {
      var who = 'alice';
      var entryFetches = 0;
      final entryClient = SimklEntryClient(
        owner: () => who,
        auth: _senderFor((_) async {
          entryFetches++;
          return _json200({'anime': []});
        }),
      );
      await entryClient.read('mal:1', isAnime: true);
      await entryClient.read('mal:1', isAnime: true);
      expect(entryFetches, 1);

      who = 'bob';
      await entryClient.read('mal:1', isAnime: true);
      expect(entryFetches, 2);

      var listFetches = 0;
      final simklClient = SimklClient(
        auth: _senderFor((r) async {
          if (r.url.path == '/sync/all-items/anime') listFetches++;
          return _json200({'anime': []});
        }),
        clientId: () => 'cid',
        appVersion: () async => '1.0.0',
      );
      final listService = SimklListService(client: simklClient, owner: () => who);
      await listService.anime();
      expect(listFetches, 1);

      SessionScopedCaches.clearFor(AccountType.simkl);

      await entryClient.read('mal:1', isAnime: true);
      expect(entryFetches, 3);
      await listService.anime();
      expect(listFetches, 2);
    });

    test('KitsuMediaDetailService caps cache size and clears via SessionScopedCaches',
        () async {
      final gql = _FakeKitsuGraphql();
      final service = KitsuMediaDetailService(graphql: gql, maxEntries: 2);

      await service.ratings(KitsuMediaKind.anime, '1');
      await service.ratings(KitsuMediaKind.anime, '2');
      await service.ratings(KitsuMediaKind.anime, '3');

      expect(service.cacheLength, 2);
      expect(
        service.peek<KitsuRatingFrequencies>(
            KitsuMediaDetailService.ratingsKey(KitsuMediaKind.anime, '1')),
        isNull,
        reason: 'oldest entry evicted',
      );
      expect(
        service.peek<KitsuRatingFrequencies>(
            KitsuMediaDetailService.ratingsKey(KitsuMediaKind.anime, '3')),
        isNotNull,
      );

      SessionScopedCaches.clearFor(AccountType.kitsu);
      expect(service.cacheLength, 0);
    });

    test('Kitsu & Simkl HomeSectionCache callbacks clear only their own tracker prefix',
        () {
      KitsuHomePage.registerSessionCaches();
      SimklHomePage.registerSessionCaches();

      HomeSectionCache.put('kitsu:userlist:alice:anime:all:10', ['k']);
      HomeSectionCache.put('simkl_continue_watching_alice_10', ['s']);
      HomeSectionCache.put('mal:userlist:alice', ['m']);

      SessionScopedCaches.clearFor(AccountType.kitsu);
      expect(
        HomeSectionCache.fresh<List>('kitsu:userlist:alice:anime:all:10',
            const Duration(hours: 1)),
        isNull,
      );
      expect(
        HomeSectionCache.fresh<List>('simkl_continue_watching_alice_10',
            const Duration(hours: 1)),
        isNotNull,
      );

      SessionScopedCaches.clearFor(AccountType.simkl);
      expect(
        HomeSectionCache.fresh<List>('simkl_continue_watching_alice_10',
            const Duration(hours: 1)),
        isNull,
      );
      expect(
        HomeSectionCache.fresh<List>(
            'mal:userlist:alice', const Duration(hours: 1)),
        isNotNull,
      );
    });
  });

  group('F-57b: Polish fixes', () {
    test('AnilistEntryClient handles non-integer mediaId safely', () async {
      final client = AnilistEntryClient(auth: _senderFor((_) async => _json200({})));
      expect(await client.read('not-an-int', isAnime: true), isNull);
      await expectLater(
        client.write('not-an-int', const SyncEntry(status: 'watching'), isAnime: true),
        throwsA(isA<SyncRequestFailed>()),
      );
    });

    test('TrackerSyncService.deleteTracker checks client.supports()', () async {
      final client = _FakeUnsupportedClient();
      final service = TrackerSyncService(
        clients: {AccountType.simkl: client},
        mal: _StubMal(),
      );
      expect(
        () => service.deleteTracker(AccountType.simkl, 'mal:1', 'manga'),
        throwsA(isA<SyncUnsupported>()),
      );
      expect(client.deleteCalled, isFalse);
    });

    test('TrackerSyncService._searchSimkl normalizes 0-10 score and checks non-empty poster',
        () async {
      final original = SimklClient.instance;
      addTearDown(() => SimklClient.instance = original);
      SimklClient.instance = SimklClient(
        auth: (_, {idempotent}) async => null,
        publicGet: (uri, headers) async => _json200([
          {
            'ids': {'simkl': 42},
            'title': 'Frieren',
            'poster': '',
            'ratings': {
              'simkl': {'rating': 8.4}
            },
          },
          {
            'ids': {'simkl': 43},
            'title': 'Dandadan',
            'poster': 'ab/cd',
            'ratings': {
              'simkl': {'rating': 9.1}
            },
          },
        ]),
        clientId: () => 'cid',
        appVersion: () async => '1.0.0',
      );
      final results =
          await TrackerSyncService().search(AccountType.simkl, 'frieren', 'anime');
      expect(results, hasLength(2));
      expect(results[0].imageUrl, isNull);
      expect(results[0].score, 84);
      expect(results[1].imageUrl, 'https://simkl.in/posters/ab/cd_m.webp');
      expect(results[1].score, 91);
    });

    testWidgets('SimklEditSheet persists partial save and preserves explicit status',
        (tester) async {
      var addCalls = 0;
      var historyCalls = 0;
      final client = SimklClient(
        auth: _senderFor((r) async {
          if (r.url.path == '/sync/add-to-list') {
            addCalls++;
            return _json200({'added': {}});
          }
          if (r.url.path == '/sync/history') {
            historyCalls++;
            if (historyCalls == 1) return http.Response('{}', 500);
            return _json200({'added': {}});
          }
          return _json200({});
        }),
        clientId: () => 'cid',
        appVersion: () async => '1.0.0',
      );
      final service = SimklListService(client: client, owner: () => 'alice');
      const entry = ListEntryView(
        id: 7,
        category: 'anime',
        title: 'Show',
        status: ListEntryStatus.current,
        progress: 11,
        total: 12,
        releaseState: ReleaseState.finished,
      );
      ListEditResult? popped;

      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.delegate.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  popped = await showSimklEditSheet(context, entry, service: service),
              child: const Text('open'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Explicitly pick On Hold and bump progress to 12/12.
      await tester.tap(find.text(ListEntryStatus.onHold.label(isAnime: true)));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pump();

      // First Save: save() succeeds, setProgress() fails.
      await tester.tap(find.widgetWithText(FilledButton, S.current.UserList_Save));
      await tester.pumpAndSettle();
      expect(addCalls, 1);
      expect(historyCalls, 1);

      // Retry Save: must skip add-to-list and retry history only, preserving onHold.
      await tester.tap(find.widgetWithText(FilledButton, S.current.UserList_Save));
      await tester.pumpAndSettle();
      expect(addCalls, 1);
      expect(historyCalls, 2);
      expect(popped, isA<ListEditUpdated>());
      final updated = (popped! as ListEditUpdated).entry;
      expect(updated.progress, 12);
      expect(updated.status, ListEntryStatus.onHold);
    });

    testWidgets('SimklTrendingCarousel updates fanart when item changes at same index',
        (tester) async {
      const first = SimklMedia(
        simklId: 1,
        title: 'First',
        fanartUrl: 'https://example.com/fanart1.jpg',
      );
      const second = SimklMedia(
        simklId: 2,
        title: 'Second',
        fanartUrl: 'https://example.com/fanart2.jpg',
      );

      await tester.pumpWidget(_app(SimklTrendingCarousel(
        items: const [first],
        onTap: (_) {},
      )));
      await tester.pump();
      expect(
        tester.widget<AppImage>(find.byType(AppImage).first).url,
        'https://example.com/fanart1.jpg',
      );

      await tester.pumpWidget(_app(SimklTrendingCarousel(
        items: const [second],
        onTap: (_) {},
      )));
      await tester.pump();
      expect(
        tester.widget<AppImage>(find.byType(AppImage).first).url,
        'https://example.com/fanart2.jpg',
      );
    });

    testWidgets('KitsuFeedList advances past empty-post page 1', (tester) async {
      var pageCalls = 0;
      final controller = KitsuFeedController((cursor) async {
        pageCalls++;
        if (cursor == null) {
          return const KitsuFeedPage(
            [
              KitsuFeedItem(
                activityId: 'a1',
                verb: KitsuFeedVerb.comment,
                foreignId: 'Comment:1',
                subjectId: '1',
                post: null,
              ),
            ],
            'cursor-2',
          );
        }
        return const KitsuFeedPage(
          [
            KitsuFeedItem(
              activityId: 'a2',
              verb: KitsuFeedVerb.post,
              foreignId: 'Post:42',
              subjectId: '42',
              post: KitsuFeedPost(
                id: 'post-42',
                content: 'Page 2 post!',
                user: KitsuFeedUser(id: 'u1', name: 'Alice'),
              ),
            ),
          ],
          null,
        );
      });
      addTearDown(controller.dispose);

      await tester.pumpWidget(_app(KitsuFeedList(
        controller: controller,
        onOpenPost: (_) {},
      )));
      await tester.pumpAndSettle();

      expect(pageCalls, 2);
      expect(find.text('Page 2 post!'), findsOneWidget);
    });

    testWidgets('KitsuProfileView offers Sign in again on KitsuSessionExpired',
        (tester) async {
      await tester.pumpWidget(_app(KitsuProfileView(
        loader: (_) async => throw const KitsuSessionExpired(),
      )));
      await tester.pumpAndSettle();

      expect(find.text(S.current.UserList_Sign_In_Again), findsOneWidget);
      expect(find.text(S.current.Prof_Retry), findsNothing);
    });

    testWidgets('KitsuPagedList keyed _Footer continues loading short pages',
        (tester) async {
      var pagesLoaded = 0;
      await tester.pumpWidget(_app(KitsuPagedList<String>(
        storageKey: 'test_short_pages',
        overlap: false,
        emptyText: 'Empty',
        createPager: () => KitsuPager<String>((after) async {
          pagesLoaded++;
          if (pagesLoaded == 1) {
            return const KitsuConnection(
              nodes: ['Row 1'],
              hasNextPage: true,
              endCursor: 'c1',
            );
          }
          if (pagesLoaded == 2) {
            return const KitsuConnection(
              nodes: ['Row 2'],
              hasNextPage: true,
              endCursor: 'c2',
            );
          }
          return const KitsuConnection(
            nodes: ['Row 3'],
            hasNextPage: false,
            endCursor: null,
          );
        }),
        itemBuilder: (_, item) => ListTile(title: Text(item)),
      )));
      await tester.pumpAndSettle();

      expect(pagesLoaded, 3);
      expect(find.text('Row 1'), findsOneWidget);
      expect(find.text('Row 2'), findsOneWidget);
      expect(find.text('Row 3'), findsOneWidget);
    });
  });
}
