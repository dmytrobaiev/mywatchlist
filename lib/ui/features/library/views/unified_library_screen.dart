import 'package:flutter/material.dart';
import 'package:mywatchlist/data/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:mywatchlist/ui/core/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/homeappbar.dart';
import 'package:mywatchlist/ui/features/library/widgets/anilist/anilist_user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/kitsu/kitsu_user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_session.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/mal_user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_view.dart';
import 'package:mywatchlist/ui/features/library/widgets/simkl/simkl_user_list_adapter.dart';

/// Composite [UserListAdapter] that routes `anime` / `manga` to the user's
/// chosen **Main List** adapter (`MAL`, `AniList`, `Kitsu`, or `Simkl`) and
/// seamlessly routes `tv` (`TV Shows`) and `movie` (`Movies`) to Simkl whenever
/// Simkl is connected as a secondary source.
class UnifiedUserListAdapter extends UserListAdapter {
  UnifiedUserListAdapter({
    required this.primary,
    this.simklSecondary,
  });

  final UserListAdapter primary;
  final UserListAdapter? simklSecondary;

  UserListAdapter _forCategory(String category) {
    if ((category == 'tv' || category == 'movie') && simklSecondary != null) {
      return simklSecondary!;
    }
    return primary;
  }

  UserListAdapter _forEntry(ListEntryView entry) => _forCategory(entry.category);

  @override
  AccountType get tracker => primary.tracker;

  @override
  String? get owner => primary.owner;

  @override
  int get maxPageSize => primary.maxPageSize;

  @override
  bool get fillsEpisodeLength => primary.fillsEpisodeLength;

  @override
  List<ListSortOption> sortOptions(String category) =>
      _forCategory(category).sortOptions(category);

  @override
  String? apiSort(String category, String sortKey, SortDirection direction) =>
      _forCategory(category).apiSort(category, sortKey, direction);

  @override
  Future<ListPage> fetch({
    required String category,
    required ListEntryStatus? status,
    required int offset,
    required int limit,
    String? apiSort,
  }) =>
      _forCategory(category).fetch(
        category: category,
        status: status,
        offset: offset,
        limit: limit,
        apiSort: apiSort,
      );

  @override
  String? changesSort(String category) =>
      _forCategory(category).changesSort(category);

  @override
  List<ListEntryStatus?> statusTabs(String category) =>
      _forCategory(category).statusTabs(category);

  @override
  Future<Map<ListEntryStatus, int>?> statusCounts(String category) =>
      _forCategory(category).statusCounts(category);

  @override
  void open(BuildContext context, ListEntryView entry) =>
      _forEntry(entry).open(context, entry);

  @override
  Future<ListEditResult> edit(BuildContext context, ListEntryView entry) =>
      _forEntry(entry).edit(context, entry);

  @override
  bool canStep(ListEntryView entry) => _forEntry(entry).canStep(entry);

  @override
  Future<ListEntryView> step(ListEntryView entry, int delta) =>
      _forEntry(entry).step(entry, delta);

  @override
  Future<ListEntryView?> afterStep(
    BuildContext context,
    ListEntryView saved, {
    required ListEntryView before,
  }) =>
      _forEntry(saved).afterStep(context, saved, before: before);

  @override
  bool isSessionExpired(Object error) => primary.isSessionExpired(error);

  @override
  Future<void> signInAgain(BuildContext context) => primary.signInAgain(context);
}

/// True Catalogue.moe-style single unified Library screen inside [UnifiedAppShell].
///
/// Always renders the shared [UserListView] backed by the active **Main List**
/// tracker (`MyAnimeList`, `AniList`, `Kitsu`, or `Simkl`). When Simkl is
/// connected alongside MAL/AniList/Kitsu, adds `TV Shows` and `Movies` right
/// into the same editorial category toggle!
class UnifiedLibraryScreen extends StatefulWidget {
  const UnifiedLibraryScreen({
    super.key,
    required this.tracker,
    this.simklConnectedOverride,
    this.categoriesBuilderOverride,
  });

  final AccountType tracker;
  final bool? simklConnectedOverride;

  /// Optional test hook returning a lightweight widget with the computed categories.
  final Widget Function(BuildContext context, List<String> categories)?
      categoriesBuilderOverride;

  /// Computes the unified Library categories for [mainTracker] and Simkl state.
  static List<String> categoriesFor({
    required AccountType mainTracker,
    required bool simklConnected,
  }) {
    if (mainTracker == AccountType.simkl) {
      return const ['tv', 'anime', 'movie'];
    }
    return [
      'anime',
      'manga',
      if (simklConnected) ...const ['tv', 'movie'],
    ];
  }

  static String categoryLabel(String category) => switch (category) {
        'tv' => S.current.Skm_Shows,
        'movie' => S.current.Skm_Movies,
        'manga' => S.current.UserList_Manga,
        _ => S.current.UserList_Anime,
      };

  @override
  State<UnifiedLibraryScreen> createState() => _UnifiedLibraryScreenState();
}

class _UnifiedLibraryScreenState extends State<UnifiedLibraryScreen> {
  final MalUserListAdapter _mal = MalUserListAdapter();
  final AnilistUserListAdapter _anilist = AnilistUserListAdapter();
  final KitsuUserListAdapter _kitsu = KitsuUserListAdapter();
  final SimklUserListAdapter _simkl = SimklUserListAdapter(
    schedule: () => SimklDiscoverService.instance.calendar(),
  );

  UserListAdapter _primaryFor(AccountType tracker) => switch (tracker) {
        AccountType.anilist => _anilist,
        AccountType.kitsu => _kitsu,
        AccountType.simkl => _simkl,
        _ => _mal,
      };

  Widget _header(
    BuildContext context,
    Widget categorySwitch, [
    List<Widget> actions = const [],
  ]) =>
      AppBarHome(
        titleWidget: categorySwitch,
        showAvatar: false,
        showSearch: false,
        showBookmarks: false,
        showCalendar: false,
        showNotifications: false,
        showSettings: false,
        trailingActions: actions,
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListenableBuilder(
        listenable: UserManager.instance,
        builder: (context, _) {
          final users = UserManager.instance;
          final main = widget.tracker;
          final simklConnected = widget.simklConnectedOverride ??
              (users.isAuthenticated(AccountType.simkl) ||
                  main == AccountType.simkl);
          final categories = UnifiedLibraryScreen.categoriesFor(
            mainTracker: main,
            simklConnected: simklConnected,
          );

          if (widget.categoriesBuilderOverride != null) {
            return widget.categoriesBuilderOverride!(context, categories);
          }

          final signedIn =
              main != AccountType.none && users.isAuthenticated(main);
          if (!signedIn) {
            final theme = Theme.of(context);
            return Column(
              children: [
                _header(context, const SizedBox.shrink()),
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.playlist_add_check_rounded,
                            size: 64,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            S.current.UserList_Sign_In_Title,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            S.current.UserList_Sign_In_Hint,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 24),
                          FilledButton.icon(
                            onPressed: () => AppRoutes.openManageAccounts(context),
                            icon: const Icon(Icons.login_rounded),
                            label: Text(S.current.UserList_Sign_In),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          }

          final primary = _primaryFor(main);
          final adapter = (main == AccountType.myanimelist && !simklConnected)
              ? primary // preserves _canSelect bulk selection on MAL-only
              : UnifiedUserListAdapter(
                  primary: primary,
                  simklSecondary:
                      (simklConnected && main != AccountType.simkl) ? _simkl : null,
                );
          final userKey = users.getUserByTracker(main)?.username ?? main.name;

          return UserListView(
            key: ValueKey('unified-lib-${main.name}-$userKey-${categories.join(",")}'),
            session: ListSession.instance,
            adapter: adapter,
            titleBuilder: _header,
            headerBuilder: _header,
            categories: categories,
            categoryLabel: UnifiedLibraryScreen.categoryLabel,
          );
        },
      ),
    );
  }
}
