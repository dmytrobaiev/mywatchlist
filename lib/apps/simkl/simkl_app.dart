import 'package:flutter/material.dart';
import 'package:mywatchlist/pages/Simkl/simkl_explore_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_home_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_search_all_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_user_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_user_profile_page.dart';
import 'package:mywatchlist/screens/home_screen.dart' show HomeShell, ShellBackScope;
import 'package:mywatchlist/widgets/Simkl/simkl_start_tab.dart';
import 'package:mywatchlist/widgets/common/bottomnavbar.dart';
import 'package:mywatchlist/widgets/common/scroll_chrome.dart';

/// The Simkl app: what MyWatchList is while a Simkl account is active. Its shell is
/// MyAnimeList's: the same bottom bar (Home, Search, My List, Explore, and the Profile tab with
/// the account avatar whose long press opens the account switcher) and the same header on the
/// tabs (logo, search, bookmarks, calendar, settings), with Simkl's own pages behind each tab:
/// the home rows and Explore over the Movies / TV shows / Anime toggle, the search over every
/// catalogue, one list switched Movies / TV shows / Anime, and the Simkl profile. The calendar
/// is the header's calendar button. Simkl has no forum, so there is none.
class SimklApp extends StatefulWidget {
  const SimklApp({super.key});

  static int get tabs => SimklTab.values.length;

  @override
  State<SimklApp> createState() => _SimklAppState();
}

class _SimklAppState extends State<SimklApp> {
  /// Opens on the start page of the Simkl settings (Home by default).
  late int _index = SimklStartTab.instance.value.index;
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
    SimklStartTab.instance.ensureLoaded().then((_) {
      if (!mounted || _ready) return;
      setState(() {
        // The saved start page, unless a tab was already picked meanwhile.
        if (!_picked) _index = SimklStartTab.instance.value.index;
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

  Widget _page(int i) => switch (SimklTab.values[i]) {
        SimklTab.home => const SimklHomePage(),
        SimklTab.search => const SimklSearchAllPage(),
        SimklTab.list => const SimklUserPage(),
        SimklTab.explore => const SimklExplorePage(),
        SimklTab.profile => const SimklProfileTab(),
      };

  void _select(int i) {
    if (!mounted || i < 0 || i >= SimklApp.tabs) return;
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
          onHomeTab: _index == SimklTab.home.index,
          goHome: () => _select(SimklTab.home.index),
          child: Scaffold(
            extendBody: true,
            bottomNavigationBar: CollapsibleNavBar(
              visible: _navVisible,
              child: BottomNavBar(startIndex: _index, onChanged: _select),
            ),
            body: IndexedStack(
              index: _index,
              children: [for (var i = 0; i < SimklApp.tabs; i++) _built[i] ?? const SizedBox.shrink()],
            ),
          ),
        ),
      ),
    );
  }
}

/// The profile of the Simkl app. Like MAL's Profile tab it carries its own pinned app bar
/// (name, menu, settings, tab strip), so no Simkl header sits above it.
class SimklProfileTab extends StatelessWidget {
  const SimklProfileTab({super.key});

  @override
  Widget build(BuildContext context) => const SimklUserProfilePage(isSelf: true);
}
