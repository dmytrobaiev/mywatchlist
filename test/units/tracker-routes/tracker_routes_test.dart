import 'dart:async' show unawaited;
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_home_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_media_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_notifications_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_user_page.dart';
import 'package:mywatchlist/screens/MAL/contentdetailedscreen.dart';
import 'package:mywatchlist/screens/bookmarks_screen.dart';
import 'package:mywatchlist/screens/calendar/calendar_screen.dart';
import 'package:mywatchlist/screens/home_screen.dart';
import 'package:mywatchlist/screens/mal_web/mal_chat_screen.dart';
import 'package:mywatchlist/screens/mal_web/messages_screen.dart';
import 'package:mywatchlist/screens/mal_web/notifications_screen.dart';
import 'package:mywatchlist/screens/search/general_search_screen.dart';
import 'package:mywatchlist/screens/search/search_filters.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_catalog.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_notifications_service.dart';
import 'package:mywatchlist/services/notifications/notification_payload.dart';
import 'package:mywatchlist/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/base_user.dart' show AuthStatus;
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/preferences/tracker_scope.dart';
import 'package:mywatchlist/user/theme/theme_bloc.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_browse_screen.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_page.dart';
import 'package:mywatchlist/widgets/Anilist/notifications/anilist_notification_bell.dart';
import 'package:mywatchlist/widgets/MAL/home/homeappbar.dart';
import 'package:mywatchlist/widgets/common/bottomnavbar.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

AnilistGraphql _emptyAnilistGql() => AnilistGraphql(
      sender: (_, {required auth}) async => http.Response(
        jsonEncode({
          'data': {
            'GenreCollection': <String>[],
            'MediaTagCollection': <Map<String, dynamic>>[],
            'Page': {
              'pageInfo': {'hasNextPage': false},
              'media': <Map<String, dynamic>>[],
              'airingSchedules': <Map<String, dynamic>>[],
              'notifications': <Map<String, dynamic>>[],
            },
            'Viewer': {'unreadNotificationCount': 0},
          },
        }),
        200,
      ),
    );

void _setTrackerAuth(AccountType tracker, {required bool signedIn, String? username}) {
  final user = UserManager.instance.getUserByTracker(tracker)!;
  user.status = signedIn ? AuthStatus.AUTHENTICATED : AuthStatus.UNAUTHENTICATED;
  user.needsReLogin = false;
  user.username = signedIn ? (username ?? '${tracker.name}_user') : null;
}

void _clearAllAuth() {
  for (final tracker in TrackerScope.trackers) {
    _setTrackerAuth(tracker, signedIn: false);
  }
}

/// Captures every route pushed onto a navigator without requiring the destination's full
/// network stack to settle.
class _RecordingObserver extends NavigatorObserver {
  final List<Route<dynamic>> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route);
    super.didPush(route, previousRoute);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AnilistDiscoverService savedAnilistDiscover;
  late AnilistCatalog savedAnilistCatalog;
  late AnilistNotificationsService savedAnilistNotif;
  late AnilistUnreadCount savedAnilistUnread;
  late AnilistMediaDetailService savedAnilistMedia;
  late InternalLinkHandler? savedInternalLinkHandler;
  late UrlOpener savedUrlOpener;

  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
    await LanguageBloc.apply('en');
    PackageInfo.setMockInitialValues(
      appName: 'MyWatchList',
      packageName: 'app.mywatchlist',
      version: '2026.12.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _clearAllAuth();
    await UserManager.instance.setCurrentTracker(AccountType.none);

    savedAnilistDiscover = AnilistDiscoverService.instance;
    savedAnilistCatalog = AnilistCatalog.instance;
    savedAnilistNotif = AnilistNotificationsService.instance;
    savedAnilistUnread = AnilistUnreadCount.instance;
    savedAnilistMedia = AnilistMediaDetailService.instance;
    savedInternalLinkHandler = WebLauncher.internalLinkHandler;
    savedUrlOpener = WebLauncher.opener;

    final gql = _emptyAnilistGql();
    AnilistDiscoverService.instance =
        AnilistDiscoverService(client: gql, signedIn: () => false, appAdult: () => false);
    AnilistCatalog.instance = AnilistCatalog(client: gql);
    AnilistNotificationsService.instance = AnilistNotificationsService(client: gql, signedIn: false);
    AnilistUnreadCount.instance =
        AnilistUnreadCount(service: AnilistNotificationsService.instance);
    AnilistMediaDetailService.instance = AnilistMediaDetailService(client: gql);
    WebLauncher.internalLinkHandler = null;
    WebLauncher.opener = (_, {barColor, onBarColor, external = true}) async => true;
  });

  tearDown(() async {
    _clearAllAuth();
    await UserManager.instance.setCurrentTracker(AccountType.none);
    AnilistDiscoverService.instance = savedAnilistDiscover;
    AnilistCatalog.instance = savedAnilistCatalog;
    AnilistNotificationsService.instance = savedAnilistNotif;
    AnilistUnreadCount.instance = savedAnilistUnread;
    AnilistMediaDetailService.instance = savedAnilistMedia;
    WebLauncher.internalLinkHandler = savedInternalLinkHandler;
    WebLauncher.opener = savedUrlOpener;
    Preferences.reset();
  });

  Future<AccountBloc> loadedAccountBloc(
    WidgetTester tester, {
    required AccountType active,
    List<AccountType> connected = const [],
  }) async {
    for (final t in {...connected, active}) {
      if (t != AccountType.none) _setTrackerAuth(t, signedIn: true);
    }
    final prefs = await SharedPreferences.getInstance();
    if (active != AccountType.none) {
      await prefs.setString(AccountBloc.selectedKey, active.toString());
    }
    final bloc = AccountBloc()..add(LoadAccountEvent());
    addTearDown(bloc.close);
    await tester.runAsync(() => bloc.stream.firstWhere((s) => s is AccountLoaded));
    return bloc;
  }

  Future<BuildContext> pumpHost(
    WidgetTester tester, {
    required AccountBloc accountBloc,
    PreferencesBloc? prefsBloc,
    NavigatorObserver? observer,
    Widget? child,
  }) async {
    final sp = await SharedPreferences.getInstance();
    final prefs = prefsBloc ?? PreferencesBloc(store: PreferencesStore(sp));
    if (prefsBloc == null) addTearDown(prefs.close);
    late BuildContext captured;
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AccountBloc>.value(value: accountBloc),
          BlocProvider<PreferencesBloc>.value(value: prefs),
          BlocProvider<ThemeBloc>(create: (_) => ThemeBloc(prefs: sp)),
          BlocProvider<HomePreferencesBloc>(create: (_) => HomePreferencesBloc()),
        ],
        child: MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          navigatorObservers: [if (observer != null) observer],
          home: Builder(
            builder: (context) {
              captured = context;
              return child ?? const Scaffold(body: SizedBox.shrink());
            },
          ),
        ),
      ),
    );
    await tester.pump();
    return captured;
  }

  group('openCalendar dispatches per active tracker', () {
    testWidgets('MAL -> CalendarScreen', (tester) async {
      final bloc = await loadedAccountBloc(tester, active: AccountType.myanimelist);
      final host = await pumpHost(tester, accountBloc: bloc);
      unawaited(AppRoutes.openCalendar(host));
      await tester.pump();
      await tester.pump();
      expect(find.byType(CalendarScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('AniList -> AnilistCalendarPage', (tester) async {
      final bloc = await loadedAccountBloc(tester, active: AccountType.anilist);
      final host = await pumpHost(tester, accountBloc: bloc);
      unawaited(AppRoutes.openCalendar(host));
      await tester.pump();
      await tester.pump();
      expect(find.byType(AnilistCalendarPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('openSearch dispatches per active tracker', () {
    testWidgets('MAL -> GeneralSearchScreen', (tester) async {
      final bloc = await loadedAccountBloc(tester, active: AccountType.myanimelist);
      final host = await pumpHost(tester, accountBloc: bloc);
      unawaited(AppRoutes.openSearch(host, query: 'frieren', category: SearchCategory.anime));
      await tester.pump();
      await tester.pump();
      final screen = tester.widget<GeneralSearchScreen>(find.byType(GeneralSearchScreen));
      expect(screen.searchQuery, 'frieren');
      expect(screen.category, SearchCategory.anime);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('AniList -> AnilistBrowseScreen (searchable, preserving query & category)',
        (tester) async {
      final bloc = await loadedAccountBloc(tester, active: AccountType.anilist);
      final host = await pumpHost(tester, accountBloc: bloc);
      unawaited(AppRoutes.openSearch(host, query: 'berserk', category: SearchCategory.manga));
      await tester.pump();
      await tester.pump();
      final screen = tester.widget<AnilistBrowseScreen>(find.byType(AnilistBrowseScreen));
      expect(screen.searchable, isTrue);
      expect(screen.query.category, 'manga');
      expect(screen.query.search, 'berserk');
      expect(screen.kind, AnilistSearchKind.manga);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('openBookmarks scopes BookmarksScreen to active tracker', () {
    testWidgets('passes active tracker to BookmarksScreen', (tester) async {
      final bloc = await loadedAccountBloc(tester, active: AccountType.anilist);
      final host = await pumpHost(tester, accountBloc: bloc);
      unawaited(AppRoutes.openBookmarks(host));
      await tester.pump();
      await tester.pump();
      final screen = tester.widget<BookmarksScreen>(find.byType(BookmarksScreen));
      expect(screen.tracker, AccountType.anilist);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('NotificationRoute & openFromNotification (F-31h)', () {
    test('NotificationRoute.parse handles tracker-tagged and legacy payloads', () {
      final alAnime = NotificationRoute.parse('anilist:anime:21')!;
      expect(alAnime.kind, NotificationRouteKind.content);
      expect(alAnime.tracker, AccountType.anilist);
      expect(alAnime.category, 'anime');
      expect(alAnime.id, 21);

      final alCal = NotificationRoute.parse('anilist:calendar')!;
      expect(alCal.kind, NotificationRouteKind.calendar);
      expect(alCal.tracker, AccountType.anilist);

      final alInbox = NotificationRoute.parse('anilist:notifications')!;
      expect(alInbox.kind, NotificationRouteKind.notifications);
      expect(alInbox.tracker, AccountType.anilist);

      final malPm = NotificationRoute.parse(NotificationPayload.malMessage(9, threadId: 44).encode())!;
      expect(malPm.kind, NotificationRouteKind.malMessage);
      expect(malPm.tracker, AccountType.myanimelist);
      expect(malPm.id, 9);
      expect(malPm.threadId, 44);

      expect(
        NotificationRoute.contentPayload('anime', 7, tracker: AccountType.anilist),
        'anilist:anime:7',
      );
      expect(NotificationRoute.contentPayload('anime', 7), 'anime:7');
    });

    testWidgets('AniList media payload while MAL active switches to AniList and opens AnilistMediaPage',
        (tester) async {
      final bloc = await loadedAccountBloc(
        tester,
        active: AccountType.myanimelist,
        connected: [AccountType.myanimelist, AccountType.anilist],
      );
      final host = await pumpHost(tester, accountBloc: bloc);

      final switched = bloc.stream.firstWhere(
        (s) => s is AccountLoaded && s.selectedAccountType == AccountType.anilist,
      );
      unawaited(AppRoutes.openFromNotification(
        host,
        NotificationPayload.anime(AccountType.anilist, 21).encode(),
      ));
      await tester.runAsync(() => switched);
      await tester.pump();
      await tester.pump();

      expect((bloc.state as AccountLoaded).selectedAccountType, AccountType.anilist);
      final page = tester.widget<AnilistMediaPage>(find.byType(AnilistMediaPage));
      expect(page.id, 21);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('MAL anime payload while AniList active switches to MAL and opens ContentDetailedScreen',
        (tester) async {
      final bloc = await loadedAccountBloc(
        tester,
        active: AccountType.anilist,
        connected: [AccountType.anilist, AccountType.myanimelist],
      );
      final host = await pumpHost(tester, accountBloc: bloc);

      final switched = bloc.stream.firstWhere(
        (s) => s is AccountLoaded && s.selectedAccountType == AccountType.myanimelist,
      );
      unawaited(AppRoutes.openFromNotification(host, 'anime:5114'));
      await tester.runAsync(() => switched);
      await tester.pump();
      await tester.pump();

      expect((bloc.state as AccountLoaded).selectedAccountType, AccountType.myanimelist);
      final page = tester.widget<ContentDetailedScreen>(find.byType(ContentDetailedScreen));
      expect(page.id, 5114);
      expect(page.category, 'anime');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('AniList notifications payload switches to AniList and opens AnilistNotificationsPage',
        (tester) async {
      final bloc = await loadedAccountBloc(
        tester,
        active: AccountType.myanimelist,
        connected: [AccountType.myanimelist, AccountType.anilist],
      );
      final host = await pumpHost(tester, accountBloc: bloc);

      final switched = bloc.stream.firstWhere(
        (s) => s is AccountLoaded && s.selectedAccountType == AccountType.anilist,
      );
      unawaited(AppRoutes.openFromNotification(
        host,
        NotificationPayload.notifications(AccountType.anilist).encode(),
      ));
      await tester.runAsync(() => switched);
      await tester.pump();
      await tester.pump();

      expect((bloc.state as AccountLoaded).selectedAccountType, AccountType.anilist);
      expect(find.byType(AnilistNotificationsPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('MAL messages and hub payloads switch from AniList to MAL and open native screens',
        (tester) async {
      final bloc = await loadedAccountBloc(
        tester,
        active: AccountType.anilist,
        connected: [AccountType.anilist, AccountType.myanimelist],
      );
      final host = await pumpHost(tester, accountBloc: bloc);

      final switched = bloc.stream.firstWhere(
        (s) => s is AccountLoaded && s.selectedAccountType == AccountType.myanimelist,
      );
      unawaited(AppRoutes.openFromNotification(
        host,
        NotificationPayload.malMessages().encode(),
      ));
      await tester.runAsync(() => switched);
      await tester.pump();
      await tester.pump();

      expect((bloc.state as AccountLoaded).selectedAccountType, AccountType.myanimelist);
      expect(find.byType(MalMessagesScreen), findsOneWidget);

      // Switch back to AniList, then tap a MAL hub notification.
      bloc.add(ChangeAccountEvent(AccountType.anilist));
      await tester.runAsync(
        () => bloc.stream.firstWhere(
          (s) => s is AccountLoaded && s.selectedAccountType == AccountType.anilist,
        ),
      );
      final switchedBack = bloc.stream.firstWhere(
        (s) => s is AccountLoaded && s.selectedAccountType == AccountType.myanimelist,
      );
      unawaited(AppRoutes.openFromNotification(
        host,
        NotificationPayload.notifications(AccountType.myanimelist).encode(),
      ));
      await tester.runAsync(() => switchedBack);
      await tester.pump();
      await tester.pump();

      expect((bloc.state as AccountLoaded).selectedAccountType, AccountType.myanimelist);
      expect(find.byType(MalNotificationsScreen), findsOneWidget);

      // And a MAL PM thread payload opens MalChatScreen.
      unawaited(AppRoutes.openFromNotification(
        host,
        NotificationPayload.malMessage(12, threadId: 77).encode(),
      ));
      await tester.pump();
      await tester.pump();
      final chat = tester.widget<MalChatScreen>(find.byType(MalChatScreen));
      expect(chat.messageId, 12);
      expect(chat.messageThreadId, 77);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('does not switch active account if target tracker is not connected', (tester) async {
      final bloc = await loadedAccountBloc(
        tester,
        active: AccountType.myanimelist,
        connected: [AccountType.myanimelist],
      );
      final host = await pumpHost(tester, accountBloc: bloc);

      unawaited(AppRoutes.openFromNotification(
        host,
        NotificationPayload.anime(AccountType.anilist, 21).encode(),
      ));
      await tester.pump();
      await tester.pump();

      expect((bloc.state as AccountLoaded).selectedAccountType, AccountType.myanimelist);
      expect(find.byType(AnilistMediaPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('AppBarHome & AnilistHomePage (F-31g)', () {
    testWidgets('AppBarHome shows MAL bell on MAL and AniList bell on AniList',
        (tester) async {
      final bloc = await loadedAccountBloc(
        tester,
        active: AccountType.myanimelist,
        connected: TrackerScope.trackers,
      );
      await pumpHost(
        tester,
        accountBloc: bloc,
        child: const Scaffold(appBar: AppBarHome()),
      );

      expect(find.byType(MalBellWithLabel), findsOneWidget);
      expect(find.byType(AnilistNotificationBell), findsNothing);

      bloc.add(ChangeAccountEvent(AccountType.anilist));
      await tester.runAsync(
        () => bloc.stream.firstWhere(
          (s) => s is AccountLoaded && s.selectedAccountType == AccountType.anilist,
        ),
      );
      await tester.pump();
      expect(find.byType(MalBellWithLabel), findsNothing);
      expect(find.byType(AnilistNotificationBell), findsOneWidget);
    });

    testWidgets('AnilistHomePage shows exactly one AniList notification bell (no duplicate in title)',
        (tester) async {
      final bloc = await loadedAccountBloc(tester, active: AccountType.anilist);
      final gql = _emptyAnilistGql();
      final feeds = AnilistFeedsService(
        client: gql,
        discover: AnilistDiscoverService.instance,
        signedIn: () => false,
        titleLang: () => 'ro',
      );
      await pumpHost(
        tester,
        accountBloc: bloc,
        child: AnilistHomePage(service: feeds),
      );
      await tester.pump();
      expect(find.byType(AnilistNotificationBell), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('HomeScreen re-evaluates startupPage on tracker switch (F-31g)', () {
    testWidgets('switches tab to the new tracker startupPage and triggers calendar once',
        (tester) async {
      final sp = await SharedPreferences.getInstance();
      final store = PreferencesStore(sp);
      await store.writeFor(
        AccountType.myanimelist,
        const AppPreferences(general: GeneralPreferences(startupPage: StartupPage.explore)),
      );
      await store.writeFor(
        AccountType.anilist,
        const AppPreferences(general: GeneralPreferences(startupPage: StartupPage.userList)),
      );
      final prefsBloc = PreferencesBloc(store: store);
      addTearDown(prefsBloc.close);

      final bloc = await loadedAccountBloc(
        tester,
        active: AccountType.myanimelist,
        connected: [AccountType.myanimelist, AccountType.anilist],
      );
      final observer = _RecordingObserver();
      await pumpHost(
        tester,
        accountBloc: bloc,
        prefsBloc: prefsBloc,
        observer: observer,
        child: const HomeScreen(checkForUpdates: false),
      );
      await tester.pump();

      // Starts on MAL's startupPage = explore.
      expect(tester.widget<BottomNavBar>(find.byType(BottomNavBar)).startIndex, HomeTab.explore);

      // Switching to AniList applies AniList's startupPage = userList.
      bloc.add(ChangeAccountEvent(AccountType.anilist));
      await tester.runAsync(
        () => bloc.stream.firstWhere(
          (s) => s is AccountLoaded && s.selectedAccountType == AccountType.anilist,
        ),
      );
      await tester.pump();
      expect(find.byType(AnilistUserPage), findsOneWidget);
      expect(tester.widget<BottomNavBar>(find.byType(BottomNavBar)).startIndex, HomeTab.userList);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('notification tracker switch does not push startupPage calendar over destination',
        (tester) async {
      final sp = await SharedPreferences.getInstance();
      final store = PreferencesStore(sp);
      await store.writeFor(
        AccountType.myanimelist,
        const AppPreferences(general: GeneralPreferences(startupPage: StartupPage.explore)),
      );
      await store.writeFor(
        AccountType.anilist,
        const AppPreferences(general: GeneralPreferences(startupPage: StartupPage.calendar)),
      );
      final prefsBloc = PreferencesBloc(store: store);
      addTearDown(prefsBloc.close);

      final bloc = await loadedAccountBloc(
        tester,
        active: AccountType.myanimelist,
        connected: [AccountType.myanimelist, AccountType.anilist],
      );
      final host = await pumpHost(
        tester,
        accountBloc: bloc,
        prefsBloc: prefsBloc,
        child: const HomeScreen(checkForUpdates: false),
      );
      await tester.pump();

      final switched = bloc.stream.firstWhere(
        (s) => s is AccountLoaded && s.selectedAccountType == AccountType.anilist,
      );
      unawaited(AppRoutes.openFromNotification(
        host,
        NotificationPayload.anime(AccountType.anilist, 21).encode(),
      ));
      await tester.runAsync(() => switched);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect((bloc.state as AccountLoaded).selectedAccountType, AccountType.anilist);
      expect(find.byType(AnilistMediaPage), findsOneWidget);
      expect(find.byType(AnilistCalendarPage), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
