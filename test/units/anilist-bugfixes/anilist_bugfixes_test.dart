import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_media_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_notifications_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_settings_page.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_follow_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_notifications_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_profile_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_settings_service.dart'
    as al_settings;
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_home_sections.dart';
import 'package:mywatchlist/widgets/Anilist/home/anilist_season_screen.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_social.dart';
import 'package:mywatchlist/widgets/Anilist/settings/notification_types_sheet.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart'
    show HomeSectionCache;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart'
    show ListEntryStatus;

import '../../helpers/no_network.dart';
import '../../helpers/pump_app.dart';

Map<String, dynamic> _mediaJson(int id, String title) => {
      'id': id,
      'idMal': id + 1000,
      'type': 'ANIME',
      'format': 'TV',
      'status': 'RELEASING',
      'weightedScore': 80,
      'isAdult': false,
      'title': {'romaji': title, 'userPreferred': title},
      'coverImage': {'large': null},
    };

Map<String, dynamic> _seasonBatch(int id, String title) => {
      'data': {
        'tv': {
          'pageInfo': {'hasNextPage': false},
          'media': [_mediaJson(id, title)],
        },
        'short': {
          'pageInfo': {'hasNextPage': false},
          'media': <Object>[],
        },
        'movie': {
          'pageInfo': {'hasNextPage': false},
          'media': <Object>[],
        },
        'other': {
          'pageInfo': {'hasNextPage': false},
          'media': <Object>[],
        },
        'leftovers': {
          'pageInfo': {'hasNextPage': false},
          'media': <Object>[],
        },
      },
    };

class _FakeSettingsService extends al_settings.AnilistSettingsService {
  _FakeSettingsService({this.failUpdate = false});

  final bool failUpdate;

  static final al_settings.AnilistSettings sample =
      al_settings.AnilistSettings.fromViewer({
    'about': 'Bio',
    'donatorTier': 0,
    'donatorBadge': '',
    'options': {
      'titleLanguage': 'ROMAJI',
      'staffNameLanguage': 'ROMAJI_WESTERN',
      'displayAdultContent': false,
      'includeAdultContentInSearch': false,
      'includeAdultContentInQuickSearch': false,
      'displayAdultActivities': false,
      'airingNotifications': true,
      'profileColor': 'blue',
      'timezone': '',
      'activityMergeTime': 0,
      'restrictMessagesToFollowing': false,
      'notificationOptions': [
        {'type': 'AIRING', 'enabled': true},
      ],
      'disabledListActivity': <Object>[],
    },
    'mediaListOptions': {
      'scoreFormat': 'POINT_10',
      'rowOrder': 'score',
      'animeList': null,
      'mangaList': null,
    },
  });

  @override
  Future<al_settings.AnilistSettings> load() async => sample;

  @override
  Future<al_settings.AnilistSettings> update({
    String? about,
    al_settings.AnilistTitleLanguage? titleLanguage,
    al_settings.AnilistStaffNameLanguage? staffNameLanguage,
    bool? displayAdultContent,
    bool? includeAdultContentInSearch,
    bool? includeAdultContentInQuickSearch,
    bool? displayAdultActivities,
    bool? airingNotifications,
    al_settings.AnilistScoreFormat? scoreFormat,
    String? rowOrder,
    String? profileColor,
    String? donatorBadge,
    String? timezone,
    int? activityMergeTime,
    bool? restrictMessagesToFollowing,
    Map<String, bool>? notificationOptions,
    Map<String, bool>? disabledListActivity,
    Map<String, Object?>? animeListOptions,
    Map<String, Object?>? mangaListOptions,
  }) async {
    if (failUpdate) throw const AnilistError(500, 'Save failed');
    return sample;
  }
}

class _FakeFollowService extends AnilistFollowService {
  _FakeFollowService(this._pages) : super(signedIn: true);

  final List<AnilistUserPageResult> _pages;
  int calls = 0;

  @override
  Future<AnilistUserPageResult> users(
    int userId,
    AnilistSocialList list, {
    int page = 1,
    int perPage = 50,
    bool self = false,
  }) async {
    calls++;
    final index = page - 1;
    if (index < _pages.length) return _pages[index];
    return const AnilistUserPageResult([], hasNext: false);
  }
}

void main() {
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting('en');
    await S.load(const Locale('en'));
  });

  group('F-24: AnilistSeasonScreen season switch', () {
    testWidgets('shows loading while switching and renders the new season grid',
        (tester) async {
      final summerCompleter = Completer<http.Response>();
      final gql = AnilistGraphql(
        sender: (body, {required auth}) async {
          final query =
              (jsonDecode(body) as Map<String, dynamic>)['query'] as String;
          if (query.contains('season: SPRING')) {
            return http.Response(
              jsonEncode(_seasonBatch(1, 'Spring Show')),
              200,
            );
          }
          if (query.contains('season: SUMMER')) {
            return summerCompleter.future;
          }
          return http.Response(jsonEncode(_seasonBatch(99, 'Other')), 200);
        },
      );
      final discover = AnilistDiscoverService(
        client: gql,
        signedIn: () => false,
        appAdult: () => false,
      );
      final feeds = AnilistFeedsService(
        client: gql,
        discover: discover,
        signedIn: () => false,
        titleLang: () => 'ro',
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [S.delegate],
          home: AnilistSeasonScreen(
            season: 'SPRING',
            year: 2026,
            service: feeds,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Spring Show'), findsOneWidget);

      // Tap next season (SPRING 2026 -> SUMMER 2026).
      await tester.tap(find.byIcon(Icons.chevron_right_rounded));
      await tester.pump();

      // While SUMMER is in flight, must show loading spinner and not stale Spring Show.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Spring Show'), findsNothing);

      // Complete SUMMER request and verify the new season grid renders.
      summerCompleter.complete(
        http.Response(jsonEncode(_seasonBatch(2, 'Summer Show')), 200),
      );
      await tester.pumpAndSettle();

      expect(find.text('Summer Show'), findsOneWidget);
      expect(find.text('Spring Show'), findsNothing);
    });
  });

  group('F-25: AnilistGraphql HTTP 200 GraphQL errors', () {
    test('throws AnilistError when HTTP 200 returns errors with null data fields',
        () async {
      final gql = AnilistGraphql(
        sender: (_, {required auth}) async => http.Response(
          jsonEncode({
            'data': {'Page': null},
            'errors': [
              {'message': 'Internal Server Error', 'status': 500},
            ],
          }),
          200,
        ),
      );

      await expectLater(
        gql.query('query { Page { media { id } } }'),
        throwsA(
          isA<AnilistError>()
              .having((e) => e.statusCode, 'statusCode', 500)
              .having((e) => e.message, 'message', 'Internal Server Error'),
        ),
      );
    });

    test('discover row does not silently cache [] on HTTP 200 GraphQL error',
        () async {
      var calls = 0;
      final gql = AnilistGraphql(
        sender: (_, {required auth}) async {
          calls++;
          if (calls == 1) {
            return http.Response(
              jsonEncode({
                'data': {'Page': null},
                'errors': [
                  {'message': 'Temporary failure', 'status': 503},
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'data': {
                'Page': {
                  'pageInfo': {'hasNextPage': false},
                  'media': [_mediaJson(10, 'Recovered Title')],
                },
              },
            }),
            200,
          );
        },
      );
      final discover = AnilistDiscoverService(
        client: gql,
        signedIn: () => false,
        appAdult: () => false,
      );
      const q = AnilistMediaQuery(category: 'anime', sort: 'TRENDING_DESC');

      await expectLater(discover.row(q), throwsA(isA<AnilistError>()));
      final items = await discover.row(q);
      expect(items.map((m) => m.title), ['Recovered Title']);
      expect(calls, 2);
    });
  });

  group('F-26: Notification parsing & duplicate-ID deduplication', () {
    test('MediaMergeNotification parses deletedMediaTitles list joined by ", "',
        () {
      final n = AnilistNotification.fromJson({
        '__typename': 'MediaMergeNotification',
        'id': 42,
        'type': 'MEDIA_MERGE',
        'deletedMediaTitles': ['Old Title A', 'Old Title B'],
        'reason': 'Duplicate entry',
        'createdAt': 1793000000,
        'media': {
          'id': 21,
          'type': 'ANIME',
          'title': {'userPreferred': 'Merged Target'},
          'coverImage': {'medium': null},
        },
      });

      expect(n, isNotNull);
      expect(n!.kind, AnilistNotificationKind.mediaMerge);
      expect(n.otherTitle, 'Old Title A, Old Title B');
    });

    testWidgets('AnilistNotificationsPage deduplicates overlapping paged IDs',
        (tester) async {
      Map<String, dynamic> notif(int id, int ep) => {
            '__typename': 'AiringNotification',
            'id': id,
            'type': 'AIRING',
            'episode': ep,
            'createdAt': 1793247420 - id * 100,
            'media': {
              'id': 100 + id,
              'type': 'ANIME',
              'title': {'userPreferred': 'Anime $id'},
              'coverImage': {'medium': null},
            },
          };

      final gql = AnilistGraphql(
        sender: (body, {required auth}) async {
          final decoded = jsonDecode(body) as Map<String, dynamic>;
          final query = decoded['query'] as String;
          if (query.contains('resetNotificationCount: true')) {
            return http.Response(
              jsonEncode({
                'data': {'Page': {'notifications': <Object>[]}},
              }),
              200,
            );
          }
          final page = (decoded['variables'] as Map)['page'] as int? ?? 1;
          if (page == 1) {
            return http.Response(
              jsonEncode({
                'data': {
                  'Viewer': {'unreadNotificationCount': 1},
                  'Page': {
                    'pageInfo': {'hasNextPage': true},
                    'notifications': [
                      for (var i = 1; i <= 15; i++) notif(i, i),
                    ],
                  },
                },
              }),
              200,
            );
          }
          // Page 2 overlaps IDs 14 and 15 from page 1.
          return http.Response(
            jsonEncode({
              'data': {
                'Viewer': {'unreadNotificationCount': 1},
                'Page': {
                  'pageInfo': {'hasNextPage': false},
                  'notifications': [notif(14, 14), notif(15, 15), notif(16, 16)],
                },
              },
            }),
            200,
          );
        },
      );

      final service = AnilistNotificationsService(client: gql, signedIn: true);
      final unread = AnilistUnreadCount(service: service)..markedRead();

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [S.delegate],
          home: AnilistNotificationsPage(service: service, unread: unread),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll to bottom to trigger page 2 load.
      await tester.drag(find.byType(ListView).last, const Offset(0, -1500));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey(15)), findsOneWidget);
      expect(find.byKey(const ValueKey(16)), findsOneWidget);
    });
  });

  group('F-57a: point10.fromRaw clamping, barHeight guard & mutual load-more',
      () {
    test('point10.fromRaw clamps 1..4 to 1 while keeping 0 as 0', () {
      expect(AnilistScoreFormat.point10.fromRaw(0), 0);
      expect(AnilistScoreFormat.point10.fromRaw(1), 1);
      expect(AnilistScoreFormat.point10.fromRaw(2), 1);
      expect(AnilistScoreFormat.point10.fromRaw(3), 1);
      expect(AnilistScoreFormat.point10.fromRaw(4), 1);
      expect(AnilistScoreFormat.point10.fromRaw(5), 1);
      expect(AnilistScoreFormat.point10.fromRaw(100), 10);
      expect(AnilistScoreFormat.point10.format(3), '1');
    });

    testWidgets('AnilistMediaPage handles barHeight >= 200 without crashing',
        (tester) async {
      final gql = AnilistGraphql(
        sender: (_, {required auth}) async => http.Response(
          jsonEncode({
            'data': {
              'media': {
                'id': 154587,
                'type': 'ANIME',
                'format': 'TV',
                'status': 'FINISHED',
                'siteUrl': 'https://anilist.co/anime/154587',
                'title': {'userPreferred': 'Frieren'},
                'description': '<p>A short synopsis.</p>',
                'genres': ['Adventure', 'Fantasy'],
                'tags': [
                  for (var i = 1; i <= 12; i++)
                    {
                      'id': i,
                      'name': 'Tag $i',
                      'rank': 80,
                      'isGeneralSpoiler': false,
                      'isMediaSpoiler': false,
                      'isAdult': false,
                    },
                ],
              },
              'threads': {
                'pageInfo': {'hasNextPage': false},
                'threads': <Object>[],
              },
            },
          }),
          200,
        ),
      );
      final service = AnilistMediaDetailService(client: gql, signedIn: false);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [S.delegate],
          home: Builder(
            builder: (context) => MediaQuery(
              // top padding 160 + kToolbarHeight (56) = 216 >= 200 (_bannerHeight)
              data: MediaQuery.of(context).copyWith(
                padding: const EdgeInsets.only(top: 160),
              ),
              child: AnilistMediaPage(id: 154587, service: service),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -250));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'AnilistSocialTab offers Load More on empty mutual pages when hasNext is true',
        (tester) async {
      final follow = _FakeFollowService([
        const AnilistUserPageResult([], hasNext: true),
        const AnilistUserPageResult([], hasNext: true),
        const AnilistUserPageResult([], hasNext: true),
        const AnilistUserPageResult([], hasNext: true),
        const AnilistUserPageResult(
          [AnilistUserRow(id: 7, name: 'MutualFriend', isFollowing: true, isFollower: true)],
          hasNext: false,
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [S.delegate],
          home: Scaffold(
            body: NestedScrollView(
              headerSliverBuilder: (context, _) => [
                SliverOverlapAbsorber(
                  handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
                  sliver: const SliverToBoxAdapter(child: SizedBox.shrink()),
                ),
              ],
              body: AnilistSocialTab(
                userId: 1,
                username: 'alice',
                isSelf: true,
                initial: AnilistSocialList.mutual,
                service: follow,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(follow.calls, 4);
      expect(find.text(S.current.Load_More), findsOneWidget);

      await tester.tap(find.text(S.current.Load_More));
      await tester.pumpAndSettle();

      expect(follow.calls, 5);
      expect(find.text('MutualFriend'), findsOneWidget);
    });
  });

  group('F-22a: SessionScopedCaches.clearFor(AccountType.anilist)', () {
    late AnilistMediaDetailService origMedia;
    late AnilistDiscoverService origDiscover;
    late AnilistFeedsService origFeeds;
    late AnilistProfileService origProfile;

    setUp(() {
      origMedia = AnilistMediaDetailService.instance;
      origDiscover = AnilistDiscoverService.instance;
      origFeeds = AnilistFeedsService.instance;
      origProfile = AnilistProfileService.instance;
      HomeSectionCache.clear();
    });

    tearDown(() {
      AnilistMediaDetailService.instance = origMedia;
      AnilistDiscoverService.instance = origDiscover;
      AnilistFeedsService.instance = origFeeds;
      AnilistProfileService.instance = origProfile;
      HomeSectionCache.clear();
    });

    test('clears AniList detail, discover, feeds, profile and home userlist caches',
        () async {
      var discoverCalls = 0;
      var feedCalls = 0;
      var profileCalls = 0;

      final discoverGql = AnilistGraphql(
        sender: (_, {required auth}) async {
          discoverCalls++;
          return http.Response(
            jsonEncode({
              'data': {
                'Page': {
                  'pageInfo': {'hasNextPage': false},
                  'media': [_mediaJson(1, 'Row Item')],
                },
              },
            }),
            200,
          );
        },
      );
      final feedsGql = AnilistGraphql(
        sender: (_, {required auth}) async {
          feedCalls++;
          return http.Response(
            jsonEncode(_seasonBatch(2, 'Season Item')),
            200,
          );
        },
      );
      final profileGql = AnilistGraphql(
        sender: (_, {required auth}) async {
          profileCalls++;
          return http.Response(
            jsonEncode({
              'data': {
                'User': {'id': 1, 'name': 'alice'},
              },
            }),
            200,
          );
        },
      );

      AnilistMediaDetailService.instance =
          AnilistMediaDetailService(signedIn: false);
      AnilistDiscoverService.instance = AnilistDiscoverService(
        client: discoverGql,
        signedIn: () => false,
        appAdult: () => false,
      );
      AnilistFeedsService.instance = AnilistFeedsService(
        client: feedsGql,
        discover: AnilistDiscoverService.instance,
        signedIn: () => false,
        titleLang: () => 'ro',
      );
      AnilistProfileService.instance =
          AnilistProfileService(client: profileGql, signedIn: false);

      // Populate all AniList caches.
      AnilistMediaDetailService.instance.keep(
        const AnilistMediaDetail(
          id: 99,
          category: 'anime',
          title: 'Cached Title',
          siteUrl: 'https://anilist.co/anime/99',
        ),
      );
      const q = AnilistMediaQuery(category: 'anime', sort: 'TRENDING_DESC');
      await AnilistDiscoverService.instance.row(q);
      await AnilistFeedsService.instance.season('SPRING', 2026);
      await AnilistProfileService.instance.load(username: 'alice');
      final userListKey = AnilistHomeSection.userListCacheKey(
        username: 'alice',
        adult: false,
        titleLang: 'ro',
        category: 'anime',
        status: ListEntryStatus.current,
        itemCount: 10,
      );
      HomeSectionCache.put(userListKey, ['alice']);
      HomeSectionCache.put('forum:1', ['keep']);

      expect(AnilistMediaDetailService.instance.peek(99), isNotNull);
      expect(AnilistProfileService.instance.kept('alice'), isNotNull);
      expect(discoverCalls, 1);
      expect(feedCalls, 1);
      expect(profileCalls, 1);

      // Trigger AniList session cache clear.
      SessionScopedCaches.clearFor(AccountType.anilist);

      expect(AnilistMediaDetailService.instance.peek(99), isNull);
      expect(AnilistProfileService.instance.kept('alice'), isNull);
      expect(
        HomeSectionCache.fresh<List<Object>>(
          userListKey,
          const Duration(hours: 1),
        ),
        isNull,
      );
      expect(
        HomeSectionCache.fresh<List<Object>>(
          'forum:1',
          const Duration(hours: 1),
        ),
        isNotNull,
      );

      // Subsequent calls must hit the network again (caches were cleared).
      await AnilistDiscoverService.instance.row(q);
      await AnilistFeedsService.instance.season('SPRING', 2026);
      await AnilistProfileService.instance.load(username: 'alice');
      expect(discoverCalls, 2);
      expect(feedCalls, 2);
      expect(profileCalls, 2);
    });

    test('media detail, discover rows, and userListCacheKey scope by user/adult/lang and enforce LRU',
        () async {
      // Media detail scoping & LRU cap
      var user = 'u:alice';
      var adult = false;
      var lang = 'ro';
      final mediaSvc = AnilistMediaDetailService(
        signedIn: true,
        userScope: () => user,
        adultScope: () => adult,
        titleLang: () => lang,
        maxCacheEntries: 2,
      );
      AnilistMediaDetail detailOf(int id, String title) => AnilistMediaDetail(
            id: id,
            category: 'anime',
            title: title,
            siteUrl: 'https://anilist.co/anime/$id',
          );

      mediaSvc.keep(detailOf(1, 'Alice Title 1'));
      mediaSvc.keep(detailOf(2, 'Alice Title 2'));
      // Touch 1 so 2 becomes least recently used.
      expect(mediaSvc.peek(1)?.title, 'Alice Title 1');
      mediaSvc.keep(detailOf(3, 'Alice Title 3'));
      expect(mediaSvc.peek(2), isNull, reason: 'LRU cap evicts least recently used');
      expect(mediaSvc.peek(1)?.title, 'Alice Title 1');
      expect(mediaSvc.peek(3)?.title, 'Alice Title 3');

      // Changing user, adult, or lang isolates the cache key.
      user = 'u:bob';
      expect(mediaSvc.peek(1), isNull);
      user = 'u:alice';
      adult = true;
      expect(mediaSvc.peek(1), isNull);
      adult = false;
      lang = 'en';
      expect(mediaSvc.peek(1), isNull);
      lang = 'ro';
      expect(mediaSvc.peek(1)?.title, 'Alice Title 1');

      // Discover row scoping & LRU cap
      var rowCalls = 0;
      final rowGql = AnilistGraphql(
        sender: (_, {required auth}) async {
          rowCalls++;
          return http.Response(
            jsonEncode({
              'data': {
                'Page': {
                  'pageInfo': {'hasNextPage': false},
                  'media': [_mediaJson(rowCalls, 'Row $rowCalls')],
                },
              },
            }),
            200,
          );
        },
      );
      var rowLang = 'ro';
      var rowAdult = false;
      var rowUser = 'u:alice';
      final discoverSvc = AnilistDiscoverService(
        client: rowGql,
        signedIn: () => false,
        appAdult: () => rowAdult,
        titleLang: () => rowLang,
        userScope: () => rowUser,
        maxRowEntries: 2,
      );
      const q1 = AnilistMediaQuery(category: 'anime', sort: 'TRENDING_DESC');
      const q2 = AnilistMediaQuery(category: 'anime', sort: 'SCORE_DESC');
      const q3 = AnilistMediaQuery(category: 'anime', sort: 'POPULARITY_DESC');

      await discoverSvc.row(q1);
      await discoverSvc.row(q1);
      expect(rowCalls, 1);

      rowLang = 'en';
      await discoverSvc.row(q1);
      expect(rowCalls, 2);

      rowAdult = true;
      await discoverSvc.row(q2);
      expect(rowCalls, 3);

      // LRU cap is 2: fetching q3 evicts the oldest entry (q1 with ro).
      await discoverSvc.row(q3);
      expect(rowCalls, 4);

      rowLang = 'ro';
      rowAdult = false;
      await discoverSvc.row(q1);
      expect(rowCalls, 5, reason: 'evicted entry refetches');

      // Home userlist cache key varies by user, adult, and titleLang.
      final kAlice = AnilistHomeSection.userListCacheKey(
        username: 'alice',
        adult: false,
        titleLang: 'ro',
        category: 'anime',
        status: null,
        itemCount: 10,
      );
      final kBob = AnilistHomeSection.userListCacheKey(
        username: 'bob',
        adult: false,
        titleLang: 'ro',
        category: 'anime',
        status: null,
        itemCount: 10,
      );
      final kAdult = AnilistHomeSection.userListCacheKey(
        username: 'alice',
        adult: true,
        titleLang: 'ro',
        category: 'anime',
        status: null,
        itemCount: 10,
      );
      final kEn = AnilistHomeSection.userListCacheKey(
        username: 'alice',
        adult: false,
        titleLang: 'en',
        category: 'anime',
        status: null,
        itemCount: 10,
      );
      expect({kAlice, kBob, kAdult, kEn}, hasLength(4));
    });
  });

  group('F-23: Settings cache invalidation & notification toggle revert', () {
    testWidgets('reverts optimistic notification toggle when save fails',
        (tester) async {
      await pumpInApp(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showNotificationTypesSheet(
                context,
                enabled: const {'AIRING': true},
                onChanged: (_, __) async =>
                    throw const AnilistError(500, 'Save failed'),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final firstSwitch = find.byType(SwitchListTile).first;
      expect(tester.widget<SwitchListTile>(firstSwitch).value, isTrue);

      await tester.tap(firstSwitch);
      await tester.pumpAndSettle();

      // Failed save must revert the switch back to true.
      expect(tester.widget<SwitchListTile>(firstSwitch).value, isTrue);
    });

    testWidgets(
        'AnilistSettingsPage reverts notification toggle in sheet on update failure',
        (tester) async {
      await pumpInApp(
        tester,
        AnilistSettingsPage(service: _FakeSettingsService(failUpdate: true)),
      );
      await tester.pumpAndSettle();

      final notifTile = find.text(S.current.Als_Notif_Types);
      await tester.scrollUntilVisible(notifTile, 200);
      await tester.ensureVisible(notifTile);
      await tester.pumpAndSettle();
      await tester.tap(notifTile);
      await tester.pumpAndSettle();

      final sheetSwitch = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(SwitchListTile),
      ).first;
      expect(tester.widget<SwitchListTile>(sheetSwitch).value, isTrue);

      await tester.tap(sheetSwitch);
      await tester.pumpAndSettle();

      expect(tester.widget<SwitchListTile>(sheetSwitch).value, isTrue);
    });

    testWidgets('AnilistSettingsPage invalidates AniList caches on save',
        (tester) async {
      final origMedia = AnilistMediaDetailService.instance;
      addTearDown(() {
        AnilistMediaDetailService.instance = origMedia;
        HomeSectionCache.clear();
      });

      AnilistMediaDetailService.instance =
          AnilistMediaDetailService(signedIn: false);
      AnilistMediaDetailService.instance.keep(
        const AnilistMediaDetail(
          id: 500,
          category: 'anime',
          title: 'Stale Title',
          siteUrl: 'https://anilist.co/anime/500',
        ),
      );
      HomeSectionCache.put('al:userlist:alice:0:ro:anime:all:10', ['stale']);

      await pumpInApp(
        tester,
        AnilistSettingsPage(service: _FakeSettingsService()),
      );
      await tester.pumpAndSettle();

      final adultSwitch = find.text('Display adult content');
      await tester.scrollUntilVisible(adultSwitch, 200);
      await tester.ensureVisible(adultSwitch);
      await tester.pumpAndSettle();
      await tester.tap(adultSwitch);
      await tester.pumpAndSettle();

      expect(AnilistMediaDetailService.instance.peek(500), isNull);
      expect(
        HomeSectionCache.fresh<List<Object>>(
          'al:userlist:alice:0:ro:anime:all:10',
          const Duration(hours: 1),
        ),
        isNull,
      );
    });
  });
}
