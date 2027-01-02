import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_filter_sheet.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_filters.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_history.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_home_view.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_people.dart';
import 'package:mywatchlist/pages/Simkl/search/simkl_search_tiles.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar.dart' show simklListById;
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_states.dart';
import 'package:mywatchlist/widgets/common/scroll_chrome.dart' show ShellNavVisibilityScope;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the search is: before a search (history, autocomplete), running, with results, with
/// none, or failed.
enum SimklSearchStage { notStarted, started, loaded, empty, error }

/// The search of the Simkl app, MyAnimeList's search screen over Simkl's three catalogues: the
/// rounded field with the layout toggle and the filter button, the Movies / TV shows / Anime
/// pills to narrow it (every catalogue by default) and the active filter chips; before a search
/// the autocomplete, the recent searches, the recently opened titles, the years and the
/// rankings ([SimklSearchHomeView]); results as the cards of the list, one tab per catalogue
/// with results when all are searched. A People pill searches people instead (actors, voice
/// actors, directors): Simkl has none, so TMDB's through the metadata API ([SimklTmdbClient]),
/// each opening the Simkl person page; the title filters are hidden there.
///
/// A text searches Simkl (`GET /search/{type}`); without one, the filters browse the catalogue
/// (`GET /{type}/genres/...`). The filter sheet is the one of MyAnimeList's search
/// ([showSimklSearchFilterSheet]). The history is Simkl's own ([SimklSearchHistory]).
class SimklSearchAllPage extends StatefulWidget {
  const SimklSearchAllPage({
    super.key,
    this.service,
    this.history,
    this.tmdb,
    this.initialQuery = '',
    this.filters = SimklSearchFilters.empty,
    this.title,
    this.browse = false,
    this.showBackButton,
  });

  /// The catalogue browsed with [filters] (a ranking, a genre, a year), titled [title].
  factory SimklSearchAllPage.browse({Key? key, required SimklSearchFilters filters, String? title}) =>
      SimklSearchAllPage(key: key, filters: filters, title: title, browse: true, showBackButton: true);

  /// Test hook; defaults to the shared Simkl discover service.
  final SimklDiscoverService? service;

  /// Test hook; defaults to [SimklSearchHistory.instance].
  final SimklSearchHistory? history;

  /// Test hook for the people search; defaults to [SimklTmdbClient.instance].
  final SimklTmdbClient? tmdb;
  final String initialQuery;
  final SimklSearchFilters filters;

  /// Title of a browse page, shown instead of the field until something is typed.
  final String? title;

  /// Starts browsing at opening, even without filters.
  final bool browse;

  /// Null: a back button when the page is pushed, none in the Simkl app's Search tab.
  final bool? showBackButton;

  @override
  State<SimklSearchAllPage> createState() => _SimklSearchAllPageState();
}

/// Pages of a catalogue read at most when the filters checked on the app side leave them empty.
const int simklSearchEmptyPages = 3;

/// The loaded pages of one catalogue.
class _KindResults {
  final List<SimklSearchHit> hits;
  final int page;
  final bool hasMore;

  const _KindResults(this.hits, this.page, this.hasMore);
}

class _SimklSearchAllPageState extends State<SimklSearchAllPage> with TickerProviderStateMixin {
  static const Duration _suggestDelay = Duration(milliseconds: 400);
  static const String _gridKey = 'simkl_search_grid';

  late final TextEditingController _controller = TextEditingController(text: widget.initialQuery);
  final FocusNode _focus = FocusNode();
  final ValueNotifier<SimklSuggestions> _suggestions = ValueNotifier(SimklSuggestions.idle);
  late SimklSearchFilters _filters = widget.filters;
  bool _grid = false;

  SimklSearchStage _stage = SimklSearchStage.notStarted;
  final Map<SimklKind, _KindResults> _results = {};
  String _query = '';
  bool _loadingMore = false;
  bool _moreFailed = false;
  int _token = 0;
  int _suggestToken = 0;
  Timer? _suggestTimer;

  /// Tabs of the all-catalogue view: the catalogues with results.
  List<SimklKind> _tabs = const [];
  TabController? _tabController;

  /// The search is over people (TMDB's) instead of Simkl's catalogues.
  bool _people = false;

  /// The loaded pages of the people search.
  List<SimklTmdbListItem> _persons = const [];
  int _peoplePage = 0;
  bool _peopleHasMore = false;

  /// The user's Simkl list by id (statuses on the cards, the edit sheet).
  Map<int, ListEntryView> _listed = const {};

  SimklDiscoverService get _service => widget.service ?? SimklDiscoverService.instance;
  SimklSearchHistory get _history => widget.history ?? SimklSearchHistory.instance;
  SimklTmdbClient get _tmdb => widget.tmdb ?? SimklTmdbClient.instance;
  bool get _searching => _query.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _history.load();
    _loadGrid();
    _loadListed();
    final initial = widget.initialQuery.trim();
    if (initial.isNotEmpty || widget.browse || !widget.filters.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _run(initial);
      });
    }
  }

  Future<void> _loadGrid() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) setState(() => _grid = prefs.getBool(_gridKey) ?? false);
    } catch (_) {}
  }

  void _loadListed() {
    if (!simklSignedIn) return;
    simklListById().then((list) {
      if (mounted) setState(() => _listed = list);
    }).ignore();
  }

  @override
  void dispose() {
    _suggestTimer?.cancel();
    _controller.dispose();
    _focus.dispose();
    _suggestions.dispose();
    _tabController?.dispose();
    super.dispose();
  }

  // --- Logic ------------------------------------------------------------------------------------

  /// Forgets the tab controller. The tab bar built in the last frame still listens to it, so it
  /// is disposed after the next frame.
  void _dropTabController() {
    final old = _tabController;
    _tabController = null;
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void _onChanged(String value) {
    final text = value.trim();
    _suggestTimer?.cancel();
    // An answer for an older text must not replace the one being typed.
    _suggestToken++;
    // Typing again goes back to the autocomplete (the bar follows the text on its own).
    if (_stage != SimklSearchStage.notStarted && text != _query) {
      setState(() {
        _token++;
        _stage = SimklSearchStage.notStarted;
      });
    }
    if (text.isEmpty) {
      _suggestions.value = SimklSuggestions.idle;
      return;
    }
    final shown = _suggestions.value;
    _suggestions.value = SimklSuggestions(
      query: text,
      items: _people ? const [] : shown.items,
      people: _people ? shown.people : const [],
      loading: true,
    );
    _suggestTimer = Timer(_suggestDelay, () => _suggest(text));
  }

  /// The first titles of every searched catalogue matching [text].
  Future<void> _suggest(String text) async {
    final token = ++_suggestToken;
    if (_people) {
      final page = await _tmdb.searchPeople(text);
      if (!mounted || token != _suggestToken) return;
      _suggestions.value = SimklSuggestions(query: text, people: (page?.items ?? const []).take(6).toList());
      return;
    }
    final kinds = _kinds;
    final answers = await Future.wait([
      for (final k in kinds)
        _service.searchPage(text, kind: k, limit: kinds.length == 1 ? 8 : 4).then(
              (r) => r.hits,
              onError: (Object _) => const <SimklSearchHit>[],
            ),
    ]);
    if (!mounted || token != _suggestToken) return;
    _suggestions.value = SimklSuggestions(query: text, items: [for (final a in answers) ...a]);
  }

  List<SimklKind> get _kinds => _filters.kind == null ? simklToggleOrder : [_filters.kind!];

  /// Searches [text] (browses the catalogue without one) in the picked catalogues.
  Future<void> _run(String text) async {
    final query = text.trim();
    _suggestTimer?.cancel();
    _suggestToken++;
    _suggestions.value = SimklSuggestions.idle;
    _focus.unfocus();
    if (query.isNotEmpty) {
      _history.addQuery(query);
      if (_controller.text.trim() != query) _controller.text = query;
    }
    if (_people) return _runPeople(query);
    final token = ++_token;
    final kinds = _kinds;
    setState(() {
      _query = query;
      _stage = SimklSearchStage.started;
      _results.clear();
      _loadingMore = false;
      _moreFailed = false;
    });
    // Kept apart until this search is known to be the current one: an older search that
    // answers late must not write into it.
    final fresh = <SimklKind, _KindResults>{};
    final failed = <SimklKind>{};
    final filters = _filters;
    await Future.wait([
      for (final k in kinds)
        _firstResults(filters, query, k, token).then((r) {
          fresh[k] = r;
        }, onError: (Object _) {
          failed.add(k);
        }),
    ]);
    if (!mounted || token != _token) return;
    final tabs = [
      for (final k in kinds)
        if (fresh[k]?.hits.isNotEmpty ?? false) k
    ];
    setState(() {
      _results
        ..clear()
        ..addAll(fresh);
      _dropTabController();
      if (failed.length == kinds.length) {
        _stage = SimklSearchStage.error;
      } else if (tabs.isEmpty) {
        _stage = SimklSearchStage.empty;
      } else {
        _stage = SimklSearchStage.loaded;
        _tabs = tabs;
        if (_filters.kind == null) _tabController = TabController(length: tabs.length, vsync: this);
      }
    });
  }

  /// The first results of [kind]: page 1, or the first of the next pages with a hit when the
  /// filters checked here leave page 1 empty (at most [simklSearchEmptyPages] pages).
  Future<_KindResults> _firstResults(SimklSearchFilters filters, String query, SimklKind kind, int token) async {
    var page = 1;
    var r = await filters.load(_service, query: query, kind: kind);
    while (r.hits.isEmpty && r.hasMore && page < simklSearchEmptyPages && mounted && token == _token) {
      page++;
      r = await filters.load(_service, query: query, kind: kind, page: page);
    }
    return _KindResults(r.hits, page, r.hasMore);
  }

  /// The first page of the people named [query].
  Future<void> _runPeople(String query) async {
    final token = ++_token;
    _dropTabController();
    setState(() {
      _query = query;
      _results.clear();
      _persons = const [];
      _peoplePage = 0;
      _peopleHasMore = false;
      _moreFailed = false;
      _loadingMore = false;
      _stage = query.isEmpty ? SimklSearchStage.notStarted : SimklSearchStage.started;
    });
    if (query.isEmpty) return;
    final page = await _tmdb.searchPeople(query);
    if (!mounted || token != _token) return;
    setState(() {
      if (page == null) {
        _stage = SimklSearchStage.error;
      } else if (page.items.isEmpty) {
        _stage = SimklSearchStage.empty;
      } else {
        _stage = SimklSearchStage.loaded;
        _persons = page.items;
        _peoplePage = page.page;
        _peopleHasMore = page.hasMore;
      }
    });
  }

  /// The next page of the people search (scrolled near its end, or the retry button).
  Future<void> _loadMorePeople() async {
    if (!_peopleHasMore || _loadingMore || _stage != SimklSearchStage.loaded) return;
    final token = _token;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    final next = await _tmdb.searchPeople(_query, page: _peoplePage + 1);
    if (!mounted || token != _token) return;
    setState(() {
      _loadingMore = false;
      if (next == null) {
        _moreFailed = true;
        return;
      }
      final seen = {for (final p in _persons) p.id};
      _persons = [
        ..._persons,
        for (final p in next.items)
          if (seen.add(p.id)) p
      ];
      _peoplePage = _peoplePage + 1;
      _peopleHasMore = next.hasMore && next.items.isNotEmpty;
    });
  }

  /// The next page of the one catalogue searched.
  Future<void> _loadMore() async {
    final kind = _filters.kind;
    final current = kind == null ? null : _results[kind];
    if (kind == null || current == null || !current.hasMore || _loadingMore) return;
    final token = _token;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    try {
      final next = await _filters.load(_service, query: _query, kind: kind, page: current.page + 1);
      if (!mounted || token != _token) return;
      final seen = {for (final h in current.hits) h.media.simklId};
      setState(() {
        _results[kind] = _KindResults(
          [
            ...current.hits,
            for (final h in next.hits)
              if (seen.add(h.media.simklId)) h
          ],
          current.page + 1,
          next.hasMore,
        );
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() {
        _loadingMore = false;
        _moreFailed = true;
      });
    }
  }

  bool get _hasResults => _stage != SimklSearchStage.notStarted;

  /// Runs the search again with the current filters, when one is shown (or the filters alone
  /// now browse).
  void _rerun() {
    if (_people) return;
    if (_hasResults || !_filters.isEmpty) _run(_controller.text);
  }

  void _pickKind(SimklKind? kind) {
    final next = !_people && _filters.kind == kind ? null : kind;
    setState(() {
      _people = false;
      _filters = _filters.forKind(next);
    });
    _switched();
  }

  /// People, or back to every catalogue on a second tap.
  void _pickPeople() {
    setState(() => _people = !_people);
    _switched();
  }

  /// The search moved to other catalogues (or to people): the results and the autocomplete
  /// follow.
  void _switched() {
    if (_hasResults) {
      _run(_controller.text);
    } else if (_controller.text.trim().isNotEmpty) {
      _onChanged(_controller.text);
    }
  }

  void _clearAll() {
    _controller.clear();
    _suggestTimer?.cancel();
    _suggestToken++;
    _suggestions.value = SimklSuggestions.idle;
    _token++;
    _dropTabController();
    setState(() {
      _filters = SimklSearchFilters(kind: _filters.kind);
      _query = '';
      _stage = SimklSearchStage.notStarted;
      _results.clear();
      _loadingMore = false;
      _moreFailed = false;
    });
  }

  Future<void> _openFilters() async {
    _focus.unfocus();
    final result = await showSimklSearchFilterSheet(
      context,
      filters: _filters,
      grid: _grid,
      searching: _controller.text.trim().isNotEmpty,
    );
    if (result == null || !mounted) return;
    final kindChanged = result.filters.kind != _filters.kind;
    final changed = result.filters != _filters;
    setState(() {
      _filters = result.filters;
      _grid = result.grid;
    });
    _saveGrid();
    if (changed || kindChanged) _rerun();
  }

  void _toggleGrid() {
    setState(() => _grid = !_grid);
    _saveGrid();
  }

  void _saveGrid() {
    SharedPreferences.getInstance().then((p) => p.setBool(_gridKey, _grid)).ignore();
  }

  void _open(SimklMedia media) {
    _history.addRecent(media);
    openSimklMedia(context, media, service: widget.service);
  }

  void _browseYear(String year) {
    setState(() => _filters = _filters.copyWith(year: year));
    _controller.clear();
    _run('');
  }

  // --- UI ---------------------------------------------------------------------------------------

  bool get _back => widget.showBackButton ?? ShellNavVisibilityScope.maybeOf(context) == null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: Column(
        children: [
          // The bar follows the typed text (clear button, title); the page does not rebuild.
          ListenableBuilder(listenable: _controller, builder: (context, _) => _bar(context)),
          Expanded(child: _body(context)),
        ],
      ),
    );
  }

  Widget _bar(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canClear = _controller.text.isNotEmpty || (!_people && !_filters.isEmpty);
    final loadedAll = _tabController != null && _stage == SimklSearchStage.loaded;
    final titled = widget.title != null && _controller.text.isEmpty && _hasResults;
    final active = _people
        ? const <SimklFilterField>[]
        : _filters.active(searching: _searching || _controller.text.trim().isNotEmpty);
    return Material(
      color: scheme.surface,
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(_back ? 4 : 14, 6, 8, 6),
              child: Row(
                children: [
                  if (_back)
                    IconButton(
                      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                      icon: const BackButtonIcon(),
                      onPressed: () => Navigator.maybePop(context),
                    ),
                  Expanded(
                    child: titled
                        ? Padding(
                            padding: const EdgeInsetsDirectional.only(start: 4),
                            child: Text(
                              widget.title!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge,
                            ),
                          )
                        : _field(context, canClear: canClear),
                  ),
                  const SizedBox(width: 4),
                  if (titled)
                    IconButton(
                      tooltip: S.current.Hw_Search,
                      icon: const Icon(Icons.search_rounded),
                      onPressed: () => setState(() {
                        _stage = SimklSearchStage.notStarted;
                        _focus.requestFocus();
                      }),
                    ),
                  IconButton(
                    key: const ValueKey('simkl-search-layout'),
                    tooltip: _grid ? S.current.Srch_Display_List : S.current.Srch_Display_Grid,
                    onPressed: _toggleGrid,
                    icon: Icon(_grid ? Icons.view_agenda_outlined : Icons.grid_view_rounded),
                  ),
                  if (!_people)
                    IconButton(
                      key: const ValueKey('simkl-search-filters'),
                      tooltip: S.current.Srch_Tab_Filter,
                      onPressed: _openFilters,
                      icon: Badge(
                        isLabelVisible: active.isNotEmpty,
                        label: Text('${active.length}'),
                        child: Icon(active.isNotEmpty ? Icons.filter_alt_rounded : Icons.filter_alt_outlined),
                      ),
                    ),
                ],
              ),
            ),
            if (loadedAll)
              TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [for (final k in _tabs) Tab(text: simklKindLabel(k))],
              )
            else
              _pills(theme),
            if (active.isNotEmpty) _activeFilters(theme, active),
            if (!loadedAll) Divider(height: 1, thickness: 0.5, color: scheme.outlineVariant.withValues(alpha: 0.35)),
          ],
        ),
      ),
    );
  }

  Widget _field(BuildContext context, {required bool canClear}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final kind = _filters.kind;
    return Container(
      height: 42,
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(999)),
      child: Row(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _focus.requestFocus,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 14, end: 8),
              child: Icon(Icons.search_rounded, size: 20, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: TextField(
              key: const ValueKey('simkl-search-field'),
              focusNode: _focus,
              controller: _controller,
              autofocus: _back && widget.initialQuery.isEmpty && !widget.browse,
              onTapOutside: (_) => _focus.unfocus(),
              textInputAction: TextInputAction.search,
              onChanged: _onChanged,
              onSubmitted: (value) {
                if (value.trim().isNotEmpty || (!_people && !_filters.isEmpty)) _run(value);
              },
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: _people
                    ? S.current.Sps_Search_People
                    : kind == null
                        ? S.current.Skn_Search_All
                        : S.current.Skm_Search_In(simklKindLabel(kind)),
                hintStyle: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
              ),
            ),
          ),
          if (canClear)
            IconButton(
              tooltip: S.current.Srch_Clear,
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              icon: Icon(Icons.close_rounded, size: 18, color: scheme.onSurfaceVariant),
              onPressed: _clearAll,
            )
          else
            const SizedBox(width: 12),
        ],
      ),
    );
  }

  /// Movies / TV shows / Anime / People: a tap narrows the search to that catalogue (or to
  /// people), a second tap searches every catalogue again.
  Widget _pills(ThemeData theme) {
    final scheme = theme.colorScheme;
    Widget pill({required Key key, required String label, required bool selected, required VoidCallback onTap}) {
      return Material(
        key: key,
        color: selected ? scheme.inverseSurface : scheme.surfaceContainerHigh,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Center(
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: selected ? scheme.onInverseSurface : scheme.onSurface,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        itemCount: simklToggleOrder.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          if (i == simklToggleOrder.length) {
            return pill(
              key: const ValueKey('simkl-search-pill-people'),
              label: S.current.Srch_Cat_Person,
              selected: _people,
              onTap: _pickPeople,
            );
          }
          final kind = simklToggleOrder[i];
          return pill(
            key: ValueKey('simkl-search-pill-${kind.name}'),
            label: simklKindLabel(kind),
            selected: !_people && kind == _filters.kind,
            onTap: () => _pickKind(kind),
          );
        },
      ),
    );
  }

  /// One chip per filter set: its value, and a cross that removes it.
  Widget _activeFilters(ThemeData theme, List<SimklFilterField> active) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        itemCount: active.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final field = active[i];
          return InputChip(
            label: Text(SimklFilterLabels.value(_filters, field)),
            visualDensity: VisualDensity.compact,
            onPressed: _openFilters,
            onDeleted: () {
              setState(() => _filters = _filters.clear(field));
              _rerun();
            },
          );
        },
      ),
    );
  }

  Widget _body(BuildContext context) {
    switch (_stage) {
      case SimklSearchStage.notStarted:
        return SimklSearchHomeView(
          history: _history,
          suggestions: _suggestions,
          kind: _filters.kind,
          people: _people,
          tmdb: widget.tmdb,
          onQuery: _run,
          onYear: _browseYear,
          onOpen: _open,
        );
      case SimklSearchStage.started:
        return const Align(
          alignment: Alignment.topCenter,
          child: Padding(padding: EdgeInsets.only(top: 60), child: CircularProgressIndicator()),
        );
      case SimklSearchStage.empty:
        return _message(
          icon: Icons.search_off_rounded,
          title: S.current.Srch_No_Results,
          hint: S.current.Srch_No_Results_Hint,
        );
      case SimklSearchStage.error:
        return _message(
          icon: Icons.cloud_off_rounded,
          title: S.current.Sk_Load_Failed,
          action: FilledButton.tonalIcon(
            onPressed: () => _run(_query),
            icon: const Icon(Icons.refresh_rounded),
            label: Text(S.current.Srch_Retry),
          ),
        );
      case SimklSearchStage.loaded:
        if (_people) return _peopleView(context);
        final tabs = _tabController;
        if (tabs != null) {
          return TabBarView(
            controller: tabs,
            children: [for (final k in _tabs) _resultsView(context, k, all: true)],
          );
        }
        return _resultsView(context, _filters.kind ?? _tabs.first, all: false);
    }
  }

  Widget _resultsView(BuildContext context, SimklKind kind, {required bool all}) {
    final results = _results[kind];
    final hits = results?.hits ?? const <SimklSearchHit>[];
    final label = simklKindLabel(kind);
    return CustomScrollView(
      key: PageStorageKey('simkl-search-${kind.name}'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 8)),
        simklResultsSliver(
          context,
          hits: hits,
          grid: _grid,
          listed: _listed,
          onOpen: (h) => _open(h.media),
          onEdited: _loadListed,
        ),
        if (all)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => SimklSearchAllPage(
                    service: widget.service,
                    history: widget.history,
                    initialQuery: _query,
                    filters: _filters.forKind(kind),
                    browse: true,
                    showBackButton: true,
                  ),
                )),
                child: Text(_query.isEmpty ? S.current.Skm_Search_In(label) : S.current.Srch_Search_In(_query, label)),
              ),
            ),
          )
        else if (results != null && (results.hasMore || _moreFailed))
          SliverToBoxAdapter(child: _loadMoreButton(context)),
        SliverToBoxAdapter(child: SizedBox(height: 100 + MediaQuery.paddingOf(context).bottom)),
      ],
    );
  }

  /// The people found, the next page loaded as the end comes near.
  Widget _peopleView(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 600 && !_moreFailed) _loadMorePeople();
        return false;
      },
      child: CustomScrollView(
        key: const PageStorageKey('simkl-search-people'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          simklPeopleResultsSliver(people: _persons, grid: _grid),
          if (_loadingMore)
            const SliverToBoxAdapter(
              child: Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
            )
          else if (_moreFailed)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: TextButton.icon(
                  onPressed: _loadMorePeople,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(S.current.Srch_Retry),
                ),
              ),
            ),
          SliverToBoxAdapter(child: SizedBox(height: 100 + MediaQuery.paddingOf(context).bottom)),
        ],
      ),
    );
  }

  Widget _loadMoreButton(BuildContext context) {
    if (_loadingMore) {
      return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: _moreFailed
          ? TextButton.icon(
              onPressed: _loadMore,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(S.current.Srch_Retry),
            )
          : OutlinedButton(onPressed: _loadMore, child: Text(S.current.Srch_Load_More)),
    );
  }

  Widget _message({required IconData icon, required String title, String? hint, Widget? action}) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.5);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: muted.withValues(alpha: 0.6)),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: theme.textTheme.bodyLarge?.copyWith(color: muted)),
            if (hint != null) ...[
              const SizedBox(height: 6),
              Text(hint, textAlign: TextAlign.center, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
            ],
            if (action != null) ...[const SizedBox(height: 16), action],
          ],
        ),
      ),
    );
  }
}
