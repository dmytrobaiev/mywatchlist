import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ValueListenable, debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/services/app_shortcuts/app_shortcuts.dart';
import 'package:mywatchlist/services/startup/launch_sync.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType, Constants;
import 'package:mywatchlist/apps/anilist/anilist_app.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_app.dart';
import 'package:mywatchlist/apps/simkl/simkl_app.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_explore_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_forum_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_home_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_user_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_user_profile_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_explore_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_forum_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_home_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_user_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_user_profile_page.dart';
import 'package:mywatchlist/pages/MAL/mal_explore_page.dart';
import 'package:mywatchlist/pages/MAL/mal_forum_page.dart';
import 'package:mywatchlist/pages/MAL/mal_home_page.dart';
import 'package:mywatchlist/pages/MAL/mal_user_page.dart';
import 'package:mywatchlist/pages/MAL/mal_user_profile_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_explore_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_forum_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_home_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_user_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_user_profile_page.dart';
import 'package:mywatchlist/pages/side_bar.dart';
import 'package:mywatchlist/screens/open_screen.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/services/updater/release_service.dart';
import 'package:mywatchlist/services/updater/update_controller.dart';
import 'package:mywatchlist/services/updater/update_dialog.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/theme/theme_bloc.dart';
import 'package:mywatchlist/user/theme/theme_state.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/common/background.dart';
import 'package:mywatchlist/user/trackers/models/tracker_model.dart' show TrackerInfo;
import 'package:mywatchlist/widgets/common/bottomnavbar.dart';

/// Tabs of the bottom bar, in [BottomNavBar] order.
abstract final class HomeTab {
  static const int home = 0;
  static const int forum = 1;
  static const int userList = 2;
  static const int profile = 3;
  static const int explore = 4;
  static const int count = 5;
}

/// Lets any page inside the home shell reach the shell (e.g. open the sidebar) without a
/// global key; read it through `AppRoutes.openSidebar`.
class HomeShell extends InheritedWidget {
  /// Opens the shell's sidebar (end drawer).
  final VoidCallback openSidebar;

  /// Switches the shell to the tab at [HomeTab] index (e.g. a section's "view all").
  final ValueChanged<int> selectTab;

  const HomeShell({super.key, required this.openSidebar, required this.selectTab, required super.child});

  /// The tab switch of the home shell on screen, for routes opened from outside it (an app
  /// icon shortcut, #421); null when no shell is up.
  static ValueChanged<int>? selectActive;

  static HomeShell? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HomeShell>();

  @override
  bool updateShouldNotify(HomeShell oldWidget) => false;
}

/// Width of the swipe zone that opens the sidebar (end drawer): past the system
/// back-gesture zone of the end edge, so a swipe that starts just inside it still reaches
/// the drawer. The zone itself belongs to Android: a swipe there is system Back, which
/// [ShellBackScope] handles, so it never closes the app by accident.
double sidebarEdgeDragWidth(EdgeInsets systemGestureInsets, TextDirection direction) {
  final insets = systemGestureInsets;
  final endInset = direction == TextDirection.ltr ? insets.right : insets.left;
  return endInset + 24;
}

/// System Back inside the home shell, in this order: closes the open sidebar, returns to
/// the home tab from any other tab (DAL behaviour), then on the home tab asks for a second
/// Back within [exitWindow] before leaving the app.
///
/// The scope also keeps Android informed that Flutter handles Back (predictive back): a
/// Scaffold drawer alone never does, so the system closed the app with the sidebar open.
class ShellBackScope extends StatefulWidget {
  /// How long the "press Back again" warning keeps the exit armed.
  static const Duration exitWindow = Duration(seconds: 2);

  /// Whether the sidebar is open (fed by `Scaffold.onEndDrawerChanged`).
  final ValueListenable<bool> sidebarOpen;
  final VoidCallback closeSidebar;
  final bool onHomeTab;
  final VoidCallback goHome;
  final Widget child;

  const ShellBackScope({
    super.key,
    required this.sidebarOpen,
    required this.closeSidebar,
    required this.onHomeTab,
    required this.goHome,
    required this.child,
  });

  @override
  State<ShellBackScope> createState() => _ShellBackScopeState();
}

class _ShellBackScopeState extends State<ShellBackScope> {
  Timer? _exitArmed;

  @override
  void didUpdateWidget(ShellBackScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.onHomeTab) _disarm();
  }

  @override
  void dispose() {
    _exitArmed?.cancel();
    super.dispose();
  }

  void _disarm() {
    _exitArmed?.cancel();
    _exitArmed = null;
  }

  void _onBack() {
    if (widget.sidebarOpen.value) {
      widget.closeSidebar();
    } else if (!widget.onHomeTab) {
      widget.goHome();
    } else {
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: ShellBackScope.exitWindow,
          content: Text(S.current.Shell_Back_Again_To_Exit),
        ));
      setState(() {
        _exitArmed?.cancel();
        _exitArmed = Timer(ShellBackScope.exitWindow, () {
          if (mounted) setState(_disarm);
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.sidebarOpen,
      child: widget.child,
      builder: (context, sidebarOpen, child) => PopScope(
        canPop: !sidebarOpen && widget.onHomeTab && _exitArmed != null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _onBack();
        },
        child: child!,
      ),
    );
  }
}

/// The home shell: bottom bar, the five tabs of the active tracker, the sidebar, the
/// startup page, the notification hook and the "session expired" prompt.
class HomeScreen extends StatefulWidget {
  /// Tab to open; null = the startup page preference.
  final int? pageIndex;

  /// Payload of the notification that opened the app (see `NotificationRoute`).
  final String? notificationPayload;

  /// Release lookup of the launch update check; replaceable in tests. Null = GitHub.
  final ReleaseService? releases;

  /// Turns the launch update check off (tests).
  final bool checkForUpdates;

  const HomeScreen({
    super.key,
    this.pageIndex,
    this.notificationPayload,
    this.releases,
    this.checkForUpdates = true,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final ValueNotifier<bool> _sidebarOpen = ValueNotifier<bool>(false);

  late int _pageIndex;

  /// Tabs already built for [_pagesFor] (only used when pages are kept in memory).
  final Map<int, Widget> _pages = {};
  AccountType? _pagesFor;

  /// The tracker whose app is on screen; another selected tracker first shows
  /// [TrackerSwitchScreen] for [switchDelay], then its own app on its home.
  AccountType? _shownTracker;
  Timer? _switching;
  static const Duration switchDelay = Duration(milliseconds: 700);

  /// Trackers whose "session expired" prompt was already shown.
  final Set<AccountType> _reLoginPrompted = {};
  bool _redirectingToLogin = false;

  @override
  void initState() {
    super.initState();
    final startup = Preferences.general.startupPage;
    _pageIndex = (widget.pageIndex ?? _tabForStartup(startup))
        .clamp(0, HomeTab.count - 1);
    UserManager.instance.addListener(_onUsersChanged);
    MalApi.sessionExpired.addListener(_onUsersChanged);
    HomeShell.selectActive = _selectTab;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.notificationPayload != null) {
        AppRoutes.openFromNotification(context, widget.notificationPayload);
      } else if (widget.pageIndex == null) {
        // Startup pages that are not tabs open on top of the home tab.
        if (startup == StartupPage.calendar) AppRoutes.openCalendar(context);
        if (startup == StartupPage.search) AppRoutes.openTrackerSearch(context);
      }
      _onUsersChanged();
      if (widget.checkForUpdates) {
        unawaited(_checkForUpdate());
        unawaited(LaunchSync.run());
      }
    });
  }

  /// Once a day at most, after the first frame: silent on any failure, never blocks the
  /// shell. Shows the update dialog once per release.
  Future<void> _checkForUpdate() async {
    final client = widget.releases == null ? http.Client() : null;
    try {
      final releases = widget.releases ?? ReleaseService(client: client);
      final info = await PackageInfo.fromPlatform();
      final prefs = await SharedPreferences.getInstance();
      final check = LaunchUpdateCheck(
        releases: releases,
        currentVersion: info.version,
        enabled: !kIsWeb && Platform.isAndroid && Constants.buildVariant != 'fdroid',
      );
      final release = await check.run(prefs);
      if (release == null || !mounted) return;
      await check.markNotified(prefs, release.tag);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => UpdateDialog(
          current: info.version,
          releases: LaunchUpdateCheck.prefetched(releases, release),
          onOpen: (url) => launchWebView(url, context: context),
        ),
      );
    } catch (e) {
      debugPrint('Launch update check failed: $e');
    } finally {
      client?.close();
    }
  }

  @override
  void dispose() {
    if (HomeShell.selectActive == _selectTab) HomeShell.selectActive = null;
    UserManager.instance.removeListener(_onUsersChanged);
    MalApi.sessionExpired.removeListener(_onUsersChanged);
    _switching?.cancel();
    _sidebarOpen.dispose();
    super.dispose();
  }

  static int _tabForStartup(StartupPage page) {
    switch (page) {
      case StartupPage.forum:
        return HomeTab.forum;
      case StartupPage.userList:
        return HomeTab.userList;
      case StartupPage.profile:
        return HomeTab.profile;
      case StartupPage.explore:
        return HomeTab.explore;
      case StartupPage.home:
      case StartupPage.calendar:
      case StartupPage.search:
        return HomeTab.home;
    }
  }

  /// Trackers whose session died: `needsReLogin` of every tracker, plus MAL's single
  /// signal from the API layer ([MalApi.sessionExpired]).
  static Set<AccountType> expiredTrackers() => {
        ...UserManager.instance.trackersNeedingReLogin,
        if (MalApi.sessionExpired.value) AccountType.myanimelist,
      };

  /// Shows one non-blocking prompt per tracker whose session died (any tracker, not only
  /// MAL); forgets the tracker once it is signed in again.
  void _onUsersChanged() {
    if (!mounted) return;
    // MAL signed in later than the launch (first sign-in, session back): sync its banner then.
    if (widget.checkForUpdates) unawaited(LaunchSync.run());
    final expired = expiredTrackers();
    _reLoginPrompted.removeWhere((t) => !expired.contains(t));
    for (final tracker in expired) {
      if (_reLoginPrompted.add(tracker)) {
        // Listeners may fire during a build: show the snackbar right after it.
        scheduleMicrotask(() => _showSessionExpired(tracker));
      }
    }
  }

  void _showSessionExpired(AccountType tracker) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 8),
        showCloseIcon: true,
        content: Text(
          S.current.Shell_Session_Expired(AppRoutes.trackerLabel(tracker)),
        ),
        action: SnackBarAction(
          label: S.current.Shell_Sign_In_Again,
          onPressed: () {
            if (mounted) AppRoutes.signInAgain(context, tracker);
          },
        ),
      ),
    );
  }

  void _redirectToLogin() {
    if (_redirectingToLogin) return;
    _redirectingToLogin = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        _redirectingToLogin = false;
        return;
      }
      // Reset once the login route returns, so a shell still on screen redirects again
      // (or shows the new account) instead of staying on its loader.
      Navigator.of(context)
          .pushReplacementNamed<Object?, Object?>('/login')
          .whenComplete(_onLoginReturned);
    });
  }

  void _onLoginReturned() {
    _redirectingToLogin = false;
    if (mounted) setState(() {});
  }

  void _goHomeTab() {
    if (_pageIndex == HomeTab.home) return;
    setState(() => _pageIndex = HomeTab.home);
  }

  void _selectTab(int index) {
    if (mounted && index >= 0 && index < HomeTab.count) _onTabSelected(index);
  }

  void _onTabSelected(int index) {
    if (index == _pageIndex) return;
    setState(() => _pageIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild the shell only when the selected tracker changes (not on avatar or account
    // list updates); null while the accounts are loading.
    return BlocSelector<AccountBloc, AccountState, AccountType?>(
      selector: (state) =>
          state is AccountLoaded ? state.selectedAccountType : null,
      builder: (context, tracker) {
        if (tracker == null) return const AppStartupLoader();
        if (tracker == AccountType.none) {
          _redirectToLogin();
          return const AppStartupLoader();
        }
        _redirectingToLogin = false;
        // The app icon shortcuts follow the tracker's app (and the language: a language
        // change rebuilds the whole tree).
        unawaited(AppShortcuts.instance.sync(tracker));
        // Another account is another app: a short loading screen, then that tracker's app on
        // its home (never the tab the previous one was on).
        if (_shownTracker != null && _shownTracker != tracker) {
          if (_switching == null) {
            // Switched from a page on top (settings, accounts...): those pages belong to the
            // previous app, so they close and the new app shows at once.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
            });
            _switching = Timer(switchDelay, () {
              if (!mounted) return;
              setState(() {
                _switching = null;
                _shownTracker = tracker;
                _pageIndex = HomeTab.home;
              });
            });
          }
          return TrackerSwitchScreen(tracker: tracker);
        }
        _shownTracker = tracker;
        if (tracker == AccountType.simkl) return const SimklApp();
        if (tracker == AccountType.anilist) return const AnilistApp();
        if (tracker == AccountType.kitsu) return const KitsuApp();
        return _buildShell(context, tracker);
      },
    );
  }

  Widget _buildShell(BuildContext context, AccountType tracker) {
    final keepInMemory = context.select<PreferencesBloc, bool>(
        (bloc) => bloc.state.general.keepPagesInMemory);
    if (_pagesFor != tracker || !keepInMemory) {
      _pages.clear();
      _pagesFor = tracker;
    }

    final Widget body;
    if (keepInMemory) {
      // Tabs are built the first time they are opened, then kept alive.
      _pages.putIfAbsent(_pageIndex, () => _createTab(tracker, _pageIndex));
      body = IndexedStack(
        index: _pageIndex,
        children: [
          for (var i = 0; i < HomeTab.count; i++)
            _pages[i] ?? const SizedBox.shrink(),
        ],
      );
    } else {
      // Only the current tab exists, so the other tabs fire no request (DAL behaviour).
      body = KeyedSubtree(
        key: ValueKey((tracker, _pageIndex)),
        child: _createTab(tracker, _pageIndex),
      );
    }

    return HomeShell(
      openSidebar: () => _scaffoldKey.currentState?.openEndDrawer(),
      selectTab: (index) {
        if (index >= 0 && index < HomeTab.count) _onTabSelected(index);
      },
      child: ShellBackScope(
        sidebarOpen: _sidebarOpen,
        closeSidebar: () => _scaffoldKey.currentState?.closeEndDrawer(),
        onHomeTab: _pageIndex == HomeTab.home,
        goHome: _goHomeTab,
        child: Scaffold(
          key: _scaffoldKey,
          endDrawer: const AppSidebar(),
          onEndDrawerChanged: (open) => _sidebarOpen.value = open,
          drawerEdgeDragWidth: sidebarEdgeDragWidth(
              MediaQuery.systemGestureInsetsOf(context), Directionality.of(context)),
          bottomNavigationBar: BottomNavBar(
            startIndex: _pageIndex,
            onChanged: _onTabSelected,
          ),
          body: Stack(
            children: [
              _HomeBackground(visible: _pageIndex == HomeTab.home),
              body,
            ],
          ),
        ),
      ),
    );
  }

  static Widget _createTab(AccountType tracker, int index) {
    switch (tracker) {
      case AccountType.anilist:
        return switch (index) {
          HomeTab.forum => AnilistForumPage(),
          HomeTab.userList => AnilistUserPage(),
          HomeTab.profile => const AnilistUserProfilePage(isSelf: true),
          HomeTab.explore => AnilistExplorePage(),
          _ => AnilistHomePage(),
        };
      case AccountType.kitsu:
        return switch (index) {
          HomeTab.forum => KitsuForumPage(),
          HomeTab.userList => KitsuUserPage(),
          HomeTab.profile => const KitsuUserProfilePage(isSelf: true),
          HomeTab.explore => KitsuExplorePage(),
          _ => KitsuHomePage(),
        };
      case AccountType.simkl:
        return switch (index) {
          HomeTab.forum => SimklForumPage(),
          HomeTab.userList => SimklUserPage(),
          HomeTab.profile => const SimklUserProfilePage(isSelf: true),
          HomeTab.explore => SimklExplorePage(),
          _ => SimklHomePage(),
        };
      case AccountType.myanimelist:
      case AccountType.none:
        return switch (index) {
          HomeTab.forum => MalForumPage(),
          HomeTab.userList => MalUserPage(),
          HomeTab.profile => const MalUserProfilePage(isSelf: true),
          HomeTab.explore => MalExplorePage(),
          _ => const MalHomePage(),
        };
    }
  }
}

/// Home tab background picture; rebuilds only when the background settings change.
class _HomeBackground extends StatelessWidget {
  final bool visible;
  const _HomeBackground({required this.visible});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ThemeBloc, ThemeState>(
      buildWhen: (previous, current) =>
          previous.showBackground != current.showBackground ||
          previous.backgroundImagePath != current.backgroundImagePath,
      builder: (context, themeState) {
        final show = visible && themeState.showBackground;
        final path = themeState.backgroundImagePath;
        final dark = Theme.of(context).brightness == Brightness.dark;
        // Fades only the picture (never the tab) and stops painting it once hidden.
        return AnimatedOpacity(
          opacity: show ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          curve: const Cubic(0.23, 1, 0.32, 1),
          child: Background(
            context: context,
            height: MediaQuery.sizeOf(context).height / 2,
            showLocalFile: path != null && path.startsWith('/'),
            isNetworkImage: false,
            url: path ??
                (dark ? 'assets/images/fall.jpg' : 'assets/images/spring.jpg'),
          ),
        );
      },
    );
  }
}

/// Shown while MyWatchList turns into the app of another tracker (account switch, sign in):
/// the tracker's round logo with the loading ring turning around it, then "Opening <tracker>".
/// The logo scales in softly (skipped when the system reduces motion).
class TrackerSwitchScreen extends StatefulWidget {
  const TrackerSwitchScreen({super.key, required this.tracker});

  final AccountType tracker;

  /// Size of the ring; the logo sits inside it.
  static const double ringSize = 104;
  static const double logoSize = 76;

  @override
  State<TrackerSwitchScreen> createState() => _TrackerSwitchScreenState();
}

class _TrackerSwitchScreenState extends State<TrackerSwitchScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  late final Animation<double> _curve =
      CurvedAnimation(parent: _enter, curve: const Cubic(0.23, 1, 0.32, 1));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_enter.isDismissed) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _enter.value = 1;
      } else {
        _enter.forward();
      }
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = TrackerInfo.of(widget.tracker);
    final ring = info?.color ?? theme.colorScheme.primary;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: TrackerSwitchScreen.ringSize,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox.expand(
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      strokeCap: StrokeCap.round,
                      color: ring,
                      backgroundColor: ring.withValues(alpha: 0.15),
                    ),
                  ),
                  if (info != null)
                    FadeTransition(
                      opacity: _curve,
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.85, end: 1).animate(_curve),
                        child: ClipOval(
                          child: Image.asset(
                            info.logoAsset,
                            key: const ValueKey('tracker-switch-logo'),
                            width: TrackerSwitchScreen.logoSize,
                            height: TrackerSwitchScreen.logoSize,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text(
              S.current.Skm_Opening(AppRoutes.trackerLabel(widget.tracker)),
              style: theme.textTheme.titleMedium,
            ),
          ],
        ),
      ),
    );
  }
}
