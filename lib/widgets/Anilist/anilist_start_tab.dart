import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The tabs of the AniList app's bottom bar, in bar order (the order of MyAnimeList's bar).
enum AnilistTab { home, search, list, explore, profile }

/// Translated name of a tab, as the start page setting shows it.
String anilistTabLabel(AnilistTab tab) => switch (tab) {
      AnilistTab.home => S.current.Prefs_Startup_Home,
      AnilistTab.search => S.current.Prefs_Startup_Search,
      AnilistTab.list => S.current.Prefs_Startup_List,
      AnilistTab.explore => S.current.Prefs_Startup_Explore,
      AnilistTab.profile => S.current.Prefs_Startup_Profile,
    };

IconData anilistTabIcon(AnilistTab tab) => switch (tab) {
      AnilistTab.home => Icons.home_outlined,
      AnilistTab.search => Icons.search,
      AnilistTab.list => Icons.view_list_outlined,
      AnilistTab.explore => Icons.explore_outlined,
      AnilistTab.profile => Icons.person_outline,
    };

/// The tab the AniList app opens on (AniList settings > AniList preferences > Start page),
/// kept across runs (`anilist_start_tab`). AniList's own setting: the start page of the other
/// trackers is not read here.
class AnilistStartTab extends ValueNotifier<AnilistTab> {
  AnilistStartTab._() : super(AnilistTab.home);

  static final AnilistStartTab instance = AnilistStartTab._();

  static const String key = 'anilist_start_tab';
  bool _loaded = false;

  /// Reads the saved tab once; an unknown value (an older or newer build) is Home.
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final saved = (await SharedPreferences.getInstance()).getString(key);
      final tab = AnilistTab.values.where((t) => t.name == saved).firstOrNull;
      if (tab != null) value = tab;
    } catch (_) {
      // nothing saved: Home
    }
  }

  /// Tests: start on [tab] without reading the saved choice.
  @visibleForTesting
  void reset([AnilistTab tab = AnilistTab.home]) {
    _loaded = true;
    value = tab;
  }

  /// Tests: read the saved choice again at the next [ensureLoaded].
  @visibleForTesting
  void unload() {
    _loaded = false;
    value = AnilistTab.home;
  }

  void pick(AnilistTab tab) {
    if (tab == value) return;
    value = tab;
    SharedPreferences.getInstance().then((p) => p.setString(key, tab.name)).ignore();
  }
}
