import 'package:flutter/foundation.dart';
import 'package:mywatchlist/cache/dub_info.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/list_query.dart';
import 'package:mywatchlist/widgets/user/list/list_session.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart';

/// Entries of one status tab of one list (anime or manga), with paging.
///
/// Two modes:
/// * paged: the tracker sorts ([UserListAdapter.apiSort] is not null), no
///   filter and no search — pages of [pageSize] are loaded as the user scrolls
///   (infinite pagination);
/// * whole list: any other sort, a filter or a search — every page is loaded,
///   then filtered and sorted on the device.
///
/// Screen state, created and disposed by `UserListView`; app-wide state stays
/// in the BLoCs and the status cache.
class UserListTabController extends ChangeNotifier {
  UserListTabController({
    required this.adapter,
    required this.category,
    required this.status,
    required ListViewSettings settings,
    String query = '',
    this.pageSize = 300,
    ListStatusCache? cache,
    this.session,
    this.catchUp,
    DateTime Function()? clock,
  })  : _settings = settings,
        _query = query,
        _cache = cache ?? ListStatusCache.instance,
        _clock = clock ?? DateTime.now {
    DubInfo.instance.addListener(_onDubChanged);
    session?.follow(_cache);
  }

  final UserListAdapter adapter;
  final String category;

  /// Null = every status ("All" tab).
  final ListEntryStatus? status;
  final int pageSize;

  /// Keeps what the tab loaded for the session (null: every opening reads the tracker).
  final ListSession? session;

  /// Brings the kept tabs of the list up to date from the tracker's changes (shared by the
  /// tabs, see `UserListView`); false when it could not, the tab then reads the tracker.
  final Future<bool> Function()? catchUp;
  final ListStatusCache _cache;
  final DateTime Function() _clock;

  ListViewSettings _settings;
  String _query;
  List<ListEntryView> _raw = const [];
  List<ListEntryView> _visible = const [];
  bool _started = false;
  bool _pendingReload = false;
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  Object? _error;
  Object? _moreError;
  int _generation = 0;
  bool _disposed = false;

  ListViewSettings get settings => _settings;
  String get query => _query;

  /// What the tab shows, filtered and sorted.
  List<ListEntryView> get entries => _visible;

  /// Every loaded entry of the status, before filter and search.
  List<ListEntryView> get loaded => _raw;
  bool get isStarted => _started;

  /// First load (or reload) in progress with nothing to show yet.
  bool get isLoading => _loading;
  bool get isLoadingMore => _loadingMore;
  bool get hasMore => _hasMore;

  /// Error of the last full load (nothing shown), or null.
  Object? get error => _error;

  /// Error of the last "next page" load (entries still shown), or null.
  Object? get loadMoreError => _moreError;

  /// Number of entries of the status when the whole status is loaded, else null.
  int? get totalCount => _started && !_loading && !_hasMore && _error == null ? _raw.length : null;

  String? get _apiSort => adapter.apiSort(category, _settings.sortKey, _settings.direction);

  bool _pagedFor(ListViewSettings s, String q) =>
      adapter.apiSort(category, s.sortKey, s.direction) != null &&
      activeListFilter(s.filter).isEmpty &&
      q.trim().isEmpty;

  bool get isPaged => _pagedFor(_settings, _query);

  /// Starts loading when the tab is first shown, or applies a reload asked
  /// while it was hidden.
  void activate() {
    if (!_started || _pendingReload) {
      _started = true;
      _pendingReload = false;
      if (!_restore()) refresh();
    }
  }

  /// Key of this tab in the [session]: a paged tab depends on the tracker's sort, a whole
  /// list does not (it is sorted and filtered here).
  String get _sessionKey => [
        adapter.tracker.name,
        adapter.owner ?? '',
        category,
        status?.name ?? 'all',
        isPaged ? 'paged:$_apiSort' : 'whole',
      ].join('|');

  DateTime? _loadedAt;

  String get _listKey => ListSession.listKeyOf(adapter.tracker, adapter.owner, category);

  /// Shows what the session kept for the tab, then brings it up to date in the background:
  /// from the tracker's changes ([catchUp]) when the last check is old or the status cache
  /// changed, by reading the tab again when it is older than [ListSession.reloadAfter]. False
  /// when there is nothing to show.
  bool _restore() {
    final s = session;
    final kept = s?.read(_sessionKey);
    if (s == null || kept == null) return false;
    _raw = kept.entries;
    _hasMore = kept.hasMore;
    _loadedAt = kept.loadedAt;
    _error = null;
    _recompute();
    _notify();
    final now = _clock();
    if (s.needsReload(kept, now)) {
      refresh(quiet: true);
    } else if (s.needsCheck(_listKey, kept, now, follows: catchUp != null)) {
      final check = catchUp;
      if (check == null) {
        refresh(quiet: true);
      } else {
        check().then((ok) {
          if (!ok && !_disposed) refresh(quiet: true);
        });
      }
    }
    return true;
  }

  void _keep() {
    final s = session;
    // A whole list half loaded is not kept: it would come back without its end.
    if (s == null || _error != null || _loadedAt == null || (!isPaged && _hasMore)) return;
    s.write(_sessionKey, entries: _raw, hasMore: _hasMore, loadedAt: _loadedAt!);
  }

  /// A pull to refresh: the adapter is told first ([UserListAdapter.pulledToRefresh]), so a
  /// tracker that keeps its list asks the tracker again, then the tab reloads.
  Future<void> pullToRefresh() {
    adapter.pulledToRefresh(category, status);
    return refresh();
  }

  /// Reloads from the first page. [quiet]: the entries stay on screen while it loads, a
  /// failure keeps them, and a paged tab keeps the pages already loaded after the new first one.
  Future<void> refresh({bool quiet = false}) async {
    _started = true;
    _pendingReload = false;
    final gen = ++_generation;
    final before = _raw;
    final hadMore = _hasMore;
    _loading = !quiet;
    if (!quiet) {
      _error = null;
      _moreError = null;
      _notify();
    }
    try {
      if (isPaged) {
        final page = await adapter.fetch(
            category: category, status: status, offset: 0, limit: pageSize, apiSort: _apiSort);
        if (gen != _generation) return;
        final more = page.hasMore && page.entries.isNotEmpty;
        if (quiet && before.length > page.entries.length && more) {
          final fresh = {for (final e in page.entries) e.id};
          _raw = List.unmodifiable([...page.entries, ...before.where((e) => !fresh.contains(e.id))]);
          _hasMore = hadMore;
        } else {
          _raw = List.unmodifiable(page.entries);
          _hasMore = more;
        }
      } else {
        await _loadAll(gen, quiet: quiet);
        if (gen != _generation) return;
      }
      _error = null;
      _loadedAt = _clock();
      DateTime? newest;
      for (final e in _raw) {
        final at = e.updatedAt;
        if (at != null && (newest == null || at.isAfter(newest))) newest = at;
      }
      session?.loaded(_listKey, _loadedAt!, newest: newest);
      _writeCache();
    } catch (e) {
      if (gen != _generation) return;
      if (!quiet) {
        _error = e;
        _raw = const [];
        _hasMore = true;
      }
    } finally {
      if (gen == _generation) {
        _loading = false;
        _recompute();
        _notify();
      }
    }
  }

  Future<void> _loadAll(int gen, {bool quiet = false}) async {
    final all = <ListEntryView>[];
    var offset = 0;
    while (true) {
      final page = await adapter.fetch(
        category: category,
        status: status,
        offset: offset,
        limit: adapter.maxPageSize,
        apiSort: null,
      );
      if (gen != _generation) return;
      all.addAll(page.entries);
      offset += page.entries.length;
      if (!page.hasMore || page.entries.isEmpty) break;
      // A quiet reload keeps the whole list on screen until the new one is complete.
      if (quiet) continue;
      // Show what is there while the next pages come.
      _raw = List.unmodifiable(all);
      _hasMore = true;
      _loading = false;
      _recompute();
      _notify();
    }
    _raw = List.unmodifiable(all);
    _hasMore = false;
  }

  /// Loads the next page (paged mode); called when the end of the list nears.
  Future<void> loadMore() async {
    if (!isPaged || !_hasMore || _loading || _loadingMore || _error != null) return;
    final gen = _generation;
    _loadingMore = true;
    _moreError = null;
    _notify();
    try {
      final page = await adapter.fetch(
          category: category,
          status: status,
          offset: _raw.length,
          limit: pageSize,
          apiSort: _apiSort);
      if (gen != _generation) return;
      final known = {for (final e in _raw) e.id};
      _raw = List.unmodifiable([..._raw, ...page.entries.where((e) => !known.contains(e.id))]);
      _hasMore = page.hasMore && page.entries.isNotEmpty;
      _writeCache(page: page.entries);
    } catch (e) {
      if (gen == _generation) _moreError = e;
    } finally {
      // Cleared even when a refresh replaced the list meanwhile, or no page would load again.
      _loadingMore = false;
      if (gen == _generation) _recompute();
      if (!_disposed) _notify();
    }
  }

  /// New sort, filter or display. [visible] = the tab is on screen (a reload
  /// it needs runs now; a hidden tab reloads when it is next shown).
  void updateSettings(ListViewSettings value, {bool visible = false}) {
    final old = _settings;
    _settings = value;
    if (old.sameQuery(value)) return;
    _requery(old, _query, visible: visible);
  }

  /// New search text.
  void updateQuery(String value, {bool visible = false}) {
    final old = _query;
    if (old == value) return;
    _query = value;
    _requery(_settings, old, visible: visible);
  }

  void _requery(ListViewSettings oldSettings, String oldQuery, {required bool visible}) {
    if (!_started) return;
    final wasPaged = _pagedFor(oldSettings, oldQuery);
    final oldApi = adapter.apiSort(category, oldSettings.sortKey, oldSettings.direction);
    final needsReload =
        _hasMore && (!isPaged || !wasPaged || oldApi != _apiSort);
    if (needsReload || _error != null) {
      if (visible) {
        refresh();
      } else {
        _pendingReload = true;
      }
      return;
    }
    _recompute();
    _notify();
  }

  /// Applies an entry saved elsewhere (edit sheet, +1): it moves in or out
  /// of this tab according to its status.
  void applyChange(ListEntryView entry) {
    if (!_started) return;
    final belongs = status == null || entry.effectiveTabStatus == status;
    final index = _raw.indexWhere((e) => e.id == entry.id);
    if (index < 0 && !belongs) return;
    final next = [..._raw];
    if (index >= 0) {
      if (belongs) {
        next[index] = entry;
      } else {
        next.removeAt(index);
      }
    } else {
      next.insert(0, entry);
    }
    _raw = List.unmodifiable(next);
    _recompute();
    _notify();
  }

  /// Applies what the status cache says about loaded entries that changed elsewhere (an
  /// episode marked from a calendar, a detail page or a notification): status, score and
  /// progress. No request; entries the cache agrees with are left as they are. True when a
  /// status changed (the tab counts are then out of date).
  bool followCache() {
    if (!_started || _raw.isEmpty) return false;
    final changed = <ListEntryView>[];
    for (final e in _raw) {
      final c = _cache.entryOf(e.id, category: category, tracker: adapter.tracker);
      if (c == null) continue;
      final status = ListEntryStatus.fromMal(c.status);
      if (status == null) continue;
      if (status == e.status && c.score == e.score && c.progress == e.progress) continue;
      changed.add(e.copyWith(status: status, score: c.score, progress: c.progress));
    }
    var moved = false;
    for (final e in changed) {
      if (_raw.firstWhere((r) => r.id == e.id).status != e.status) moved = true;
      applyChange(e);
    }
    return moved;
  }

  /// Removes [id] (deleted from the list).
  void removeEntry(int id) {
    if (!_started) return;
    final next = _raw.where((e) => e.id != id).toList();
    if (next.length == _raw.length) return;
    _raw = List.unmodifiable(next);
    _recompute();
    _notify();
  }

  void _recompute() {
    final filtered = filterEntries(_raw, _settings.filter,
        query: _query, now: _clock(), extraValues: adapter.facetValues);
    // A paged list keeps the tracker's order; a whole list is sorted here.
    _visible = isPaged && _hasMore
        ? List.unmodifiable(filtered)
        : List.unmodifiable(adapter.sortList(
            filtered, category, _settings.sortKey, _settings.direction, now: _clock()));
    if (!_loading) _keep();
  }

  void _writeCache({List<ListEntryView>? page}) {
    final source = page ?? _raw;
    final values = {
      for (final e in source)
        if (e.status != null)
          e.id: CachedListStatus(
            status: e.status!.malValue(isAnime: e.isAnime),
            score: e.score,
            progress: e.progress,
            repeating: e.repeating,
          ),
    };
    if (page == null && !_hasMore) {
      _cache.replaceStatuses(values,
          statuses: status == null ? null : {status!.malValue(isAnime: category == 'anime')},
          keepRepeating: status == ListEntryStatus.completed,
          category: category,
          tracker: adapter.tracker);
    } else {
      _cache.putAll(values, category: category, tracker: adapter.tracker);
    }
  }

  /// The dub setting or its data changed: a dub filter now matches other titles (or none).
  void _onDubChanged() {
    if (!_started || !_settings.filter.included.containsKey(ListFacetKeys.dub) &&
        !_settings.filter.excluded.containsKey(ListFacetKeys.dub)) {
      return;
    }
    _recompute();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    DubInfo.instance.removeListener(_onDubChanged);
    super.dispose();
  }
}
