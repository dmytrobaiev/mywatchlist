import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/profile/other_list_adapter.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_states.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart' show anilistErrorText;
import 'package:mywatchlist/widgets/common/category_toggle.dart';
import 'package:mywatchlist/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_look.dart' show ListEntryLookScope;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/list_query.dart';
import 'package:mywatchlist/widgets/user/list/list_view_store.dart';
import 'package:mywatchlist/widgets/user/list/user_list_controller.dart';
import 'package:mywatchlist/widgets/user/list/user_list_tab.dart'
    show listGridDelegate, listGridPadding;

const List<ListEntryStatus?> _statuses = [
  null,
  ListEntryStatus.current,
  ListEntryStatus.completed,
  ListEntryStatus.onHold,
  ListEntryStatus.dropped,
  ListEntryStatus.planned,
];

/// An AniList user's anime and manga list as a page of its own (from a link, a user row).
/// The body is [AnilistListSection], the Lists tab of the profile.
class AnilistOtherListPage extends StatelessWidget {
  final String username;
  final String initialCategory;

  /// Replaces the list source (tests).
  final AnilistOtherListSource? source;

  const AnilistOtherListPage({
    super.key,
    required this.username,
    this.initialCategory = 'anime',
    this.source,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(S.of(context).Alpp_List_Of(username))),
      body: AnilistListSection(
        username: username,
        initialCategory: initialCategory,
        source: source,
        storageKey: 'al_other_$username',
      ),
    );
  }
}

/// An AniList user's anime and manga list, read only, as MAL's List tab of a profile: the
/// Anime / Manga switch and the status chips over the same cards as My List, sort, filter
/// and display from the shared sheet, and "Compare with my list" (your score or "Not on
/// your list" on every card, narrowing to the titles you share or only they have). A card
/// opens the AniList title; nothing here writes to either list.
///
/// [inProfile]: it is a tab under the profile's pinned header (the overlap injector first).
/// [isSelf]: the signed-in user's own lists (no compare).
class AnilistListSection extends StatefulWidget {
  final String username;
  final String initialCategory;
  final bool inProfile;
  final bool isSelf;
  final String storageKey;

  /// Replaces the list source (tests).
  final AnilistOtherListSource? source;

  const AnilistListSection({
    super.key,
    required this.username,
    required this.storageKey,
    this.initialCategory = 'anime',
    this.inProfile = false,
    this.isSelf = false,
    this.source,
  });

  @override
  State<AnilistListSection> createState() => _AnilistListSectionState();
}

class _AnilistListSectionState extends State<AnilistListSection>
    with AutomaticKeepAliveClientMixin {
  late final AnilistOtherListSource _source =
      widget.source ?? AnilistOtherListSource(username: widget.username);
  late final AnilistReadOnlyListAdapter _adapter = AnilistReadOnlyListAdapter(source: _source);
  final ListStatusCache _cache = _DiscardingStatusCache();
  final Map<String, UserListTabController> _controllers = {};
  final Map<String, ListViewSettings> _settings = {};
  final ValueNotifier<Set<int>> _busy = ValueNotifier(const {});
  late final EntryActions _actions = EntryActions(
    onOpen: (e) => _adapter.open(context, e),
    onEdit: null,
    onStep: null,
    canStep: (_) => false,
    busy: _busy,
  );

  late String _category = widget.initialCategory == 'manga' ? 'manga' : 'anime';
  ListEntryStatus? _status;
  bool _compare = false;
  Map<int, AnilistMine> _mine = const {};
  Object? _compareError;

  bool get _isAnime => _category == 'anime';
  bool get _canCompare => _source.signedIn && !widget.isSelf;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _readDisplays();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _current.activate();
    });
  }

  /// The cards look like the viewer's own My List (display read, never written).
  Future<void> _readDisplays() async {
    const store = ListViewStore();
    for (final category in const ['anime', 'manga']) {
      final saved = await store.readView(AccountType.anilist, category);
      if (!mounted) return;
      _apply(category, _settingsOf(category).copyWith(display: saved.display));
    }
  }

  ListViewSettings _settingsOf(String category) =>
      _settings[category] ?? ListViewStore.defaults(category);

  UserListTabController _controllerFor(String category, ListEntryStatus? status) {
    return _controllers.putIfAbsent(
      '$category:${status?.name ?? 'all'}',
      () => UserListTabController(
        adapter: _adapter,
        category: category,
        status: status,
        settings: _settingsOf(category),
        cache: _cache,
      ),
    );
  }

  UserListTabController get _current => _controllerFor(_category, _status);

  void _select({String? category, ListEntryStatus? status, bool changeStatus = false}) {
    setState(() {
      if (category != null) _category = category;
      if (changeStatus) _status = status;
    });
    _current.activate();
    if (_compare) _loadMine();
  }

  void _apply(String category, ListViewSettings value) {
    _settings[category] = value;
    final visible = _controllerFor(_category, _status);
    for (final entry in _controllers.entries) {
      if (entry.key.startsWith('$category:')) {
        entry.value.updateSettings(value, visible: identical(entry.value, visible));
      }
    }
    setState(() {});
  }

  Future<void> _loadMine() async {
    final category = _category;
    try {
      final mine = await _source.mine(category);
      if (!mounted) return;
      setState(() {
        _mine = {..._mine, ...mine};
        _compareError = null;
      });
    } catch (e) {
      if (mounted) setState(() => _compareError = e);
    }
  }

  void _toggleCompare() {
    setState(() => _compare = !_compare);
    if (_compare) {
      _loadMine();
    } else {
      _setFilter(AnilistCompareFilter.all);
    }
  }

  void _setFilter(AnilistCompareFilter filter) {
    if (_adapter.compareFilter == filter) return;
    _adapter.compareFilter = filter;
    // The tabs hold what the old filter let through: start them again. The old controllers
    // are still listened to by this frame's builder, so they go once it is rebuilt.
    _dropControllers();
    _current.activate();
  }

  void _dropControllers() {
    final old = _controllers.values.toList();
    _controllers.clear();
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in old) {
        c.dispose();
      }
    });
  }

  /// Pull to refresh: the list is read again from AniList.
  Future<void> _refresh() async {
    try {
      await _source.all(_category, force: true);
    } catch (_) {
      // The tab shows the error of its own read.
    }
    if (!mounted) return;
    _dropControllers();
    _current.activate();
  }

  Future<void> _openSheet(ListSortFilterTab tab) async {
    final settings = _settingsOf(_category);
    final result = await showListSortFilterSheet(
      context,
      settings: settings,
      initialTab: tab,
      options: ListSortFilterOptions(
        sorts: _adapter.sortOptions(_category),
        facets: facetsFor(_current.loaded, isAnime: _isAnime),
        matchCount: (f) => filterEntries(_current.loaded, f).length,
        hasMorePages: _current.hasMore,
      ),
    );
    if (result != null && mounted && result != settings) _apply(_category, result);
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _busy.dispose();
    _cache.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final controller = _current;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => ListEntryLookScope(
        look: _compare ? AnilistCompareLook(_mine, base: _adapter) : _adapter,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: CustomScrollView(
            key: PageStorageKey<String>('${widget.storageKey}_$_category'),
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (widget.inProfile)
                SliverOverlapInjector(
                    handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context)),
              SliverToBoxAdapter(child: _header(context)),
              ..._body(context, controller),
              SliverToBoxAdapter(
                  child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final s = S.of(context);
    final cs = Theme.of(context).colorScheme;
    final settings = _settingsOf(_category);
    final filterCount = activeListFilter(settings.filter).activeCount;
    const compact = BoxConstraints.tightFor(width: 36, height: 36);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 52,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 12, end: 8),
            child: Row(
              children: [
                CategoryToggle<String>(
                  fontSize: 18,
                  spacing: 18,
                  items: [
                    CategoryToggleItem(value: 'anime', label: s.UserList_Anime),
                    CategoryToggleItem(value: 'manga', label: s.UserList_Manga),
                  ],
                  selected: _category,
                  onSelected: (v) => _select(category: v),
                ),
                const Spacer(),
                if (_canCompare) ...[
                  IconButton(
                    tooltip: s.Alpp_Compare,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: compact,
                    isSelected: _compare,
                    icon: const Icon(Icons.compare_arrows_rounded),
                    selectedIcon: Icon(Icons.compare_arrows_rounded, color: cs.primary),
                    onPressed: _toggleCompare,
                  ),
                  const SizedBox(width: 8),
                ],
                IconButton(
                  tooltip: s.UserList_Filter,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: compact,
                  onPressed: () => _openSheet(ListSortFilterTab.filter),
                  icon: Badge(
                    isLabelVisible: filterCount > 0,
                    label: Text('$filterCount'),
                    child: Icon(
                        filterCount > 0 ? Icons.filter_alt_rounded : Icons.filter_alt_outlined),
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            itemCount: _statuses.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final status = _statuses[i];
              final controller = _controllers['$_category:${status?.name ?? 'all'}'];
              final count = controller?.totalCount;
              final label = status?.label(isAnime: _isAnime) ?? s.UserList_All;
              return ChoiceChip(
                label: Text(count == null ? label : s.Pl_Count_Label(label, count)),
                selected: status == _status,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => _select(status: status, changeStatus: true),
              );
            },
          ),
        ),
        if (_compare)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                for (final (filter, icon, label) in [
                  (AnilistCompareFilter.all, Icons.list_rounded, s.Alpp_Compare_All),
                  (AnilistCompareFilter.onMine, Icons.person_rounded, s.Alpp_Compare_On_Mine),
                  (
                    AnilistCompareFilter.notOnMine,
                    Icons.person_off_outlined,
                    s.Alpp_Compare_Not_On_Mine
                  ),
                ])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      avatar: Icon(icon, size: 18),
                      label: Text(label),
                      selected: _adapter.compareFilter == filter,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => _setFilter(filter),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  List<Widget> _body(BuildContext context, UserListTabController c) {
    final s = S.of(context);
    final entries = c.entries;
    if (entries.isEmpty) {
      final error = c.error;
      final filtered = !activeListFilter(c.settings.filter).isEmpty;
      if (!c.isStarted || c.isLoading || (filtered && c.hasMore && error == null)) {
        return [anilistTabFill(AnilistProfileLoading(label: s.Prof_Loading))];
      }
      if (error != null) {
        return [
          anilistTabFill(AnilistProfileMessage(
            icon: Icons.cloud_off_outlined,
            title: anilistErrorText(error),
            actionLabel: s.Prof_Retry,
            onAction: c.refresh,
          )),
        ];
      }
      if (filtered) {
        return [
          anilistTabFill(AnilistProfileMessage(
            icon: Icons.filter_alt_off_outlined,
            title: s.UserList_No_Match,
            actionLabel: s.UserList_Clear_Filters,
            onAction: () =>
                _apply(_category, _settingsOf(_category).copyWith(filter: ListFilter.none)),
          )),
        ];
      }
      return [anilistTabFill(AnilistProfileMessage(icon: Icons.inbox_outlined, title: s.Pl_List_Empty))];
    }
    final now = DateTime.now();
    final display = c.settings.display;
    final style = EntryCardStyle.fromPreferences(
      Preferences.general,
      showStatus: _status == null,
      colorScoreByStatus: true,
    );
    final Widget list;
    if (display.isGrid) {
      list = SliverPadding(
        padding: listGridPadding(display.subType, top: 4),
        sliver: SliverGrid.builder(
          gridDelegate: listGridDelegate(
            display,
            textScaler: MediaQuery.textScalerOf(context),
            newComfortableGrid: style.newComfortableGrid,
          ),
          itemCount: entries.length,
          itemBuilder: (context, i) => EntryGridCard(
            key: ValueKey(entries[i].id),
            entry: entries[i],
            subType: display.subType,
            actions: _actions,
            style: style,
            now: now,
          ),
        ),
      );
    } else {
      final subType = display.subType;
      final locale = Localizations.localeOf(context).toString();
      list = SliverFixedExtentList.builder(
        itemExtent: listRowExtent(subType),
        itemCount: entries.length,
        itemBuilder: (context, i) => EntryListTile(
          key: ValueKey(entries[i].id),
          entry: entries[i],
          subType: subType,
          actions: _actions,
          style: style,
          now: now,
          locale: locale,
        ),
      );
    }
    return [
      if (_compareError != null)
        SliverToBoxAdapter(
          child: ListTile(
            leading: const Icon(Icons.cloud_off_outlined),
            title: Text(anilistErrorText(_compareError!)),
            trailing: TextButton(onPressed: _loadMine, child: Text(S.of(context).Prof_Retry)),
          ),
        ),
      const SliverToBoxAdapter(child: SizedBox(height: 4)),
      list,
      if (c.hasMore || c.loadMoreError != null) SliverToBoxAdapter(child: _Footer(controller: c)),
    ];
  }
}

/// End of the list: asks the next page when it nears the viewport, spinner meanwhile, retry
/// after an error.
class _Footer extends StatelessWidget {
  final UserListTabController controller;

  const _Footer({required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: TextButton.icon(
            onPressed: c.loadMore,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(S.of(context).UserList_Load_More_Failed),
          ),
        ),
      );
    }
    if (c.isPaged && !c.isLoadingMore) {
      WidgetsBinding.instance.addPostFrameCallback((_) => c.loadMore());
    }
    return const Padding(
      padding: EdgeInsets.all(20),
      child: Center(
        child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
      ),
    );
  }
}

/// A status cache that keeps nothing: another user's statuses must never replace the
/// signed-in user's badges.
class _DiscardingStatusCache extends ListStatusCache {
  @override
  void putAll(Map<int, CachedListStatus> values,
      {String category = 'anime', AccountType tracker = AccountType.myanimelist}) {}

  @override
  void replaceStatuses(Map<int, CachedListStatus> values,
      {required Set<String>? statuses,
      bool keepRepeating = false,
      String category = 'anime',
      AccountType tracker = AccountType.myanimelist}) {}
}
