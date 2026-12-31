// ignore_for_file: library_private_types_in_public_api

import 'dart:async';
import 'dart:io' show Platform;

import 'package:just_audio_background/just_audio_background.dart';
import 'package:mywatchlist/background_bootstrap.dart';
import 'package:mywatchlist/data/cache/bookmarks.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/db/legacy_prefs_migrator.dart';
import 'package:mywatchlist/data/repositories/app_storage_repository.dart';
import 'package:mywatchlist/data/repositories/draft_repository.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/repositories/explore_seasonal_repository.dart';
import 'package:mywatchlist/data/repositories/home_feed_repository.dart';
import 'package:mywatchlist/data/repositories/media_detail_repository.dart';
import 'package:mywatchlist/data/repositories/user_list_repository.dart';
import 'package:mywatchlist/data/repositories/user_profile_swr_repository.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/data/services/connectivity_monitor.dart';
import 'package:mywatchlist/data/services/rate_limit_registry.dart';
import 'package:mywatchlist/domain/use_cases/merge_media_detail.dart';
import 'package:mywatchlist/domain/use_cases/plan_entry_write.dart';
import 'package:mywatchlist/domain/use_cases/record_list_edit.dart';
import 'package:mywatchlist/data/cache/navigation_memory.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_messenger.dart';
import 'package:mywatchlist/ui/core/widgets/common/crash_recovery_screen.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_queue_cubit.dart';
import 'package:mywatchlist/data/services/theme_music/theme_player.dart';
import 'package:mywatchlist/ui/core/widgets/common/theme_music/floating_theme_player.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/auth/views/login_page.dart';
import 'package:mywatchlist/ui/features/explore/views/explore_images.dart';
import 'package:mywatchlist/ui/core/shell/open_screen.dart';
import 'package:flutter_phoenix/flutter_phoenix.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_web_store.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/data/services/api/jikan_source.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/mal_scrapper.dart';
import 'package:mywatchlist/data/services/auth/mal_auth_v2.dart';
import 'package:mywatchlist/data/services/auth/anilist_auth_v2.dart';
import 'package:mywatchlist/data/services/auth/simkl_auth_v2.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/services/home_widgets/home_widgets.dart';
import 'package:mywatchlist/data/services/notifications/mal_hub_poller.dart';
import 'package:mywatchlist/data/services/notifications/notification_backend.dart' show PluginNotificationBackend;
import 'package:mywatchlist/data/services/notifications/notification_service.dart';
import 'package:mywatchlist/data/services/user/user_mal_v2.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:app_links/app_links.dart';
import 'package:mywatchlist/data/services/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:mywatchlist/ui/core/utils/deep_links.dart';
import 'package:mywatchlist/data/services/user/accounts/account_bloc.dart';
import 'package:mywatchlist/data/services/user/accounts/active_tracker_session.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_sync.dart';
import 'package:mywatchlist/data/services/user/language/language_bloc.dart';
import 'package:mywatchlist/data/services/user/language/language_state.dart';
import 'package:mywatchlist/data/services/user/language/supported_languages.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/data/services/user/requests/requests_bloc.dart';
import 'package:mywatchlist/ui/core/theme/theme_bloc.dart';
import 'package:mywatchlist/ui/core/theme/theme_event.dart';
import 'package:mywatchlist/ui/core/theme/theme_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:mywatchlist/ui/core/widgets/common/tracker_add_status.dart';
import 'package:workmanager/workmanager.dart';

// The message poller lives with the hub poller; kept visible here for the settings screen.
export 'package:mywatchlist/data/services/notifications/mal_hub_poller.dart' show MalHubMessagesPoller, MalMessagesWatcher;

/// Global UserManager instance (POO architecture for multi-tracker)
late UserManager userManager;
/// Initial index for home navigation
final int homeIndex = 0;

/// Navigator of the app: lets a tapped notification open a screen from outside the widget tree.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// Application entry point
/// Initializes services, preferences and runs the app
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  CrashRecovery.install();
  ExploreImages.registerLicense();

  // Run at the panel's highest refresh rate (90/120 Hz) instead of the 60 Hz default.
  await _useHighRefreshRate();

  // Load environment variables from .env
  await dotenv.load(fileName: "assets/.env");

  // Load shared preferences
  final sharedPreferences = await SharedPreferences.getInstance();
  final appStorageRepository = AppStorageRepository(sharedPreferences);
  unawaited(ConnectivityMonitor.instance.start());

  // Open SQLite data layer (Android/iOS/macOS) and run one-time transactional migration
  // from legacy SharedPreferences blobs before hydrating user-data stores.
  AppDatabase? appDatabase;
  WorkIdentityRepository? identityRepository;
  EntryWriteQueueRepository? writeQueueRepository;
  DraftRepository? draftRepository;
  RecordListEdit? recordListEdit;
  const planEntryWrite = PlanEntryWrite();
  const mergeMediaDetail = MergeMediaDetail();

  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
    try {
      appDatabase = await AppDatabase.openAsInstance();
      final migrator = LegacyPrefsMigrator(
        database: appDatabase,
        prefs: sharedPreferences,
      );
      await migrator.migrate(deleteLegacyKeys: true);
      await Bookmarks.listenable.reload();

      identityRepository = WorkIdentityRepository(database: appDatabase);
      WorkIdentityRepository.setInstance(identityRepository);

      writeQueueRepository = EntryWriteQueueRepository(
        database: appDatabase,
        identity: identityRepository,
      );
      EntryWriteQueueRepository.setInstance(writeQueueRepository);

      draftRepository = DraftRepository(database: appDatabase);
      DraftRepository.setInstance(draftRepository);
      unawaited(draftRepository.pruneOlderThan(const Duration(days: 30)));

      recordListEdit = RecordListEdit(
        queue: writeQueueRepository,
        identity: identityRepository,
        planner: planEntryWrite,
      );
      RecordListEdit.setInstance(recordListEdit);
    } catch (e) {
      debugPrint('SQLite data layer startup failed: $e');
    }
  }

  // One data source for Jikan-shaped requests (Jikan or Tenrai, never both): the saved mute
  // or a light Jikan probe decides, without blocking the launch; requests wait for it (5 s max).
  unawaited(JikanSource.instance.start(sharedPreferences));

  // DailyAL preferences (the contract read by every feature): legacy keys moved first, then
  // the bloc starts from the saved values so the first frame already uses them.
  final preferencesStore = PreferencesStore(sharedPreferences);
  await preferencesStore.migrateLegacy();
  final preferencesBloc = PreferencesBloc(store: preferencesStore);

  // Airing notifications: plugin start and the notification that launched the app (never
  // throws), then follow the notification preferences to reschedule when they change.
  // Registration only: the poller (mal_hub_poller.dart) also reads the MAL inbox each round.
  MalHubPoller.instance = MalHubMessagesPoller();
  await NotificationService.instance.init();
  // A home screen widget that started the app: opened by the home shell like a notification.
  await HomeWidgets.instance.loadLaunch();
  NotificationService.instance.bindPreferences(preferencesBloc.stream);

  // What browsing kept in memory is let go after a long stay in the background.
  NavigationMemory.instance.watch();

  // Saved list statuses in memory before the first frame, so cards show their badges at once.
  await ListStatusCache.instance.ensureLoaded();
  await TrackerAddStatus.loadAll();

  // Initialize UserManager (POO architecture with BaseUser inheritance)
  userManager = UserManager.instance;
  await userManager.initializeAllUsers();
  writeQueueRepository?.startAutoResume(userManager: userManager);

  // What the app last read of the MAL website (notifications, friends, messages, chats), so
  // those screens show it at once; again when the MAL account changes.
  await MalWebStore.instance.load(UserMalV2.instance.username);
  userManager.addListener(() => unawaited(MalWebStore.instance.load(UserMalV2.instance.username)));

  // The whole MAL lists in the status cache (every 12 h, at once for another account), so
  // every card and row can show "in my list" with its status and score.
  unawaited(ListStatusSync.instance.syncIfDue());
  userManager.addListener(() => unawaited(ListStatusSync.instance.syncIfDue()));

  // MAL notifications and messages, and AniList notifications, while the app is closed
  // (Android WorkManager, every 30 min).
  unawaited(MalBackgroundPolling.instance.start(preferencesBloc.stream, userManager));
  HomeWidgets.instance.onActiveChanged = () => unawaited(MalBackgroundPolling.instance.sync());

  // Initialize API clients
  final jikanApi = JikanApi(); // Jikan REST client
  final malApi = MalApi();     // MAL REST client
  final malScraper = MalScraper(); // MAL scraper client

  // Initialize Blocs for state management
  final activeTrackerSession = ActiveTrackerSession.current;
  final accountBloc = AccountBloc(
    storage: appStorageRepository,
    activeSession: activeTrackerSession,
  );
  final themeBloc = ThemeBloc(prefs: sharedPreferences);
  // Starts from the saved language; its strings are loaded before the first frame.
  final languageBloc = LanguageBloc(prefs: sharedPreferences);
  await languageBloc.applyCurrent();

  // Openings and endings (#500): one music player for the whole app, playing on with the
  // screen off or the app in the background, with its controls in a media notification.
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.teen.mywatchlist.music',
    androidNotificationChannelName: S.current.Ath_Notification_Channel,
    androidNotificationIcon: 'drawable/ic_stat_notification',
  );

  // Trigger initial loading of data in Blocs
  accountBloc.add(LoadAccountEvent());
  themeBloc.add(ThemeLoadStarted());

  // Update account singleton on account changes
  AccountType? playingFor;
  accountBloc.stream.listen((state) {
    if (state is AccountLoaded) {
      // Another account is another app: its music stops.
      if (playingFor != null && playingFor != state.selectedAccountType) {
        unawaited(ThemePlayer.instance.stop());
      }
      playingFor = state.selectedAccountType;
      activeTrackerSession.setActive(state.selectedAccountType);
      // Tracker settings are per tracker (#349): the active account's apply.
      preferencesBloc.add(PreferencesTrackerChanged(state.selectedAccountType));
    }
  });

  // Run the Flutter app with Phoenix for hot restart
  runApp(
    Phoenix(
      child: MultiRepositoryProvider(
        providers: [
          RepositoryProvider<AppStorageRepository>.value(value: appStorageRepository),
          RepositoryProvider<ActiveTrackerSession>.value(value: activeTrackerSession),
          RepositoryProvider<RateLimitRegistry>.value(value: RateLimitRegistry.instance),
          RepositoryProvider<ConnectivityMonitor>.value(value: ConnectivityMonitor.instance),
          RepositoryProvider<QueryCache>.value(value: QueryCache.instance),
          RepositoryProvider<PlanEntryWrite>.value(value: planEntryWrite),
          RepositoryProvider<MergeMediaDetail>.value(value: mergeMediaDetail),
          RepositoryProvider<HomeFeedRepository>(
            create: (_) => HomeFeedRepository(cache: QueryCache.instance),
          ),
          RepositoryProvider<UserListRepository>(
            create: (_) => UserListRepository(
              cache: QueryCache.instance,
              writeQueue: writeQueueRepository,
            ),
          ),
          RepositoryProvider<MediaDetailRepository>(
            create: (_) => MediaDetailRepository(
              cache: QueryCache.instance,
              identity: identityRepository,
              merger: mergeMediaDetail,
            ),
          ),
          RepositoryProvider<ExploreSeasonalRepository>(
            create: (_) => ExploreSeasonalRepository(cache: QueryCache.instance),
          ),
          RepositoryProvider<UserProfileSwrRepository>(
            create: (_) => UserProfileSwrRepository(cache: QueryCache.instance),
          ),
          if (appDatabase != null)
            RepositoryProvider<AppDatabase>.value(value: appDatabase),
          if (identityRepository != null)
            RepositoryProvider<WorkIdentityRepository>.value(value: identityRepository),
          if (writeQueueRepository != null)
            RepositoryProvider<EntryWriteQueueRepository>.value(value: writeQueueRepository),
          if (draftRepository != null)
            RepositoryProvider<DraftRepository>.value(value: draftRepository),
          if (recordListEdit != null)
            RepositoryProvider<RecordListEdit>.value(value: recordListEdit),
        ],
        child: MultiProvider(
          providers: [
            // UserManager with V2 architecture (legacy V1 User* providers retired)
            ChangeNotifierProvider.value(value: userManager),
          ],
          child: MultiBlocProvider(
            providers: [
              // The instances created above: the active tracker listener watches this one.
              BlocProvider.value(value: accountBloc),
              BlocProvider.value(value: themeBloc),
              BlocProvider.value(value: languageBloc),
              BlocProvider.value(value: preferencesBloc),
              if (writeQueueRepository case final queueRepo?)
                BlocProvider(
                  create: (_) => SyncQueueCubit(repository: queueRepo),
                ),
              BlocProvider(
                create: (context) => RequestsBloc(
                  malScraper: malScraper,
                  jikanApi: jikanApi,
                  malApi: malApi,
                ),
              ),
              BlocProvider(create: (context) => HomePreferencesBloc(accounts: accountBloc)..add(LoadHomePreferencesEvent())),
            ],
            child: MyWatchListApp(),
          ),
        ),
      ),
    ),
  );
}

/// Asks Android for the display mode with the highest refresh rate at the current resolution
/// (DailyAL does the same). Without it most 90/120 Hz phones keep Flutter at 60 Hz. Never throws:
/// unsupported devices (Android < 6, emulators without modes) simply stay where they are.
Future<void> _useHighRefreshRate() async {
  if (kIsWeb || !Platform.isAndroid) return;
  try {
    await FlutterDisplayMode.setHighRefreshRate();
  } catch (e) {
    debugPrint('High refresh rate unavailable: $e');
  }
}

/// Root widget of the MyWatchList application
class MyWatchListApp extends StatefulWidget {
  const MyWatchListApp({super.key});

  @override
  _MyWatchListAppState createState() => _MyWatchListAppState();
}

class _MyWatchListAppState extends State<MyWatchListApp> {
  StreamSubscription? _sub;

  /// Payload of the notification that launched the app, taken once so a Phoenix restart or a
  /// rebuilt root does not open it again.
  String? _launchPayload;

  @override
  void initState() {
    super.initState();
    _launchPayload =
        NotificationService.instance.takeLaunchPayload() ?? HomeWidgets.instance.takeLaunch();
    // A notification tapped while the app runs opens its screen on the app navigator.
    NotificationService.instance.onOpen = _openNotification;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NotificationService.instance.flushPendingTap();
      // Home screen widgets: the tap that started the app, then fresh data for them.
      HomeWidgets.instance.onOpen = _openNotification;
      unawaited(HomeWidgets.instance.start());
      // Refresh the airing reminders (at most once a day) once the first frame is out of the way.
      Future<void>.delayed(const Duration(seconds: 5), NotificationService.instance.refreshIfDue);
    });
    // myanimelist.net links (tapped in the app or handed by the system) open their screen.
    unawaited(DeepLinks.start());
    // Listen for deep links (OAuth callbacks from multiple trackers)
    final appLinks = AppLinks();
    _sub = appLinks.uriLinkStream.listen((Uri? uri) {
      if (uri != null && uri.scheme == 'com.teen.mywatchlist') {
        _handleOAuthCallback(uri);
      }
    });
  }

  void _openNotification(String payload) {
    final context = appNavigatorKey.currentContext;
    if (context == null) return;
    AppRoutes.openFromNotification(context, payload);
  }

  /// Route OAuth callbacks to the appropriate tracker auth handler
  /// Based on the callback host (myanimelist-callback, anilist-callback, simkl-callback)
  /// Uses new V2 Auth classes with UserManager architecture
  Future<void> _handleOAuthCallback(Uri uri) async {
    print('🔗 OAuth callback received: ${uri.toString()}');
    print('   Host: ${uri.host}');
    print('   Code: ${uri.queryParameters['code']?.substring(0, 10)}...');

    // Route based on callback host
    switch (uri.host) {
      case 'myanimelist-callback':
        print('✅ Routing to MAL auth handler (V2)');
        final malAuth = MalAuthV2();
        final success = await malAuth.checkIfSignIn(uri);
        if (success) {
          print('   ✅ MAL authentication successful');
          // UserMalV2 is already updated via setAuthResponse
          // UserManager listeners will propagate the change
        } else {
          print('   ❌ MAL authentication failed');
        }
        break;

      case 'anilist-callback':
        print('✅ Routing to AniList auth handler (V2)');
        final anilistAuth = AnilistAuthV2();
        final success = await anilistAuth.checkIfSignIn(uri);
        if (success) {
          print('   ✅ AniList authentication successful');
        } else {
          print('   ❌ AniList authentication failed');
        }
        break;

      case 'simkl-callback':
        print('✅ Routing to Simkl auth handler (V2)');
        final simklAuth = SimklAuthV2();
        final success = await simklAuth.checkIfSignIn(uri);
        if (success) {
          print('   ✅ Simkl authentication successful');
        } else {
          print('   ❌ Simkl authentication failed');
        }
        break;

      default:
        print('❌ Unknown callback host: ${uri.host}');
    }
  }

  @override
  void dispose() {
    _sub?.cancel(); // Cancel deep link subscription
    if (NotificationService.instance.onOpen == _openNotification) {
      NotificationService.instance.onOpen = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild UI when theme or language changes
    // Only what MaterialApp reads may rebuild it: a rebuild here re-runs every route's build.
    return BlocConsumer<LanguageBloc, LanguageState>(
      listenWhen: (previous, current) => previous != current,
      buildWhen: (previous, current) => previous.appLocale != current.appLocale,
      // Many widgets read S.current (no inherited dependency): rebuild the whole tree once the
      // new strings are loaded, keeping every route and its state.
      listener: (context, _) =>
          WidgetsBinding.instance.addPostFrameCallback((_) => _rebuildAll(context)),
      builder: (context, languageState) => BlocBuilder<ThemeBloc, ThemeState>(
      // The background image, its visibility and the other ThemeState fields are read by the
      // screens that draw them, not by MaterialApp.
      buildWhen: _themeChanged,
      builder: (context, themeState) {
        return MaterialApp(
          navigatorKey: appNavigatorKey,
          debugShowCheckedModeBanner: false,
          title: 'MyWatchList',
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          // null = follow the device; Arabic switches the whole app to right-to-left.
          locale: languageState.appLocale,
          localeListResolutionCallback: (deviceLocales, supported) =>
              localeFromCode(SupportedLanguages.resolveSystem(deviceLocales ?? const [])),
          supportedLocales: S.delegate.supportedLocales,
          theme: themeState.lightThemeData, // Light theme
          darkTheme: themeState.darkThemeData, // Dark theme
          themeMode: themeState.themeMode, // Theme mode (light/dark/system)
          home: OpenScreen(notificationPayload: _launchPayload),
          // The music player floats over every page (#500); every message is the app's pill
          // (#518): AppMessenger sits under MaterialApp's messenger, so pages find it first.
          builder: (context, child) => AppMessenger(
            child: Stack(
              children: [
                child ?? const SizedBox.shrink(),
                FloatingThemePlayer(navigator: () => appNavigatorKey.currentState),
              ],
            ),
          ),
          routes: {
            '/login': (context) => const LoginPage(),
          },
        );
      },
      ),
    );
  }

  static bool _themeChanged(ThemeState previous, ThemeState current) =>
      previous.themeMode != current.themeMode ||
      previous.lightThemeData != current.lightThemeData ||
      previous.darkThemeData != current.darkThemeData;

  static void _rebuildAll(BuildContext context) {
    if (!context.mounted) return;
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }
}

/// Restarts the application using Phoenix
void restartApp(BuildContext context) {
  // Another account may follow, or a backup was restored: nothing the session kept in
  // memory is shown again.
  NavigationMemory.clearAll();
  Phoenix.rebirth(context);
}


// ---------------------------------------------------------------------------------------------
// MAL hub and AniList notifications in the background
// ---------------------------------------------------------------------------------------------

/// Unique name and task name of the periodic WorkManager job.
const String malHubWorkerName = 'com.teen.mywatchlist.mal_hub_poll';
const String malHubWorkerTask = 'mal_hub_poll';

/// How often the job runs (Android's own minimum is 15 minutes).
const Duration malHubWorkerFrequency = Duration(minutes: 30);

/// Entry point of the background isolate started by WorkManager.
@pragma('vm:entry-point')
void malHubCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    await runMalHubWorker();
    await runAnilistWorker();
    await runAiringWorker();
    await runWidgetsWorker();
    // Never "retry": the next period comes in 30 minutes anyway.
    return true;
  });
}

/// One background round: rebuilds what the poller needs in a bare isolate (preferences, the
/// MAL session, the language, the notification plugin), then polls the hub (the job's period
/// is the hub's); the friends' feeds keep their own 3 h interval. Never throws.
Future<void> runMalHubWorker({
  Future<SharedPreferences> Function()? storage,
  MalHubPoller? poller,
}) async {
  BackgroundContainer? container;
  try {
    container = await BackgroundContainer.open(storageFactory: storage);
    await container.users.mal.loadFromPreferences();
    await MalWebStore.instance.load(UserMalV2.instance.username);
    final round = poller ??
        MalHubMessagesPoller(
          readPrefs: () => container!.preferencesStore.read().notifications,
        );
    if (round is MalHubMessagesPoller) await round.loadSwitches(container.prefs);
    MalHubPoller.instance = round;
    if (poller == null) await PluginNotificationBackend().init((_) {});
    await MalHubPoller.instance.poll(forceHub: true);
    // What the round read is on the device for the screens before the isolate ends.
    await MalWebStore.instance.flush();
  } catch (e) {
    debugPrint('MAL hub worker: $e');
  } finally {
    await container?.dispose();
  }
}

/// The airing part of a background round: plans the episode alarms again from the lists as
/// they are now (once a day, [NotificationService.refreshEvery]), so an anime that left the
/// watching / plan-to-watch lists, or the lists of an account signed out, stops notifying
/// even when the app is not opened. Never throws.
Future<void> runAiringWorker({Future<SharedPreferences> Function()? storage}) async {
  BackgroundContainer? container;
  try {
    container = await BackgroundContainer.open(
      storageFactory: storage,
      applyLanguage: false,
    );
    if (!container.preferencesStore.read().notifications.enabled) return;
    await dotenv.load(fileName: 'assets/.env');
    await container.users.initializeAllUsers();
    await container.users.loadCurrentTracker();
    container.bindActiveTracker(
      NotificationService.candidateTracker(
        container.users.currentTracker,
        container.users.isAuthenticated,
      ),
    );
    final language = LanguageBloc(prefs: container.prefs);
    await language.applyCurrent();
    await language.close();
    final backend = PluginNotificationBackend();
    await backend.init((_) {});
    await NotificationService(
      backend: backend,
      readPrefs: () => container!.preferencesStore.read().notifications,
    ).scheduleAll();
  } catch (e) {
    debugPrint('Airing worker: $e');
  } finally {
    await container?.dispose();
  }
}

/// The home screen widgets' part of a background round (#501): a new snapshot of the active
/// account's list and its episodes, so the calendar keeps going without the app. Skipped when
/// no widget is on the home screen. Never throws.
Future<void> runWidgetsWorker({Future<SharedPreferences> Function()? storage}) async {
  BackgroundContainer? container;
  try {
    container = await BackgroundContainer.open(
      storageFactory: storage,
      applyLanguage: false,
    );
    if (container.storage.getBool(HomeWidgets.activeKey) != true) return;
    await dotenv.load(fileName: 'assets/.env');
    await container.users.initializeAllUsers();
    await container.users.loadCurrentTracker();
    container.bindActiveTracker(
      NotificationService.candidateTracker(
        container.users.currentTracker,
        container.users.isAuthenticated,
      ),
    );
    final language = LanguageBloc(prefs: container.prefs);
    await language.applyCurrent();
    await language.close();
    await HomeWidgets.instance.refresh(background: true);
  } catch (e) {
    debugPrint('Widgets worker: $e');
  } finally {
    await container?.dispose();
  }
}

/// The AniList part of a background round (same job as the MAL hub): rebuilds the AniList
/// session, the language and the notification plugin in the bare isolate, then lets
/// [AnilistBackgroundNotifier] read the inbox. Skipped without an AniList account or with
/// its switch off. Never throws.
Future<void> runAnilistWorker({
  Future<SharedPreferences> Function()? storage,
  AnilistBackgroundNotifier? notifier,
}) async {
  BackgroundContainer? container;
  try {
    container = await BackgroundContainer.open(
      storageFactory: storage,
      applyLanguage: false,
    );
    await container.users.anilist.loadFromPreferences();
    final round = notifier ??
        AnilistBackgroundNotifier(
          readPrefs: () => container!.preferencesStore.read().notifications,
          storage: storage,
        );
    await round.loadSwitch(container.prefs);
    if (!round.wanted) return;
    if (notifier == null) {
      final language = LanguageBloc(prefs: container.prefs);
      await language.applyCurrent();
      await language.close();
      await PluginNotificationBackend().init((_) {});
    }
    await round.poll();
  } catch (e) {
    debugPrint('AniList worker: $e');
  } finally {
    await container?.dispose();
  }
}

/// The part of WorkManager the app uses (a fake in tests).
abstract class MalHubScheduler {
  bool get isSupported;
  Future<void> register();
  Future<void> cancel();
}

class WorkmanagerMalHubScheduler implements MalHubScheduler {
  bool _initialized = false;

  @override
  bool get isSupported => !kIsWeb && Platform.isAndroid;

  Future<void> _init() async {
    if (_initialized) return;
    await Workmanager().initialize(malHubCallbackDispatcher);
    _initialized = true;
  }

  @override
  Future<void> register() async {
    await _init();
    await Workmanager().registerPeriodicTask(
      malHubWorkerName,
      malHubWorkerTask,
      frequency: malHubWorkerFrequency,
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      // Battery friendly: only with a network, and not while the battery is low.
      constraints: Constraints(networkType: NetworkType.connected, requiresBatteryNotLow: true),
    );
  }

  @override
  Future<void> cancel() async {
    await _init();
    await Workmanager().cancelByUniqueName(malHubWorkerName);
  }
}

/// Keeps the background job registered exactly while it can be useful: the notification
/// master switch is on and either a MyAnimeList account is signed in with at least one of
/// the MAL switches (hub, friends, messages) on, an AniList account is signed in with its
/// switch on ([AnilistBackgroundNotifier.wanted]), or any tracker is signed in (the airing
/// alarms are refreshed from its lists, [runAiringWorker]).
class MalBackgroundPolling {
  MalBackgroundPolling({MalHubScheduler? scheduler, bool Function()? wanted})
      : _scheduler = scheduler ?? WorkmanagerMalHubScheduler(),
        _wanted = wanted ?? _defaultWanted;

  static MalBackgroundPolling instance = MalBackgroundPolling();

  final MalHubScheduler _scheduler;
  final bool Function() _wanted;
  bool? _registered;

  bool get isRegistered => _registered == true;

  static bool _defaultWanted() {
    final poller = MalHubPoller.instance;
    final mal = Preferences.current.notifications.enabled &&
        UserManager.instance.isAuthenticated(AccountType.myanimelist) &&
        (poller.pushHub.value || poller.pushFriends.value || MalMessagesWatcher.instance.push.value);
    // Airing alarms: refreshed in the background so they follow the lists (any tracker).
    final airing = Preferences.current.notifications.enabled &&
        AccountType.values.any((t) => t != AccountType.none && UserManager.instance.isAuthenticated(t));
    // Home screen widgets: their calendar is refreshed from the lists in the background.
    final widgets = HomeWidgets.instance.active &&
        AccountType.values.any((t) => t != AccountType.none && UserManager.instance.isAuthenticated(t));
    return mal || airing || widgets || AnilistBackgroundNotifier.instance.wanted;
  }

  /// Registers the job at start and follows what decides it.
  Future<void> start(Stream<AppPreferences> preferences, Listenable accounts) async {
    if (!_scheduler.isSupported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final poller = MalHubPoller.instance;
      if (poller is MalHubMessagesPoller) await poller.loadSwitches(prefs);
      await AnilistBackgroundNotifier.instance.loadSwitch(prefs);
    } catch (_) {}
    preferences.listen((_) => unawaited(sync()));
    accounts.addListener(() => unawaited(sync()));
    await sync();
  }

  /// Registers or cancels the job to match [_wanted]. Never throws.
  Future<void> sync() async {
    if (!_scheduler.isSupported) return;
    final wanted = _wanted();
    if (_registered == wanted) return;
    try {
      if (wanted) {
        await _scheduler.register();
      } else {
        await _scheduler.cancel();
      }
      _registered = wanted;
    } catch (e) {
      debugPrint('MAL hub worker registration: $e');
    }
  }
}
