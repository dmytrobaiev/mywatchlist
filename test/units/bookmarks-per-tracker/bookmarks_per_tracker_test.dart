import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/cache/bookmarks.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_character_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_media_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_staff_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_media_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_media_page.dart';
import 'package:mywatchlist/screens/MAL/contentdetailedscreen.dart';
import 'package:mywatchlist/screens/bookmarks_screen.dart';
import 'package:mywatchlist/screens/forum/forum_posts_screen.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media_detail.dart';
import 'package:mywatchlist/services/api/SimKl/scrapper/simkl_web_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/bookmarks/bookmark_button.dart';
import 'package:mywatchlist/widgets/bookmarks/bookmark_kind_info.dart';
import 'package:mywatchlist/widgets/bookmarks/bookmark_opener.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

class _RecordingObserver extends NavigatorObserver {
  final List<Route<dynamic>> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) pushed.add(route);
  }
}

/// Minimal AniList media payload (no pictures, offline).
Map<String, dynamic> _anilistMediaJson({
  int id = 154587,
  int? idMal = 52991,
  String type = 'ANIME',
  String title = 'Sousou no Frieren',
}) =>
    {
      'id': id,
      'idMal': idMal,
      'type': type,
      'format': type == 'MANGA' ? 'MANGA' : 'TV',
      'status': 'FINISHED',
      'siteUrl': 'https://anilist.co/${type.toLowerCase()}/$id',
      'isAdult': false,
      'isFavourite': false,
      'title': {
        'romaji': title,
        'english': title,
        'native': title,
        'userPreferred': title,
      },
      'synonyms': const <String>[],
      'seasonYear': 2023,
      'episodes': type == 'ANIME' ? 28 : null,
      'chapters': type == 'MANGA' ? 120 : null,
      'genres': const ['Fantasy'],
      'popularity': 1000,
      'favourites': 500,
      'trending': 10,
      'coverImage': const {'extraLarge': null, 'large': null, 'color': null},
      'rankings': const <Object>[],
      'stats': const {
        'scoreDistribution': <Object>[],
        'statusDistribution': <Object>[],
      },
      'tags': const <Object>[],
      'externalLinks': const <Object>[],
      'streamingEpisodes': const <Object>[],
      'studios': const {'edges': <Object>[]},
      'staff': const {'edges': <Object>[]},
      'characters': const {'edges': <Object>[]},
      'relations': const {'edges': <Object>[]},
      'recommendations': const {'nodes': <Object>[]},
      'reviews': const {'nodes': <Object>[]},
      'trends': const {'nodes': <Object>[]},
      'airingSchedule': const {'nodes': <Object>[]},
    };

AnilistMediaDetailService _fakeAnilistService(Map<String, dynamic> media) {
  final client = AnilistGraphql(
    sender: (_, {required auth}) async => http.Response(
      jsonEncode({
        'data': {'media': media},
      }),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    ),
  );
  return AnilistMediaDetailService(client: client, signedIn: false);
}

KitsuMediaDetailService _fakeKitsuService({
  String id = '46474',
  String slug = 'sousou-no-frieren',
  String title = 'Sousou no Frieren',
  KitsuMediaKind kind = KitsuMediaKind.anime,
}) {
  final typename = kind == KitsuMediaKind.manga ? 'Manga' : 'Anime';
  final root = kind == KitsuMediaKind.manga ? 'findMangaBySlug' : 'findAnimeBySlug';
  final rootById = kind == KitsuMediaKind.manga ? 'findMangaById' : 'findAnimeById';
  final media = <String, dynamic>{
    '__typename': typename,
    'id': id,
    'slug': slug,
    'titles': {'canonical': title},
    'status': 'FINISHED',
    'subtype': kind == KitsuMediaKind.manga ? 'MANGA' : 'TV',
    'startDate': '2023-09-29',
    'mappings': {
      'nodes': [
        {
          'externalSite': kind == KitsuMediaKind.manga
              ? 'MYANIMELIST_MANGA'
              : 'MYANIMELIST_ANIME',
          'externalId': '52991',
        },
      ],
    },
  };
  final client = MockClient((req) async {
    if (req.method == 'POST') {
      final key = req.body.contains('ById') ? rootById : root;
      return http.Response.bytes(
        utf8.encode(jsonEncode({'data': {key: media}})),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    return http.Response('{}', 404);
  });
  return KitsuMediaDetailService(
    graphql: KitsuGraphql(
      client: client,
      rest: KitsuHttp(publicClient: client),
    ),
  );
}

SimklDetailService _fakeSimklService({
  int simklId = 831411,
  int? malId = 38000,
  String title = 'Kimetsu no Yaiba',
}) {
  final client = SimklClient(
    auth: (send, {idempotent}) async => null,
    publicGet: (uri, headers) async {
      if (uri.path == '/anime/$simklId') {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'title': title,
            'year': 2019,
            'anime_type': 'tv',
            'ids': {
              'simkl': simklId,
              'slug': 'kimetsu-no-yaiba',
              if (malId != null) 'mal': '$malId',
            },
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (uri.path == '/anime/episodes/$simklId') {
        return http.Response('[]', 200);
      }
      return http.Response('[]', 404);
    },
    clientId: () => 'cid',
    appVersion: () async => '1.0.0',
  );
  final web = SimklWebClient(
    get: (_, __) async => http.Response('', 403),
  );
  return SimklDetailService(
    client: client,
    web: web,
    runner: <Q, R>(R Function(Q) fn, Q input) async => fn(input),
  );
}

Future<void> _pumpApp(
  WidgetTester tester,
  Widget home, {
  Key? appKey,
  Locale locale = const Locale('en'),
  List<NavigatorObserver> observers = const [],
  AccountBloc? accountBloc,
  PreferencesBloc? prefsBloc,
}) async {
  await tester.runAsync(() => S.load(locale));
  Widget app = MaterialApp(
    key: appKey,
    locale: locale,
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.delegate.supportedLocales,
    navigatorObservers: observers,
    home: home,
  );
  if (prefsBloc != null) {
    app = BlocProvider.value(value: prefsBloc, child: app);
  }
  if (accountBloc != null) {
    app = BlocProvider.value(value: accountBloc, child: app);
  }
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Bookmarks.store = BookmarkStore();
    await Bookmarks.listenable.ready;
    await UserManager.instance.setCurrentTracker(AccountType.none);
  });

  group('BookmarkStore per-tracker isolation', () {
    test('distinguishes same (kind, id) across trackers and preserves bookmarks_v1',
        () async {
      await Bookmarks.toggle(
          tracker: 'myanimelist',
          kind: BookmarkKind.anime,
          id: 42,
          title: 'MAL 42');
      await Bookmarks.toggle(
          tracker: 'anilist',
          kind: BookmarkKind.anime,
          id: 42,
          title: 'AniList 42',
          malId: 5114);
      await Bookmarks.toggle(
          tracker: 'kitsu',
          kind: BookmarkKind.anime,
          id: '42',
          title: 'Kitsu 42');
      await Bookmarks.toggle(
          tracker: 'simkl',
          kind: BookmarkKind.anime,
          id: 42,
          title: 'Simkl 42');

      expect(Bookmarks.listenable.length, 4);
      expect(Bookmarks.forTracker('myanimelist').map((b) => b.title), ['MAL 42']);
      expect(Bookmarks.forTracker('anilist').map((b) => b.title), ['AniList 42']);
      expect(Bookmarks.forTracker('kitsu').map((b) => b.title), ['Kitsu 42']);
      expect(Bookmarks.forTracker('simkl').map((b) => b.title), ['Simkl 42']);

      // Reload from SharedPreferences (bookmarks_v1 compatibility).
      final reloaded = BookmarkStore();
      await reloaded.ready;
      expect(reloaded.length, 4);
      expect(reloaded.get('anilist:anime:42')?.malId, 5114);

      // Clearing one tracker leaves the other three intact.
      await Bookmarks.listenable.clear(tracker: 'anilist');
      expect(Bookmarks.forTracker('anilist'), isEmpty);
      expect(Bookmarks.forTracker('myanimelist'), hasLength(1));
      expect(Bookmarks.forTracker('kitsu'), hasLength(1));
      expect(Bookmarks.forTracker('simkl'), hasLength(1));
    });

    test('visibleBookmarkKinds hides inapplicable kinds unless items exist', () {
      final simklAnime = [
        Bookmark(
          tracker: 'simkl',
          kind: BookmarkKind.anime,
          id: '1',
          title: 'A',
          addedAt: DateTime(2026),
        ),
      ];
      expect(visibleBookmarkKinds(AccountType.simkl, simklAnime),
          [BookmarkKind.anime]);

      final kitsuMedia = [
        Bookmark(
          tracker: 'kitsu',
          kind: BookmarkKind.anime,
          id: '1',
          title: 'A',
          addedAt: DateTime(2026),
        ),
        Bookmark(
          tracker: 'kitsu',
          kind: BookmarkKind.manga,
          id: '2',
          title: 'M',
          addedAt: DateTime(2026),
        ),
      ];
      expect(visibleBookmarkKinds(AccountType.kitsu, kitsuMedia),
          [BookmarkKind.anime, BookmarkKind.manga]);

      // Legacy item of an inapplicable kind still appears when present.
      final withLegacy = [
        ...simklAnime,
        Bookmark(
          tracker: 'simkl',
          kind: BookmarkKind.club,
          id: '9',
          title: 'Legacy',
          addedAt: DateTime(2026),
        ),
      ];
      expect(visibleBookmarkKinds(AccountType.simkl, withLegacy),
          [BookmarkKind.anime, BookmarkKind.club]);
    });
  });

  group('BookmarksScreen tracker isolation (F-31f)', () {
    Future<void> seedAllTrackers(WidgetTester tester) async {
      await tester.runAsync(() async {
        await Bookmarks.toggle(
            tracker: 'myanimelist',
            kind: BookmarkKind.anime,
            id: 5114,
            title: 'MAL FMA');
        await Bookmarks.toggle(
            tracker: 'anilist',
            kind: BookmarkKind.anime,
            id: 154587,
            title: 'AniList Frieren');
        await Bookmarks.toggle(
            tracker: 'anilist',
            kind: BookmarkKind.manga,
            id: 126287,
            title: 'AniList Manga');
        await Bookmarks.toggle(
            tracker: 'kitsu',
            kind: BookmarkKind.anime,
            id: '46474',
            title: 'Kitsu Frieren');
        await Bookmarks.toggle(
            tracker: 'simkl',
            kind: BookmarkKind.anime,
            id: 831411,
            title: 'Simkl Kimetsu');
      });
    }

    testWidgets('shows only MAL bookmarks on MAL and hides other trackers',
        (tester) async {
      await seedAllTrackers(tester);
      await _pumpApp(
          tester, const BookmarksScreen(tracker: AccountType.myanimelist));

      expect(find.text('MAL FMA'), findsOneWidget);
      expect(find.text('AniList Frieren'), findsNothing);
      expect(find.text('Kitsu Frieren'), findsNothing);
      expect(find.text('Simkl Kimetsu'), findsNothing);
      // No cross-tracker filter chip exists.
      expect(find.byType(FilterChip), findsNothing);
    });

    testWidgets('shows only AniList bookmarks on AniList with kind filters only',
        (tester) async {
      await seedAllTrackers(tester);
      await _pumpApp(
          tester, const BookmarksScreen(tracker: AccountType.anilist));

      expect(find.text('AniList Frieren'), findsOneWidget);
      expect(find.text('AniList Manga'), findsOneWidget);
      expect(find.text('MAL FMA'), findsNothing);
      expect(find.text('Kitsu Frieren'), findsNothing);
      expect(find.text('Simkl Kimetsu'), findsNothing);
      expect(find.byType(FilterChip), findsNothing);
      // Kind filters: All, Anime, Manga.
      expect(find.byType(ChoiceChip), findsNWidgets(3));
    });

    testWidgets('shows only Kitsu bookmarks on Kitsu', (tester) async {
      await seedAllTrackers(tester);
      await _pumpApp(tester, const BookmarksScreen(tracker: AccountType.kitsu));

      expect(find.text('Kitsu Frieren'), findsOneWidget);
      expect(find.text('MAL FMA'), findsNothing);
      expect(find.text('AniList Frieren'), findsNothing);
      expect(find.text('Simkl Kimetsu'), findsNothing);
      expect(find.byType(FilterChip), findsNothing);
    });

    testWidgets('shows only Simkl bookmarks on Simkl', (tester) async {
      await seedAllTrackers(tester);
      await _pumpApp(tester, const BookmarksScreen(tracker: AccountType.simkl));

      expect(find.text('Simkl Kimetsu'), findsOneWidget);
      expect(find.text('MAL FMA'), findsNothing);
      expect(find.text('AniList Frieren'), findsNothing);
      expect(find.text('Kitsu Frieren'), findsNothing);
      expect(find.byType(FilterChip), findsNothing);
    });

    testWidgets('follows UserManager.currentTracker when no override is given',
        (tester) async {
      await seedAllTrackers(tester);
      await tester.runAsync(
          () => UserManager.instance.setCurrentTracker(AccountType.kitsu));
      await _pumpApp(tester, const BookmarksScreen());

      expect(find.text('Kitsu Frieren'), findsOneWidget);
      expect(find.text('MAL FMA'), findsNothing);

      await tester.runAsync(
          () => UserManager.instance.setCurrentTracker(AccountType.simkl));
      await tester.pumpAndSettle();

      expect(find.text('Simkl Kimetsu'), findsOneWidget);
      expect(find.text('Kitsu Frieren'), findsNothing);
    });

    testWidgets('follows AccountBloc selectedAccountType when provided',
        (tester) async {
      await seedAllTrackers(tester);
      final bloc = AccountBloc();
      addTearDown(bloc.close);
      bloc.emit(AccountLoaded(
        selectedAccountType: AccountType.anilist,
        profileImageUrl: null,
        availableAccounts: const [],
      ));

      await _pumpApp(tester, const BookmarksScreen(), accountBloc: bloc);

      expect(find.text('AniList Frieren'), findsOneWidget);
      expect(find.text('MAL FMA'), findsNothing);
    });

    testWidgets('clear all only removes the active tracker bookmarks',
        (tester) async {
      await seedAllTrackers(tester);
      await _pumpApp(
          tester, const BookmarksScreen(tracker: AccountType.anilist));

      await tester.tap(find.byType(PopupMenuButton<Object>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.current.Bm_Clear_All));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.current.Bm_Remove));
      await tester.pumpAndSettle();

      expect(Bookmarks.forTracker('anilist'), isEmpty);
      expect(Bookmarks.forTracker('myanimelist'), hasLength(1));
      expect(Bookmarks.forTracker('kitsu'), hasLength(1));
      expect(Bookmarks.forTracker('simkl'), hasLength(1));
    });

    testWidgets('empty state copy is translated in French per tracker',
        (tester) async {
      await _pumpApp(
        tester,
        const BookmarksScreen(tracker: AccountType.simkl),
        locale: const Locale('fr', 'FR'),
      );
      expect(find.text('Aucun signet pour l’instant'), findsOneWidget);
      expect(
        find.text(
            'Touchez l’icône de signet d’un anime pour le retrouver ici.'),
        findsOneWidget,
      );
    });
  });

  group('BookmarkButton on native title pages', () {
    testWidgets('AnilistMediaPage toggles and persists bookmark with AniList ID',
        (tester) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final service = _fakeAnilistService(_anilistMediaJson());
      await _pumpApp(
        tester,
        AnilistMediaPage(
          id: 154587,
          title: 'Sousou no Frieren',
          service: service,
        ),
      );

      final button = find.byType(BookmarkButton);
      expect(button, findsOneWidget);
      expect(
        Bookmarks.isBookmarked(
            tracker: 'anilist', kind: BookmarkKind.anime, id: 154587),
        isFalse,
      );

      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(
        Bookmarks.isBookmarked(
            tracker: 'anilist', kind: BookmarkKind.anime, id: 154587),
        isTrue,
      );
      final saved = Bookmarks.listenable.get('anilist:anime:154587');
      expect(saved?.title, 'Sousou no Frieren');
      expect(saved?.malId, 52991);

      // Toggle off.
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(
        Bookmarks.isBookmarked(
            tracker: 'anilist', kind: BookmarkKind.anime, id: 154587),
        isFalse,
      );
    });

    testWidgets('KitsuMediaPage toggles and persists bookmark with Kitsu ID',
        (tester) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final prefs =
          PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
      addTearDown(prefs.close);

      await _pumpApp(
        tester,
        KitsuMediaPage(
          kind: KitsuMediaKind.anime,
          slug: 'sousou-no-frieren',
          title: 'Sousou no Frieren',
          service: _fakeKitsuService(),
          signedIn: false,
        ),
        prefsBloc: prefs,
      );

      final button = find.byType(BookmarkButton);
      expect(button, findsOneWidget);

      await tester.tap(button);
      await tester.pumpAndSettle();

      // Keyed by Kitsu's canonical numeric ID (46474), not MAL ID.
      expect(
        Bookmarks.isBookmarked(
            tracker: 'kitsu', kind: BookmarkKind.anime, id: '46474'),
        isTrue,
      );
      final saved = Bookmarks.listenable.get('kitsu:anime:46474');
      expect(saved?.title, 'Sousou no Frieren');
      expect(saved?.malId, 52991);

      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(
        Bookmarks.isBookmarked(
            tracker: 'kitsu', kind: BookmarkKind.anime, id: '46474'),
        isFalse,
      );
    });

    testWidgets('SimklMediaPage toggles and persists bookmark with Simkl ID',
        (tester) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final prefs =
          PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
      addTearDown(prefs.close);

      await _pumpApp(
        tester,
        SimklMediaPage(
          simklId: 831411,
          title: 'Kimetsu no Yaiba',
          service: _fakeSimklService(),
        ),
        prefsBloc: prefs,
      );

      final button = find.byType(BookmarkButton);
      expect(button, findsOneWidget);

      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(
        Bookmarks.isBookmarked(
            tracker: 'simkl', kind: BookmarkKind.anime, id: 831411),
        isTrue,
      );
      final saved = Bookmarks.listenable.get('simkl:anime:831411');
      expect(saved?.title, 'Kimetsu no Yaiba');
      expect(saved?.malId, 38000);

      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(
        Bookmarks.isBookmarked(
            tracker: 'simkl', kind: BookmarkKind.anime, id: 831411),
        isFalse,
      );
    });
  });

  group('openBookmark routing & forumTopic guard (F-31f)', () {
    Future<Widget?> captureOpenedWidget(
      WidgetTester tester,
      Bookmark bookmark,
    ) async {
      final observer = _RecordingObserver();
      late BuildContext hostContext;
      await _pumpApp(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) {
              hostContext = context;
              return ElevatedButton(
                onPressed: () => openBookmark(context, bookmark),
                child: const Text('Open'),
              );
            },
          ),
        ),
        appKey: UniqueKey(),
        observers: [observer],
      );

      await tester.tap(find.text('Open'));

      if (observer.pushed.isEmpty) {
        await tester.pump();
        return null;
      }
      final route = observer.pushed.last;
      final built =
          route is MaterialPageRoute ? route.builder(hostContext) : null;
      // Clear the tree before pumping so target screens don't spin up
      // background timers during this routing-only assertion.
      await tester.pumpWidget(const SizedBox.shrink());
      return built;
    }

    testWidgets('opens AnilistMediaPage for AniList anime & manga bookmarks',
        (tester) async {
      final animePage = await captureOpenedWidget(
        tester,
        Bookmark(
          tracker: 'anilist',
          kind: BookmarkKind.anime,
          id: '154587',
          title: 'Frieren',
          malId: 52991,
          addedAt: DateTime(2026),
        ),
      );
      expect(animePage, isA<AnilistMediaPage>());
      expect((animePage! as AnilistMediaPage).id, 154587);

      final mangaPage = await captureOpenedWidget(
        tester,
        Bookmark(
          tracker: 'anilist',
          kind: BookmarkKind.manga,
          id: '126287',
          title: 'Frieren Manga',
          addedAt: DateTime(2026),
        ),
      );
      expect(mangaPage, isA<AnilistMediaPage>());
      expect((mangaPage! as AnilistMediaPage).id, 126287);

      final charPage = await captureOpenedWidget(
        tester,
        Bookmark(
          tracker: 'anilist',
          kind: BookmarkKind.character,
          id: '176754',
          title: 'Frieren',
          addedAt: DateTime(2026),
        ),
      );
      expect(charPage, isA<AnilistCharacterPage>());

      final staffPage = await captureOpenedWidget(
        tester,
        Bookmark(
          tracker: 'anilist',
          kind: BookmarkKind.person,
          id: '119331',
          title: 'Atsumi Tanezaki',
          addedAt: DateTime(2026),
        ),
      );
      expect(staffPage, isA<AnilistStaffPage>());
    });

    testWidgets('opens KitsuMediaPage for Kitsu numeric ID and slug bookmarks',
        (tester) async {
      final byId = await captureOpenedWidget(
        tester,
        Bookmark(
          tracker: 'kitsu',
          kind: BookmarkKind.anime,
          id: '46474',
          title: 'Frieren',
          malId: 52991,
          addedAt: DateTime(2026),
        ),
      );
      expect(byId, isA<KitsuMediaPage>());
      final kitsuIdPage = byId! as KitsuMediaPage;
      expect(kitsuIdPage.kind, KitsuMediaKind.anime);
      expect(kitsuIdPage.id, '46474');
      expect(kitsuIdPage.slug, isNull);

      final bySlug = await captureOpenedWidget(
        tester,
        Bookmark(
          tracker: 'kitsu',
          kind: BookmarkKind.manga,
          id: 'berserk',
          title: 'Berserk',
          addedAt: DateTime(2026),
        ),
      );
      expect(bySlug, isA<KitsuMediaPage>());
      final kitsuSlugPage = bySlug! as KitsuMediaPage;
      expect(kitsuSlugPage.kind, KitsuMediaKind.manga);
      expect(kitsuSlugPage.id, isNull);
      expect(kitsuSlugPage.slug, 'berserk');
    });

    testWidgets('opens SimklMediaPage for Simkl anime bookmark', (tester) async {
      final page = await captureOpenedWidget(
        tester,
        Bookmark(
          tracker: 'simkl',
          kind: BookmarkKind.anime,
          id: '831411',
          title: 'Kimetsu no Yaiba',
          malId: 38000,
          addedAt: DateTime(2026),
        ),
      );
      expect(page, isA<SimklMediaPage>());
      expect((page! as SimklMediaPage).simklId, 831411);
    });

    testWidgets('opens MAL ContentDetailedScreen & ForumPostsScreen for MAL',
        (tester) async {
      final contentPage = await captureOpenedWidget(
        tester,
        Bookmark(
          tracker: 'myanimelist',
          kind: BookmarkKind.anime,
          id: '5114',
          title: 'FMAB',
          addedAt: DateTime(2026),
        ),
      );
      expect(contentPage, isA<ContentDetailedScreen>());
      final malPage = contentPage! as ContentDetailedScreen;
      expect(malPage.id, 5114);
      expect(malPage.category, 'anime');

      final forumPage = await captureOpenedWidget(
        tester,
        Bookmark(
          tracker: 'myanimelist',
          kind: BookmarkKind.forumTopic,
          id: '12345',
          title: 'MAL Topic',
          addedAt: DateTime(2026),
        ),
      );
      expect(forumPage, isA<ForumPostsScreen>());
      expect((forumPage! as ForumPostsScreen).topic?.id, 12345);
    });

    testWidgets(
        'guards forumTopic and MAL-only kinds against foreign tracker IDs',
        (tester) async {
      for (final tracker in const ['anilist', 'kitsu', 'simkl']) {
        for (final kind in const [
          BookmarkKind.forumTopic,
          BookmarkKind.club,
          BookmarkKind.news,
          BookmarkKind.featured,
          BookmarkKind.interestStack,
        ]) {
          final page = await captureOpenedWidget(
            tester,
            Bookmark(
              tracker: tracker,
              kind: kind,
              id: '9999',
              title: 'Foreign $tracker ${kind.name}',
              malId: 5114,
              addedAt: DateTime(2026),
            ),
          );
          expect(
            page,
            isNull,
            reason:
                '$tracker ${kind.name} must never open a MAL screen (F-31f)',
          );
          expect(find.text(S.current.Bm_Cannot_Open), findsOneWidget);
        }
      }
    });
  });
}
