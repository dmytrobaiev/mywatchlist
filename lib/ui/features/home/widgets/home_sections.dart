import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/data/cache/cachemanager.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/domain/models/enums.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/library/views/mal/mal_user_page.dart';
import 'package:mywatchlist/ui/features/social/views/forum/forum_topics_screen.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_forum_api.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_user.dart';
import 'package:mywatchlist/data/services/api/MAL/models/forum/forum_topics_data.dart';
import 'package:mywatchlist/data/services/user/MAL/mal_home_page_preferences.dart';
import 'package:mywatchlist/data/services/user/accounts/account_bloc.dart';
import 'package:mywatchlist/data/services/user/accounts/active_tracker_session.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/ui/core/shell/home_screen.dart' show HomeShell, HomeTab;
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:mywatchlist/ui/core/widgets/common/list_sort_filter.dart' show SortDirection;
import 'package:mywatchlist/ui/features/library/widgets/anilist/anilist_user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/kitsu/kitsu_user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_query.dart' show ListSortKeys;
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/simkl/simkl_user_list_adapter.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/contentlistwidget.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/section_header.dart';
import 'package:mywatchlist/ui/features/social/widgets/forum/forum_common.dart';
import 'package:mywatchlist/ui/features/social/widgets/forum/forum_topic_widget.dart';
import 'package:mywatchlist/ui/core/widgets/loading/loadingcard.dart';

/// Answers of the home sections kept in [QueryCache], so coming back to the home
/// (or a rebuild) shows them at once. Cleared by a pull to refresh.
class HomeSectionCache {
  HomeSectionCache._();

  static String _scoped(String key) => 'home:$key';

  /// The kept answer for [key] when it is younger than [maxAge].
  static T? fresh<T>(String key, Duration maxAge) =>
      QueryCache.instance.peek<T>(_scoped(key), maxAge: maxAge);

  static void put(String key, Object data) => QueryCache.instance.putMemory<Object>(
        _scoped(key),
        data,
        staleAfter: const Duration(hours: 1),
        expireAfter: const Duration(hours: 24),
        tags: const <String>{'home'},
      );

  static void clear() => QueryCache.instance.invalidateByTag('home');

  /// Drops every entry whose key starts with [prefix] (one scope, e.g. user-list sections).
  static void clearPrefix(String prefix) =>
      QueryCache.instance.invalidatePrefix(_scoped(prefix));
}

/// The anime of one season for a home row, most members first like DailyAL (MAL's
/// `anime_score` sort of the seasonal endpoint is not a score order: it put Black Clover and
/// Doraemon (2005) ahead of One Piece, Detective Conan and Steel Ball Run). Kept on disk: with
/// [preferCache] a copy younger than [maxAge] is served without a request, and when the request
/// fails a copy of the last 7 days is shown before giving up.
Future<List<Anime>> loadHomeSeasonRow({
  required SeasonType season,
  required int year,
  required int limit,
  required Duration maxAge,
  bool preferCache = true,
  Future<List<Anime>> Function()? fetch,
  CacheManager? cache,
}) async {
  final store = cache ?? CacheManager.instance;
  final key = homeSeasonCacheKey(season, year, limit);
  if (preferCache) {
    final cached = await store.getCachedAnimeList(key, maxAge.inSeconds);
    if (cached != null && cached.isNotEmpty) return cached;
  }
  try {
    final items = await (fetch ??
        () => MalApi.getAnimeSeasonal(season, year,
            sortType: SortType.AnimeNumListUsers, limit: limit))();
    await store.cacheAnimeList(key, items);
    return items;
  } catch (_) {
    final fallback = await store.getCachedAnimeList(key, const Duration(days: 7).inSeconds);
    if (fallback != null && fallback.isNotEmpty) return fallback;
    rethrow;
  }
}

/// Disk cache key of a home season row ("members" marks the sort, so the rows cached with the
/// old score sort are never read back).
String homeSeasonCacheKey(SeasonType season, int year, int limit) =>
    'homeSeason-members:${season.name}:$year@$limit';

/// Loads [load] once (or reads the in-memory answer), shows [loading] meanwhile, an error state
/// with a "Try again" button when it fails and [builder] with the data otherwise. A new
/// [refresh] value reloads from the network and keeps the old data on screen until the new
/// answer comes.
class HomeAsync<T extends Object> extends StatefulWidget {
  final String cacheKey;
  final Duration maxAge;
  final int refresh;
  final Future<T> Function() load;
  final Widget loading;
  final Widget Function(BuildContext context, T data) builder;

  const HomeAsync({
    super.key,
    required this.cacheKey,
    required this.maxAge,
    required this.load,
    required this.loading,
    required this.builder,
    this.refresh = 0,
  });

  @override
  State<HomeAsync<T>> createState() => _HomeAsyncState<T>();
}

class _HomeAsyncState<T extends Object> extends State<HomeAsync<T>> {
  T? _data;
  bool _failed = false;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _start(force: false);
  }

  @override
  void didUpdateWidget(covariant HomeAsync<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cacheKey != widget.cacheKey) {
      _data = null;
      _start(force: false);
    } else if (oldWidget.refresh != widget.refresh) {
      _start(force: true);
    }
  }

  Future<void> _start({required bool force}) async {
    final cached = force ? null : HomeSectionCache.fresh<T>(widget.cacheKey, widget.maxAge);
    if (cached != null) {
      _data = cached;
      _failed = false;
      return;
    }
    final token = ++_token;
    final key = widget.cacheKey; // the widget may point to another key when the answer comes
    if (_failed) setState(() => _failed = false);
    try {
      final data = await widget.load();
      HomeSectionCache.put(key, data);
      if (!mounted || token != _token) return;
      setState(() {
        _data = data;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() => _failed = _data == null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data != null) return widget.builder(context, data);
    if (_failed) {
      return HomeMessage(
        icon: Icons.cloud_off_outlined,
        text: S.current.Hw_Section_Failed,
        actionLabel: S.current.Hw_Retry,
        onAction: () => _start(force: true),
      );
    }
    return widget.loading;
  }
}

/// A compact state card of a home section (empty, signed out, failed) with an optional action.
class HomeMessage extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  const HomeMessage({
    super.key,
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(icon, size: 40, color: scheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

/// The user's own MyAnimeList list (one category, optionally one status) as a row of cards, most
/// recently updated first. Signed out, it explains what is missing and opens the accounts.
class HomeUserListSection extends StatefulWidget {
  final HomeSectionPreference section;
  final double cardWidth;
  final double cardHeight;
  final int refresh;

  /// Prefix of every cache key of the per-account sections.
  static const String cachePrefix = 'userlist:';

  const HomeUserListSection({
    super.key,
    required this.section,
    required this.cardWidth,
    required this.cardHeight,
    this.refresh = 0,
  });

  /// Cache key of a user-list section: keyed by tracker and account so one account never
  /// reads another account's list.
  static String cacheKeyFor({
    required AccountType tracker,
    required String? accountId,
    required String category,
    required String? status,
    required int itemCount,
  }) =>
      '$cachePrefix${tracker.name}:${accountId ?? ''}:$category:${status ?? 'all'}:$itemCount';

  /// The part of an [AccountLoaded] that decides whose list is shown.
  static String accountSignature(AccountLoaded state) => [
        state.selectedAccountType.name,
        for (final a in state.availableAccounts)
          '${a.typeAcc.name}=${a.name}/${a.needsReLogin}',
      ].join('|');

  @override
  State<HomeUserListSection> createState() => _HomeUserListSectionState();
}

class _HomeUserListSectionState extends State<HomeUserListSection> {
  StreamSubscription<AccountState>? _sub;
  AccountBloc? _bloc;
  String? _signature;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    AccountBloc? bloc;
    try {
      bloc = BlocProvider.of<AccountBloc>(context, listen: false);
    } catch (_) {
      bloc = null; // no AccountBloc above (e.g. isolated widget): nothing to follow.
    }
    if (identical(bloc, _bloc)) return;
    _sub?.cancel();
    _bloc = bloc;
    final current = bloc?.state;
    _signature = current is AccountLoaded ? HomeUserListSection.accountSignature(current) : null;
    _sub = bloc?.stream.listen(_onAccountState);
  }

  void _onAccountState(AccountState state) {
    if (state is! AccountLoaded) return;
    final signature = HomeUserListSection.accountSignature(state);
    if (signature == _signature) return;
    _signature = signature;
    // The account changed: forget every per-account answer and rebuild so the new key loads.
    HomeSectionCache.clearPrefix(HomeUserListSection.cachePrefix);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  AccountType _activeMainTracker() {
    final active = ActiveTrackerSession.current.active;
    if (active != AccountType.none && UserManager.instance.isAuthenticated(active)) {
      return active;
    }
    final authed = UserManager.instance.authenticatedTrackers
        .where((t) => t != AccountType.none)
        .firstOrNull;
    return authed ?? AccountType.none;
  }

  Future<List<Anime>> _loadForTracker(
    AccountType tracker, {
    required String category,
    required String? status,
  }) async {
    if (tracker == AccountType.myanimelist) {
      return MalUser.getMyContentList(
        category: category,
        status: status,
        limit: widget.section.itemCount,
        sortType: 'list_updated_at',
      );
    }
    // Simkl has no manga category: gracefully return empty for manga rows.
    if (tracker == AccountType.simkl && category == 'manga') {
      return const <Anime>[];
    }
    final UserListAdapter adapter = switch (tracker) {
      AccountType.anilist => AnilistUserListAdapter(),
      AccountType.kitsu => KitsuUserListAdapter(),
      AccountType.simkl => SimklUserListAdapter(),
      _ => throw StateError('Unsupported tracker: $tracker'),
    };
    final page = await adapter.fetch(
      category: category,
      status: ListEntryStatus.fromMal(status),
      offset: 0,
      limit: widget.section.itemCount,
      apiSort: adapter.apiSort(category, ListSortKeys.updated, SortDirection.descending),
    );
    return [
      for (final e in page.entries.take(widget.section.itemCount))
        Anime(
          id: e.malId ?? e.id,
          title: e.title,
          imageUrl: e.largeImageUrl ?? e.imageUrl ?? '',
          score: e.meanScore ?? 0,
          members: e.members ?? 0,
          mediaType: e.mediaType,
          numEpisodes: e.total,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: widget.section.getDisplayTitle(),
            onTap: () {
              final shell = HomeShell.maybeOf(context);
              if (shell != null) {
                shell.selectTab(HomeTab.userList);
              } else {
                AppRoutes.openUserList(context, const MalUserPage());
              }
            },
          ),
          ListenableBuilder(
            listenable: UserManager.instance,
            builder: (context, _) {
              final tracker = _activeMainTracker();
              if (tracker == AccountType.none) {
                return HomeMessage(
                  icon: Icons.person_outline_rounded,
                  text: S.current.Hw_Sign_In_List,
                  actionLabel: S.current.Acc_Connect_Tracker,
                  onAction: () => AppRoutes.openManageAccounts(context),
                );
              }
              return _loaded(context, tracker);
            },
          ),
        ],
      ),
    );
  }

  Widget _loaded(BuildContext context, AccountType tracker) {
    final category = widget.section.userCategory;
    final status = widget.section.userStatus;
    final accountName = UserManager.instance.getUserByTracker(tracker)?.username;
    return HomeAsync<List<Anime>>(
      cacheKey: HomeUserListSection.cacheKeyFor(
        tracker: tracker,
        accountId: accountName,
        category: category,
        status: status,
        itemCount: widget.section.itemCount,
      ),
      maxAge: Duration(hours: widget.section.cacheDurationHours),
      refresh: widget.refresh,
      load: () => _loadForTracker(tracker, category: category, status: status),
      loading: loadingCardList(
        containerHeight: widget.cardHeight,
        height: widget.cardHeight,
        width: widget.cardWidth,
        itemCount: widget.section.itemCount,
        listPadding: const EdgeInsets.all(8),
      ),
      builder: (context, items) {
        if (items.isEmpty) {
          return HomeMessage(icon: Icons.inbox_outlined, text: S.current.Hw_Empty_List);
        }
        return ContentListWidget(
          category: category,
          items: items,
          height: widget.cardHeight,
          padding: const EdgeInsets.all(8),
          tileWidth: widget.cardWidth,
          tileHeight: widget.cardHeight,
        );
      },
    );
  }
}

/// The latest topics of the MyAnimeList forum (one board or sub-board, or the whole forum).
class HomeForumSection extends StatelessWidget {
  final HomeSectionPreference section;
  final int refresh;

  /// Topics shown at most; the header opens the full board.
  static const int maxTopics = 6;

  const HomeForumSection({super.key, required this.section, this.refresh = 0});

  Future<List<ForumTopicsData>> _load() async {
    final result = await MalForumApi().getForumTopics(
      boardId: section.boardId,
      subboardId: section.subboardId,
      limit: maxTopics + 2,
      fromHtml: true,
    );
    // null = the request failed: the section shows its error state with "Try again".
    if (result == null) throw StateError('forum topics unavailable');
    return result.data ?? const [];
  }

  @override
  Widget build(BuildContext context) {
    final title = section.getDisplayTitle();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: title,
            onTap: () => AppRoutes.push<void>(
              context,
              ForumTopicsScreen(
                boardId: section.boardId,
                subBoardId: section.subboardId,
                title: title,
              ),
            ),
          ),
          HomeAsync<List<ForumTopicsData>>(
            cacheKey: 'forum:${section.boardId}:${section.subboardId}',
            maxAge: Duration(hours: section.cacheDurationHours),
            refresh: refresh,
            load: _load,
            loading: const ForumSkeleton(count: 3),
            builder: (context, topics) {
              final shown = topics.take(maxTopics).toList();
              if (shown.isEmpty) {
                return HomeMessage(
                    icon: Icons.forum_outlined, text: S.current.Fc_Topics_Empty_Title);
              }
              return Column(
                children: [for (final topic in shown) ForumTopicWidget(topic: topic)],
              );
            },
          ),
        ],
      ),
    );
  }
}
