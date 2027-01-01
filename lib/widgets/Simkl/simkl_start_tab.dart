import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The tabs of the Simkl app's bottom bar, in bar order (the order of MyAnimeList's bar).
enum SimklTab { home, search, list, explore, profile }

/// Translated name of a tab, as the start page setting shows it.
String simklTabLabel(SimklTab tab) => switch (tab) {
      SimklTab.home => S.current.Prefs_Startup_Home,
      SimklTab.search => S.current.Prefs_Startup_Search,
      SimklTab.list => S.current.Prefs_Startup_List,
      SimklTab.explore => S.current.Prefs_Startup_Explore,
      SimklTab.profile => S.current.Prefs_Startup_Profile,
    };

IconData simklTabIcon(SimklTab tab) => switch (tab) {
      SimklTab.home => Icons.home_outlined,
      SimklTab.search => Icons.search,
      SimklTab.list => Icons.view_list_outlined,
      SimklTab.explore => Icons.explore_outlined,
      SimklTab.profile => Icons.person_outline,
    };

/// The tab the Simkl app opens on (Simkl settings > Start page), kept across runs
/// (`simkl_start_tab`). Simkl's own setting: MyAnimeList's start page is not read here.
class SimklStartTab extends ValueNotifier<SimklTab> {
  SimklStartTab._() : super(SimklTab.home);

  static final SimklStartTab instance = SimklStartTab._();

  static const String key = 'simkl_start_tab';
  bool _loaded = false;

  /// Reads the saved tab once; an unknown value (an older or newer build) is Home.
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final saved = (await SharedPreferences.getInstance()).getString(key);
      final tab = SimklTab.values.where((t) => t.name == saved).firstOrNull;
      if (tab != null) value = tab;
    } catch (_) {
      // nothing saved: Home
    }
  }

  /// Tests: start on [tab] without reading the saved choice.
  @visibleForTesting
  void reset([SimklTab tab = SimklTab.home]) {
    _loaded = true;
    value = tab;
  }

  /// Tests: read the saved choice again at the next [ensureLoaded].
  @visibleForTesting
  void unload() {
    _loaded = false;
    value = SimklTab.home;
  }

  void pick(SimklTab tab) {
    if (tab == value) return;
    value = tab;
    SharedPreferences.getInstance().then((p) => p.setString(key, tab.name)).ignore();
  }
}
