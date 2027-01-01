import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_explore_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_search_service.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_filter_sheet.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_history.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_home.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_labels.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_results.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the search is: before a search (history, autocomplete, season picker, rankings),
/// running, with results, with none, or failed.
enum KitsuSearchStage { notStarted, started, loaded, empty, error }

/// The search of the Kitsu app, MyAnimeList's search screen over Kitsu: the rounded field with
/// the layout toggle and the filter button, the Anime / Manga / Characters / People / Users
/// pills and the active filter chips; before a search the autocomplete (a short pause after
/// typing, nothing under two letters, an older answer never replaces a newer one), the recent
/// searches, the recently opened titles, the season picker and the ranking cards
/// ([KitsuSearchHomeView], no request); results as the shared title cards (grid) or rows, the
/// next page loaded as the end comes near.
///
/// A text searches Kitsu in its order of relevance (it already ranks the well known titles
/// first: "naruto" gives Naruto Shippuuden and Naruto before the films), or in the order picked
/// in the filter sheet ([showKitsuFilterSheet]); without a text, the filters (titles) or a
/// "view all" browse Kitsu by popularity. Every answer is kept 10 minutes
/// ([KitsuSearchService]).
class KitsuSearchView extends StatefulWidget {
  const KitsuSearchView({
    super.key,
    this.kind,
    this.query = const KitsuMediaQuery(isAnime: true),
    this.title,
    this.browse = false,
    this.showBackButton,
    this.header,
    this.service,
    this.feed,
    this.history,
    this.now,
  });

  /// The kind the search opens on; titles of [query]'s kind by default.
  final KitsuSearchKind? kind;

  /// The filters, order and text the search opens with.
  final KitsuMediaQuery query;

  /// Title of a browse page ("view all"), shown instead of the field until something is typed.
  final String? title;

  /// Shows the results at opening, even without a text or filters.
  final bool browse;

  /// Null: a back button when the page is pushed, none as a tab.
  final bool? showBackButton;

  /// Drawn above the results of a browse page while nothing is typed (a category's trending
  /// row).
  final Widget? header;

  /// Test hooks.
  final KitsuSearchService? service;
  final KitsuExploreFeed? feed;
  final KitsuSearchHistory? history;
  final DateTime Function()? now;

  @override
  State<KitsuSearchView> createState() => _KitsuSearchViewState();
}

class _KitsuSearchViewState extends State<KitsuSearchView> {
  static const Duration _suggestDelay = Duration(milliseconds: 450);
  static const String _layoutKey = 'kitsu_search_layout_v1';
  static const int _minSuggest = 2;
  static const int _suggestCount = 8;

  late final TextEditingController _controller = TextEditingController(text: widget.query.text ?? '');
  final FocusNode _focus = FocusNode();
  final ValueNotifier<KitsuSuggestions> _suggestions = ValueNotifier(KitsuSuggestions.idle);
  late KitsuSearchKind _kind = widget.kind ?? (widget.query.isAnime ? KitsuSearchKind.anime : KitsuSearchKind.manga);
  late KitsuMediaQuery _query = widget.query.copyWith(text: null);
  bool _grid = true;
  KitsuCategoryTree? _tree;

  KitsuSearchStage _stage = KitsuSearchStage.notStarted;
  String _text = '';
  final List<KitsuMedia> _items = [];
  final List<KitsuSearchHit> _hits = [];
  String? _next;
  bool _loadingMore = false;
  bool _moreFailed = false;
  int _token = 0;
  int _suggestToken = 0;
  Timer? _suggestTimer;

  KitsuSearchService get _service => widget.service ?? KitsuSearchService.instance;
  KitsuExploreFeed get _feed => widget.feed ?? KitsuExploreFeed.instance;
  KitsuSearchHistory get _history => widget.history ?? KitsuSearchHistory.instance;

  Future<KitsuCategoryTree> _loadTree() async {
    final tree = await _feed.categoryTree();
    if (mounted && !identical(tree, _tree)) setState(() => _tree = tree);
    return tree;
  }

  @override
  void initState() {
    super.initState();
    _history.load();
    // The category names are only needed to name a category chip (kept a week): the search
    // home opens without a request.
    if (_query.filterList('categories').isNotEmpty) _loadTree().ignore();
    SharedPreferences.getInstance().then((p) {
      final grid = p.getString(_layoutKey) != 'list';
      if (mounted && grid != _grid) setState(() => _grid = grid);
    }).catchError((_) {});
    final initial = (widget.query.text ?? '').trim();
    if (initial.isNotEmpty || widget.browse || (_kind.isMedia && _query.hasFilters)) {
      // The first frame shows the search starting; the request goes out right after it.
      _stage = KitsuSearchStage.started;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _run(initial, record: false);
      });
    }
  }

  @override
  void dispose() {
    _suggestTimer?.cancel();
    _controller.dispose();
    _focus.dispose();
    _suggestions.dispose();
    super.dispose();
  }

  // --- Logic ------------------------------------------------------------------------------------

  /// The query of the titles searched: without a text and without an order, the most followed
  /// first.
  KitsuMediaQuery _mediaQuery(String text) {
    final q = _query.copyWith(text: text);
    return q.text == null && q.sort == null ? q.copyWith(sort: '-userCount') : q;
  }

  void _onChanged(String value) {
    final text = value.trim();
    _suggestTimer?.cancel();
    // An answer for an older text must not replace the one being typed.
    _suggestToken++;
    if (_stage != KitsuSearchStage.notStarted && text != _text) {
      setState(() {
        _token++;
        _stage = KitsuSearchStage.notStarted;
      });
    }
    // One letter matches too much to be worth a request.
    if (text.length < _minSuggest) {
      _suggestions.value = KitsuSuggestions.idle;
      return;
    }
    final shown = _suggestions.value;
    _suggestions.value = KitsuSuggestions(
      query: text,
      items: _kind.isMedia ? shown.items : const [],
      hits: _kind.isMedia ? const [] : shown.hits,
      loading: true,
    );
    _suggestTimer = Timer(_suggestDelay, () => _suggest(text));
  }

  /// The first titles (or people) of the picked kind matching [text]. Each text is asked once
  /// (10 minutes): typing it again, or erasing back to it, reads the cache.
  Future<void> _suggest(String text) async {
    final token = ++_suggestToken;
    final kind = _kind;
    try {
      if (kind.isMedia) {
        final page = await _service.media(_query.copyWith(text: text), limit: _suggestCount);
        if (!mounted || token != _suggestToken) return;
        _suggestions.value = KitsuSuggestions(query: text, items: page.items);
      } else {
        final page = await _service.hits(kind, text, limit: _suggestCount);
        if (!mounted || token != _suggestToken) return;
        _suggestions.value = KitsuSuggestions(query: text, hits: page.items);
      }
    } catch (_) {
      if (!mounted || token != _suggestToken) return;
      _suggestions.value = KitsuSuggestions(query: text);
    }
  }

  /// Searches [text] (browses Kitsu in the order picked without one) in the picked kind.
  Future<void> _run(String text, {bool record = true}) async {
    final query = text.trim();
    _suggestTimer?.cancel();
    _suggestToken++;
    _suggestions.value = KitsuSuggestions.idle;
    _focus.unfocus();
    if (query.isNotEmpty) {
      if (record) _history.addQuery(query);
      if (_controller.text.trim() != query) _controller.text = query;
    }
    final token = ++_token;
    setState(() {
      _text = query;
      _stage = KitsuSearchStage.started;
      _items.clear();
      _hits.clear();
      _next = null;
      _loadingMore = false;
      _moreFailed = false;
    });
    try {
      final count = await _fetch(null, token);
      if (!mounted || token != _token) return;
      setState(() => _stage = count == 0 ? KitsuSearchStage.empty : KitsuSearchStage.loaded);
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() => _stage = KitsuSearchStage.error);
    }
  }

  /// The page of the current search starting at [from], added to the results. Answers how many
  /// came; nothing is added when [token] is no longer the current search.
  Future<int> _fetch(String? from, int token) async {
    if (_kind.isMedia) {
      final page = await _service.media(_mediaQuery(_text), offset: int.tryParse(from ?? '') ?? 0);
      if (mounted && token == _token) {
        final known = {for (final m in _items) m.id};
        _items.addAll(page.items.where((m) => known.add(m.id)));
        _next = page.next;
      }
      return page.items.length;
    }
    if (_text.isEmpty) {
      if (mounted && token == _token) _next = null;
      return 0;
    }
    final page = await _service.hits(_kind, _text, after: from);
    if (mounted && token == _token) {
      final known = {for (final h in _hits) h.id};
      _hits.addAll(page.items.where((h) => known.add(h.id)));
      _next = page.next;
    }
    return page.items.length;
  }

  Future<void> _loadMore() async {
    if (_next == null || _loadingMore || _stage != KitsuSearchStage.loaded) return;
    final token = _token;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    try {
      final count = await _fetch(_next, token);
      if (!mounted || token != _token) return;
      setState(() {
        if (count == 0) _next = null;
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

  bool get _hasResults => _stage != KitsuSearchStage.notStarted;

  /// Runs the search again with the current filters: with a text, with filters (titles) or on
  /// a browse page; with none of them, back to the screen before a search.
  void _rerun() {
    final text = _controller.text.trim();
    if (text.isNotEmpty || (_kind.isMedia && (_query.hasFilters || widget.browse))) {
      _run(text, record: false);
      return;
    }
    _token++;
    setState(() {
      _text = '';
      _stage = KitsuSearchStage.notStarted;
      _items.clear();
      _hits.clear();
    });
  }

  void _pickKind(KitsuSearchKind kind) {
    if (kind == _kind) return;
    setState(() {
      _kind = kind;
      if (kind.isMedia) _query = _query.forKind(kind == KitsuSearchKind.anime);
    });
    if (_hasResults) {
      _rerun();
    } else if (_controller.text.trim().isNotEmpty) {
      _onChanged(_controller.text);
    }
  }

  void _clearAll() {
    _controller.clear();
    _suggestTimer?.cancel();
    _suggestToken++;
    _suggestions.value = KitsuSuggestions.idle;
    _token++;
    setState(() {
      _query = KitsuMediaQuery(isAnime: _query.isAnime);
      _text = '';
      _stage = KitsuSearchStage.notStarted;
      _items.clear();
      _hits.clear();
      _loadingMore = false;
      _moreFailed = false;
    });
  }

  Future<void> _openFilters() async {
    _focus.unfocus();
    final picked = await showKitsuFilterSheet(
      context,
      query: _query.copyWith(text: _controller.text.trim()),
      tree: _loadTree,
    );
    if (picked == null || !mounted) return;
    final next = picked.copyWith(text: null);
    if (next == _query) return;
    setState(() => _query = next);
    if (next.filterList('categories').isNotEmpty && _tree == null) _loadTree().ignore();
    _rerun();
  }

  Future<void> _toggleGrid() async {
    setState(() => _grid = !_grid);
    try {
      await (await SharedPreferences.getInstance()).setString(_layoutKey, _grid ? 'grid' : 'list');
    } catch (_) {}
  }

  void _openMedia(KitsuMedia media) {
    _history.addRecent(media);
    openKitsuMedia(context, media);
  }

  // --- UI ---------------------------------------------------------------------------------------

  bool get _back => widget.showBackButton ?? (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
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
    final media = _kind.isMedia;
    final canClear = _controller.text.isNotEmpty || (media && _query.hasFilters);
    final titled = widget.title != null && _controller.text.isEmpty && _hasResults;
    final active = media ? activeKitsuFilters(_query, tree: _tree) : const <KitsuActiveFilter>[];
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
                            child: Text(widget.title!,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleLarge),
                          )
                        : _field(context, canClear: canClear),
                  ),
                  const SizedBox(width: 4),
                  if (titled)
                    IconButton(
                      key: const ValueKey('kse-search-open-field'),
                      tooltip: S.current.Srch_Go,
                      icon: const Icon(Icons.search_rounded),
                      onPressed: () => setState(() {
                        _stage = KitsuSearchStage.notStarted;
                        _focus.requestFocus();
                      }),
                    ),
                  IconButton(
                    key: const ValueKey('kse-search-layout'),
                    tooltip: _grid ? S.current.Srch_Display_List : S.current.Srch_Display_Grid,
                    onPressed: _toggleGrid,
                    icon: Icon(_grid ? Icons.view_agenda_outlined : Icons.grid_view_rounded),
                  ),
                  if (media)
                    IconButton(
                      key: const ValueKey('kse-search-filters'),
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
            _pills(theme),
            if (active.isNotEmpty) _activeFilters(active),
            Divider(height: 1, thickness: 0.5, color: scheme.outlineVariant.withValues(alpha: 0.35)),
          ],
        ),
      ),
    );
  }

  Widget _field(BuildContext context, {required bool canClear}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
              key: const ValueKey('kse-search-field'),
              focusNode: _focus,
              controller: _controller,
              autofocus: _back && (widget.query.text ?? '').isEmpty && !widget.browse,
              onTapOutside: (_) => _focus.unfocus(),
              textInputAction: TextInputAction.search,
              onChanged: _onChanged,
              onSubmitted: (value) {
                if (value.trim().isNotEmpty || (_kind.isMedia && _query.hasFilters)) _run(value);
              },
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: S.current.Srch_Hint_In(KitsuLabels.kind(_kind)),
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
              key: const ValueKey('kse-search-clear'),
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

  /// Anime / Manga / Characters / People / Users: a tap searches that kind.
  Widget _pills(ThemeData theme) {
    final scheme = theme.colorScheme;
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        itemCount: KitsuSearchKind.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final kind = KitsuSearchKind.values[i];
          final selected = kind == _kind;
          return Material(
            key: ValueKey('kse-search-pill-${kind.name}'),
            color: selected ? scheme.inverseSurface : scheme.surfaceContainerHigh,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _pickKind(kind),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Center(
                  child: Text(
                    KitsuLabels.kind(kind),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: selected ? scheme.onInverseSurface : scheme.onSurface,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// One chip per filter set: its value, and a cross that removes it.
  Widget _activeFilters(List<KitsuActiveFilter> active) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        itemCount: active.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final f = active[i];
          return InputChip(
            label: Text(f.label),
            visualDensity: VisualDensity.compact,
            onPressed: _openFilters,
            onDeleted: () {
              setState(() => _query = f.remove());
              _rerun();
            },
          );
        },
      ),
    );
  }

  Widget _body(BuildContext context) {
    switch (_stage) {
      case KitsuSearchStage.notStarted:
        return KitsuSearchHomeView(
          history: _history,
          suggestions: _suggestions,
          onQuery: _run,
          onOpen: _openMedia,
          now: widget.now,
        );
      case KitsuSearchStage.started:
        return const Align(
          alignment: Alignment.topCenter,
          child: Padding(padding: EdgeInsets.only(top: 60), child: CircularProgressIndicator()),
        );
      case KitsuSearchStage.empty:
        return _message(
          icon: Icons.search_off_rounded,
          title: S.current.Srch_No_Results,
          hint: S.current.Srch_No_Results_Hint,
        );
      case KitsuSearchStage.error:
        return _message(
          icon: Icons.cloud_off_rounded,
          title: S.current.Al_Load_Failed,
          action: FilledButton.tonalIcon(
            onPressed: () => _run(_text, record: false),
            icon: const Icon(Icons.refresh_rounded),
            label: Text(S.current.Srch_Retry),
          ),
        );
      case KitsuSearchStage.loaded:
        return _results(context);
    }
  }

  Widget _results(BuildContext context) {
    final sliver = _kind.isMedia
        ? kitsuMediaResultsSliver(items: _items, grid: _grid, onOpen: _openMedia)
        : kitsuHitResultsSliver(hits: _hits, grid: _grid);
    final header = widget.header;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 600 && !_moreFailed) _loadMore();
        return false;
      },
      child: CustomScrollView(
        key: PageStorageKey('kse-search-results-${_kind.name}'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          if (header != null && _text.isEmpty && _kind.isMedia) SliverToBoxAdapter(child: header),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          sliver,
          SliverToBoxAdapter(child: _more()),
          SliverToBoxAdapter(child: SizedBox(height: 96 + MediaQuery.paddingOf(context).bottom)),
        ],
      ),
    );
  }

  Widget _more() {
    if (_loadingMore) {
      return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
    }
    if (_moreFailed) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: TextButton.icon(
          onPressed: _loadMore,
          icon: const Icon(Icons.refresh_rounded),
          label: Text(S.current.Srch_Retry),
        ),
      );
    }
    return const SizedBox.shrink();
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
