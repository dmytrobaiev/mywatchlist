import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/episodes/episodes_screen.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_episode.dart' as ep;
import 'package:mywatchlist/services/api/Jikan/jikan_anime_forum.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_news.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_animeuserupdate.dart' as uu;
import 'package:mywatchlist/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_fallbacks.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/episodes_page.dart';
import 'package:mywatchlist/services/api/MAL/web/friends_updates_api.dart';
import 'package:mywatchlist/services/api/MAL/web/mal_web_client.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_client.dart';
import 'package:mywatchlist/services/api/jikan_source.dart';
import 'package:mywatchlist/services/auth/mal_auth_v2.dart';
import 'package:mywatchlist/services/auth/mal_web_session.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/MAL/content/userupdate_widget.dart';
import 'package:mywatchlist/widgets/MAL/content/videowidget.dart';
import 'package:mywatchlist/widgets/MAL/home/show_news.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(body: home),
    );

class _FakeCookies implements WebViewCookies {
  String? jar;
  _FakeCookies([this.jar]);
  @override
  Future<String?> read(String url) async => jar;
  @override
  Future<void> clear(String url) async => jar = null;
}

const String _sampleStatsTableHtml = '''
<!DOCTYPE html>
<html>
<head>
  <title>Sousou no Frieren - Statistics - MyAnimeList.net</title>
  <meta name="csrf_token" content="abc123">
</head>
<body>
  <div class="wrapper">Huge unrelated header content</div>
  <table class="table-recently-updated" width="100%">
    <tr><td class="fw-b">Member</td><td class="fw-b">Score</td><td class="fw-b">Status</td><td class="fw-b">Episodes</td><td class="fw-b">Date</td></tr>
    <tr>
      <td><a href="/profile/frieren_fan" style="background-image:url(https://cdn.myanimelist.net/images/userimages/1.jpg)"></a><a href="/profile/frieren_fan">frieren_fan</a></td>
      <td>10</td>
      <td>Completed</td>
      <td>28 / 28</td>
      <td>2 minutes ago</td>
    </tr>
  </table>
  <div class="pagination"><a href="/anime/52991/_/stats?m=all&amp;show=75">Next Page</a></div>
</body>
</html>
''';

uu.AnimeUserUpdatesResponse _singleUpdate(String username) =>
    uu.AnimeUserUpdatesResponse(
      data: [
        uu.AnimeUserUpdate(
          user: uu.User(username: username),
          score: 9,
          status: 'Watching',
          episodesSeen: 12,
          episodesTotal: 28,
          date: '2026-11-30T08:00:00Z',
        ),
      ],
      pagination: uu.Pagination(hasNextPage: false),
    );

void main() {
  setUpAll(() async {
    await S.load(const Locale('en'));
  });

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  group('Player overlay math & MinimalSeekBar hold-drag', () {
    test('formatBracketDelta and formatSeekHint match reference layout', () {
      expect(VideoPlayerOverlayMath.formatBracketDelta(50), '[+00:50]');
      expect(VideoPlayerOverlayMath.formatBracketDelta(-10), '[-00:10]');
      expect(VideoPlayerOverlayMath.formatBracketDelta(3900), '[+1:05:00]');
      expect(
        VideoPlayerOverlayMath.formatSeekHint(
            targetSeconds: 86, deltaSeconds: 50),
        '01:26 [+00:50]',
      );
      expect(
        VideoPlayerOverlayMath.formatSeekHint(
            targetSeconds: 36, deltaSeconds: -10),
        '00:36 [-00:10]',
      );
    });

    test('accumulateDoubleTap stacks same-side taps and resets on side switch',
        () {
      var acc = VideoPlayerOverlayMath.accumulateDoubleTap(
        currentSeconds: 0,
        currentIsRight: null,
        tapIsRight: true,
      );
      expect(acc, 10);
      expect(VideoPlayerOverlayMath.formatSideDoubleTap(acc), '+10');

      acc = VideoPlayerOverlayMath.accumulateDoubleTap(
        currentSeconds: acc,
        currentIsRight: true,
        tapIsRight: true,
      );
      expect(acc, 20);
      expect(VideoPlayerOverlayMath.formatSideDoubleTap(acc), '+20');

      acc = VideoPlayerOverlayMath.accumulateDoubleTap(
        currentSeconds: acc,
        currentIsRight: true,
        tapIsRight: false,
      );
      expect(acc, -10);
      expect(VideoPlayerOverlayMath.formatSideDoubleTap(acc), '-10');
    });

    testWidgets('MinimalSeekBar hold-drag commits seek only once on release',
        (tester) async {
      final starts = <double>[];
      final updates = <double>[];
      final ends = <double>[];

      await tester.pumpWidget(_app(Center(
        child: SizedBox(
          width: 200,
          child: MinimalSeekBar(
            played: 0.2,
            buffered: 0.5,
            activeColor: Colors.red,
            onScrubStart: starts.add,
            onScrubUpdate: updates.add,
            onScrubEnd: ends.add,
          ),
        ),
      )));

      final rect = tester.getRect(find.byType(MinimalSeekBar));
      final gesture =
          await tester.startGesture(Offset(rect.left + 40, rect.center.dy));
      await tester.pump();

      // Finger-down starts visual scrubbing without prematurely committing seek.
      expect(starts, isNotEmpty);
      expect(ends, isEmpty);

      await gesture.moveTo(Offset(rect.left + 120, rect.center.dy));
      await tester.pump();
      await gesture.moveTo(Offset(rect.left + 160, rect.center.dy));
      await tester.pump();
      expect(updates, isNotEmpty);
      expect(ends, isEmpty);

      await gesture.up();
      await tester.pump();
      expect(ends, hasLength(1));
      expect(ends.single, closeTo(0.8, 0.05));
    });

    testWidgets('MinimalSeekBar clean tap commits once on tap-up',
        (tester) async {
      final ends = <double>[];

      await tester.pumpWidget(_app(Center(
        child: SizedBox(
          width: 200,
          child: MinimalSeekBar(
            played: 0.1,
            buffered: 0.5,
            activeColor: Colors.red,
            onScrubStart: (_) {},
            onScrubUpdate: (_) {},
            onScrubEnd: ends.add,
          ),
        ),
      )));

      final rect = tester.getRect(find.byType(MinimalSeekBar));
      await tester.tapAt(Offset(rect.left + 100, rect.center.dy));
      await tester.pump();
      expect(ends, hasLength(1));
      expect(ends.single, closeTo(0.5, 0.05));
    });
  });

  group('Episodes & cross-API consistency', () {
    late JikanClient originalClient;

    setUp(() {
      originalClient = JikanClient.instance;
      MalEpisodesPage.reset();
      JikanFallbacks.reset();
    });

    tearDown(() {
      JikanClient.instance = originalClient;
      MalEpisodesPage.reset();
      JikanFallbacks.reset();
    });

    test('parseJikanDate and formatJikanDisplayDate normalize all API formats',
        () {
      expect(parseJikanDate('2023-09-29T00:00:00+00:00')?.year, 2023);
      expect(parseJikanDate('Sep 29, 2023'), DateTime(2023, 9, 29));
      expect(parseJikanDate('Jun 30, 9:26 AM'), isNull);
      expect(parseJikanDate('?'), isNull);

      expect(formatJikanDisplayDate('Sep 29, 2023', 'en'), 'Sep 29, 2023');
      expect(
        formatJikanDisplayDate('2023-09-29T00:00:00+00:00', 'en'),
        'Sep 29, 2023',
      );
      expect(formatJikanDisplayDate('Jun 30, 9:26 AM', 'en'), 'Jun 30');
      expect(formatJikanDisplayDate('Nov 27', 'en'), 'Nov 27');
    });

    test('parses jikan-edge aired, score, and forumReplies into EpisodeEntry',
        () async {
      final source = JikanSource();
      await source.setDebugOverride(DebugApiOverride.jikanEdge);
      JikanClient.instance = JikanClient(
        source: source,
        minInterval: Duration.zero,
        client: MockClient((_) async => http.Response(
              jsonEncode({
                'meta': {
                  'pagination': {'hasNextPage': false}
                },
                'data': [
                  {
                    'number': 1,
                    'title': "The Journey's End",
                    'titleJapanese': '冒険の終わり',
                    'url': 'https://myanimelist.net/anime/52991/_/episode/1',
                    'aired': 'Sep 29, 2023',
                    'score': 4.28,
                    'forumReplies': 791,
                    'filler': false,
                    'recap': false,
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            )),
      );

      final page = await MalEpisodesPage.load(52991);
      expect(page.episodes, hasLength(1));
      final first = page.episodes.first;
      expect(first.number, 1);
      expect(first.aired, DateTime(2023, 9, 29));
      expect(first.score, 4.28);
      expect(first.replies, 791);
    });

    test('parses Tenrai score, replies, and inline synopsis into EpisodeEntry',
        () async {
      final parsed = ep.AnimeEpisodesResponse.fromJson({
        'pagination': {'last_visible_page': 1, 'has_next_page': false},
        'data': [
          {
            'mal_id': 1,
            'url': 'https://myanimelist.net/anime/52991/_/episode/1',
            'title': "The Journey's End",
            'aired': '2023-09-29T00:00:00+00:00',
            'score': 4.28,
            'replies': 791,
            'synopsis': 'After a 10-year quest, Frieren returns.',
            'forum_url': 'https://myanimelist.net/forum/?topicid=2119201',
            'filler': false,
            'recap': false,
          },
        ],
      });
      final source = JikanSource();
      await source.setDebugOverride(DebugApiOverride.tenrai);
      JikanClient.instance = JikanClient(source: source, minInterval: Duration.zero);
      MalEpisodesPage.jikanPage = (_, __) async => parsed.data;

      final page = await MalEpisodesPage.load(52991);
      final first = page.episodes.first;
      expect(first.aired?.year, 2023);
      expect(first.score, 4.28);
      expect(first.replies, 791);
      expect(first.topicId, 2119201);
      expect(first.synopsis, 'After a 10-year quest, Frieren returns.');
    });

    test('JikanApi.getAnimeForum honors DebugApiOverride for jikanEdge, tenrai, and malHtml',
        () async {
      final jikanRequested = <Uri>[];
      final tenraiRequested = <Uri>[];
      final tenrai = TenraiClient(
        minInterval: Duration.zero,
        client: MockClient((r) async {
          tenraiRequested.add(r.url);
          return http.Response(
            jsonEncode({'data': []}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final source = JikanSource(tenrai: tenrai);
      await source.setDebugOverride(DebugApiOverride.jikanEdge);
      JikanClient.instance = JikanClient(
        source: source,
        minInterval: Duration.zero,
        client: MockClient((r) async {
          jikanRequested.add(r.url);
          return http.Response(
            jsonEncode({'data': []}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      JikanFallbacks.forum = (_, __) async => [
            AnimeForum(malId: 77, title: 'MAL HTML topic'),
          ];

      await JikanApi().getAnimeForum(52991, AnimeForumFilter.all);
      expect(jikanRequested.last.path, endsWith('/anime/52991/forum'));
      expect(jikanRequested.last.queryParameters.containsKey('filter'), isFalse);

      await source.setDebugOverride(DebugApiOverride.tenrai);
      await JikanApi().getAnimeForum(52991, AnimeForumFilter.all);
      expect(tenraiRequested.last.path, endsWith('/anime/52991/forum'));
      expect(tenraiRequested.last.queryParameters['filter'], 'episode');

      await source.setDebugOverride(DebugApiOverride.malHtml);
      final malRes = await JikanApi().getAnimeForum(52991, AnimeForumFilter.all);
      expect(malRes.data.single.title, 'MAL HTML topic');
    });
  });

  group('Episode sheet external browser link & inline synopsis', () {
    tearDown(() {
      WebLauncher.internalLinkHandler = null;
      WebLauncher.opener = defaultUrlOpener;
      MalEpisodesPage.reset();
    });

    testWidgets(
        'Open on MyAnimeList opens externally without internalLinkHandler and shows inline synopsis',
        (tester) async {
      var internalCalled = false;
      var fetchCalled = false;
      Uri? openedUri;
      bool? openedExternal;
      WebLauncher.internalLinkHandler = (_, __) async {
        internalCalled = true;
        return true;
      };
      WebLauncher.opener = (uri, {barColor, onBarColor, external = false}) async {
        openedUri = uri;
        openedExternal = external;
        return true;
      };
      MalEpisodesPage.fetch = (_) async {
        fetchCalled = true;
        throw StateError('should not fetch when inline synopsis exists');
      };

      const entry = EpisodeEntry(
        number: 1,
        title: "The Journey's End",
        synopsis: 'Inline Tenrai synopsis text.',
      );

      await tester.pumpWidget(_app(Builder(
        builder: (context) => ElevatedButton(
          onPressed: () => showEpisodeSheet(context, 52991, entry),
          child: const Text('Open'),
        ),
      )));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Inline Tenrai synopsis text.'), findsOneWidget);
      expect(fetchCalled, isFalse);

      await tester.tap(find.text(S.current.Ep_Open_Mal));
      await tester.pumpAndSettle();

      expect(internalCalled, isFalse);
      expect(openedExternal, isTrue);
      expect(
        openedUri,
        Uri.parse('https://myanimelist.net/anime/52991/_/episode/1'),
      );
    });
  });

  group('Details News card layout', () {
    tearDown(() {
      ShowAnimeNews.resetLoader();
    });

    testWidgets('hides comments icon/count and aligns date to the right',
        (tester) async {
      ShowAnimeNews.loader = (_, __, ___) async => AnimeNewsResponse(
            pagination: Pagination(hasNextPage: false),
            data: [
              AnimeNews(
                malId: 10,
                title: 'Frieren News',
                excerpt: 'Episode broadcast details.',
                authorUsername: 'Aiimee',
                date: 'Jun 30, 9:26 AM',
                comments: 123,
              ),
            ],
          );

      await tester.pumpWidget(_app(const SingleChildScrollView(
        child: ShowAnimeNews(animeId: 52991),
      )));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
      expect(find.text('123'), findsNothing);
      final authorFinder = find.text('Aiimee');
      final dateFinder = find.text('Jun 30');
      expect(authorFinder, findsOneWidget);
      expect(dateFinder, findsOneWidget);
      final dateWidget = tester.widget<Text>(dateFinder);
      expect(dateWidget.textAlign, TextAlign.right);
      expect(
        tester.getRect(dateFinder).left,
        greaterThan(tester.getRect(authorFinder).left),
      );
    });
  });

  group('MAL HTML User Updates reliability & performance', () {
    late JikanClient originalClient;

    setUp(() {
      originalClient = JikanClient.instance;
      JikanFallbacks.reset();
      FriendsUpdatesApi.resetTesting();
      UserUpdatesPage.resetTimings();
      FriendsUpdatesApi.retryDelay = Duration.zero;
      FriendsUpdatesApi.parseInline = true;
    });

    tearDown(() {
      JikanClient.instance = originalClient;
      JikanFallbacks.reset();
      FriendsUpdatesApi.resetTesting();
      UserUpdatesPage.resetTimings();
    });

    test('extractUpdatesTableHtml slices table+next, detects genuine empty vs blocked',
        () {
      final snippet = extractUpdatesTableHtml(_sampleStatsTableHtml);
      expect(snippet, isNotNull);
      expect(snippet!.length, lessThan(_sampleStatsTableHtml.length));
      expect(snippet, contains('table-recently-updated'));
      expect(snippet, contains('Next Page'));

      final parsed = parseAllUpdates(_sampleStatsTableHtml);
      expect(parsed.updates.single.username, 'frieren_fan');
      expect(parsed.hasNextPage, isTrue);

      const genuineEmpty =
          '<html><head><meta name="csrf_token" content="tok"></head><body>No entries yet</body></html>';
      expect(extractUpdatesTableHtml(genuineEmpty), isNull);
      expect(parseAllUpdates(genuineEmpty).updates, isEmpty);

      const blockedChallenge =
          '<html><head><title>Just a moment...</title></head><body>Checking your browser</body></html>';
      expect(() => extractUpdatesTableHtml(blockedChallenge),
          throwsFormatException);
      expect(() => parseAllUpdates(blockedChallenge), throwsFormatException);
    });

    test('fetchAll uses plain HTTP without cookies and retries once on 429/503/network',
        () async {
      var attempts = 0;
      Map<String, String>? seenHeaders;
      final api = FriendsUpdatesApi(
        publicClient: MockClient((r) async {
          attempts++;
          seenHeaders = r.headers;
          if (attempts == 1) return http.Response('rate limited', 429);
          return http.Response(_sampleStatsTableHtml, 200);
        }),
      );

      final res = await api.fetchAll('anime', 52991);
      expect(attempts, 2);
      expect(seenHeaders?['User-Agent'], contains('Mozilla/5.0'));
      expect(seenHeaders?.containsKey('Cookie'), isFalse);
      expect(res.updates.single.username, 'frieren_fan');

      // Also retries once on SocketException
      var netAttempts = 0;
      final netApi = FriendsUpdatesApi(
        publicClient: MockClient((_) async {
          netAttempts++;
          if (netAttempts == 1) throw const SocketException('reset');
          return http.Response(_sampleStatsTableHtml, 200);
        }),
      );
      final netRes = await netApi.fetchAll('anime', 52991);
      expect(netAttempts, 2);
      expect(netRes.updates.single.username, 'frieren_fan');
    });

    test('Friends fetch retries once on 503', () async {
      final session = MalWebSession(
        cookies: _FakeCookies('MALSESSIONID=abc; is_logged_in=1'),
        platformSupported: true,
      );
      expect(await session.captureFromWebView(username: 'tester'), isTrue);

      var attempts = 0;
      final client = MalWebClient(
        session: session,
        minGap: Duration.zero,
        clientFactory: () => MockClient((_) async {
          attempts++;
          if (attempts == 1) return http.Response('unavailable', 503);
          return http.Response(
            '<html><span>My Top Friends | My Friends | All Members</span>'
            '<table class="table-recently-updated"><tr>'
            '<td><a href="/profile/pal">pal</a></td><td>8</td><td>Watching</td><td>4 / 12</td><td>1 hour ago</td>'
            '</tr></table></html>',
            200,
          );
        }),
      );

      final api = FriendsUpdatesApi(client: client);
      final res = await api.fetch('anime', 52991, FriendsSource.friends);
      expect(attempts, 2);
      expect(res.signedIn, isTrue);
      expect(res.updates.single.username, 'pal');
    });

    testWidgets('UserUpdatesPage races slow MAL HTML against Jikan and wins fast',
        (tester) async {
      UserUpdatesPage.malHeadStart = const Duration(milliseconds: 30);
      final slowMal = Completer<uu.AnimeUserUpdatesResponse>();
      JikanFallbacks.userUpdates = (_, __, ___) => slowMal.future;
      JikanFallbacks.mwlUserUpdates = (_, __, ___) async =>
          throw StateError('backend down');
      JikanClient.instance = JikanClient(
        minInterval: Duration.zero,
        client: MockClient((_) async => http.Response(
              jsonEncode({
                'data': [
                  {
                    'user': {'username': 'jikan_winner'},
                    'score': 9,
                    'status': 'Watching',
                  },
                ],
              }),
              200,
            )),
      );

      await tester.pumpWidget(_app(const UserUpdatesPage(
        id: 52991,
        category: 'anime',
        horizPadding: 10,
      )));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump();

      expect(find.text('jikan_winner'), findsOneWidget);
      slowMal.complete(_singleUpdate('late_mal'));
      await tester.pump();
    });

    testWidgets(
        'UserUpdatesPage uses mwlUserUpdates third source when MAL HTML and Jikan fail',
        (tester) async {
      JikanFallbacks.userUpdates = (_, __, ___) async =>
          throw const FormatException('anti-bot');
      JikanClient.instance = JikanClient(
        minInterval: Duration.zero,
        client: MockClient((_) async => throw http.ClientException('down')),
      );
      JikanFallbacks.mwlUserUpdates = (_, __, ___) async =>
          _singleUpdate('backend_hero');

      await tester.pumpWidget(_app(const UserUpdatesPage(
        id: 52991,
        category: 'anime',
        horizPadding: 10,
      )));
      await tester.pumpAndSettle();

      expect(find.text('backend_hero'), findsOneWidget);
    });

    testWidgets(
        'UserUpdatesPage shows error with Retry (not false empty) when MAL is empty and backups fail',
        (tester) async {
      JikanFallbacks.userUpdates = (_, __, ___) async =>
          uu.AnimeUserUpdatesResponse(
            data: const [],
            pagination: uu.Pagination(hasNextPage: false),
          );
      JikanClient.instance = JikanClient(
        minInterval: Duration.zero,
        client: MockClient((_) async => throw http.ClientException('down')),
      );
      JikanFallbacks.mwlUserUpdates = (_, __, ___) async =>
          throw StateError('down');

      await tester.pumpWidget(_app(const UserUpdatesPage(
        id: 52991,
        category: 'anime',
        horizPadding: 10,
      )));
      await tester.pumpAndSettle();

      expect(find.text(S.current.Social_Updates_Failed), findsOneWidget);
      expect(find.text(S.current.Social_Updates_Empty), findsNothing);
    });

    testWidgets(
        'UserUpdatesPage caches non-empty updates for 60s across remounts',
        (tester) async {
      var malCalls = 0;
      JikanFallbacks.userUpdates = (_, __, ___) async {
        malCalls++;
        return _singleUpdate('cached_user');
      };
      JikanFallbacks.mwlUserUpdates = (_, __, ___) async =>
          throw StateError('unused');

      await tester.pumpWidget(_app(const UserUpdatesPage(
        key: ValueKey('mount-1'),
        id: 52991,
        category: 'anime',
        horizPadding: 10,
      )));
      await tester.pumpAndSettle();
      expect(find.text('cached_user'), findsOneWidget);
      expect(malCalls, 1);

      // Remount with a fresh widget key — served from 60 s memory cache.
      await tester.pumpWidget(_app(const UserUpdatesPage(
        key: ValueKey('mount-2'),
        id: 52991,
        category: 'anime',
        horizPadding: 10,
      )));
      await tester.pumpAndSettle();
      expect(find.text('cached_user'), findsOneWidget);
      expect(malCalls, 1);
    });
  });

  group('MAL OAuth authorize URI formatting', () {
    test('percent-encodes redirect_uri and includes code_challenge_method=plain',
        () {
      dotenv.testLoad(fileInput: 'MAL_CLIENT_ID=test_client_id');
      final uri = MalAuthV2().buildAuthorizeUri(
        codeChallenge: 'AbCdEf0123456789-_verifier',
      );
      final raw = uri.toString();
      expect(uri.host, 'myanimelist.net');
      expect(uri.path, '/v1/oauth2/authorize');
      expect(uri.queryParameters['response_type'], 'code');
      expect(uri.queryParameters['code_challenge_method'], 'plain');
      expect(uri.queryParameters['code_challenge'], 'AbCdEf0123456789-_verifier');
      expect(
        uri.queryParameters['redirect_uri'],
        'com.teen.mywatchlist://myanimelist-callback',
      );
      expect(
        raw,
        contains('redirect_uri=com.teen.mywatchlist%3A%2F%2Fmyanimelist-callback'),
      );
    });
  });
}
