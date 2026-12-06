import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/mal_web/notifications_screen.dart';
import 'package:mywatchlist/screens/settings/mal_home_settings.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/user_friends.dart';
import 'package:mywatchlist/services/notifications/mal_hub.dart';
import 'package:mywatchlist/user/MAL/mal_home_page_preferences.dart';
import 'package:mywatchlist/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/widgets/MAL/home/friends_activity_row.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

const String _animeRssXml = '''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0">
<channel>
  <title>Alice's Anime from MyAnimeList.net</title>
  <item>
    <title>Frieren: Beyond Journey's End - TV</title>
    <link>https://myanimelist.net/anime/52991/Sousou_no_Frieren</link>
    <description><![CDATA[Watching - 4 of 28 episodes]]></description>
    <pubDate>Wed, 28 Oct 2026 10:00:00 +0000</pubDate>
  </item>
  <item>
    <title>Cowboy Bebop - TV</title>
    <link>https://myanimelist.net/anime/1/Cowboy_Bebop</link>
    <description><![CDATA[Completed - 26 of 26 episodes]]></description>
    <pubDate>Wed, 28 Oct 2026 08:00:00 +0000</pubDate>
  </item>
</channel>
</rss>''';

const String _mangaRssXml = '''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0">
<channel>
  <title>Bob's Manga from MyAnimeList.net</title>
  <item>
    <title>Berserk - Manga</title>
    <link>https://myanimelist.net/manga/2/Berserk</link>
    <description><![CDATA[Reading - 12 of ? chapters]]></description>
    <pubDate>Wed, 28 Oct 2026 11:30:00 +0000</pubDate>
  </item>
</channel>
</rss>''';

Widget _wrapApp(Widget home, {Locale locale = const Locale('en')}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: S.delegate.supportedLocales,
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: ThemeData.light(useMaterial3: true),
    home: Scaffold(body: home),
  );
}

Future<void> _pumpLoaded(WidgetTester tester, Widget widget) async {
  await tester.pumpWidget(widget);
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    forbidNetwork();
    FriendsActivityApi.parseInline = true;
    await LanguageBloc.apply('en');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FriendsActivityFeedCache.instance.clearMemory();
    FriendTitleCoverCache.instance.clearMemory();
  });

  group('SectionType.friendsActivity & preferences', () {
    test('appended at the end of enum without shifting existing indices', () {
      expect(SectionType.news.index, 0);
      expect(SectionType.seasonNow.index, 1);
      expect(SectionType.forum.index, 15);
      expect(SectionType.topMangaFavorites.index, 25);
      expect(SectionType.friendsActivity.index, 26);
      expect(SectionType.values.last, SectionType.friendsActivity);
      expect(SectionType.friendsActivity.isContentRow, isFalse);
      expect(SectionType.friendsActivity.animeRanking, isNull);
      expect(SectionType.friendsActivity.mangaRanking, isNull);
      expect(kSectionPickerOrder, contains(SectionType.friendsActivity));
    });

    test('default MAL home sections include friendsActivity enabled right after news', () {
      final prefs = MalHomePreferences();
      final newsIdx = prefs.sections.indexWhere((s) => s.type == SectionType.news);
      final friendsIdx =
          prefs.sections.indexWhere((s) => s.type == SectionType.friendsActivity);
      expect(newsIdx, 0);
      expect(friendsIdx, 1);
      expect(prefs.sections[friendsIdx].enabled, isTrue);
      expect(prefs.sections[friendsIdx].cacheDurationHours, 3);
    });

    test('round-trips through JSON and preserves existing indices', () {
      final prefs = MalHomePreferences(sections: [
        HomeSectionPreference(type: SectionType.news, itemCount: 10),
        HomeSectionPreference(
          type: SectionType.friendsActivity,
          enabled: false,
          itemCount: 20,
          cacheDurationHours: 3,
          customTitle: 'Pals',
        ),
        HomeSectionPreference(type: SectionType.topMangaFavorites, itemCount: 15),
      ]);

      final encoded = jsonEncode(prefs.toJson());
      final decoded =
          MalHomePreferences.fromJson(jsonDecode(encoded) as Map<String, dynamic>);

      expect(decoded.sections.map((s) => s.type), [
        SectionType.news,
        SectionType.friendsActivity,
        SectionType.topMangaFavorites,
      ]);
      expect(decoded.sections[1].enabled, isFalse);
      expect(decoded.sections[1].itemCount, 20);
      expect(decoded.sections[1].cacheDurationHours, 3);
      expect(decoded.sections[1].customTitle, 'Pals');
    });

    test('migrates legacy saved preferences once, then respects user removal', () async {
      final legacy = MalHomePreferences(sections: [
        HomeSectionPreference(type: SectionType.news, itemCount: 10),
        HomeSectionPreference(type: SectionType.seasonNow, itemCount: 15),
      ]);
      SharedPreferences.setMockInitialValues({
        'mal_home_preferences': jsonEncode(legacy.toJson()),
      });

      final migrated = await MalHomePreferences.load();
      expect(migrated.sections.map((s) => s.type), [
        SectionType.news,
        SectionType.friendsActivity,
        SectionType.seasonNow,
      ]);

      // User removes friendsActivity and saves: next load must not re-add it.
      migrated.sections.removeWhere((s) => s.type == SectionType.friendsActivity);
      await migrated.save();

      final reloaded = await MalHomePreferences.load();
      expect(
        reloaded.sections.map((s) => s.type),
        [SectionType.news, SectionType.seasonNow],
      );
    });

    test('localized titles and compact progress labels work in English and French', () async {
      final animeAct = FriendActivity(
        friend: 'Alice',
        category: 'anime',
        malId: 52991,
        title: 'Frieren',
        link: 'https://myanimelist.net/anime/52991',
        status: 'watching',
        progress: 4,
        total: 28,
      );
      final mangaAct = FriendActivity(
        friend: 'Bob',
        category: 'manga',
        malId: 2,
        title: 'Berserk',
        link: 'https://myanimelist.net/manga/2',
        status: 'reading',
        progress: 12,
      );

      final en = await S.load(const Locale('en'));
      await LanguageBloc.apply('en');
      expect(HomeSectionPreference(type: SectionType.friendsActivity).getDefaultTitle(),
          'Friends activity');
      expect(friendCompactProgressLabel(animeAct, en), 'Ep 4/28');
      expect(friendCompactProgressLabel(mangaAct, en), 'Ch 12');

      final fr = await S.load(const Locale('fr', 'FR'));
      await LanguageBloc.apply('fr_FR');
      expect(HomeSectionPreference(type: SectionType.friendsActivity).getDefaultTitle(),
          'Activité des amis');
      expect(friendCompactProgressLabel(animeAct, fr), 'Ép 4/28');
      expect(friendCompactProgressLabel(mangaAct, fr), 'Ch 12');

      await LanguageBloc.apply('en');
      await S.load(const Locale('en'));
    });
  });

  group('FriendsActivityRow widget', () {
    final now = DateTime.utc(2026, 10, 28, 12, 0);

    Future<List<FriendActivity>> rssFetcher(String username) {
      final api = FriendsActivityApi(
        loadFriends: (_) async => [
          ProfileFriend(username: 'Alice', lastSeenAt: now),
          ProfileFriend(username: 'Bob', lastSeenAt: now.subtract(const Duration(minutes: 10))),
        ],
        fetchFeed: (url) async {
          final u = url.queryParameters['u'];
          final type = url.queryParameters['type'];
          if (u == 'Alice' && type == 'rw') return _animeRssXml;
          if (u == 'Bob' && type == 'rm') return _mangaRssXml;
          return null;
        },
      );
      return api.load(username);
    }

    testWidgets('shows friends updates from RSS data with title, status, progress, time, friend',
        (tester) async {
      final cache = FriendsActivityFeedCache(clock: () => now, persist: false);
      final coverCache = FriendTitleCoverCache(persist: false);

      await _pumpLoaded(
        tester,
        _wrapApp(
          FriendsActivityRow(
            section: HomeSectionPreference(type: SectionType.friendsActivity),
            cache: cache,
            coverCache: coverCache,
            clock: () => now,
            isMalSignedIn: () => true,
            malUsername: () => 'me',
            fetcher: rssFetcher,
            coverResolver: (_, __) async => null,
          ),
        ),
      );

      // Header + View all
      expect(find.text('Friends activity'), findsOneWidget);
      expect(find.text('View all'), findsOneWidget);

      // Uses AppImage (never Image.network)
      expect(find.byType(AppImage), findsWidgets);

      // First card (newest): Bob - Berserk (30 minutes ago, Reading, Ch 12)
      expect(find.text('Bob'), findsOneWidget);
      expect(find.text('Berserk'), findsOneWidget);
      expect(find.text('Reading'), findsOneWidget);
      expect(find.text('Ch 12'), findsOneWidget);
      expect(find.text('30 minutes ago'), findsOneWidget);

      // Second & third cards: Alice - Frieren (2 hours ago, Watching, Ep 4/28) and Cowboy Bebop
      expect(find.text('Alice'), findsNWidgets(2));
      expect(find.text("Frieren: Beyond Journey's End"), findsOneWidget);
      expect(find.text('Watching'), findsOneWidget);
      expect(find.text('Ep 4/28'), findsOneWidget);
      expect(find.text('2 hours ago'), findsOneWidget);
      expect(find.text('Cowboy Bebop'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);

      // Status chip uses AppColors semantic status container color
      final watchingChip = tester.widget<Container>(
        find
            .ancestor(of: find.text('Watching'), matching: find.byType(Container))
            .first,
      );
      final expectedColor = AppColors.statusChips[ListStatusTone.watching];
      expect((watchingChip.decoration as BoxDecoration).color, expectedColor);
    });

    testWidgets('tap opens title, avatar/name tap and long-press open profile, View all opens tab 1',
        (tester) async {
      final cache = FriendsActivityFeedCache(clock: () => now, persist: false);
      final coverCache = FriendTitleCoverCache(persist: false);
      final openedContent = <FriendActivity>[];
      final openedProfiles = <String>[];
      var viewAllTapped = 0;

      await _pumpLoaded(
        tester,
        _wrapApp(
          FriendsActivityRow(
            section: HomeSectionPreference(type: SectionType.friendsActivity),
            cache: cache,
            coverCache: coverCache,
            clock: () => now,
            isMalSignedIn: () => true,
            malUsername: () => 'me',
            fetcher: rssFetcher,
            coverResolver: (_, __) async => null,
            onOpenContent: openedContent.add,
            onOpenProfile: openedProfiles.add,
            onViewAll: () => viewAllTapped++,
          ),
        ),
      );

      // Tap card title -> opens content
      await tester.tap(find.text('Berserk'));
      await tester.pump();
      expect(openedContent, hasLength(1));
      expect(openedContent.single.malId, 2);
      expect(openedContent.single.category, 'manga');

      // Tap friend name/avatar -> opens profile
      await tester.tap(find.text('Bob'));
      await tester.pump();
      expect(openedProfiles, ['Bob']);

      // Long-press card -> opens profile
      await tester.longPress(find.text("Frieren: Beyond Journey's End"));
      await tester.pump();
      expect(openedProfiles, ['Bob', 'Alice']);

      // Tap View all -> opens Friends activity view
      await tester.tap(find.text('View all'));
      await tester.pump();
      expect(viewAllTapped, 1);
    });

    testWidgets('default View all action navigates to MalNotificationsScreen(initialTab: 1)',
        (tester) async {
      final cache = FriendsActivityFeedCache(clock: () => now, persist: false);
      final coverCache = FriendTitleCoverCache(persist: false);

      await _pumpLoaded(
        tester,
        _wrapApp(
          FriendsActivityRow(
            section: HomeSectionPreference(type: SectionType.friendsActivity),
            cache: cache,
            coverCache: coverCache,
            clock: () => now,
            isMalSignedIn: () => true,
            malUsername: () => 'me',
            fetcher: rssFetcher,
            coverResolver: (_, __) async => null,
          ),
        ),
      );

      await tester.tap(find.text('View all'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final screen = tester.widget<MalNotificationsScreen>(
        find.byType(MalNotificationsScreen),
      );
      expect(screen.initialTab, 1);
    });

    testWidgets('hides cleanly when empty, signed out, or missing username', (tester) async {
      // 1. Empty feed
      final emptyCache = FriendsActivityFeedCache(clock: () => now, persist: false);
      await _pumpLoaded(
        tester,
        _wrapApp(
          FriendsActivityRow(
            section: HomeSectionPreference(type: SectionType.friendsActivity),
            cache: emptyCache,
            coverCache: FriendTitleCoverCache(persist: false),
            clock: () => now,
            isMalSignedIn: () => true,
            malUsername: () => 'me',
            fetcher: (_) async => const [],
            coverResolver: (_, __) async => null,
          ),
        ),
      );
      expect(find.text('Friends activity'), findsNothing);
      expect(find.text('View all'), findsNothing);

      // 2. Signed out (fetcher must never even be called)
      var fetchCalls = 0;
      await _pumpLoaded(
        tester,
        _wrapApp(
          FriendsActivityRow(
            key: const ValueKey('signed_out'),
            section: HomeSectionPreference(type: SectionType.friendsActivity),
            cache: FriendsActivityFeedCache(clock: () => now, persist: false),
            coverCache: FriendTitleCoverCache(persist: false),
            clock: () => now,
            isMalSignedIn: () => false,
            malUsername: () => 'me',
            fetcher: (_) async {
              fetchCalls++;
              return const [];
            },
            coverResolver: (_, __) async => null,
          ),
        ),
      );
      expect(fetchCalls, 0);
      expect(find.text('Friends activity'), findsNothing);

      // 3. Signed in but no username
      await _pumpLoaded(
        tester,
        _wrapApp(
          FriendsActivityRow(
            key: const ValueKey('no_user'),
            section: HomeSectionPreference(type: SectionType.friendsActivity),
            cache: FriendsActivityFeedCache(clock: () => now, persist: false),
            coverCache: FriendTitleCoverCache(persist: false),
            clock: () => now,
            isMalSignedIn: () => true,
            malUsername: () => '',
            fetcher: (_) async {
              fetchCalls++;
              return const [];
            },
            coverResolver: (_, __) async => null,
          ),
        ),
      );
      expect(fetchCalls, 0);
      expect(find.text('Friends activity'), findsNothing);
    });

    testWidgets('respects the 3-hour cache interval and refreshes after 3 hours', (tester) async {
      var currentTime = DateTime.utc(2026, 10, 28, 12, 0);
      var fetchCount = 0;
      var latestTitle = 'Initial Anime';

      Future<List<FriendActivity>> fakeFetch(String _) async {
        fetchCount++;
        return [
          FriendActivity(
            friend: 'Alice',
            category: 'anime',
            malId: 100 + fetchCount,
            title: latestTitle,
            link: 'https://myanimelist.net/anime/${100 + fetchCount}',
            status: 'watching',
            progress: fetchCount,
            total: 12,
            date: currentTime.subtract(const Duration(minutes: 5)),
          ),
        ];
      }

      final cache = FriendsActivityFeedCache(clock: () => currentTime, persist: true);
      final coverCache = FriendTitleCoverCache(persist: false);

      Widget buildRow(Key key, {int refresh = 0}) => _wrapApp(
            FriendsActivityRow(
              key: key,
              section: HomeSectionPreference(
                type: SectionType.friendsActivity,
                cacheDurationHours: 3,
              ),
              refresh: refresh,
              cache: cache,
              coverCache: coverCache,
              clock: () => currentTime,
              isMalSignedIn: () => true,
              malUsername: () => 'me',
              fetcher: fakeFetch,
              coverResolver: (_, __) async => null,
            ),
          );

      // 1st mount -> fetches once
      await _pumpLoaded(tester, buildRow(const ValueKey('first')));
      expect(fetchCount, 1);
      expect(find.text('Initial Anime'), findsOneWidget);

      // 2nd mount 2h59m later -> served from memory cache, NO re-fetch
      currentTime = currentTime.add(const Duration(hours: 2, minutes: 59));
      latestTitle = 'Should Not Appear Yet';
      await _pumpLoaded(tester, buildRow(const ValueKey('second')));
      expect(fetchCount, 1);
      expect(find.text('Initial Anime'), findsOneWidget);

      // Cold-start simulation (clear memory only, keep SharedPreferences) within 3h -> NO re-fetch
      cache.clearMemory();
      await _pumpLoaded(tester, buildRow(const ValueKey('cold_within_3h')));
      expect(fetchCount, 1);
      expect(find.text('Initial Anime'), findsOneWidget);

      // After 3h has elapsed -> re-fetches and displays updated item
      currentTime = currentTime.add(const Duration(minutes: 2));
      latestTitle = 'Refreshed After 3h';
      await _pumpLoaded(tester, buildRow(const ValueKey('after_3h')));
      expect(fetchCount, 2);
      expect(find.text('Refreshed After 3h'), findsOneWidget);
    });
  });

  group('HomeSettingsPage integration', () {
    testWidgets('SectionType.friendsActivity can be toggled and reordered in HomeSettingsPage',
        (tester) async {
      final bloc = HomePreferencesBloc();
      addTearDown(bloc.close);

      await _pumpLoaded(
        tester,
        BlocProvider<HomePreferencesBloc>.value(
          value: bloc,
          child: _wrapApp(const HomeSettingsPage()),
        ),
      );

      // Default preferences show News then Friends activity
      expect(find.text('Friends activity'), findsOneWidget);
      expect(
        bloc.state.preferences.sections[1].type,
        SectionType.friendsActivity,
      );
      expect(bloc.state.preferences.sections[1].enabled, isTrue);

      // Toggle Friends activity off via its Switch
      final friendsCard = find.ancestor(
        of: find.text('Friends activity'),
        matching: find.byType(Card),
      );
      final friendsSwitch = find.descendant(
        of: friendsCard,
        matching: find.byType(Switch),
      );
      await tester.tap(friendsSwitch);
      await tester.pumpAndSettle();

      expect(bloc.state.preferences.sections[1].enabled, isFalse);

      // Reorder Friends activity from index 1 to index 0 (above News)
      final reorderList = tester.widget<SliverReorderableList>(
        find.byType(SliverReorderableList),
      );
      reorderList.onReorderItem!(1, 0);
      await tester.pumpAndSettle();

      expect(
        bloc.state.preferences.sections[0].type,
        SectionType.friendsActivity,
      );
      expect(bloc.state.preferences.sections[1].type, SectionType.news);

      // Re-open edit dialog on Friends activity to verify 3h dropdown option does not throw
      final editBtn = find.descendant(
        of: find.ancestor(
          of: find.text('Friends activity'),
          matching: find.byType(Card),
        ),
        matching: find.byIcon(Icons.edit),
      );
      await tester.tap(editBtn);
      await tester.pumpAndSettle();
      expect(find.text('3 h'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    });
  });
}
