import 'package:flutter/material.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_explore_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_home_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_search_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_user_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_user_profile_page.dart';
import 'package:mywatchlist/screens/home_screen.dart' show HomeShell, ShellBackScope;
import 'package:mywatchlist/widgets/Kitsu/kitsu_app_bar.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_start_tab.dart';
import 'package:mywatchlist/widgets/common/bottomnavbar.dart';
import 'package:mywatchlist/widgets/common/scroll_chrome.dart';

/// The Kitsu app: what MyWatchList is while a Kitsu account is active. Its shell is
/// MyAnimeList's: the same bottom bar (Home, Search, My List, Explore, and the Profile tab with
/// the account avatar whose long press opens the account switcher) and the same header on the
/// tabs (logo, search, bookmarks, calendar, the Kitsu bell, settings), with Kitsu's own pages
/// behind each tab. The feed is reached from Explore and Home; the quick update is a section of
/// Home.
class KitsuApp extends StatefulWidget {
  const KitsuApp({super.key, this.pageBuilder});

  /// Replaces the page of a tab (tests: pages that never reach Kitsu).
  @visibleForTesting
  final Widget Function(KitsuTab tab)? pageBuilder;

  static int get tabs => KitsuTab.values.length;

  @override
  State<KitsuApp> createState() => _KitsuAppState();
}

class _KitsuAppState extends State<KitsuApp> {
  /// Opens on the start page of the Kitsu preferences (Home by default).
  late int _index = KitsuStartTab.instance.value.index;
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
    KitsuStartTab.instance.ensureLoaded().then((_) {
      if (!mounted || _ready) return;
      setState(() {
        if (!_picked) _index = KitsuStartTab.instance.value.index;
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
    final tab = KitsuTab.values[i];
    final custom = widget.pageBuilder;
    if (custom != null) return custom(tab);
    return switch (tab) {
      KitsuTab.home => const KitsuHomeTab(),
      KitsuTab.search => const KitsuSearchPage(),
      KitsuTab.list => const KitsuUserPage(embedded: true),
      KitsuTab.explore => const KitsuExplorePage(embedded: true),
      KitsuTab.profile => const KitsuProfileTab(),
    };
  }

  void _select(int i) {
    if (!mounted || i < 0 || i >= KitsuApp.tabs) return;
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
          onHomeTab: _index == KitsuTab.home.index,
          goHome: () => _select(KitsuTab.home.index),
          child: Scaffold(
            extendBody: true,
            bottomNavigationBar: CollapsibleNavBar(
              visible: _navVisible,
              child: BottomNavBar(startIndex: _index, onChanged: _select),
            ),
            body: IndexedStack(
              index: _index,
              children: [for (var i = 0; i < KitsuApp.tabs; i++) _built[i] ?? const SizedBox.shrink()],
            ),
          ),
        ),
      ),
    );
  }
}

/// Home of the Kitsu app: one page under the Kitsu header (logo, search, bookmarks, calendar,
/// bell, settings), as MyAnimeList's home.
class KitsuHomeTab extends StatelessWidget {
  const KitsuHomeTab({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: Colors.transparent,
        appBar: KitsuAppBar(),
        body: KitsuHomePage(embedded: true),
      );
}

/// The profile of the Kitsu app: the signed-in Kitsu profile. Like MyAnimeList's Profile tab
/// it carries its own bar, with the Kitsu bell and settings.
class KitsuProfileTab extends StatelessWidget {
  const KitsuProfileTab({super.key});

  @override
  // No header above: the banner covers the top of the screen; the Kitsu buttons are in the
  // profile's own bar.
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: Colors.transparent,
        body: KitsuUserProfilePage(
          isSelf: true,
          barActions: [
            KitsuBarButtons(showSearch: false, showBookmarks: false, showCalendar: false),
          ],
        ),
      );
}
