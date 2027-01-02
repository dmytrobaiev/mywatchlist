import 'package:flutter/material.dart';
import 'package:mywatchlist/pages/Anilist/anilist_explore_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_home_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_search_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_user_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_user_profile_page.dart';
import 'package:mywatchlist/screens/home_screen.dart' show HomeShell, ShellBackScope;
import 'package:mywatchlist/widgets/Anilist/anilist_app_bar.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_start_tab.dart';
import 'package:mywatchlist/widgets/common/bottomnavbar.dart';
import 'package:mywatchlist/widgets/common/scroll_chrome.dart';

/// The AniList app: what MyWatchList is while an AniList account is active. Its shell is
/// MyAnimeList's: the same bottom bar (Home, Search, My List, Explore, and the Profile tab with
/// the account avatar whose long press opens the account switcher) and the same header on the
/// tabs (logo, search, bookmarks, calendar, the AniList bell, settings), with AniList's own
/// pages behind each tab. The forum is reached from Explore and Home.
class AnilistApp extends StatefulWidget {
  const AnilistApp({super.key, this.pageBuilder});

  /// Replaces the page of a tab (tests: pages that never reach AniList).
  @visibleForTesting
  final Widget Function(AnilistTab tab)? pageBuilder;

  static int get tabs => AnilistTab.values.length;

  @override
  State<AnilistApp> createState() => _AnilistAppState();
}

class _AnilistAppState extends State<AnilistApp> {
  /// Opens on the start page of the AniList preferences (Home by default).
  late int _index = AnilistStartTab.instance.value.index;
  final Map<int, Widget> _built = {};

  /// No tab is built before the saved start page is known: Home would start all its requests
  /// and show for a frame before the saved page replaces it.
  bool _ready = false;

  /// A tab picked before then (a shortcut, a notification) wins over the saved one.
  bool _picked = false;
  final ValueNotifier<bool> _noSidebar = ValueNotifier(false);

  /// The bar slides away while the list scrolls, as on MyAnimeList.
  final ValueNotifier<bool> _navVisible = ValueNotifier(true);
  ValueChanged<int>? _previousSelectActive;

  @override
  void initState() {
    super.initState();
    // App icon shortcuts and notifications ("My list") switch tabs through the shell on screen.
    _previousSelectActive = HomeShell.selectActive;
    HomeShell.selectActive = _select;
    AnilistStartTab.instance.ensureLoaded().then((_) {
      if (!mounted || _ready) return;
      setState(() {
        if (!_picked) _index = AnilistStartTab.instance.value.index;
        _ready = true;
      });
    });
  }

  @override
  void dispose() {
    if (HomeShell.selectActive == _select) HomeShell.selectActive = _previousSelectActive;
    _noSidebar.dispose();
    _navVisible.dispose();
    super.dispose();
  }

  Widget _page(int i) {
    final tab = AnilistTab.values[i];
    final custom = widget.pageBuilder;
    if (custom != null) return custom(tab);
    return switch (tab) {
      AnilistTab.home => const AnilistHomeTab(),
      AnilistTab.search => const AnilistSearchPage(),
      AnilistTab.list => const AnilistUserPage(embedded: true),
      AnilistTab.explore => const AnilistExplorePage(embedded: true),
      AnilistTab.profile => const AnilistProfileTab(),
    };
  }

  void _select(int i) {
    if (!mounted || i < 0 || i >= AnilistApp.tabs) return;
    _picked = true;
    if (i == _index && _ready) return;
    _navVisible.value = true;
    setState(() {
      _index = i;
      _ready = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Tabs are built the first time they are opened, then kept.
    if (_ready) _built.putIfAbsent(_index, () => _page(_index));
    return HomeShell(
      openSidebar: () {},
      selectTab: _select,
      child: ShellNavVisibilityScope(
        visible: _navVisible,
        child: ShellBackScope(
          sidebarOpen: _noSidebar,
          closeSidebar: () {},
          // Back from another tab returns to Home, as on MyAnimeList.
          onHomeTab: _index == AnilistTab.home.index,
          goHome: () => _select(AnilistTab.home.index),
          child: Scaffold(
            extendBody: true,
            bottomNavigationBar: CollapsibleNavBar(
              visible: _navVisible,
              child: BottomNavBar(startIndex: _index, onChanged: _select),
            ),
            body: IndexedStack(
              index: _index,
              children: [for (var i = 0; i < AnilistApp.tabs; i++) _built[i] ?? const SizedBox.shrink()],
            ),
          ),
        ),
      ),
    );
  }
}

/// Home of the AniList app: one page under the AniList header (logo, search, bookmarks,
/// calendar, bell, settings), as MyAnimeList's home.
class AnilistHomeTab extends StatelessWidget {
  const AnilistHomeTab({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AnilistAppBar(),
        body: AnilistHomePage(embedded: true),
      );
}

/// The profile of the AniList app: the signed-in AniList profile. Like MyAnimeList's Profile
/// tab it carries its own bar, with the AniList bell and settings.
class AnilistProfileTab extends StatelessWidget {
  const AnilistProfileTab({super.key});

  @override
  Widget build(BuildContext context) => const AnilistUserProfilePage(
        isSelf: true,
        barActions: [
          AnilistBarButtons(showSearch: false, showBookmarks: false, showCalendar: false),
        ],
      );
}
