import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/constants/constants.dart' show AccountType, Constants;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_explore_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_home_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_user_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_user_profile_page.dart';
import 'package:mywatchlist/pages/MAL/mal_explore_page.dart';
import 'package:mywatchlist/pages/MAL/mal_home_page.dart';
import 'package:mywatchlist/pages/MAL/mal_user_page.dart';
import 'package:mywatchlist/pages/MAL/mal_user_profile_page.dart';
import 'package:mywatchlist/screens/open_screen.dart';
import 'package:mywatchlist/screens/search/search_tab_page.dart';
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/services/updater/release_service.dart';
import 'package:mywatchlist/services/updater/update_controller.dart';
import 'package:mywatchlist/services/updater/update_dialog.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/preferences/tracker_scope.dart';
import 'package:mywatchlist/user/theme/theme_bloc.dart';
import 'package:mywatchlist/user/theme/theme_state.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/common/background.dart';
import 'package:mywatchlist/widgets/common/bottomnavbar.dart';
import 'package:mywatchlist/widgets/themes/theme_mini_player_bar.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tabs of the bottom bar, in [BottomNavBar] order.
abstract final class HomeTab {
  static const int home = 0;
  static const int search = 1;
  static const int userList = 2;
  static const int explore = 3;
  static const int profile = 4;
  static const int count = 5;
}

/// System Back inside the home shell: returns to the home tab from any other
/// tab (DAL behaviour), then on the home tab asks for a second Back within
/// [exitWindow] before leaving the app.
class ShellBackScope extends StatefulWidget {
  /// How long the "press Back again" warning keeps the exit armed.
  static const Duration exitWindow = Duration(seconds: 2);

  final bool onHomeTab;
  final VoidCallback goHome;
  final Widget child;

  const ShellBackScope({
    super.key,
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
    if (!widget.onHomeTab) {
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
    return PopScope(
      canPop: widget.onHomeTab && _exitArmed != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: widget.child,
    );
  }
}

/// The home shell: bottom bar, the five tabs of the active tracker, the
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
  /// Bumped when the shell changes tab itself (Back to home): [BottomNavBar] reads its
  /// index only once, so it is rebuilt to show the new tab.
  int _navBarGeneration = 0;

  late int _pageIndex;

  /// Tabs already built for [_pagesFor] (only used when pages are kept in memory).
  final Map<int, Widget> _pages = {};
  AccountType? _pagesFor;

  /// Tracker for which [StartupPage] has already been applied (avoids re-firing
  /// calendar pushes on ordinary rebuilds).
  AccountType? _startupAppliedFor;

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

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.notificationPayload != null) {
        unawaited(AppRoutes.openFromNotification(context, widget.notificationPayload));
      }
      _onUsersChanged();
      if (widget.checkForUpdates) unawaited(_checkForUpdate());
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
    UserManager.instance.removeListener(_onUsersChanged);
    MalApi.sessionExpired.removeListener(_onUsersChanged);
    super.dispose();
  }

  static int _tabForStartup(StartupPage page) {
    switch (page) {
      case StartupPage.search:
        return HomeTab.search;
      case StartupPage.userList:
        return HomeTab.userList;
      case StartupPage.explore:
        return HomeTab.explore;
      case StartupPage.profile:
        return HomeTab.profile;
      case StartupPage.home:
      case StartupPage.calendar:
        return HomeTab.home;
    }
  }

  /// Trackers whose session died: `needsReLogin` of every tracker, plus MAL's single
  /// signal from the API layer ([MalApi.sessionExpired]).
  static Set<AccountType> expiredTrackers() => {
        ...UserManager.instance.trackersNeedingReLogin,
        if (MalApi.sessionExpired.value) AccountType.myanimelist,
      };

  /// Shows one non-blocking prompt per tracker whose session died; forgets the
  /// tracker once it is signed in again.
  void _onUsersChanged() {
    if (!mounted) return;
    final expired = expiredTrackers();
    _reLoginPrompted.removeWhere((t) => !expired.contains(t));
    for (final tracker in expired) {
      if (_reLoginPrompted.add(tracker)) {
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
    setState(() {
      _pageIndex = HomeTab.home;
      _navBarGeneration++;
    });
  }

  void _onTabSelected(int index) {
    if (index == _pageIndex) return;
    setState(() => _pageIndex = index);
  }

  @override
  Widget build(BuildContext context) {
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
        return _buildShell(context, tracker);
      },
    );
  }

  StartupPage _startupPageFor(BuildContext context, AccountType tracker) {
    PreferencesBloc? bloc;
    try {
      bloc = context.read<PreferencesBloc>();
    } catch (_) {
      bloc = Preferences.bloc;
    }
    if (bloc != null) {
      if (tracker != AccountType.none &&
          bloc.store.prefs.containsKey(TrackerScope.key(PreferencesStore.keyGeneral, tracker))) {
        return bloc.store.readFor(tracker).general.startupPage;
      }
      return bloc.state.general.startupPage;
    }
    return Preferences.general.startupPage;
  }

  /// Applies [tracker]'s [StartupPage] once per tracker switch: sets the initial tab (and
  /// rebuilds [BottomNavBar]) and opens Calendar once on top when the shell is current.
  void _applyStartupForTracker(
    BuildContext context,
    AccountType tracker, {
    required bool isInitial,
  }) {
    if (isInitial && (widget.pageIndex != null || widget.notificationPayload != null)) {
      _startupAppliedFor = tracker;
      return;
    }
    if (_startupAppliedFor == tracker) return;
    _startupAppliedFor = tracker;

    final startup = _startupPageFor(context, tracker);
    final targetTab = _tabForStartup(startup).clamp(0, HomeTab.count - 1);
    if (targetTab != _pageIndex) {
      _pageIndex = targetTab;
      _navBarGeneration++;
    }
    if (startup == StartupPage.calendar) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _pagesFor != tracker) return;
        if (!(ModalRoute.of(this.context)?.isCurrent ?? true)) return;
        unawaited(AppRoutes.openCalendar(this.context, tracker: tracker));
      });
    }
  }

  Widget _buildShell(BuildContext context, AccountType tracker) {
    final keepInMemory = context.select<PreferencesBloc, bool>(
        (bloc) => bloc.state.general.keepPagesInMemory);
    final previousTracker = _pagesFor;
    final trackerChanged = previousTracker != tracker;
    if (trackerChanged || !keepInMemory) {
      _pages.clear();
      _pagesFor = tracker;
    }
    if (trackerChanged) {
      _applyStartupForTracker(context, tracker, isInitial: previousTracker == null);
    }

    final Widget body;
    if (keepInMemory) {
      _pages.putIfAbsent(_pageIndex, () => _createTab(tracker, _pageIndex));
      body = IndexedStack(
        index: _pageIndex,
        children: [
          for (var i = 0; i < HomeTab.count; i++)
            _pages[i] ?? const SizedBox.shrink(),
        ],
      );
    } else {
      body = KeyedSubtree(
        key: ValueKey((tracker, _pageIndex)),
        child: _createTab(tracker, _pageIndex),
      );
    }

    return ShellBackScope(
      onHomeTab: _pageIndex == HomeTab.home,
      goHome: _goHomeTab,
      child: Scaffold(
        bottomNavigationBar: BottomNavBar(
          key: ValueKey(_navBarGeneration),
          startIndex: _pageIndex,
          onChanged: _onTabSelected,
        ),
        body: Stack(
          children: [
            _HomeBackground(visible: _pageIndex == HomeTab.home),
            body,
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ThemeMiniPlayerBar(hostAudioWebView: true),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _createTab(AccountType tracker, int index) {
    switch (tracker) {
      case AccountType.anilist:
        return switch (index) {
          HomeTab.search => const SearchTabPage(tracker: AccountType.anilist),
          HomeTab.userList => AnilistUserPage(),
          HomeTab.explore => AnilistExplorePage(),
          HomeTab.profile => const AnilistUserProfilePage(isSelf: true),
          _ => AnilistHomePage(),
        };
      case AccountType.myanimelist:
      case AccountType.none:
        return switch (index) {
          HomeTab.search => const SearchTabPage(tracker: AccountType.myanimelist),
          HomeTab.userList => MalUserPage(),
          HomeTab.explore => MalExplorePage(),
          HomeTab.profile => const MalUserProfilePage(isSelf: true),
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
