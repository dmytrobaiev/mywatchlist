import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/ui/core/shell/adapters/anilist/anilist_app.dart'
    show AnilistHomeTab, AnilistProfileTab;
import 'package:mywatchlist/ui/core/shell/adapters/kitsu/kitsu_app.dart'
    show KitsuFeedTab, KitsuProfileTab;
import 'package:mywatchlist/ui/core/shell/adapters/simkl/simkl_app.dart'
    show SimklCalendarTab, SimklCatalogueTab, SimklProfileTab;
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/services/connectivity_monitor.dart';
import 'package:mywatchlist/ui/features/library/views/anilist/anilist_explore_page.dart';
import 'package:mywatchlist/ui/features/library/views/anilist/anilist_forum_page.dart';
import 'package:mywatchlist/ui/features/library/views/anilist/anilist_user_page.dart';
import 'package:mywatchlist/ui/features/explore/views/kitsu/kitsu_explore_page.dart';
import 'package:mywatchlist/ui/features/home/views/kitsu/kitsu_home_page.dart';
import 'package:mywatchlist/ui/features/library/views/kitsu/kitsu_user_page.dart';
import 'package:mywatchlist/ui/features/explore/views/mal/mal_explore_page.dart';
import 'package:mywatchlist/ui/features/home/views/mal/mal_home_page.dart';
import 'package:mywatchlist/ui/features/library/views/mal/mal_user_page.dart';
import 'package:mywatchlist/ui/features/profile/views/mal/mal_user_profile_page.dart';
import 'package:mywatchlist/ui/features/search/views/simkl/simkl_search_all_page.dart';
import 'package:mywatchlist/ui/features/library/views/simkl/simkl_user_page.dart';
import 'package:mywatchlist/ui/core/shell/home_screen.dart'
    show HomeShell, HomeTab, ShellBackScope;
import 'package:mywatchlist/ui/features/search/views/search_tab_page.dart';
import 'package:mywatchlist/ui/core/haptics/app_haptics.dart';
import 'package:mywatchlist/ui/core/shell/offline_bar.dart';
import 'package:mywatchlist/ui/core/shell/sync_toast.dart';
import 'package:mywatchlist/ui/core/theme/theme_bloc.dart';
import 'package:mywatchlist/ui/core/theme/theme_state.dart';
import 'package:mywatchlist/ui/features/detail/widgets/simkl/simkl_catalogue.dart';
import 'package:mywatchlist/ui/core/widgets/common/background.dart';
import 'package:mywatchlist/ui/core/widgets/common/bottomnavbar.dart';
import 'package:mywatchlist/ui/core/widgets/common/scroll_chrome.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_queue_cubit.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_queue_drawer.dart';

/// Catalogue-style unified navigation shell shared across every Main Tracker
/// (`MyAnimeList`, `AniList`, `Kitsu`, `Simkl`).
///
/// Instead of swapping between 4 disconnected app shells (`AnilistApp`,
/// `KitsuApp`, `SimklApp`, MAL-only `HomeScreen`), every tracker runs inside
/// the same 5-tab navigation shell (`Home`, `Search`, `Library`, `Explore`,
/// `Profile`) with global [OfflineBar], [SyncQueuePill], and [SyncToastOverlay].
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

  /// Maps the unified 5-tab slot ([HomeTab]) to the active Main Tracker's
  /// screen while preserving tracker-specific features (AniList Activity/Forum,
  /// Kitsu Quick Update/Feed, Simkl Catalogues/Calendar, MAL Home/Explore/Stacks).
  static Widget buildTab(AccountType tracker, int index) {
    return switch (tracker) {
      AccountType.anilist => switch (index) {
          HomeTab.search => const AnilistExplorePage(embedded: true),
          HomeTab.userList => const AnilistUserPage(embedded: true),
          HomeTab.explore => const AnilistForumPage(embedded: true),
          HomeTab.profile => const AnilistProfileTab(),
          _ => const AnilistHomeTab(),
        },
      AccountType.kitsu => switch (index) {
          HomeTab.search => const KitsuExplorePage(embedded: true),
          HomeTab.userList => const KitsuUserPage(embedded: true),
          HomeTab.explore => const KitsuFeedTab(),
          HomeTab.profile => const KitsuProfileTab(),
          _ => const KitsuHomePage(embedded: true),
        },
      AccountType.simkl => switch (index) {
          HomeTab.search => const SimklSearchAllPage(),
          HomeTab.userList => const SimklUserPage(),
          HomeTab.explore => const SimklCalendarTab(),
          HomeTab.profile => const SimklProfileTab(),
          _ => SimklCatalogueTab(kind: SimklCatalogue.instance.value),
        },
      _ => switch (index) {
          HomeTab.search => const SearchTabPage(),
          HomeTab.userList => MalUserPage(),
          HomeTab.explore => const MalExplorePage(),
          HomeTab.profile => const MalUserProfilePage(isSelf: true),
          _ => const MalHomePage(),
        },
    };
  }

  void _handleTabTap(int index) {
    if (index == pageIndex) return;
    AppHaptics.selection();
    onTabSelected(index);
  }

  @override
  Widget build(BuildContext context) {
    final tabContent = KeyedSubtree(
      key: ValueKey<(AccountType, int)>((tracker, pageIndex)),
      child: (tabBuilder ?? buildTab)(tracker, pageIndex),
    );
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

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
                OfflineBar(monitor: connectivityMonitor),
                Expanded(
                  child: Stack(
                    children: [
                      if (tracker == AccountType.myanimelist)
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
