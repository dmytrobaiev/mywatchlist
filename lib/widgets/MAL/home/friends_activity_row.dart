import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/constants/constants.dart' show AccountType, Constants;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/mal_web/notifications_screen.dart';
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/services/auth/mal_web_session.dart';
import 'package:mywatchlist/services/notifications/mal_hub.dart';
import 'package:mywatchlist/services/notifications/mal_hub_texts.dart';
import 'package:mywatchlist/user/MAL/mal_home_page_preferences.dart';
import 'package:mywatchlist/user/requests/requests_bloc.dart';
import 'package:mywatchlist/user/user_mal_v2.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/mal_web/notification_tiles.dart' show hubAgo;
import 'package:shared_preferences/shared_preferences.dart';

/// Compact progress label for a friend's update: `Ep 4/8` (or `Ep 4`) for anime,
/// `Ch 12/24` (or `Ch 12`) for manga; null when MAL gave no progress.
String? friendCompactProgressLabel(FriendActivity activity, S s) {
  final progress = activity.progress;
  if (progress == null) return null;
  final total = activity.total;
  final hasTotal = total != null && total > 0;
  if (activity.category == 'manga') {
    return hasTotal
        ? s.Mff_Ch_Progress_Total('$progress', '$total')
        : s.Mff_Ch_Progress('$progress');
  }
  return hasTotal
      ? s.Mff_Ep_Progress_Total('$progress', '$total')
      : s.Mff_Ep_Progress('$progress');
}

/// Cache for MAL friends' list updates shown on the home page, respecting the 3-hour
/// refresh interval so revisiting Home does not hammer MAL.
///
/// Keeps entries in memory per MAL username and optionally persists them to
/// [SharedPreferences] so cold restarts within the interval also avoid re-fetching.
class FriendsActivityFeedCache {
  FriendsActivityFeedCache({
    DateTime Function()? clock,
    Future<SharedPreferences> Function()? storage,
    this.persist = true,
  })  : _clock = clock ?? DateTime.now,
        _storage = storage ?? SharedPreferences.getInstance;

  static FriendsActivityFeedCache instance = FriendsActivityFeedCache();

  /// Matches `MalHubPoller.friendsInterval` (3 hours).
  static const Duration defaultRefreshInterval = Duration(hours: 3);

  /// SharedPreferences key holding the last fetched friends feed snapshot.
  static const String prefsKey = 'mal_home_friends_feed_v1';

  static const int _maxPersistedItems = 60;

  final DateTime Function() _clock;
  final Future<SharedPreferences> Function() _storage;
  final bool persist;

  final Map<String, ({DateTime at, List<FriendActivity> items})> _entries = {};
  final Map<String, Future<List<FriendActivity>?>> _inFlight = {};

  /// Returns cached items synchronously if they are younger than [maxAge].
  List<FriendActivity>? peekFresh(String username, Duration maxAge) {
    final key = username.toLowerCase();
    final entry = _entries[key];
    if (entry == null) return null;
    if (_clock().difference(entry.at) >= maxAge) return null;
    return entry.items;
  }

  /// Stores [items] for [username] at the current clock time (in memory only).
  @visibleForTesting
  void putMemory(String username, List<FriendActivity> items, {DateTime? at}) {
    _entries[username.toLowerCase()] = (at: at ?? _clock(), items: List.unmodifiable(items));
  }

  /// Loads friends' activity for [username], reusing memory or disk cache when younger
  /// than [maxAge] unless [force] is true. Deduplicates concurrent loads. Never throws.
  Future<List<FriendActivity>?> load({
    required String username,
    required Duration maxAge,
    required Future<List<FriendActivity>> Function(String username) fetcher,
    bool force = false,
  }) {
    final key = username.toLowerCase();
    if (!force) {
      final fresh = peekFresh(username, maxAge);
      if (fresh != null) return Future.value(fresh);
    }
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final task = _loadInternal(
      key: key,
      username: username,
      maxAge: maxAge,
      fetcher: fetcher,
      force: force,
    ).whenComplete(() {
      _inFlight.remove(key);
    });
    _inFlight[key] = task;
    return task;
  }

  Future<List<FriendActivity>?> _loadInternal({
    required String key,
    required String username,
    required Duration maxAge,
    required Future<List<FriendActivity>> Function(String username) fetcher,
    required bool force,
  }) async {
    if (!force && persist) {
      final restored = await _readPersisted(key, maxAge);
      if (restored != null) {
        _entries[key] = restored;
        return restored.items;
      }
    }
    try {
      final fetched = List<FriendActivity>.unmodifiable(await fetcher(username));
      final now = _clock();
      _entries[key] = (at: now, items: fetched);
      if (persist) {
        await _writePersisted(key, now, fetched);
      }
      return fetched;
    } catch (e) {
      debugPrint('FriendsActivityFeedCache: failed for $username ($e)');
      return _entries[key]?.items;
    }
  }

  Future<({DateTime at, List<FriendActivity> items})?> _readPersisted(
    String userKey,
    Duration maxAge,
  ) async {
    try {
      final prefs = await _storage();
      final raw = prefs.getString(prefsKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      if ((decoded['user'] as String?)?.toLowerCase() != userKey) return null;
      final atMs = decoded['at'];
      final list = decoded['items'];
      if (atMs is! int || list is! List) return null;
      final at = DateTime.fromMillisecondsSinceEpoch(atMs);
      if (_clock().difference(at) >= maxAge) return null;
      final items = List<FriendActivity>.unmodifiable(
        list.map(FriendActivity.fromJson).whereType<FriendActivity>(),
      );
      return (at: at, items: items);
    } catch (e) {
      debugPrint('FriendsActivityFeedCache: read error ($e)');
      return null;
    }
  }

  Future<void> _writePersisted(
    String userKey,
    DateTime at,
    List<FriendActivity> items,
  ) async {
    try {
      final prefs = await _storage();
      final payload = jsonEncode({
        'user': userKey,
        'at': at.millisecondsSinceEpoch,
        'items': [
          for (final item in items.take(_maxPersistedItems)) item.toJson(),
        ],
      });
      await prefs.setString(prefsKey, payload);
    } catch (e) {
      debugPrint('FriendsActivityFeedCache: write error ($e)');
    }
  }

  /// Drops in-memory entries only.
  void clearMemory() {
    _entries.clear();
    _inFlight.clear();
  }

  /// Clears both memory and persisted feed cache.
  Future<void> clear() async {
    clearMemory();
    if (!persist) return;
    try {
      final prefs = await _storage();
      await prefs.remove(prefsKey);
    } catch (_) {}
  }
}

/// Lightweight cover URL cache for titles appearing in friends' RSS updates
/// (MAL's RSS feed omits cover images).
class FriendTitleCoverCache {
  FriendTitleCoverCache({
    Future<SharedPreferences> Function()? storage,
    this.persist = true,
  }) : _storage = storage ?? SharedPreferences.getInstance;

  static FriendTitleCoverCache instance = FriendTitleCoverCache();

  static const String prefsKey = 'mal_friends_title_covers_v1';
  static const int _maxPersisted = 200;

  final Future<SharedPreferences> Function() _storage;
  final bool persist;

  final Map<String, String?> _covers = {};
  final Map<String, Future<String?>> _inFlight = {};
  bool _loadedDisk = false;

  static String _key(String category, int malId) => '$category:$malId';

  String? peek(String category, int malId) => _covers[_key(category, malId)];

  bool hasEntry(String category, int malId) => _covers.containsKey(_key(category, malId));

  void seed(String category, int malId, String url) {
    if (url.isEmpty) return;
    _covers.putIfAbsent(_key(category, malId), () => url);
  }

  Future<void> _ensureDiskLoaded() async {
    if (_loadedDisk || !persist) return;
    _loadedDisk = true;
    try {
      final prefs = await _storage();
      final raw = prefs.getString(prefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        for (final entry in decoded.entries) {
          final k = entry.key;
          final v = entry.value;
          if (k is String && v is String && v.isNotEmpty) {
            _covers.putIfAbsent(k, () => v);
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _saveDisk() async {
    if (!persist) return;
    try {
      final prefs = await _storage();
      final persisted = <String, String>{};
      for (final entry in _covers.entries) {
        final v = entry.value;
        if (v != null && v.isNotEmpty) {
          persisted[entry.key] = v;
          if (persisted.length >= _maxPersisted) break;
        }
      }
      await prefs.setString(prefsKey, jsonEncode(persisted));
    } catch (_) {}
  }

  /// Resolves a title's cover URL via [resolver] (or MAL v2 `fields=main_picture`),
  /// caching the result in memory and on disk. Never throws.
  Future<String?> resolve(
    String category,
    int malId, {
    Future<String?> Function(String category, int malId)? resolver,
  }) async {
    final key = _key(category, malId);
    if (_covers.containsKey(key)) return _covers[key];
    await _ensureDiskLoaded();
    if (_covers.containsKey(key)) return _covers[key];
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final fetch = resolver ?? defaultResolver;
    final future = () async {
      try {
        final url = await fetch(category, malId);
        final normalized = (url != null && url.isNotEmpty) ? url : null;
        _covers[key] = normalized;
        if (normalized != null) {
          await _saveDisk();
        }
        return normalized;
      } catch (_) {
        _covers[key] = null;
        return null;
      }
    }()
        .whenComplete(() {
      _inFlight.remove(key);
    });
    _inFlight[key] = future;
    return future;
  }

  /// Fetches only `main_picture` from MAL API v2 with a short timeout and no retry loop.
  static Future<String?> defaultResolver(String category, int malId) async {
    final endpoint =
        category == 'manga' ? Constants.malmangaEndPoint : Constants.malanimeEndPoint;
    final uri = Uri.parse('$endpoint/$malId?fields=main_picture');
    final response = await http.get(
      uri,
      headers: {'X-MAL-CLIENT-ID': MalApi.clientId},
    ).timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) return null;
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) return null;
    final pic = decoded['main_picture'];
    if (pic is! Map) return null;
    final url = (pic['medium'] as String?) ?? (pic['large'] as String?);
    return (url != null && url.isNotEmpty) ? url : null;
  }

  void clearMemory() {
    _covers.clear();
    _inFlight.clear();
    _loadedDisk = false;
  }

  Future<void> clear() async {
    clearMemory();
    if (!persist) return;
    try {
      final prefs = await _storage();
      await prefs.remove(prefsKey);
    } catch (_) {}
  }
}

/// Horizontal row of compact cards showing MAL friends' latest anime/manga list updates.
///
/// Hidden cleanly (`SizedBox.shrink()`) when signed out, without a MAL session/username,
/// or when there are no updates to show. Respects the 3-hour friends refresh interval via
/// [FriendsActivityFeedCache].
class FriendsActivityRow extends StatefulWidget {
  const FriendsActivityRow({
    super.key,
    required this.section,
    this.refresh = 0,
    this.refreshInterval,
    this.cache,
    this.coverCache,
    this.clock,
    this.fetcher,
    this.coverResolver,
    this.isMalSignedIn,
    this.malUsername,
    this.onOpenContent,
    this.onOpenProfile,
    this.onViewAll,
  });

  final HomeSectionPreference section;

  /// Bumped by pull-to-refresh on the home page to force a reload.
  final int refresh;

  /// Overrides the refresh interval; defaults to [section.cacheDurationHours] hours
  /// (which defaults to 3 h for [SectionType.friendsActivity]).
  final Duration? refreshInterval;

  /// Injectable feed cache (defaults to [FriendsActivityFeedCache.instance]).
  final FriendsActivityFeedCache? cache;

  /// Injectable title cover cache (defaults to [FriendTitleCoverCache.instance]).
  final FriendTitleCoverCache? coverCache;

  /// Clock used for relative timestamps (defaults to [DateTime.now]).
  final DateTime Function()? clock;

  /// Injectable friends feed fetcher (defaults to [FriendsActivityApi.instance.load]).
  final Future<List<FriendActivity>> Function(String username)? fetcher;

  /// Injectable title cover resolver (defaults to [FriendTitleCoverCache.defaultResolver]).
  final Future<String?> Function(String category, int malId)? coverResolver;

  /// Injectable MAL sign-in check (defaults to `UserManager.instance.isAuthenticated(AccountType.myanimelist)`).
  final bool Function()? isMalSignedIn;

  /// Injectable MAL username lookup (defaults to `UserMalV2.instance.username ?? MalWebSession.instance.username`).
  final String? Function()? malUsername;

  /// Callback when a card is tapped (defaults to [AppRoutes.openContent]).
  final ValueChanged<FriendActivity>? onOpenContent;

  /// Callback when a friend's avatar/name is tapped or card is long-pressed
  /// (defaults to [AppRoutes.openUserProfile]).
  final ValueChanged<String>? onOpenProfile;

  /// Callback when "View all" is tapped (defaults to opening the Friends activity tab
  /// of [MalNotificationsScreen]).
  final VoidCallback? onViewAll;

  static const double _rowHeight = 136;
  static const double _cardWidth = 280;
  static const double _itemExtent = _cardWidth + 12;

  @override
  State<FriendsActivityRow> createState() => _FriendsActivityRowState();
}

class _FriendsActivityRowState extends State<FriendsActivityRow> {
  List<FriendActivity> _items = const [];
  bool _signedIn = false;
  String? _username;
  int _loadToken = 0;
  bool _resolvingCovers = false;

  FriendsActivityFeedCache get _cache => widget.cache ?? FriendsActivityFeedCache.instance;
  FriendTitleCoverCache get _coverCache => widget.coverCache ?? FriendTitleCoverCache.instance;

  Duration get _interval {
    if (widget.refreshInterval != null) return widget.refreshInterval!;
    final hours = widget.section.cacheDurationHours;
    return hours > 0 ? Duration(hours: hours) : FriendsActivityFeedCache.defaultRefreshInterval;
  }

  bool _checkSignedIn() =>
      widget.isMalSignedIn?.call() ?? UserManager.instance.isAuthenticated(AccountType.myanimelist);

  String? _readUsername() =>
      widget.malUsername?.call() ?? UserMalV2.instance.username ?? MalWebSession.instance.username;

  Future<List<FriendActivity>> _fetch(String user) =>
      widget.fetcher?.call(user) ?? FriendsActivityApi.instance.load(user);

  @override
  void initState() {
    super.initState();
    UserManager.instance.addListener(_onAccountChanged);
    MalWebSession.instance.addListener(_onAccountChanged);
    _syncAuthAndLoad(force: false, initial: true);
  }

  @override
  void didUpdateWidget(covariant FriendsActivityRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refresh != widget.refresh) {
      _syncAuthAndLoad(force: true, initial: false);
    } else if (oldWidget.cache != widget.cache ||
        oldWidget.fetcher != widget.fetcher ||
        oldWidget.isMalSignedIn != widget.isMalSignedIn ||
        oldWidget.malUsername != widget.malUsername ||
        oldWidget.refreshInterval != widget.refreshInterval) {
      _syncAuthAndLoad(force: false, initial: false);
    } else if (oldWidget.section.itemCount != widget.section.itemCount) {
      _scheduleCoverResolution();
    }
  }

  @override
  void dispose() {
    UserManager.instance.removeListener(_onAccountChanged);
    MalWebSession.instance.removeListener(_onAccountChanged);
    super.dispose();
  }

  void _onAccountChanged() {
    final signedIn = _checkSignedIn();
    final user = _readUsername()?.trim();
    final normalizedUser = (user == null || user.isEmpty) ? null : user;
    if (signedIn == _signedIn && normalizedUser == _username) return;
    _syncAuthAndLoad(force: false, initial: false);
  }

  void _syncAuthAndLoad({required bool force, required bool initial}) {
    final signedIn = _checkSignedIn();
    final rawUser = _readUsername()?.trim();
    final user = (rawUser == null || rawUser.isEmpty) ? null : rawUser;

    _signedIn = signedIn && user != null;
    _username = user;

    if (!_signedIn || user == null) {
      _loadToken++;
      if (initial) {
        _items = const [];
      } else if (mounted) {
        setState(() => _items = const []);
      }
      return;
    }

    // Check synchronous in-memory cache first so revisiting Home renders on frame 0.
    if (!force) {
      final fresh = _cache.peekFresh(user, _interval);
      if (fresh != null) {
        if (initial) {
          _items = fresh;
        } else if (mounted) {
          setState(() => _items = fresh);
        }
        _scheduleCoverResolution();
        return;
      }
      // Warm up from MalNotificationsHub if using production defaults and it already has rows.
      if (widget.cache == null && widget.fetcher == null) {
        final hubRows = MalNotificationsHub.instance.activity;
        if (hubRows.isNotEmpty) {
          if (initial) {
            _items = hubRows;
          } else if (mounted) {
            setState(() => _items = hubRows);
          }
        }
      }
    }

    unawaited(_loadAsync(user, force: force));
  }

  Future<void> _loadAsync(String user, {required bool force}) async {
    final token = ++_loadToken;
    final rows = await _cache.load(
      username: user,
      maxAge: _interval,
      fetcher: _fetch,
      force: force,
    );
    if (!mounted || token != _loadToken) return;
    if (rows != null) {
      setState(() => _items = rows);
      _scheduleCoverResolution();
    }
  }

  void _seedCoversFromHomeRows() {
    try {
      final state = BlocProvider.of<RequestsBloc>(context, listen: false).state;
      for (final entry in state.rows.entries) {
        final category = entry.key.mangaRanking != null ? 'manga' : 'anime';
        for (final anime in entry.value) {
          if (anime.imageUrl.isNotEmpty) {
            _coverCache.seed(category, anime.id, anime.imageUrl);
          }
        }
      }
    } catch (_) {
      // No RequestsBloc in widget tree (e.g. isolated tests).
    }
  }

  void _scheduleCoverResolution() {
    if (_resolvingCovers || _items.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _seedCoversFromHomeRows();
      unawaited(_resolveMissingCovers());
    });
  }

  Future<void> _resolveMissingCovers() async {
    if (_resolvingCovers) return;
    _resolvingCovers = true;
    try {
      final shown = _visibleItems();
      final pending = <({String category, int id})>[];
      final seen = <String>{};
      for (final item in shown) {
        final key = '${item.category}:${item.malId}';
        if (seen.add(key) && !_coverCache.hasEntry(item.category, item.malId)) {
          pending.add((category: item.category, id: item.malId));
        }
      }
      if (pending.isEmpty) return;

      const concurrency = 2;
      var cursor = 0;
      Future<void> worker() async {
        while (cursor < pending.length && mounted) {
          final target = pending[cursor++];
          final url = await _coverCache.resolve(
            target.category,
            target.id,
            resolver: widget.coverResolver,
          );
          if (url != null && mounted) {
            setState(() {});
          }
        }
      }

      await Future.wait([for (var i = 0; i < concurrency; i++) worker()]);
    } finally {
      _resolvingCovers = false;
    }
  }

  List<FriendActivity> _visibleItems() {
    final limit = widget.section.itemCount;
    return _items.length > limit ? _items.sublist(0, limit) : _items;
  }

  void _openViewAll() {
    if (widget.onViewAll != null) {
      widget.onViewAll!();
      return;
    }
    unawaited(MalNotificationsScreen.open(context, tab: 1));
  }

  void _openContent(FriendActivity activity) {
    if (widget.onOpenContent != null) {
      widget.onOpenContent!(activity);
      return;
    }
    unawaited(AppRoutes.openContent(context, id: activity.malId, category: activity.category));
  }

  void _openProfile(String friend) {
    if (widget.onOpenProfile != null) {
      widget.onOpenProfile!(friend);
      return;
    }
    unawaited(
      AppRoutes.openUserProfile(
        context,
        tracker: AccountType.myanimelist,
        username: friend,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_signedIn || _items.isEmpty) return const SizedBox.shrink();

    final shown = _visibleItems();
    final s = S.of(context);
    final now = widget.clock?.call() ?? DateTime.now();
    final title = widget.section.getDisplayTitle();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FriendsActivityHeader(
            title: title,
            viewAllLabel: s.Hw_View_All,
            onViewAll: _openViewAll,
          ),
          SizedBox(
            height: FriendsActivityRow._rowHeight,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: shown.length,
              itemExtent: FriendsActivityRow._itemExtent,
              itemBuilder: (context, index) {
                final activity = shown[index];
                final coverUrl = _coverCache.peek(activity.category, activity.malId);
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: _FriendActivityCard(
                    key: ValueKey(activity.key),
                    activity: activity,
                    coverUrl: coverUrl,
                    now: now,
                    onTap: () => _openContent(activity),
                    onFriendTap: () => _openProfile(activity.friend),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _FriendsActivityHeader extends StatelessWidget {
  const _FriendsActivityHeader({
    required this.title,
    required this.viewAllLabel,
    required this.onViewAll,
  });

  final String title;
  final String viewAllLabel;
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onViewAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15.0, vertical: 8.0),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: theme.textTheme.titleLarge,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  viewAllLabel,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 18,
                  color: scheme.primary,
                  textDirection: Directionality.of(context),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FriendActivityCard extends StatelessWidget {
  const _FriendActivityCard({
    super.key,
    required this.activity,
    required this.coverUrl,
    required this.now,
    required this.onTap,
    required this.onFriendTap,
  });

  final FriendActivity activity;
  final String? coverUrl;
  final DateTime now;
  final VoidCallback onTap;
  final VoidCallback onFriendTap;

  static const double _coverWidth = 74;
  static const double _coverHeight = 112;
  static const double _avatarSize = 22;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final appColors = AppColors.of(context);
    final s = S.of(context);

    final statusRole = appColors.statusOf(activity.status);
    final statusLabel = friendStatusLabel(activity, s);
    final progressLabel = friendCompactProgressLabel(activity, s);
    final date = activity.date;
    final timeText = date != null ? hubAgo(date.toLocal(), strings: s, now: now) : null;

    return Material(
      color: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onFriendTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TitleCover(
                url: coverUrl,
                category: activity.category,
                width: _coverWidth,
                height: _coverHeight,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Semantics(
                      button: true,
                      label: s.Mff_Open_Profile(activity.friend),
                      child: InkWell(
                        onTap: onFriendTap,
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          child: Row(
                            children: [
                              _FriendAvatar(
                                url: activity.friendImageUrl,
                                size: _avatarSize,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  activity.friend,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: scheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        activity.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w600,
                          height: 1.18,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        if (statusLabel.isNotEmpty)
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: statusRole?.container ?? scheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                statusLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: statusRole?.onContainer ?? scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        if (statusLabel.isNotEmpty && progressLabel != null)
                          const SizedBox(width: 6),
                        if (progressLabel != null)
                          Flexible(
                            child: Text(
                              progressLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (timeText != null)
                      Text(
                        timeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TitleCover extends StatelessWidget {
  const _TitleCover({
    required this.url,
    required this.category,
    required this.width,
    required this.height,
  });

  final String? url;
  final String category;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(10);
    Widget fallback(BuildContext _) => Container(
          width: width,
          height: height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: radius,
          ),
          child: Icon(
            category == 'manga' ? Icons.menu_book_rounded : Icons.movie_outlined,
            size: 24,
            color: scheme.onSurfaceVariant,
          ),
        );

    return AppImage(
      url: url,
      width: width,
      height: height,
      fit: BoxFit.cover,
      borderRadius: radius,
      placeholderColor: scheme.surfaceContainerHighest,
      errorWidget: fallback,
    );
  }
}

class _FriendAvatar extends StatelessWidget {
  const _FriendAvatar({required this.url, required this.size});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(size / 2);
    Widget fallback(BuildContext _) => Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.person_outline,
            size: size * 0.62,
            color: scheme.onSecondaryContainer,
          ),
        );

    return AppImage(
      url: url,
      width: size,
      height: size,
      fit: BoxFit.cover,
      borderRadius: radius,
      placeholderColor: scheme.surfaceContainerHighest,
      errorWidget: fallback,
    );
  }
}
