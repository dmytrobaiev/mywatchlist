import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/services/connectivity_monitor.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/ui/core/haptics/app_haptics.dart';
import 'package:mywatchlist/ui/core/shell/home_screen.dart'
    show HomeShell, HomeTab, ShellBackScope;
import 'package:mywatchlist/ui/core/shell/offline_bar.dart';
import 'package:mywatchlist/ui/core/shell/sync_toast.dart';
import 'package:mywatchlist/ui/core/theme/theme_bloc.dart';
import 'package:mywatchlist/ui/core/theme/theme_state.dart';
import 'package:mywatchlist/ui/core/widgets/common/background.dart';
import 'package:mywatchlist/ui/core/widgets/common/bottomnavbar.dart';
import 'package:mywatchlist/ui/core/widgets/common/scroll_chrome.dart';
import 'package:mywatchlist/ui/features/explore/views/unified_explore_screen.dart';
import 'package:mywatchlist/ui/features/home/views/unified_home_screen.dart';
import 'package:mywatchlist/ui/features/library/views/unified_library_screen.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_queue_cubit.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_queue_drawer.dart';
import 'package:mywatchlist/ui/features/profile/views/unified_profile_screen.dart';
import 'package:mywatchlist/ui/features/search/views/unified_search_screen.dart';

/// True Catalogue.moe-style unified navigation shell shared across every Main
/// List tracker (`MyAnimeList`, `AniList`, `Kitsu`, `Simkl`).
///
/// There are **zero per-tracker UI forks**: every user runs inside the exact
/// same 5 canonical screens ([UnifiedHomeScreen], [UnifiedSearchScreen],
/// [UnifiedLibraryScreen], [UnifiedExploreScreen], [UnifiedProfileScreen]),
/// keyed only by tab index so switching Main List refreshes list/profile data
/// in-place without destroying Home/Search/Explore state or swapping apps.
class UnifiedAppShell extends StatelessWidget {
  const UnifiedAppShell({
    super.key,
    required this.tracker,
    required this.pageIndex,
    required this.onTabSelected,
    required this.onGoHome,
    required this.navVisible,
    required this.sidebarOpen,
    this.scaffoldKey,
    this.tabBuilder,
    this.connectivityMonitor,
    this.writeQueue,
    this.syncQueueCubit,
  });

  final AccountType tracker;
  final int pageIndex;
  final ValueChanged<int> onTabSelected;
  final VoidCallback onGoHome;
  final ValueNotifier<bool> navVisible;
  final ValueNotifier<bool> sidebarOpen;
  final GlobalKey<ScaffoldState>? scaffoldKey;

  /// Optional test hook overriding tab body creation without network pages.
  final Widget Function(AccountType tracker, int index)? tabBuilder;
  final ConnectivityMonitor? connectivityMonitor;
  final EntryWriteQueueRepository? writeQueue;
  final SyncQueueCubit? syncQueueCubit;

  /// Maps the unified 5-tab slot ([HomeTab]) to the single canonical screen.
  static Widget buildTab(AccountType tracker, int index) {
    return switch (index) {
      HomeTab.search => UnifiedSearchScreen(tracker: tracker),
      HomeTab.userList => UnifiedLibraryScreen(tracker: tracker),
      HomeTab.explore => UnifiedExploreScreen(tracker: tracker),
      HomeTab.profile => UnifiedProfileScreen(tracker: tracker, isSelf: true),
      _ => UnifiedHomeScreen(tracker: tracker),
    };
  }

  void _handleTabTap(int index) {
    if (index == pageIndex) return;
    AppHaptics.selection();
    onTabSelected(index);
  }

  @override
  Widget build(BuildContext context) {
    final monitor = connectivityMonitor ?? ConnectivityMonitor.instance;
    final tabContent = KeyedSubtree(
      // Key by tab index only (never by tracker) so switching Main List keeps
      // Home/Search/Explore mounted and never feels like swapping tracker apps.
      key: ValueKey<int>(pageIndex),
      child: (tabBuilder ?? buildTab)(tracker, pageIndex),
    );
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    final mainStack = Stack(
      children: [
        _UnifiedHomeBackground(visible: pageIndex == HomeTab.home),
        tabContent,
        PositionedDirectional(
          start: 16,
          end: 16,
          bottom: kBottomNavigationBarHeight + bottomInset + 12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SyncToastOverlay(
                queue: writeQueue,
                cubit: syncQueueCubit,
              ),
              const SizedBox(height: 6),
              SyncQueuePill(cubit: syncQueueCubit),
            ],
          ),
        ),
      ],
    );

    return HomeShell(
      openSidebar: () {},
      selectTab: (index) {
        if (index >= 0 && index < HomeTab.count) _handleTabTap(index);
      },
      child: ShellNavVisibilityScope(
        visible: navVisible,
        child: ShellBackScope(
          sidebarOpen: sidebarOpen,
          closeSidebar: () {},
          onHomeTab: pageIndex == HomeTab.home,
          goHome: onGoHome,
          child: Scaffold(
            key: scaffoldKey,
            extendBody: true,
            bottomNavigationBar: CollapsibleNavBar(
              visible: navVisible,
              child: BottomNavBar(
                startIndex: pageIndex,
                onChanged: _handleTabTap,
              ),
            ),
            body: Column(
              children: [
                OfflineBar(monitor: monitor),
                Expanded(
                  // OfflineBar already consumes the top status-bar safe area
                  // while offline; strip duplicate top padding from the tab
                  // body underneath so app bars sit flush below the banner.
                  child: ListenableBuilder(
                    listenable: monitor,
                    child: mainStack,
                    builder: (context, child) => MediaQuery.removePadding(
                      context: context,
                      removeTop: monitor.isOffline,
                      child: child!,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Home tab background picture; rebuilds only when background settings change.
class _UnifiedHomeBackground extends StatelessWidget {
  final bool visible;
  const _UnifiedHomeBackground({required this.visible});

  @override
  Widget build(BuildContext context) {
    ThemeBloc? bloc;
    try {
      bloc = context.read<ThemeBloc>();
    } catch (_) {
      return const SizedBox.shrink();
    }
    return BlocBuilder<ThemeBloc, ThemeState>(
      bloc: bloc,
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
