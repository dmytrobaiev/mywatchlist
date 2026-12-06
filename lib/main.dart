// ignore_for_file: library_private_types_in_public_api

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/login_page.dart';
import 'package:mywatchlist/screens/explore/explore_images.dart';
import 'package:mywatchlist/screens/open_screen.dart';
import 'package:flutter_phoenix/flutter_phoenix.dart';
import 'package:mywatchlist/services/api/MAL/web/mal_web_store.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/services/api/jikan_source.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/mal_scrapper.dart';
import 'package:mywatchlist/services/auth/mal_auth_v2.dart';
import 'package:mywatchlist/services/auth/anilist_auth_v2.dart';
import 'package:mywatchlist/services/auth/simkl_auth_v2.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/notifications/mal_hub_poller.dart';
import 'package:mywatchlist/services/notifications/notification_backend.dart' show PluginNotificationBackend;
import 'package:mywatchlist/services/notifications/notification_gate.dart' show NotificationGate;
import 'package:mywatchlist/services/notifications/notification_service.dart';
import 'package:mywatchlist/user/user_mal_v2.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:app_links/app_links.dart';
import 'package:mywatchlist/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/deep_links.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/accounts/provider/account_manager_singleton.dart';
import 'package:mywatchlist/user/list_cache/list_status_sync.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/language/language_state.dart';
import 'package:mywatchlist/user/language/supported_languages.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/requests/requests_bloc.dart';
import 'package:mywatchlist/user/theme/theme_bloc.dart';
import 'package:mywatchlist/user/theme/theme_event.dart';
import 'package:mywatchlist/user/theme/theme_state.dart';
import 'package:mywatchlist/user/user.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:workmanager/workmanager.dart';

// The message poller lives with the hub poller; kept visible here for the settings screen.
export 'package:mywatchlist/services/notifications/mal_hub_poller.dart' show MalHubMessagesPoller, MalMessagesWatcher;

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
  ExploreImages.registerLicense();

  // Run at the panel's highest refresh rate (90/120 Hz) instead of the 60 Hz default.
  await _useHighRefreshRate();

  // Load environment variables from .env
  await dotenv.load(fileName: "assets/.env");

  // Load shared preferences
  final sharedPreferences = await SharedPreferences.getInstance();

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
  NotificationService.instance.bindPreferences(preferencesBloc.stream);

  // Saved list statuses in memory before the first frame, so cards show their badges at once.
  await ListStatusCache.instance.ensureLoaded();

  // Initialize UserManager (POO architecture with BaseUser inheritance)
  userManager = UserManager.instance;
  await userManager.initializeAllUsers();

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

  // Initialize API clients
  final jikanApi = JikanApi(); // Jikan REST client
  final malApi = MalApi();     // MAL REST client
  final malScraper = MalScraper(); // MAL scraper client

  // Initialize Blocs for state management
  final accountBloc = AccountBloc();
  final themeBloc = ThemeBloc(prefs: sharedPreferences);
  // Starts from the saved language; its strings are loaded before the first frame.
  final languageBloc = LanguageBloc(prefs: sharedPreferences);
  await languageBloc.applyCurrent();

  // Trigger initial loading of data in Blocs
  accountBloc.add(LoadAccountEvent());
  themeBloc.add(ThemeLoadStarted());

  // Update account singleton on account changes
  accountBloc.stream.listen((state) {
    if (state is AccountLoaded) {
      AccountManagerSingleton().updateAccountType(state.selectedAccountType);
    }
  });

  // Run the Flutter app with Phoenix for hot restart
  runApp(
    Phoenix(
      child: MultiProvider(
        providers: [
          // Legacy User singletons (used by existing API/UI code)
          ChangeNotifierProvider(create: (_) => UserMal()),
          ChangeNotifierProvider(create: (_) => UserAnilist()),
          ChangeNotifierProvider(create: (_) => UserKitsu()),
          ChangeNotifierProvider(create: (_) => UserSimkl()),
          // UserManager with V2 architecture
          ChangeNotifierProvider.value(value: userManager),
        ],
        child: MultiBlocProvider(
          providers: [
            // The instances created above: the AccountManagerSingleton listener watches this one.
            BlocProvider.value(value: accountBloc),
            BlocProvider.value(value: themeBloc),
            BlocProvider.value(value: languageBloc),
            BlocProvider.value(value: preferencesBloc),
            BlocProvider(
              create: (context) => RequestsBloc(
                malScraper: malScraper,
                jikanApi: jikanApi,
                malApi: malApi,
              ),
            ),
            BlocProvider(create: (context) => HomePreferencesBloc()..add(LoadHomePreferencesEvent())),
          ],
          child: MyWatchListApp(),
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
  StreamSubscription<Uri>? _sub;
  String? _lastHandledOAuthUri;

  /// Payload of the notification that launched the app, taken once so a Phoenix restart or a
  /// rebuilt root does not open it again.
  String? _launchPayload;

  @override
  void initState() {
    super.initState();
    _launchPayload = NotificationService.instance.takeLaunchPayload();
    // A notification tapped while the app runs opens its screen on the app navigator.
    NotificationService.instance.onOpen = _openNotification;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NotificationService.instance.flushPendingTap();
      // Refresh the airing reminders (at most once a day) once the first frame is out of the way.
      Future<void>.delayed(const Duration(seconds: 5), NotificationService.instance.refreshIfDue);
    });
    // myanimelist.net links (tapped in the app or handed by the system) open their screen.
    unawaited(DeepLinks.start());
    // Listen for deep links (OAuth callbacks from multiple trackers)
    final appLinks = AppLinks();
    _sub = appLinks.uriLinkStream.listen((Uri uri) {
      if (uri.scheme == 'com.teen.mywatchlist') {
        unawaited(_handleOAuthCallback(uri));
      }
    });
    unawaited(appLinks.getInitialLink().then((Uri? uri) {
      if (uri != null && uri.scheme == 'com.teen.mywatchlist') {
        unawaited(_handleOAuthCallback(uri));
      }
    }).catchError((_) {}));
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
    // Synchronous dedupe before the first await prevents cold-start double
    // redemption when getInitialLink() and uriLinkStream deliver the same URI.
    final raw = uri.toString();
    if (_lastHandledOAuthUri == raw) return;
    _lastHandledOAuthUri = raw;

    if (kDebugMode) {
      debugPrint('OAuth callback received (host=${uri.host})');
    }

    // Route based on callback host
    switch (uri.host) {
      case 'myanimelist-callback':
        if (kDebugMode) debugPrint('Routing to MAL auth handler (V2)');
        final malAuth = MalAuthV2();
        final success = await malAuth.checkIfSignIn(uri);
        if (kDebugMode) {
          debugPrint(success ? 'MAL authentication successful' : 'MAL authentication failed');
        }
        break;

      case 'anilist-callback':
        if (kDebugMode) debugPrint('Routing to AniList auth handler (V2)');
        final anilistAuth = AnilistAuthV2();
        final success = await anilistAuth.checkIfSignIn(uri);
        if (kDebugMode) {
          debugPrint(success ? 'AniList authentication successful' : 'AniList authentication failed');
        }
        break;

      case 'simkl-callback':
        if (kDebugMode) debugPrint('Routing to Simkl auth handler (V2)');
        final simklAuth = SimklAuthV2();
        final success = await simklAuth.checkIfSignIn(uri);
        if (kDebugMode) {
          debugPrint(success ? 'Simkl authentication successful' : 'Simkl authentication failed');
        }
        break;

      default:
        if (kDebugMode) debugPrint('Unknown callback host: ${uri.host}');
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel()); // Cancel deep link subscription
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

// ---------------------------------------------------------------------------------------------
// MAL hub and AniList notifications in the background
// ---------------------------------------------------------------------------------------------

/// Unique name and task name of the periodic WorkManager job.
const String malHubWorkerName = 'com.teen.mywatchlist.mal_hub_poll';
const String malHubWorkerTask = 'mal_hub_poll';

/// How often the job runs (Android's own minimum is 15 minutes).
const Duration malHubWorkerFrequency = Duration(minutes: 30);

Future<void> _ensureDotenvLoaded() async {
  if (!dotenv.isInitialized) {
    await dotenv.load(fileName: 'assets/.env');
  }
}

/// Entry point of the background isolate started by WorkManager.
@pragma('vm:entry-point')
void malHubCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await _ensureDotenvLoaded();
    } catch (e) {
      if (kDebugMode) debugPrint('Background dotenv load failed (${e.runtimeType})');
    }
    await runMalHubWorker();
    await runAnilistWorker();
    await runAiringWorker();
    await UserManager.instance.flushPersistence();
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
  try {
    WidgetsFlutterBinding.ensureInitialized();
    await _ensureDotenvLoaded();
    final prefs = await (storage ?? SharedPreferences.getInstance)();
    // The app process wrote the switches: read the file again, not this isolate's copy.
    await prefs.reload();
    await UserManager.instance.mal.loadFromPreferences();
    if (UserManager.instance.mal.status == AuthStatus.AUTHENTICATED) {
      try {
        await UserManager.instance.mal.ensureFreshToken();
      } catch (_) {}
    }
    await MalWebStore.instance.load(UserMalV2.instance.username);
    final language = LanguageBloc(prefs: prefs);
    await language.applyCurrent();
    await language.close();
    final store = PreferencesStore(prefs);
    final gate = NotificationGate(prefs);
    final malPrefs = store.readFor(AccountType.myanimelist).notifications;
    final round = poller ??
        MalHubMessagesPoller(
          gate: gate,
          readPrefs: () => gate.switchOn
              ? malPrefs.copyWith(subscribedAt: malPrefs.subscribedAt ?? DateTime.now())
              : const NotificationPreferences(),
        );
    if (round is MalHubMessagesPoller) await round.loadSwitches(prefs);
    MalHubPoller.instance = round;
    if (poller == null) await PluginNotificationBackend().init((_) {});
    await MalHubPoller.instance.poll(forceHub: true);
    // What the round read is on the device for the screens before the isolate ends.
    await MalWebStore.instance.flush();
  } catch (e) {
    if (kDebugMode) debugPrint('MAL hub worker: $e');
  } finally {
    await UserManager.instance.mal.flushPersistence();
  }
}

/// The airing part of a background round: plans episode alarms across EVERY connected tracker
/// whose airing switch is on (once a day, [NotificationService.refreshEvery]), so alarms keep
/// coming even when the app is not opened and follow list/account changes. Never throws.
Future<void> runAiringWorker({Future<SharedPreferences> Function()? storage}) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    await _ensureDotenvLoaded();
    final prefs = await (storage ?? SharedPreferences.getInstance)();
    await prefs.reload();
    final gate = NotificationGate(prefs);
    final store = PreferencesStore(prefs);
    await UserManager.instance.initializeAllUsers(awaitRefresh: true);
    await UserManager.instance.loadCurrentTracker();
    final active = UserManager.instance.currentTracker;
    final notifPrefs = store.readFor(active).notifications;
    if (!gate.switchOn || !notifPrefs.anyAiringEnabled) return;
    if (active != AccountType.none) {
      AccountManagerSingleton().updateAccountType(active);
    }
    final language = LanguageBloc(prefs: prefs);
    await language.applyCurrent();
    await language.close();
    final backend = PluginNotificationBackend();
    await backend.init((_) {});
    final service = NotificationService(
      backend: backend,
      gate: gate,
      readPrefs: () => notifPrefs,
    );
    try {
      await service.scheduleAll();
    } finally {
      service.dispose();
    }
  } catch (e) {
    if (kDebugMode) debugPrint('Airing worker: $e');
  } finally {
    await UserManager.instance.flushPersistence();
  }
}

/// The AniList part of a background round (same job as the MAL hub): rebuilds the AniList
/// session, the language and the notification plugin in the bare isolate, then lets
/// [AnilistBackgroundNotifier] read the inbox. Skipped without an AniList account, with the
/// global [NotificationGate] off, or with its switch off. Never throws.
Future<void> runAnilistWorker({
  Future<SharedPreferences> Function()? storage,
  AnilistBackgroundNotifier? notifier,
}) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    await _ensureDotenvLoaded();
    final prefs = await (storage ?? SharedPreferences.getInstance)();
    await prefs.reload();
    await UserManager.instance.anilist.loadFromPreferences();
    if (UserManager.instance.anilist.status == AuthStatus.AUTHENTICATED) {
      try {
        await UserManager.instance.anilist.ensureFreshToken();
      } catch (_) {}
    }
    final gate = NotificationGate(prefs);
    // Ensure AniList per-tracker preferences are loaded for this isolate.
    PreferencesStore(prefs).readFor(AccountType.anilist);
    final round = notifier ?? AnilistBackgroundNotifier(gate: gate, storage: storage);
    await round.loadSwitch(prefs);
    if (!round.wanted) return;
    if (notifier == null) {
      final language = LanguageBloc(prefs: prefs);
      await language.applyCurrent();
      await language.close();
      await PluginNotificationBackend().init((_) {});
    }
    await round.poll();
  } catch (e) {
    if (kDebugMode) debugPrint('AniList worker: $e');
  } finally {
    await UserManager.instance.anilist.flushPersistence();
  }
}

/// The part of WorkManager the app uses (a fake in tests).
abstract class MalHubScheduler {
  bool get isSupported;
  Future<void> register();
  Future<void> cancel();
}

class WorkmanagerMalHubScheduler implements MalHubScheduler {
  Future<void>? _initFuture;

  @override
  bool get isSupported => !kIsWeb && Platform.isAndroid;

  Future<void> _init() {
    return _initFuture ??= Workmanager()
        .initialize(malHubCallbackDispatcher)
        .catchError((Object e) {
      _initFuture = null;
      throw e;
    });
  }

  @override
  Future<void> register() async {
    await _init();
    await Workmanager().registerPeriodicTask(
      malHubWorkerName,
      malHubWorkerTask,
      frequency: malHubWorkerFrequency,
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      // Connected network only (no battery-not-low gate so chat PM notifications still arrive).
      constraints: Constraints(networkType: NetworkType.connected),
    );
  }

  @override
  Future<void> cancel() async {
    await _init();
    await Workmanager().cancelByUniqueName(malHubWorkerName);
  }
}

/// Keeps the background job registered exactly while [NotificationGate] is on and ANY
/// connected tracker has ANY notification switch on (MAL hub/friends/messages/airing,
/// AniList inbox/airing, Kitsu airing, or Simkl airing) — independent of the legacy airing
/// master switch.
class MalBackgroundPolling {
  MalBackgroundPolling({
    MalHubScheduler? scheduler,
    bool Function()? wanted,
    NotificationGate? gate,
    NotificationPreferences Function()? readPrefs,
    bool Function(AccountType tracker)? isSignedIn,
  })  : _scheduler = scheduler ?? WorkmanagerMalHubScheduler(),
        _gate = gate,
        _readPrefs = readPrefs,
        _isSignedIn = isSignedIn,
        _customWanted = wanted;

  static MalBackgroundPolling instance = MalBackgroundPolling();

  final MalHubScheduler _scheduler;
  final bool Function()? _customWanted;
  NotificationGate? _gate;
  final NotificationPreferences Function()? _readPrefs;
  final bool Function(AccountType tracker)? _isSignedIn;
  bool _gateSwitchOn = NotificationGate.defaultSwitch;
  bool? _registered;
  Future<void> _syncQueue = Future<void>.value();

  bool get isRegistered => _registered == true;

  bool _wanted() {
    final custom = _customWanted;
    if (custom != null) return custom();
    return evaluateWanted(
      gateOn: _gate?.switchOn ?? _gateSwitchOn,
      prefs: (_readPrefs ?? () => Preferences.current.notifications)(),
      isSignedIn: _isSignedIn ?? UserManager.instance.isAuthenticated,
      malHub: MalHubPoller.instance.pushHub.value,
      malFriends: MalHubPoller.instance.pushFriends.value,
      malMessages: MalMessagesWatcher.instance.push.value,
      anilistPush: AnilistBackgroundNotifier.instance.push.value,
    );
  }

  /// Pure policy check: true when the global [NotificationGate] is on and at least one
  /// connected tracker has at least one notification switch on.
  static bool evaluateWanted({
    required bool gateOn,
    required NotificationPreferences prefs,
    required bool Function(AccountType tracker) isSignedIn,
    required bool malHub,
    required bool malFriends,
    required bool malMessages,
    required bool anilistPush,
  }) {
    if (!gateOn) return false;
    final mal = isSignedIn(AccountType.myanimelist) &&
        (malHub || malFriends || malMessages || prefs.airingFor(AccountType.myanimelist));
    final anilist = isSignedIn(AccountType.anilist) &&
        (anilistPush || prefs.airingFor(AccountType.anilist));
    final kitsu = isSignedIn(AccountType.kitsu) && prefs.airingFor(AccountType.kitsu);
    final simkl = isSignedIn(AccountType.simkl) && prefs.airingFor(AccountType.simkl);
    return mal || anilist || kitsu || simkl;
  }

  /// Registers the job at start and follows what decides it.
  Future<void> start(Stream<AppPreferences> preferences, Listenable accounts) async {
    if (!_scheduler.isSupported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final poller = MalHubPoller.instance;
      if (poller is MalHubMessagesPoller) await poller.loadSwitches(prefs);
      await AnilistBackgroundNotifier.instance.loadSwitch(prefs);
      _gateSwitchOn = prefs.getBool(NotificationGate.switchKey) ?? NotificationGate.defaultSwitch;
      final sharedGate = _gate ?? await NotificationGate.shared();
      _gate = sharedGate;
      sharedGate.switchListenable.addListener(() => unawaited(sync()));
    } catch (_) {}
    preferences.listen((_) => unawaited(sync()));
    accounts.addListener(() => unawaited(sync()));
    await sync();
  }

  /// Registers or cancels the job to match [_wanted]. Calls are serialized so
  /// concurrent preference/account notifications cannot race register vs cancel.
  /// Never throws.
  Future<void> sync() {
    if (!_scheduler.isSupported) return Future<void>.value();
    final next = _syncQueue.then((_) => _syncOnce());
    _syncQueue = next;
    return next;
  }

  Future<void> _syncOnce() async {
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
      if (kDebugMode) debugPrint('MAL hub worker registration: $e');
    }
  }
}
