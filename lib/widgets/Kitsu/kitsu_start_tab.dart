import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The tabs of the Kitsu app's bottom bar, in bar order (the order of MyAnimeList's bar).
enum KitsuTab { home, search, list, explore, profile }

/// Translated name of a tab, as the start page setting shows it.
String kitsuTabLabel(KitsuTab tab) => switch (tab) {
      KitsuTab.home => S.current.Prefs_Startup_Home,
      KitsuTab.search => S.current.Prefs_Startup_Search,
      KitsuTab.list => S.current.Prefs_Startup_List,
      KitsuTab.explore => S.current.Prefs_Startup_Explore,
      KitsuTab.profile => S.current.Prefs_Startup_Profile,
    };

IconData kitsuTabIcon(KitsuTab tab) => switch (tab) {
      KitsuTab.home => Icons.home_outlined,
      KitsuTab.search => Icons.search,
      KitsuTab.list => Icons.view_list_outlined,
      KitsuTab.explore => Icons.explore_outlined,
      KitsuTab.profile => Icons.person_outline,
    };

/// The tab the Kitsu app opens on (Kitsu settings > Kitsu preferences > Start page),
/// kept across runs (`kitsu_start_tab`). Kitsu's own setting: the start page of the other
/// trackers is not read here.
class KitsuStartTab extends ValueNotifier<KitsuTab> {
  KitsuStartTab._() : super(KitsuTab.home);

  static final KitsuStartTab instance = KitsuStartTab._();

  static const String key = 'kitsu_start_tab';
  bool _loaded = false;

  /// Reads the saved tab once; an unknown value (an older or newer build) is Home.
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final saved = (await SharedPreferences.getInstance()).getString(key);
      final tab = KitsuTab.values.where((t) => t.name == saved).firstOrNull;
      if (tab != null) value = tab;
    } catch (_) {
      // nothing saved: Home
    }
  }

  /// Tests: start on [tab] without reading the saved choice.
  @visibleForTesting
  void reset([KitsuTab tab = KitsuTab.home]) {
    _loaded = true;
    value = tab;
  }

  /// Tests: read the saved choice again at the next [ensureLoaded].
  @visibleForTesting
  void unload() {
    _loaded = false;
    value = KitsuTab.home;
  }

  void pick(KitsuTab tab) {
    if (tab == value) return;
    value = tab;
    SharedPreferences.getInstance().then((p) => p.setString(key, tab.name)).ignore();
  }
}
