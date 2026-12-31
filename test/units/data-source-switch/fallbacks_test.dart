import 'dart:async';
import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mwl_api/client/http_connect.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/sections/featured_section.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_fallbacks.dart';
import 'package:mywatchlist/data/services/api/MAL/web/friends_updates_api.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_web_client.dart';
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_client.dart';
import 'package:mywatchlist/data/services/api/jikan_source.dart';
import 'package:mywatchlist/data/services/api/mwl_api.dart';
import 'package:mywatchlist/data/services/auth/mal_web_session.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/reviews_feed.dart';
import 'package:mywatchlist/data/services/api/MAL/user_anime_statistics.dart' show ListStats;
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart' show ListEntryStatus;
import 'package:mywatchlist/ui/features/library/widgets/list/mal_user_list_adapter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'source_fakes.dart';

class _NoCookies implements WebViewCookies {
  @override
  Future<String?> read(String url) async => null;
  @override
  Future<void> clear(String url) async {}
}

String _fixture(String name) => File('test/units/data-source-switch/fixtures/$name').readAsStringSync();

void main() {
  late JikanClient original;

  setUpAll(() => dotenv.testLoad(fileInput: 'MAL_CLIENT_ID=cid'));

  setUp(() {
    original = JikanClient.instance;
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    JikanClient.instance = original;
    JikanFallbacks.reset();
  });

  group('#361: an empty fallback never wins against a loading Jikan leg', () {
    test('an empty list waits; the slower Jikan answer wins', () async {
      JikanFallbacks.headStart = Duration.zero;
      final result = await JikanFallbacks.race<List<int>>(
        jikan: () => Future.delayed(const Duration(milliseconds: 40), () => [1, 2, 3]),
        fallback: () async => <int>[],
      );
      expect(result.winner, RaceWinner.jikan);
      expect(result.value, [1, 2, 3]);
    });

    test('the empty answer is used when the Jikan leg fails', () async {
      JikanFallbacks.headStart = Duration.zero;
      final result = await JikanFallbacks.race<List<int>>(
        jikan: () => Future.delayed(const Duration(milliseconds: 20), () => throw StateError('down')),
        fallback: () async => <int>[],
      );
      expect(result.winner, RaceWinner.fallback);
      expect(result.value, isEmpty);
    });

    test('the empty answer is used when the budget ends', () async {
      JikanFallbacks.headStart = Duration.zero;
      JikanFallbacks.budget = const Duration(milliseconds: 50);
      final result = await JikanFallbacks.race<List<int>>(
        jikan: () => Completer<List<int>>().future,
        fallback: () async => <int>[],
      );
      expect(result.value, isEmpty);
    });

    test('a non-empty fallback still wins at once', () async {
      JikanFallbacks.headStart = Duration.zero;
      final result = await JikanFallbacks.race<List<int>>(
        jikan: () => Completer<List<int>>().future,
        fallback: () async => [7],
      );
      expect(result.winner, RaceWinner.fallback);
    });

    test('reviews prefer Tenrai primary and fall back to MAL HTML when Tenrai fails', () async {
      addTearDown(ReviewsFeed.resetLoaders);
      ReviewsFeed.tenraiLoader = ({
        required id,
        required category,
        required page,
        required sort,
        sentiments,
        reactions,
        orderBy,
        preliminary,
        spoilers,
      }) async =>
          AnimeReviewsResponse(
            data: [AnimeReview(malId: 10, review: 'Tenrai review', score: 9)],
            pagination: Pagination(lastVisiblePage: 3, hasNextPage: true),
          );
      JikanFallbacks.reviews = (id, category, page) async =>
          [AnimeReview(malId: 9, review: 'MAL fallback', score: 10)];
      final feed = ReviewsFeed(id: 21);
      await feed.start();
      expect(feed.failed, isFalse);
      expect(feed.reviews.single.review, 'Tenrai review');
      expect(feed.hasMore, isTrue);
      feed.dispose();

      // When Tenrai fails, ReviewsFeed falls back to MAL HTML.
      ReviewsFeed.tenraiLoader = ({
        required id,
        required category,
        required page,
        required sort,
        sentiments,
        reactions,
        orderBy,
        preliminary,
        spoilers,
      }) async =>
          throw StateError('tenrai down');
      final fallbackFeed = ReviewsFeed(id: 21);
      await fallbackFeed.start();
      expect(fallbackFeed.failed, isFalse);
      expect(fallbackFeed.reviews.single.review, 'MAL fallback');
      fallbackFeed.dispose();
    });

    test('all review sources unreachable: the feed fails instead of showing nothing', () async {
      addTearDown(ReviewsFeed.resetLoaders);
      final rig = SourceRig(probe: false, jikan: ServerMode.refused);
      await rig.source.start(await SharedPreferences.getInstance());
      JikanClient.instance = rig.client;
      ReviewsFeed.tenraiLoader = ({
        required id,
        required category,
        required page,
        required sort,
        sentiments,
        reactions,
        orderBy,
        preliminary,
        spoilers,
      }) async =>
          throw StateError('tenrai down');
      JikanFallbacks.reviews = (id, category, page) async =>
          throw const MwlApiNoAnswer('reviews', 'no answer');
      final feed = ReviewsFeed(id: 21);
      await feed.start();
      expect(feed.failed, isTrue);
      feed.dispose();
    });

  });

  group('Recently Updated By, all members, from MAL page', () {
    test('parser: header row skipped, rows read, next page seen', () {
      final page = parseAllUpdates(_fixture('anime_all.html'), now: DateTime.utc(2026, 10, 30, 12));
      expect(page.updates.map((u) => u.username), ['GBlaken', 'yugenop', 'jek50']);
      expect(page.updates.first.score, 9);
      expect(page.updates.first.status, 'Watching');
      expect(page.updates.first.episodesSeen, 231);
      expect(page.updates[2].score, isNull);
      expect(page.hasNextPage, isTrue);
      final jikanShape = userUpdatesFromHtml(page);
      expect(jikanShape.data.first.user?.username, 'GBlaken');
      expect(jikanShape.pagination.hasNextPage, isTrue);
    });

    test('fetchAll reads ?m=all without a session; page 2 uses show=75', () async {
      final sent = <Uri>[];
      final headers = <Map<String, String>>[];
      final api = FriendsUpdatesApi(
        client: MalWebClient(
          session: MalWebSession(cookies: _NoCookies(), platformSupported: true),
          minGap: Duration.zero,
          clientFactory: () => MockClient((r) async {
            sent.add(r.url);
            headers.add(r.headers);
            return http.Response(_fixture('anime_all.html'), 200,
                headers: {'content-type': 'text/html; charset=utf-8'});
          }),
        ),
      );
      final first = await api.fetchAll('anime', 21);
      expect(first.updates, hasLength(3));
      await api.fetchAll('manga', 13, page: 2);
      expect(sent[0].toString(), 'https://myanimelist.net/anime/21/_/stats?m=all');
      expect(sent[1].toString(), 'https://myanimelist.net/manga/13/_/stats?m=all&show=75');
      expect(headers.first.containsKey('Cookie'), isFalse);
    });

    test('MAL refusing the page fails (the section shows its error)', () async {
      final api = FriendsUpdatesApi(
        client: MalWebClient(
          session: MalWebSession(cookies: _NoCookies(), platformSupported: true),
          minGap: Duration.zero,
          clientFactory: () => MockClient((r) async => http.Response('', 403)),
        ),
      );
      await expectLater(api.fetchAll('anime', 21), throwsA(isA<MalWebActionFailed>()));
    });
  });

  test('manga statistics with Tenrai muted: no profile numbers -> routes to jikan-edge, never Tenrai', () async {
    final rig = SourceRig(probe: false);
    await rig.source.start(await SharedPreferences.getInstance());
    JikanClient.instance = rig.client;
    final adapter = MalUserListAdapter(owner: () => 'someone', mangaStats: (_) async => null);
    expect(await adapter.statusCounts('manga'), isNull);
    expect(rig.jikanServer.requests, hasLength(1));
    expect(rig.jikanServer.requests.single.path, '/v1/users/someone/statistics');
    expect(rig.tenraiServer.requests, isEmpty, reason: 'users/{name}/statistics is not on Tenrai');
  });

  test('manga statistics with Tenrai muted come from the MAL profile page', () async {
    final rig = SourceRig(probe: false);
    await rig.source.start(await SharedPreferences.getInstance());
    JikanClient.instance = rig.client;
    final adapter = MalUserListAdapter(
      owner: () => 'someone',
      mangaStats: (_) async => const ListStats(totalEntries: 37, current: 2, completed: 30, onHold: 1, planned: 4),
    );
    final counts = await adapter.statusCounts('manga');
    expect(counts![ListEntryStatus.completed], 30);
    expect(rig.jikanServer.requests, isEmpty);
    expect(rig.tenraiServer.requests, isEmpty);
  });

  group('F-15: FeaturedArticles and ReviewsFeed obey JikanSource mute and empty 200', () {
    late JikanSource savedSource;
    late TenraiClient savedTenrai;

    const fallbackHtml = '''
<html><body>
  <div class="news-unit clearfix">
    <div class="title"><a href="https://myanimelist.net/featured/123">Fallback Feature</a></div>
    <div class="text">Summary</div>
    <div class="information">
      <div class="info"><a href="/profile/ed">ed</a></div>
      <div class="pv">42 views</div>
    </div>
  </div>
</body></html>
''';

    late http.Client savedHttpClient;

    setUp(() {
      savedSource = JikanSource.instance;
      savedTenrai = TenraiClient.instance;
      savedHttpClient = HttpConnect.client;
      FeaturedArticles.reset();
    });

    tearDown(() {
      JikanSource.instance = savedSource;
      TenraiClient.instance = savedTenrai;
      HttpConnect.client = savedHttpClient;
      FeaturedArticles.reset();
      ReviewsFeed.resetLoaders();
    });

    test('FeaturedArticles does NOT fall back to MwlApi on HTTP 200 data: []', () async {
      final rig = SourceRig(probe: true);
      rig.tenraiServer.body = (_) => '{"data":[]}';
      await rig.source.start(await SharedPreferences.getInstance());
      JikanSource.instance = rig.source;
      TenraiClient.instance = rig.source.tenrai;

      final mwlCalls = <Uri>[];
      HttpConnect.client = MockClient((req) async {
        mwlCalls.add(req.url);
        return http.Response(fallbackHtml, 200);
      });
      final result = await FeaturedArticles.load(1, 'anime', 'Cowboy Bebop');

      expect(result.featuredArticles, isEmpty);
      expect(FeaturedArticles.isKnownEmpty(1, 'anime'), isTrue);
      expect(rig.tenraiServer.requests, hasLength(1));
      expect(mwlCalls, isEmpty, reason: 'HTTP 200 data: [] must never trigger MwlApi fallback');
    });

    test('FeaturedArticles skips Tenrai and falls back to MwlApi when Tenrai is muted', () async {
      final rig = SourceRig(probe: false);
      await rig.source.start(await SharedPreferences.getInstance());
      JikanSource.instance = rig.source;
      TenraiClient.instance = rig.source.tenrai;

      final mwlCalls = <Uri>[];
      HttpConnect.client = MockClient((req) async {
        mwlCalls.add(req.url);
        return http.Response(fallbackHtml, 200);
      });
      final result = await FeaturedArticles.load(2, 'anime', 'Cowboy Bebop');

      expect(rig.tenraiServer.requests, isEmpty, reason: 'muted Tenrai must not be called');
      expect(mwlCalls, isNotEmpty);
      expect(result.featuredArticles.single.title, 'Fallback Feature');
    });

    test('FeaturedArticles falls back to MwlApi on Tenrai 503 WITHOUT muting Tenrai', () async {
      final rig = SourceRig(probe: true, tenrai: ServerMode.error503);
      await rig.source.start(await SharedPreferences.getInstance());
      JikanSource.instance = rig.source;
      TenraiClient.instance = rig.source.tenrai;

      final mwlCalls = <Uri>[];
      HttpConnect.client = MockClient((req) async {
        mwlCalls.add(req.url);
        return http.Response(fallbackHtml, 200);
      });
      final result = await FeaturedArticles.load(3, 'anime', 'Cowboy Bebop');

      expect(rig.tenraiServer.requests, hasLength(1));
      expect(rig.source.active, DataSource.tenrai, reason: '5xx must not mute Tenrai');
      expect(rig.source.tenraiMuted, isFalse);
      expect(mwlCalls, isNotEmpty);
      expect(result.featuredArticles.single.title, 'Fallback Feature');
    });

    test('FeaturedArticles falls back to MwlApi on Tenrai network error AND mutes Tenrai',
        () async {
      final rig = SourceRig(probe: true, tenrai: ServerMode.refused);
      await rig.source.start(await SharedPreferences.getInstance());
      JikanSource.instance = rig.source;
      TenraiClient.instance = rig.source.tenrai;

      final mwlCalls = <Uri>[];
      HttpConnect.client = MockClient((req) async {
        mwlCalls.add(req.url);
        return http.Response(fallbackHtml, 200);
      });
      final result = await FeaturedArticles.load(4, 'anime', 'Cowboy Bebop');

      expect(rig.tenraiServer.requests, hasLength(1));
      expect(rig.source.active, DataSource.jikan, reason: 'network error mutes Tenrai');
      expect(rig.source.tenraiMuted, isTrue);
      expect(mwlCalls, isNotEmpty);
      expect(result.featuredArticles.single.title, 'Fallback Feature');
    });

    test('ReviewsFeed skips Tenrai when muted and does not fall back on HTTP 200 data: []',
        () async {
      // Empty 200 on active Tenrai: no fallback.
      final activeRig = SourceRig(probe: true);
      activeRig.tenraiServer.body = (_) =>
          '{"data":[],"pagination":{"last_visible_page":1,"has_next_page":false}}';
      await activeRig.source.start(await SharedPreferences.getInstance());
      JikanSource.instance = activeRig.source;
      TenraiClient.instance = activeRig.source.tenrai;
      var malCalled = 0;
      JikanFallbacks.reviews = (id, category, page) async {
        malCalled++;
        return [AnimeReview(malId: 9, review: 'MAL fallback', score: 10)];
      };
      final emptyFeed = ReviewsFeed(id: 21);
      await emptyFeed.start();
      expect(emptyFeed.failed, isFalse);
      expect(emptyFeed.reviews, isEmpty);
      expect(malCalled, 0, reason: 'HTTP 200 data: [] must not fall back');
      emptyFeed.dispose();

      // Muted Tenrai: skips Tenrai and falls back to MAL HTML.
      final mutedRig = SourceRig(probe: false);
      await mutedRig.source.start(await SharedPreferences.getInstance());
      JikanSource.instance = mutedRig.source;
      TenraiClient.instance = mutedRig.source.tenrai;
      final mutedFeed = ReviewsFeed(id: 21);
      await mutedFeed.start();
      expect(mutedRig.tenraiServer.requests, isEmpty, reason: 'muted Tenrai must not be called');
      expect(malCalled, 1);
      expect(mutedFeed.reviews.single.review, 'MAL fallback');
      mutedFeed.dispose();
    });
  });
}
