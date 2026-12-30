import 'package:flutter/widgets.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/screens/user_profile/user_insights.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_client.dart';
import 'package:mywatchlist/services/api/relations/anilist_relations_service.dart';
import 'package:mywatchlist/services/api/relations/mal_relations_service.dart';
import 'package:mywatchlist/services/cache/session_memo.dart';
import 'package:mywatchlist/widgets/calendar/airing_schedule.dart';
import 'package:mywatchlist/widgets/user/list/list_session.dart';

/// Evicts RAM-resident browsing caches when the app returns after [idleLimit]
/// in the background (or on explicit [clearAll]).
///
/// Disk-persisted snapshots in [QueryCache] (`query_cache` SQLite table),
/// bookmarks, calendar widgets, and notifications remain intact across RAM eviction.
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
  static bool _ownersRegistered = false;

  static void _ensureOwnersRegistered() {
    if (_ownersRegistered) return;
    _ownersRegistered = true;
    QueryCache.instance.registerMemoryOwner(SessionMemo.clearAll);
    QueryCache.instance.registerMemoryOwner(() => ListSession.instance.clear());
    QueryCache.instance.registerMemoryOwner(UserInsightsLoader.forget);
    QueryCache.instance.registerMemoryOwner(() => JikanClient.instance.clearCache());
    QueryCache.instance.registerMemoryOwner(() => TenraiClient.instance.clearCache());
    QueryCache.instance.registerMemoryOwner(() => AnilistRelationsService.instance.clearCache());
    QueryCache.instance.registerMemoryOwner(() => MalRelationsService.instance.clearCache());
    QueryCache.instance.registerMemoryOwner(() => AiringSchedule.instance.reset());
  }

  /// Forgets everything the session kept in RAM for browsing via [QueryCache].
  static void clearAll() {
    _ensureOwnersRegistered();
    QueryCache.instance.evictMemory();
    // Pictures on screen stay; the decoded ones kept for later are let go.
    PaintingBinding.instance.imageCache.clear();
  }

  /// Follows the app going to the background and coming back.
  void watch() {
    if (_watching) return;
    _watching = true;
    _ensureOwnersRegistered();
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
