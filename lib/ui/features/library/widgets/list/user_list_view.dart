import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/data/cache/dub_info.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/capabilities/entry_patch.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/use_cases/list_mutation_bridge.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/shell/home_screen.dart' show ShellBackInterceptorScope;
import 'package:mywatchlist/ui/core/haptics/app_haptics.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/ui/core/widgets/common/category_toggle.dart';
import 'package:mywatchlist/ui/core/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/ui/core/widgets/common/scroll_chrome.dart';
import 'package:mywatchlist/ui/core/widgets/common/smooth_collapse.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/mal_user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/bulk/list_bulk.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/cards/entry_parts.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_query.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_view_store.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_session.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/rapid_step_controller.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_controller.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_tab.dart';

const double _searchRowHeight = 52;

/// The user's anime / manga list of one tracker (DailyAL user page, list
/// part): category switch, status tabs with counts, search in the list,
/// sort / filter / display sheet, grid and list layouts, custom cards, pull to
/// refresh, pagination and quick edit.
///
/// Tracker-agnostic: everything tracker-specific comes from [adapter]. The
/// page around it gives the app bar title through [titleBuilder], which
/// receives the category switch to place in it.
class UserListView extends StatefulWidget {
  final UserListAdapter adapter;
  final Widget Function(BuildContext context, Widget categorySwitch) titleBuilder;
  final Widget Function(BuildContext context, Widget categorySwitch, List<Widget> actions)?
      headerBuilder;
  final ListViewStore store;
  final ListStatusCache? cache;

  /// Keeps the loaded tabs for the session ([ListSession.instance] on the user's own list
  /// pages); null loads them on every opening.
  final ListSession? session;

  /// The categories the tracker has, in switch order. With a single one (Simkl has no manga)
  /// the Anime/Manga switch is not built: [titleBuilder] receives an empty widget and the list
  /// always opens on that category, whatever the "default category" preference says.
  final List<String> categories;

  /// The name of a category in the switch; null = Anime / Manga.
  final String Function(String category)? categoryLabel;

  /// False inside a page that already has its own app bar (the Simkl app's catalogue tabs):
  /// the list keeps only its search, sort and status rows.
  final bool showToolbar;

  const UserListView({
    super.key,
    required this.adapter,
    required this.titleBuilder,
    this.headerBuilder,
    this.store = const ListViewStore(),
    this.cache,
    this.session,
    this.categories = const ['anime', 'manga'],
    this.categoryLabel,
    this.showToolbar = true,
  }) : assert(categories.length > 0);

  @override
  State<UserListView> createState() => _UserListViewState();
}

class _UserListViewState extends State<UserListView> with TickerProviderStateMixin {
  late TabController _tabs = TabController(length: _statuses.length, vsync: this);
  late final ListStatusCache _cache = widget.cache ?? ListStatusCache.instance;
  final Map<String, ListViewSettings> _settings = {};
  final Map<String, Map<ListEntryStatus?, UserListTabController>> _controllers = {};
  final Map<String, Map<ListEntryStatus, int>?> _counts = {};
  final Set<String> _countsAsked = {};
  final ValueNotifier<Set<int>> _busy = ValueNotifier(const {});
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollChromeController _scrollChrome = ScrollChromeController();
  ValueNotifier<bool>? _shellNav;
  Timer? _searchDebounce;
  bool _ready = false;
  String _category = 'anime';
  ListPlace _place = const ListPlace();

  /// Titles picked to change or remove at once (MAL lists).
  final ListSelection _selection = ListSelection();
  VoidCallback? _unregisterBack;
  ShellBackInterceptorScope? _backScope;

  /// Selection mode exists for the user's own MAL list (the writes are MAL's).
  bool get _canSelect => _adapter is MalUserListAdapter && (_adapter as MalUserListAdapter).isSelf;

  UserListAdapter get _adapter => widget.adapter;

  /// The status tabs of the shown category (a Simkl movie is never watched or on hold).
  List<ListEntryStatus?> get _statuses => _adapter.statusTabs(_category);

  /// Shows [category] on its tab [index], with a new tab controller when its tabs differ.
  void _showCategory(String category, int Function(String category) index) {
    final before = _statuses;
    _category = category;
    if (!listEquals(before, _statuses)) {
      _tabs.removeListener(_onTabChanged);
      _tabs.dispose();
      _tabs = TabController(length: _statuses.length, vsync: this)..addListener(_onTabChanged);
    }
    _tabs.index = index(category);
  }

  /// Where [status] sits in the tabs, the "All" tab when it has none.
  int _indexOf(ListEntryStatus? status) => status == null ? 0 : _statuses.indexOf(status).clamp(0, _statuses.length);
  /// Watched in episodes (anime, and Simkl's shows and movies), not read.
  bool get _isAnime => _category != 'manga';
  ListViewSettings get _current => _settings[_category] ?? ListViewStore.defaults(_category);

  @override
  void initState() {
    super.initState();
    _scrollChrome.addListener(_syncShellNav);
    _tabs.addListener(_onTabChanged);
    DubInfo.instance.addListener(_onDubChanged);
    _cache.addListener(_onCacheChanged);
    _init();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shellNav = ShellNavVisibilityScope.maybeOf(context);
    final backScope = ShellBackInterceptorScope.maybeOf(context);
    if (!identical(backScope, _backScope)) {
      _unregisterBack?.call();
      _unregisterBack = null;
      _backScope = backScope;
      if (backScope != null) {
        _unregisterBack = backScope.register(_handleBack);
      }
    }
  }

  bool _handleBack() {
    if (!_selection.active) return false;
    _selection.stop();
    return true;
  }

  void _syncShellNav() {
    final nav = _shellNav;
    if (nav != null && nav.value != _scrollChrome.visible) {
      nav.value = _scrollChrome.visible;
    }
  }

  /// Drops any entries deleted from outside My List (e.g. Details, Home, Search)
  /// from mounted tab controllers immediately so removed titles never linger.
  void _onCacheChanged() {
    if (!mounted || !_ready) return;
    for (final entry in _controllers.entries) {
      final category = entry.key;
      final removedIds = _cache.removedIdsOf(
        category: category,
        tracker: _adapter.tracker,
      );
      if (removedIds.isEmpty) continue;
      var droppedAny = false;
      for (final controller in entry.value.values) {
        final before = controller.loaded.length;
        for (final id in removedIds) {
          controller.removeEntry(id);
        }
        if (controller.loaded.length != before) droppedAny = true;
      }
      if (droppedAny) {
        for (final id in removedIds) {
          widget.session?.removeById(_countsKey(category), id);
        }
        unawaited(_reloadCounts(category));
      }
    }
  }

  /// The dub setting was turned off: the dub filter of every category is cleared for good
  /// (the other filters stay), so turning the setting on again starts without it.
  void _onDubChanged() {
    if (!_ready || DubInfo.instance.enabled) return;
    if (_dropDubFilters()) setState(() {});
  }

  /// Clears the dub facet of each saved category filter while the dub setting is off;
  /// true when something changed.
  bool _dropDubFilters() {
    if (DubInfo.instance.enabled) return false;
    var changed = false;
    final visible = _statuses.isEmpty ? null : _statuses[_tabs.index];
    for (final category in _settings.keys.toList()) {
      final value = _settings[category]!;
      final filter = value.filter;
      if (!filter.included.containsKey(ListFacetKeys.dub) &&
          !filter.excluded.containsKey(ListFacetKeys.dub)) {
        continue;
      }
      final next = value.copyWith(filter: filter.clearFacet(ListFacetKeys.dub));
      _settings[category] = next;
      widget.store.writeView(_adapter.tracker, category, next);
      for (final entry in (_controllers[category] ?? const {}).entries) {
        entry.value.updateSettings(next, visible: category == _category && entry.key == visible);
      }
      changed = true;
    }
    return changed;
  }

  Future<void> _init() async {
    _cache.ensureLoaded();
    _cache.bindOwner(_adapter.tracker, _adapter.owner);
    final tracker = _adapter.tracker;
    final results = await Future.wait([
      for (final c in widget.categories) widget.store.readView(tracker, c),
    ]);
    final place = await widget.store.readPlace(tracker);
    if (!mounted) return;
    final prefs = Preferences.list;
    for (var i = 0; i < widget.categories.length; i++) {
      _settings[widget.categories[i]] = results[i];
    }
    // The dub setting may have been turned off while the list was closed.
    _dropDubFilters();
    _place = place;
    final wanted = switch (prefs.defaultCategory) {
      ListCategory.anime => 'anime',
      ListCategory.manga => 'manga',
      ListCategory.none => place.category,
    };
    _showCategory(widget.categories.contains(wanted) ? wanted : widget.categories.first, _initialTab);
    setState(() => _ready = true);
    _loadCounts(_category);
  }

  /// Tab of [category] at opening: the preference when set, else the last one.
  int _initialTab(String category) {
    final prefs = Preferences.list;
    final forced = category == 'manga' ? prefs.defaultMangaTab : prefs.defaultAnimeTab;
    final value = forced != ListPreferences.noDefaultTab ? forced : _place.tabs[category];
    if (value == null || value == 'all') return 0;
    final status = ListEntryStatus.fromMal(value) ??
        ListEntryStatus.values.where((s) => s.name == value).firstOrNull;
    return _indexOf(status);
  }

  void _onTabChanged() {
    if (_tabs.indexIsChanging) return;
    _searchFocus.unfocus();
    _scrollChrome.show();
    // The picks belong to the tab they were made in.
    _selection.stop();
    final status = _statuses[_tabs.index];
    _controllerFor(_category, status).activate();
    _place = _place.copyWith(tabCategory: _category, tab: status?.name ?? 'all');
    widget.store.writePlace(_adapter.tracker, _place);
  }

  UserListTabController _controllerFor(String category, ListEntryStatus? status) {
    final map = _controllers.putIfAbsent(category, () => {});
    return map.putIfAbsent(
      status,
      () => UserListTabController(
        adapter: _adapter,
        category: category,
        status: status,
        settings: _settings[category] ?? ListViewStore.defaults(category),
        query: _search.text,
        cache: _cache,
        session: widget.session,
        // Only a tracker that lists its changes: the others read the tab again.
        catchUp: widget.session == null || _adapter.changesSort(category) == null
            ? null
            : () => _catchUp(category),
      ),
    );
  }

  final Map<String, Future<bool>> _catchUps = {};

  /// Brings the kept tabs and counts of [category] up to date from what changed on the
  /// tracker since the last check (an entry dropped from a TV app moves to Dropped): one
  /// small request, shared by the tabs restored at once. False when the tracker could not
  /// tell; the tabs then read the list again.
  Future<bool> _catchUp(String category) {
    final running = _catchUps[category];
    if (running != null) return running;
    final future = _runCatchUp(category);
    _catchUps[category] = future;
    future.whenComplete(() {
      if (identical(_catchUps[category], future)) _catchUps.remove(category);
    });
    return future;
  }

  Future<bool> _runCatchUp(String category) async {
    final session = widget.session;
    if (session == null) return false;
    final listKey = _countsKey(category);
    final since = session.mark(listKey);
    if (since == null) return false;
    final changes = await _adapter.changedSince(category, since);
    if (changes == null || !mounted) return false;
    DateTime? newest;
    var moved = false;
    // Oldest first: the newest change ends on top of the tabs.
    for (final entry in changes.reversed) {
      final at = entry.updatedAt;
      if (at != null && (newest == null || at.isAfter(newest))) newest = at;
      // Read before the tabs were (between the mark and the load): nothing to change.
      if (session.knows(listKey, entry)) continue;
      moved = true;
      // The counts are read again below: the status an entry had is not always known (an
      // edit made on its detail page already changed the status cache).
      _applyChange(entry, moveCount: false);
      session.patch(listKey, entry);
    }
    session.checked(listKey, DateTime.now(), newest: newest);
    if (moved) await _reloadCounts(category);
    return true;
  }

  Future<void> _reloadCounts(String category) async {
    final counts = await _adapter.statusCounts(category);
    if (!mounted || counts == null) return;
    widget.session?.writeCounts(_countsKey(category), counts, DateTime.now(), loaded: true);
    setState(() => _counts[category] = counts);
  }

  String _countsKey(String category) => ListSession.listKeyOf(_adapter.tracker, _adapter.owner, category);

  Future<void> _loadCounts(String category) async {
    if (!_countsAsked.add(category)) return;
    final session = widget.session;
    session?.follow(_cache);
    final key = _countsKey(category);
    final kept = session?.countsOf(key, DateTime.now(),
        follows: _adapter.changesSort(category) != null);
    if (kept != null) {
      setState(() => _counts[category] = kept.counts);
      // Counts kept before a change made elsewhere: the tracker's changes correct them.
      if (!kept.stale || await _catchUp(category)) return;
      if (!mounted) return;
    } else if (session != null) {
      final diskCounts = await session.readDiskCounts(key);
      if (!mounted) return;
      if (diskCounts != null) {
        setState(() => _counts[category] = diskCounts);
      }
    }
    final counts = await _adapter.statusCounts(category);
    if (!mounted) return;
    if (counts != null) {
      session?.writeCounts(key, counts, DateTime.now(), loaded: true);
      setState(() => _counts[category] = counts);
    }
  }

  void _changeCategory(String category) {
    if (category == _category) return;
    _searchFocus.unfocus();
    setState(() => _showCategory(category, _initialTabAfterSwitch));
    _place = _place.copyWith(category: category);
    widget.store.writePlace(_adapter.tracker, _place);
    _loadCounts(category);
    _applyQuery();
  }

  int _initialTabAfterSwitch(String category) {
    final saved = _place.tabs[category];
    if (saved == null || saved == 'all') return 0;
    final status = ListEntryStatus.values.where((s) => s.name == saved).firstOrNull;
    return _indexOf(status);
  }

  void _applySettings(ListViewSettings value) {
    _settings[_category] = value;
    widget.store.writeView(_adapter.tracker, _category, value);
    final visible = _statuses[_tabs.index];
    for (final entry in (_controllers[_category] ?? const {}).entries) {
      entry.value.updateSettings(value, visible: entry.key == visible);
    }
    setState(() {});
  }

  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), _applyQuery);
    setState(() {});
  }

  void _applyQuery() {
    final visible = _statuses[_tabs.index];
    for (final entry in (_controllers[_category] ?? const {}).entries) {
      entry.value.updateQuery(_search.text, visible: entry.key == visible);
    }
  }

  void _clearFilters() {
    if (_search.text.isNotEmpty) {
      _search.clear();
      _applyQuery();
      setState(() {});
    }
    if (!_current.filter.isEmpty) _applySettings(_current.copyWith(filter: ListFilter.none));
  }

  Future<void> _openSheet(ListSortFilterTab tab) async {
    _searchFocus.unfocus();
    final visible = _controllerFor(_category, _statuses[_tabs.index]);
    final result = await showListSortFilterSheet(
      context,
      settings: _current.copyWith(filter: activeListFilter(_current.filter)),
      initialTab: tab,
      options: ListSortFilterOptions(
        sorts: _adapter.sortOptions(_category),
        facets: facetsFor(visible.loaded, isAnime: _isAnime),
        matchCount: (f) => filterEntries(visible.loaded, f, query: _search.text).length,
        hasMorePages: visible.hasMore,
      ),
    );
    if (result != null && mounted && result != _current) _applySettings(result);
  }

  // Entry actions -----------------------------------------------------------

  late final EntryActions _actions = EntryActions(
    onOpen: (e) => _adapter.open(context, e),
    onEdit: _edit,
    onStep: _step,
    canStep: _adapter.canStep,
    busy: _busy,
  );

  late final RapidStepController _stepper = RapidStepController(
    onCommit: (confirmed, delta) => _adapter.step(confirmed, delta),
    onOptimistic: (optimistic, {required old}) {
      if (mounted) _applyChange(optimistic, old: old);
    },
    onCommitted: (saved, {required old}) async {
      if (!mounted) return;
      _applyChange(saved, old: old);
      unawaited(
        ListMutationBridge.mirrorAfterPrimaryWrite(
          activeTracker: _adapter.tracker,
          kind: MediaKind.fromCategory(saved.category),
          siteId: '${saved.id}',
          patch: EntryPatch(
            status: saved.status?.malValue(isAnime: saved.isAnime),
            progress: saved.progress,
          ),
        ),
      );
      final followed = await _adapter.afterStep(context, saved, before: old);
      if (followed != null && mounted) _applyChange(followed, old: saved);
    },
    onRollback: (reverted, {required from}) {
      if (mounted) _applyChange(reverted, old: from);
    },
    onError: (e) {
      if (!mounted) return;
      final expired = _adapter.isSessionExpired(e);
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(expired
              ? S.current.UserList_Session_Expired
              : S.current.Upv2_Update_Progress_Failed),
          action: expired
              ? SnackBarAction(
                  label: S.current.UserList_Sign_In_Again,
                  onPressed: () => _adapter.signInAgain(context))
              : null,
        ));
    },
  );

  Future<void> _edit(ListEntryView entry) async {
    final result = await _adapter.edit(context, entry);
    if (!mounted) {
      if (result is ListEditUpdated) result.commit?.ignore();
      if (result is ListEditRemoved) result.commit?.ignore();
      return;
    }
    switch (result) {
      case ListEditUpdated(entry: final saved, commit: final commit):
        _stepper.clearEntry(entry.id);
        _applyChange(saved, old: entry);
        if (_adapter.tracker != AccountType.myanimelist) {
          AppHaptics.success();
          unawaited(
            ListMutationBridge.mirrorAfterPrimaryWrite(
              activeTracker: _adapter.tracker,
              kind: MediaKind.fromCategory(saved.category),
              siteId: '${saved.id}',
              patch: EntryPatch(
                status: saved.status?.malValue(isAnime: saved.isAnime),
                score: saved.score > 0 ? saved.score.toDouble() : null,
                progress: saved.progress,
                volumes: saved.isAnime ? null : saved.progressVolumes,
              ),
            ),
          );
        }
        if (commit != null) {
          unawaited(commit.then((confirmed) {
            if (!mounted) return;
            _applyChange(confirmed, old: saved);
          }).catchError((Object _) {
            if (!mounted) return;
            _applyChange(entry, old: saved);
          }));
        }
      case ListEditRemoved(commit: final commit):
        _stepper.clearEntry(entry.id);
        _removeEverywhere(entry);
        if (_adapter.tracker != AccountType.myanimelist) {
          AppHaptics.warning();
          unawaited(
            ListMutationBridge.mirrorAfterPrimaryWrite(
              activeTracker: _adapter.tracker,
              kind: MediaKind.fromCategory(entry.category),
              siteId: '${entry.id}',
              patch: EntryPatch.empty,
              isDelete: true,
            ),
          );
        }
        if (commit != null) {
          unawaited(commit.catchError((Object _) {
            if (!mounted) return;
            _applyChange(entry);
          }));
        }
      case ListEditUnchanged():
        break;
    }
  }

  void _step(ListEntryView entry, int delta) {
    AppHaptics.light();
    _stepper.step(entry, delta);
  }

  /// [moveCount] false: the caller reads the counts again.
  void _applyChange(ListEntryView entry, {ListEntryView? old, bool moveCount = true}) {
    final category = entry.category;
    final status = entry.status;
    if (status != null) {
      _cache.put(
        entry.id,
        CachedListStatus(
          status: status.malValue(isAnime: entry.isAnime),
          score: entry.score,
          progress: entry.progress,
          repeating: entry.repeating,
        ),
        category: category,
        tracker: _adapter.tracker,
      );
    }
    // After the cache: the snapshots the tabs keep then already count this edit.
    for (final c in (_controllers[category] ?? const {}).values) {
      c.applyChange(entry);
    }
    if (moveCount) _moveCount(category, old?.effectiveTabStatus, entry.effectiveTabStatus);
  }

  void _removeEverywhere(ListEntryView entry) {
    _cache.remove(entry.id, category: entry.category, tracker: _adapter.tracker);
    widget.session?.removeById(_countsKey(entry.category), entry.id);
    for (final c in (_controllers[entry.category] ?? const {}).values) {
      c.removeEntry(entry.id);
    }
    _moveCount(entry.category, entry.effectiveTabStatus, null);
  }

  void _moveCount(String category, ListEntryStatus? from, ListEntryStatus? to) {
    final counts = _counts[category];
    if (counts == null || from == to) return;
    final next = {...counts};
    if (from != null && (next[from] ?? 0) > 0) next[from] = next[from]! - 1;
    if (to != null) next[to] = (next[to] ?? 0) + 1;
    widget.session?.writeCounts(_countsKey(category), next, DateTime.now(), loaded: false);
    setState(() => _counts[category] = next);
  }

  @override
  void dispose() {
    _unregisterBack?.call();
    _unregisterBack = null;
    _scrollChrome.removeListener(_syncShellNav);
    _scrollChrome.dispose();
    if (_shellNav != null) _shellNav!.value = true;
    _cache.removeListener(_onCacheChanged);
    DubInfo.instance.removeListener(_onDubChanged);
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    _searchDebounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    _busy.dispose();
    _selection.dispose();
    _stepper.dispose();
    for (final map in _controllers.values) {
      for (final c in map.values) {
        c.dispose();
      }
    }
    super.dispose();
  }

  // Build -------------------------------------------------------------------

  EntryCardStyle _style(BuildContext context, {required bool showStatus}) {
    GeneralPreferences general;
    double scale;
    bool newComfortableGrid;
    try {
      general = context.select((PreferencesBloc b) => b.state.general);
      // The card size and grid A/B switch update immediately without restart.
      scale = context.select((PreferencesBloc b) => b.state.list.cardScale);
      newComfortableGrid =
          context.select((PreferencesBloc b) => b.state.list.newComfortableGrid);
    } on ProviderNotFoundException {
      general = Preferences.general;
      scale = Preferences.list.cardScale;
      newComfortableGrid = Preferences.list.newComfortableGrid;
    }
    return EntryCardStyle.fromPreferences(
      general,
      showStatus: showStatus,
      scale: scale,
      newComfortableGrid: newComfortableGrid,
    );
  }

  Widget _categorySwitch() {
    if (widget.categories.length < 2) return const SizedBox.shrink();
    return CategoryToggle<String>(
      style: CategoryToggleStyle.editorial,
      items: [
        for (final c in widget.categories)
          CategoryToggleItem(
            value: c,
            label: widget.categoryLabel?.call(c) ??
                (c == 'anime' ? S.current.UserList_Anime : S.current.UserList_Manga),
          ),
      ],
      selected: _category,
      onSelected: _changeCategory,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final headerBg = theme.appBarTheme.backgroundColor ?? theme.colorScheme.surface;
    final topInset = MediaQuery.paddingOf(context).top;
    final expandedHeaderHeight = topInset +
        (widget.showToolbar ? kToolbarHeight + 8 : 0) +
        _searchRowHeight +
        46 +
        1;
    final view = Stack(
      children: [
        Positioned.fill(
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (_searchFocus.hasFocus && n is UserScrollNotification) {
                _searchFocus.unfocus();
              }
              return _scrollChrome.handleNotification(n);
            },
            child: !_ready
                ? const SizedBox.shrink()
                : TabBarView(
                    key: ValueKey('tabs-$_category'),
                    controller: _tabs,
                    children: [
                      for (final status in _statuses)
                        _tab(context, status, topPadding: expandedHeaderHeight),
                    ],
                  ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Material(
            color: headerBg,
            child: SafeArea(
              bottom: false,
              child: ListenableBuilder(
                listenable: _scrollChrome,
                builder: (context, _) {
                  final showChrome = _scrollChrome.visible;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.showToolbar)
                        SmoothCollapse(
                          expanded: showChrome,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          child: SizedBox(
                            height: kToolbarHeight + 8,
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: widget.headerBuilder != null
                                  ? widget.headerBuilder!(
                                      context,
                                      _categorySwitch(),
                                      _ready ? _headerActions(theme) : const [],
                                    )
                                  : widget.titleBuilder(context, _categorySwitch()),
                            ),
                          ),
                        ),
                      // Searchbar + Filter and Status tabs stay pinned; only the top navigation collapses.
                      if (_ready)
                        SizedBox(height: _searchRowHeight, child: _searchRow(theme))
                      else
                        const SizedBox(height: _searchRowHeight),
                      // Status tabs stay pinned while scrolling down.
                      _ready ? _tabBar() : const SizedBox(height: 46),
                      Divider(
                        height: 1,
                        thickness: 0.5,
                        color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
    if (!_canSelect) return view;
    final body = Stack(
      children: [
        view,
        ListenableBuilder(
          listenable: _selection,
          builder: (context, _) => _selection.active
              ? PositionedDirectional(start: 0, end: 0, bottom: 0, child: _bulkBar(context))
              : const SizedBox.shrink(),
        ),
      ],
    );
    // When hosted inside HomeScreen's ShellBackScope, _handleBack intercepts
    // predictive back cleanly before ShellBackScope switches back to Home.
    // Outside ShellBackScope (standalone route), use a local PopScope.
    if (_backScope != null) return body;
    return ListenableBuilder(
      listenable: _selection,
      builder: (context, child) => PopScope(
        canPop: !_selection.active,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _selection.active) _selection.stop();
        },
        child: child!,
      ),
      child: body,
    );
  }

  Widget _tab(BuildContext context, ListEntryStatus? status, {double topPadding = 0}) {
    final settings = _current;
    final display = settings.display;
    return UserListTab(
      key: PageStorageKey('tab-$_category-${status?.name ?? 'all'}'),
      controller: _controllerFor(_category, status),
      adapter: _adapter,
      display: display,
      actions: _actions,
      style: _style(context, showStatus: status == null),
      onClearFilters: _clearFilters,
      selection: _canSelect ? _selection : null,
      topPadding: topPadding,
    );
  }

  /// The entries of the tab on screen.
  List<ListEntryView> get _shownEntries => _controllerFor(_category, _statuses[_tabs.index]).entries;

  List<ListEntryView> _picked() => [for (final e in _shownEntries) if (_selection.contains(e.id)) e];

  Widget _bulkBar(BuildContext context) {
    final s = S.of(context);
    final picked = _picked();
    return BulkActionBar(
      selection: _selection,
      shown: [for (final e in _shownEntries) e.id],
      actions: [
        BulkAction(
          icon: Icons.edit_outlined,
          label: s.Bulk_Edit,
          onPressed: picked.isEmpty ? null : () => _bulkEdit(picked),
        ),
        BulkAction(
          icon: Icons.delete_outline_rounded,
          label: s.Bulk_Remove,
          destructive: true,
          onPressed: picked.isEmpty ? null : () => _bulkRemove(picked),
        ),
      ],
    );
  }

  Future<void> _bulkEdit(List<ListEntryView> picked) async {
    final edit = await showBulkEditSheet(
      context,
      entries: picked,
      isAnime: _isAnime,
    );
    if (edit == null || edit.isEmpty || !mounted) return;
    final writer = MalBulkWriter(cache: _cache);
    await runBulkWithProgress(
      context,
      total: picked.length,
      work: (onProgress) => writer.applyEdit(
        picked,
        edit,
        onProgress: onProgress,
        onSaved: (old, saved) {
          if (mounted) _applyChange(saved, old: old);
        },
      ),
    );
    if (mounted) _selection.stop();
  }

  Future<void> _bulkRemove(List<ListEntryView> picked) async {
    if (!await confirmBulkRemove(context, picked.length) || !mounted) return;
    final writer = MalBulkWriter(cache: _cache);
    await runBulkWithProgress(
      context,
      total: picked.length,
      work: (onProgress) => writer.remove(
        picked,
        onProgress: onProgress,
        onRemoved: (e) {
          if (mounted) _removeEverywhere(e);
        },
      ),
    );
    if (mounted) _selection.stop();
  }

  Widget _tabBar() {
    return SizedBox(
      height: 46,
      child: TabBar(
        controller: _tabs,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        tabs: [
          for (final status in _statuses)
            Tab(
              child: _TabLabel(
                key: ValueKey('label-$_category-${status?.name ?? 'all'}'),
                controller: _controllerFor(_category, status),
                label: status == null
                    ? S.current.UserList_All
                    : _adapter.statusLabel(status, isAnime: _isAnime),
                countFromProfile: _profileCount(status),
              ),
            ),
        ],
      ),
    );
  }

  int? _profileCount(ListEntryStatus? status) {
    final counts = _counts[_category];
    if (counts == null) return null;
    if (status == null) return counts.values.fold<int>(0, (a, b) => a + b);
    return counts[status];
  }

  List<Widget> _headerActions(ThemeData theme) => [
        if (_canSelect) _selectTitlesButton(theme),
      ];

  Widget _selectTitlesButton(ThemeData theme) => ListenableBuilder(
        listenable: _selection,
        builder: (context, _) => IconButton(
          tooltip: S.current.Bulk_Select,
          isSelected: _selection.active,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 42, height: 44),
          padding: EdgeInsets.zero,
          icon: const Icon(Icons.checklist_rounded, size: 22.5),
          selectedIcon: Icon(
            Icons.checklist_rounded,
            size: 22.5,
            color: theme.colorScheme.primary,
          ),
          onPressed: () => _selection.active ? _selection.stop() : _selection.start(),
        ),
      );

  Widget _filtersButton(ThemeData theme) {
    final filterCount = activeListFilter(_current.filter).activeCount;
    return IconButton(
      tooltip: S.current.UserList_Filter,
      onPressed: () => _openSheet(ListSortFilterTab.filter),
      icon: Badge(
        isLabelVisible: filterCount > 0,
        label: Text('$filterCount'),
        child: Icon(filterCount > 0 ? Icons.filter_alt_rounded : Icons.filter_alt_outlined),
      ),
    );
  }

  Widget _searchRow(ThemeData theme) {
    final scheme = theme.colorScheme;
    final showInlineSelect = widget.headerBuilder == null && _canSelect;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 42,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  Tooltip(
                    message: S.current.UserList_Search_In_List,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _searchFocus.requestFocus(),
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(start: 14, end: 8),
                        child: Icon(
                          Icons.search_rounded,
                          size: 20,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('search'),
                      controller: _search,
                      focusNode: _searchFocus,
                      onChanged: _onSearchChanged,
                      onTapOutside: (_) => _searchFocus.unfocus(),
                      textInputAction: TextInputAction.search,
                      style: theme.textTheme.bodyMedium,
                      decoration: InputDecoration(
                        hintText: S.current.UserList_Search_In_List,
                        hintStyle: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  if (_search.text.isNotEmpty)
                    IconButton(
                      tooltip: S.current.UserList_Close_Search,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                      icon: Icon(Icons.close_rounded, size: 18, color: scheme.onSurfaceVariant),
                      onPressed: () {
                        _search.clear();
                        _applyQuery();
                        setState(() {});
                      },
                    )
                  else
                    const SizedBox(width: 12),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          if (showInlineSelect) _selectTitlesButton(theme),
          _filtersButton(theme),
        ],
      ),
    );
  }
}

/// "Watching · 12": follows its tab's controller for the exact count.
class _TabLabel extends StatelessWidget {
  final UserListTabController controller;
  final String label;
  final int? countFromProfile;

  const _TabLabel({
    super.key,
    required this.controller,
    required this.label,
    required this.countFromProfile,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final filtered =
            !activeListFilter(controller.settings.filter).isEmpty || controller.query.trim().isNotEmpty;
        final int? count = filtered
            ? (controller.hasMore || !controller.isStarted ? null : controller.entries.length)
            : (controller.totalCount ?? countFromProfile);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            if (count != null) ...[
              const SizedBox(width: 6),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: const BorderRadius.all(Radius.circular(10)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  child: Text('$count', style: Theme.of(context).textTheme.labelSmall),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
