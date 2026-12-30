import 'package:flutter/widgets.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_memory.dart';
import 'package:mywatchlist/screens/explore/explore_data.dart' show ExploreCache;
import 'package:mywatchlist/screens/user_profile/user_insights.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_client.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_relations_service.dart';
import 'package:mywatchlist/services/api/meta/meta_api.dart';
import 'package:mywatchlist/services/api/relations/mal_relations_service.dart';
import 'package:mywatchlist/services/cache/session_memo.dart';
import 'package:mywatchlist/widgets/calendar/airing_schedule.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart' show HomeSectionCache;
import 'package:mywatchlist/widgets/user/list/list_session.dart';

/// What the app kept in memory while browsing this session: sections, title pages, list
/// tabs, profile figures and the decoded pictures. Never on disk, so the images saved for
/// the calendar, the notifications and the widgets are not part of it.
///
/// It is let go when the app comes back after [idleLimit] in the background (whatever was
/// read then is old, and the memory goes back to the system), and on [clearAll] (another
/// account, a restored backup).
class NavigationMemory with WidgetsBindingObserver {
  NavigationMemory({
    this.idleLimit = const Duration(minutes: 15),
    DateTime Function()? clock,
    void Function()? clear,
  })  : _clock = clock ?? DateTime.now,
        _clear = clear ?? clearAll;

  static final NavigationMemory instance = NavigationMemory();

  final Duration idleLimit;
  final DateTime Function() _clock;
  final void Function() _clear;

  /// When the app went to the background; null while it is in front.
  DateTime? _leftAt;
  bool _watching = false;

  /// Forgets everything the session kept for browsing.
  static void clearAll() {
    SessionMemo.clearAll();
    DetailMemory.instance.clear();
    ListSession.instance.clear();
    UserInsightsLoader.forget();
    ExploreCache.instance.clear();
    HomeSectionCache.clear();
    MetaApi.clearCache();
    JikanClient.instance.clearCache();
    TenraiClient.instance.clearCache();
    TenraiRelationsService.instance.clearCache();
    MalRelationsService.instance.clearCache();
    AiringSchedule.instance.reset();
    // Pictures on screen stay; the decoded ones kept for later are let go.
    PaintingBinding.instance.imageCache.clear();
  }

  /// Follows the app going to the background and coming back.
  void watch() {
    if (_watching) return;
    _watching = true;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _leftAt ??= _clock();
      case AppLifecycleState.resumed:
        final leftAt = _leftAt;
        _leftAt = null;
        if (leftAt != null && _clock().difference(leftAt) >= idleLimit) _clear();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }
}
