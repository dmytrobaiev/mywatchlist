import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuRatingSystem;
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind;
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart' show KitsuSessionExpired;
import 'package:mywatchlist/services/api/Kitsu/kitsu_profile.dart';
import 'package:mywatchlist/user/base_user.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_user_list_adapter.dart' show kitsuStatusShortLabel;
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_rating.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_rows.dart' show kitsuStatusLabel;
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_states.dart';
import 'package:mywatchlist/widgets/common/category_toggle.dart';
import 'package:mywatchlist/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/list_query.dart';
import 'package:mywatchlist/widgets/user/list/list_view_store.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart';
import 'package:mywatchlist/widgets/user/list/user_list_controller.dart';
import 'package:mywatchlist/widgets/user/list/user_list_tab.dart' show listGridDelegate, listGridPadding;

const List<ListEntryStatus?> _statuses = [
  null,
  ListEntryStatus.current,
  ListEntryStatus.completed,
  ListEntryStatus.onHold,
  ListEntryStatus.dropped,
  ListEntryStatus.planned,
];

/// The viewer's own entry of a title, read next to another user's library to compare.
@immutable
class KitsuMine {
  final ListEntryStatus? status;

  /// `ratingTwenty`, 0 when unrated.
  final int twenty;
  final int progress;
  const KitsuMine(this.status, this.twenty, this.progress);
}

/// A Kitsu user's library, read only: the whole category in one request per 500 entries, kept
/// like the profile ([KitsuProfiles.libraryOf]). `mine` reads the viewer's own library the same
/// way (shared with every profile compared to it).
class KitsuOtherListSource {
  KitsuOtherListSource({
    required this.userId,
    this.isSelf = false,
    KitsuProfiles? profiles,
    bool? signedIn,
    Future<String> Function()? viewerId,
  })  : _profiles = profiles,
        _signedIn = signedIn,
        _viewerId = viewerId;

  final String userId;
  final bool isSelf;
  final KitsuProfiles? _profiles;
  final bool? _signedIn;
  final Future<String> Function()? _viewerId;

  KitsuProfiles get _api => _profiles ?? KitsuProfiles.instance;
  bool get signedIn => _signedIn ?? UserKitsuV2.instance.status == AuthStatus.AUTHENTICATED;

  final Map<String, KitsuProfileLibrary> _loaded = {};

  /// The exact rating (`ratingTwenty`) of [mediaId] on that user's library, null when unrated.
  int? ratingOf(String category, int mediaId) => _loaded[category]?.ratings[mediaId];

  /// Every entry of [category] (`anime` | `manga`).
  Future<List<ListEntryView>> all(String category, {bool force = false}) async {
    final library = await _api.libraryOf(userId, category, auth: isSelf, force: force);
    _loaded[category] = library;
    return library.entries;
  }

  /// Entries per status: Kitsu's own counts, else counted from the entries.
  Future<Map<ListEntryStatus, int>> counts(String category) async {
    final library = await _api.libraryOf(userId, category, auth: isSelf);
    if (library.statusCounts != null) return library.statusCounts!;
    final out = {for (final s in ListEntryStatus.values) s: 0};
    for (final e in library.entries) {
      if (e.status != null) out[e.status!] = out[e.status!]! + 1;
    }
    return out;
  }

  /// The viewer's own entries of [category], by Kitsu media id (empty when signed out).
  Future<Map<int, KitsuMine>> mine(String category) async {
    if (!signedIn) return const {};
    final me = await (_viewerId ?? _api.library.userId)();
    final library = await _api.libraryOf(me, category, auth: true);
    return {
      for (final e in library.entries) e.id: KitsuMine(e.status, library.ratings[e.id] ?? 0, e.progress),
    };
  }
}

/// How the compare mode narrows the list.
enum KitsuCompareFilter { all, onMine, notOnMine }

/// The rating [twenty] (2-20) in the viewer's rating system, as the list cards show a score.
ListScoreText? kitsuRatingScore(int? twenty) {
  if (twenty == null || twenty <= 0) return null;
  final system = KitsuRating.current;
  return ListScoreText(
    KitsuRating.text(twenty, system),
    icon: switch (system) {
      KitsuRatingSystem.simple => KitsuRating.simpleIcon(KitsuRating.simpleIndex(twenty)),
      KitsuRatingSystem.regular => Icons.star_rounded,
      KitsuRatingSystem.advanced => null,
    },
    spoken: KitsuRating.spoken(twenty, system),
  );
}

/// [KitsuOtherListSource] for the shared list widgets, read only: a row opens the Kitsu title,
/// nothing edits the user's library, there is no quick +1.
class KitsuReadOnlyListAdapter extends UserListAdapter {
  KitsuReadOnlyListAdapter({required this.source});

  final KitsuOtherListSource source;

  /// Narrows [fetch] to titles on / not on the viewer's list (set by the section, which then
  /// reloads its tabs).
  KitsuCompareFilter compareFilter = KitsuCompareFilter.all;

  @override
  AccountType get tracker => AccountType.kitsu;

  @override
  String? get owner => source.userId;

  @override
  int get maxPageSize => 1000;

  /// The shared sorts without the MAL-only ones (priority, number of scorers).
  @override
  List<ListSortOption> sortOptions(String category) => [
        for (final o in standardSortOptions(isAnime: category == 'anime'))
          if (o.key != ListSortKeys.priority && o.key != ListSortKeys.scorers) o,
      ];

  @override
  String? apiSort(String category, String sortKey, SortDirection direction) => null;

  @override
  String statusShortLabel(ListEntryStatus status, {required bool isAnime}) =>
      kitsuStatusShortLabel(status, isAnime: isAnime);

  @override
  String statusLabel(ListEntryStatus status, {required bool isAnime}) =>
      kitsuStatusLabel(status, isAnime: isAnime);

  /// That user's rating, in the viewer's rating system.
  @override
  ListScoreText? userScore(ListEntryView entry) => kitsuRatingScore(source.ratingOf(entry.category, entry.id));

  /// The community score as Kitsu writes it: a percentage.
  @override
  ListScoreText? meanScore(ListEntryView entry) {
    final mean = entry.meanScore;
    if (mean == null || mean <= 0) return null;
    final percent = NumberFormat.percentPattern(Intl.getCurrentLocale()).format(mean / 10);
    return ListScoreText(percent, icon: Icons.favorite_rounded, spoken: S.current.Tlh_Community_Approval(percent));
  }

  @override
  Future<ListPage> fetch({
    required String category,
    required ListEntryStatus? status,
    required int offset,
    required int limit,
    String? apiSort,
  }) async {
    var all = await source.all(category);
    if (compareFilter != KitsuCompareFilter.all) {
      final mine = await source.mine(category);
      all = [
        for (final e in all)
          if (mine.containsKey(e.id) == (compareFilter == KitsuCompareFilter.onMine)) e,
      ];
    }
    final inStatus = status == null ? all : [for (final e in all) if (e.status == status) e];
    final from = offset.clamp(0, inStatus.length);
    final end = (offset + limit).clamp(0, inStatus.length);
    return ListPage(inStatus.sublist(from, end), hasMore: end < inStatus.length);
  }

  @override
  Future<Map<ListEntryStatus, int>?> statusCounts(String category) async {
    try {
      return await source.counts(category);
    } catch (_) {
      return null;
    }
  }

  @override
  void open(BuildContext context, ListEntryView entry) => openKitsuTitle(
        context,
        kind: entry.isAnime ? KitsuMediaKind.anime : KitsuMediaKind.manga,
        id: '${entry.id}',
        title: entry.title,
        posterUrl: entry.largeImageUrl ?? entry.imageUrl,
      );

  @override
  Future<ListEditResult> edit(BuildContext context, ListEntryView entry) async => const ListEditUnchanged();

  @override
  bool isSessionExpired(Object error) => error is KitsuSessionExpired;

  @override
  Future<void> signInAgain(BuildContext context) => AppRoutes.signInAgain(context, AccountType.kitsu);
}

/// The cards of the compare mode: each title shows the viewer's own rating (or progress) as a
/// badge, or "Not on your list".
class KitsuCompareLook extends ListEntryLook {
  final Map<int, KitsuMine> mine;

  /// The look of the list the cards belong to (its ratings and community percentage).
  final ListEntryLook? base;

  const KitsuCompareLook(this.mine, {this.base});

  @override
  String statusLabel(ListEntryStatus status, {required bool isAnime}) =>
      base?.statusLabel(status, isAnime: isAnime) ?? super.statusLabel(status, isAnime: isAnime);

  @override
  String statusShortLabel(ListEntryStatus status, {required bool isAnime}) =>
      base?.statusShortLabel(status, isAnime: isAnime) ?? super.statusShortLabel(status, isAnime: isAnime);

  @override
  ListScoreText? userScore(ListEntryView entry) => base?.userScore(entry) ?? super.userScore(entry);

  @override
  ListScoreText? meanScore(ListEntryView entry) => base?.meanScore(entry) ?? super.meanScore(entry);

  @override
  List<ListCardBadge> cardBadges(ListEntryView entry) {
    final s = S.current;
    final own = mine[entry.id];
    if (own == null) {
      return [ListCardBadge(icon: Icons.person_off_outlined, label: '-', detail: s.Alpp_Not_On_Your_List)];
    }
    final label = own.twenty > 0 ? KitsuRating.text(own.twenty, KitsuRating.current) : '${own.progress}';
    return [
      ListCardBadge(
        icon: Icons.person_outline,
        label: label,
        detail: own.twenty > 0 ? s.Alpp_Your_Score(label) : s.Alpp_Your_Progress(own.progress),
      ),
    ];
  }
}

/// A Kitsu user's anime and manga library, read only, as MAL's List tab of a profile: the
/// Anime / Manga switch and the status chips over the same cards as My List, sort, filter and
/// display from the shared sheet, and "Compare with my list" (your rating or "Not on your list"
/// on every card, narrowing to the titles you share or only they have). A card opens the Kitsu
/// title; nothing here writes to either library.
///
/// [inProfile]: it is a tab under the profile's pinned header (the overlap injector first).
/// [isSelf]: the signed-in user's own library (no compare).
class KitsuListSection extends StatefulWidget {
  final String userId;
  final String initialCategory;
  final bool inProfile;
  final bool isSelf;
  final String storageKey;

  /// Replaces the list source (tests).
  final KitsuOtherListSource? source;

  const KitsuListSection({
    super.key,
    required this.userId,
    required this.storageKey,
    this.initialCategory = 'anime',
    this.inProfile = false,
    this.isSelf = false,
    this.source,
  });

  @override
  State<KitsuListSection> createState() => _KitsuListSectionState();
}

class _KitsuListSectionState extends State<KitsuListSection> with AutomaticKeepAliveClientMixin {
  late final KitsuOtherListSource _source =
      widget.source ?? KitsuOtherListSource(userId: widget.userId, isSelf: widget.isSelf);
  late final KitsuReadOnlyListAdapter _adapter = KitsuReadOnlyListAdapter(source: _source);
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
  Map<int, KitsuMine> _mine = const {};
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
      final saved = await store.readView(AccountType.kitsu, category);
      if (!mounted) return;
      _apply(category, _settingsOf(category).copyWith(display: saved.display));
    }
  }

  ListViewSettings _settingsOf(String category) => _settings[category] ?? ListViewStore.defaults(category);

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
      _setFilter(KitsuCompareFilter.all);
    }
  }

  void _setFilter(KitsuCompareFilter filter) {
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

  /// Pull to refresh: the library is read again from Kitsu.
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
        look: _compare ? KitsuCompareLook(_mine, base: _adapter) : _adapter,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: CustomScrollView(
            key: PageStorageKey<String>('${widget.storageKey}_$_category'),
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (widget.inProfile)
                SliverOverlapInjector(handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context)),
              SliverToBoxAdapter(child: _header(context)),
              ..._body(context, controller),
              SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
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
                    child: Icon(filterCount > 0 ? Icons.filter_alt_rounded : Icons.filter_alt_outlined),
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
              final label = status == null ? s.UserList_All : kitsuStatusLabel(status, isAnime: _isAnime);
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
                  (KitsuCompareFilter.all, Icons.list_rounded, s.Alpp_Compare_All),
                  (KitsuCompareFilter.onMine, Icons.person_rounded, s.Alpp_Compare_On_Mine),
                  (KitsuCompareFilter.notOnMine, Icons.person_off_outlined, s.Alpp_Compare_Not_On_Mine),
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
        return [kitsuTabFill(KitsuProfileLoading(label: s.Prof_Loading))];
      }
      if (error != null) {
        return [
          kitsuTabFill(KitsuProfileMessage(
            icon: Icons.cloud_off_outlined,
            title: s.Prof_Error_Title,
            body: s.Prof_Error_Body,
            actionLabel: s.Prof_Retry,
            onAction: c.refresh,
          )),
        ];
      }
      if (filtered) {
        return [
          kitsuTabFill(KitsuProfileMessage(
            icon: Icons.filter_alt_off_outlined,
            title: s.UserList_No_Match,
            actionLabel: s.UserList_Clear_Filters,
            onAction: () => _apply(_category, _settingsOf(_category).copyWith(filter: ListFilter.none)),
          )),
        ];
      }
      return [kitsuTabFill(KitsuProfileMessage(icon: Icons.inbox_outlined, title: s.Pl_List_Empty))];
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
            title: Text(s.Prof_Error_Body),
            trailing: TextButton(onPressed: _loadMine, child: Text(s.Prof_Retry)),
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
