import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_catalog.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_filter_sheet.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_search_history.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_search_home.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_search_links.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_search_results.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_tag_explorer.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the search is: before a search (history, autocomplete, season picker, rankings), running, with
/// results, with none, or failed.
enum AnilistSearchStage { notStarted, started, loaded, empty, error }

/// The search of the AniList app, MyAnimeList's search screen over AniList: the rounded field
/// with the layout toggle and the filter button, the Anime / Manga / Characters / Staff /
/// Studios / Users pills and the active filter chips; before a search the autocomplete (a
/// short pause after typing), the recent searches, the recently opened titles and AniList's
/// season picker and the ranking cards ([AnilistSearchHomeView], no request); results as the cards of the list (titles) or rows of
/// people, the next page loaded as the end comes near.
///
/// A text searches AniList (`Page.media(search:)`, `Page.characters(search:)`…); without one,
/// the filters (titles) or a "view all" browse AniList by their order. The filter sheet is
/// MyAnimeList's sheet over every `Page.media` filter ([showAnilistFilterSheet]). The history
/// is AniList's own ([AnilistSearchHistory]).
class AnilistSearchView extends StatefulWidget {
  const AnilistSearchView({
    super.key,
    this.kind,
    this.query = const AnilistMediaQuery(category: 'anime', sort: 'SEARCH_MATCH'),
    this.title,
    this.browse = false,
    this.showBackButton,
    this.service,
    this.catalog,
    this.history,
  });

  /// The kind the search opens on; titles of [query]'s category by default.
  final AnilistSearchKind? kind;

  /// The filters, order and text (its `search`) the search opens with.
  final AnilistMediaQuery query;

  /// Title of a browse page ("view all"), shown instead of the field until something is typed.
  final String? title;

  /// Shows the results at opening, even without a text or filters.
  final bool browse;

  /// Null: a back button when the page is pushed, none as a tab.
  final bool? showBackButton;

  /// Test hooks.
  final AnilistDiscoverService? service;
  final AnilistCatalog? catalog;
  final AnilistSearchHistory? history;

  @override
  State<AnilistSearchView> createState() => _AnilistSearchViewState();
}

class _AnilistSearchViewState extends State<AnilistSearchView> {
  static const Duration _suggestDelay = Duration(milliseconds: 450);
  static const String _layoutKey = 'anilist_search_layout_v1';
  static const int _perPage = 30;
  static const int _minSuggest = 2;
  static const Duration _suggestMaxAge = Duration(minutes: 10);

  late final TextEditingController _controller = TextEditingController(text: widget.query.search ?? '');
  final FocusNode _focus = FocusNode();
  final ValueNotifier<AnilistSuggestions> _suggestions = ValueNotifier(AnilistSuggestions.idle);
  late AnilistSearchKind _kind =
      widget.kind ?? (widget.query.category == 'manga' ? AnilistSearchKind.manga : AnilistSearchKind.anime);
  late AnilistMediaQuery _query = widget.query.copyWith(search: null);
  bool _grid = false;
  AnilistCatalogData? _catalog;

  AnilistSearchStage _stage = AnilistSearchStage.notStarted;
  String _text = '';
  final List<AnilistSearchMedia> _items = [];
  final List<AnilistSearchHit> _hits = [];
  int _page = 0;
  bool _hasNext = false;
  bool _loadingMore = false;
  bool _moreFailed = false;
  int _token = 0;
  int _suggestToken = 0;
  Timer? _suggestTimer;

  AnilistDiscoverService get _service => widget.service ?? AnilistDiscoverService.instance;
  AnilistCatalog get _catalogSource => widget.catalog ?? AnilistCatalog.instance;

  Future<AnilistCatalogData> _loadCatalog() async {
    final c = await _catalogSource.load();
    if (mounted && !identical(c, _catalog)) setState(() => _catalog = c);
    return c;
  }
  AnilistSearchHistory get _history => widget.history ?? AnilistSearchHistory.instance;

  @override
  void initState() {
    super.initState();
    _history.load();
    _catalog = _catalogSource.cached;
    // The genres, tags and services (kept a day) are only needed to name a tag or a service
    // chip, or by the filter sheet: the search home opens without a request.
    if (_catalog == null && (widget.query.tag != null || widget.query.licensedByIds.isNotEmpty)) _loadCatalog();
    SharedPreferences.getInstance().then((p) {
      final grid = p.getString(_layoutKey) == 'grid';
      if (mounted && grid != _grid) setState(() => _grid = grid);
    }).catchError((_) {});
    final initial = (widget.query.search ?? '').trim();
    if (initial.isNotEmpty || widget.browse || (_kind.isMedia && _query.hasFilters)) {
      // The first frame shows the search starting; the request goes out right after it.
      _stage = AnilistSearchStage.started;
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

  void _onChanged(String value) {
    final text = value.trim();
    _suggestTimer?.cancel();
    // An answer for an older text must not replace the one being typed.
    _suggestToken++;
    if (_stage != AnilistSearchStage.notStarted && text != _text) {
      setState(() {
        _token++;
        _stage = AnilistSearchStage.notStarted;
      });
    }
    // One letter matches too much to be worth a request.
    if (text.length < _minSuggest) {
      _suggestions.value = AnilistSuggestions.idle;
      return;
    }
    final shown = _suggestions.value;
    _suggestions.value = AnilistSuggestions(
      query: text,
      items: _kind.isMedia ? shown.items : const [],
      hits: _kind.isMedia ? const [] : shown.hits,
      loading: true,
    );
    _suggestTimer = Timer(_suggestDelay, () => _suggest(text));
  }

  /// The first titles (or people) of the picked kind matching [text].
  Future<void> _suggest(String text) async {
    final token = ++_suggestToken;
    final kind = _kind;
    try {
      // Each text is asked once: typing it again (or erasing back to it) reads the cache.
      final key = 'anilist-suggest|${kind.name}|${kind.isMedia ? _query.key : ''}|${text.toLowerCase()}';
      if (kind.isMedia) {
        final items = await QueryCache.instance.fetch<List<AnilistSearchMedia>>(
          key: key,
          fetcher: () async => (await _service.search(_query.copyWith(search: text), perPage: 8)).items,
          staleAfter: _suggestMaxAge,
          expireAfter: _suggestMaxAge,
          tracker: AccountType.anilist,
          staleWhileRevalidate: false,
        );
        if (!mounted || token != _suggestToken) return;
        _suggestions.value = AnilistSuggestions(query: text, items: items);
      } else {
        final hits = await QueryCache.instance.fetch<List<AnilistSearchHit>>(
          key: key,
          fetcher: () async => (await _service.people(kind, text, perPage: 8)).items,
          staleAfter: _suggestMaxAge,
          expireAfter: _suggestMaxAge,
          tracker: AccountType.anilist,
          staleWhileRevalidate: false,
        );
        if (!mounted || token != _suggestToken) return;
        _suggestions.value = AnilistSuggestions(query: text, hits: hits);
      }
    } catch (_) {
      if (!mounted || token != _suggestToken) return;
      _suggestions.value = AnilistSuggestions(query: text);
    }
  }

  /// Searches [text] (browses AniList in the order picked without one) in the picked kind.
  Future<void> _run(String text, {bool record = true}) async {
    final query = text.trim();
    _suggestTimer?.cancel();
    _suggestToken++;
    _suggestions.value = AnilistSuggestions.idle;
    _focus.unfocus();
    if (query.isNotEmpty) {
      if (record) _history.addQuery(query);
      if (_controller.text.trim() != query) _controller.text = query;
    }
    final token = ++_token;
    setState(() {
      _text = query;
      _stage = AnilistSearchStage.started;
      _items.clear();
      _hits.clear();
      _page = 0;
      _hasNext = false;
      _loadingMore = false;
      _moreFailed = false;
    });
    try {
      final (int count, bool hasNext) result = await _fetch(1, token);
      if (!mounted || token != _token) return;
      setState(() {
        _page = 1;
        _hasNext = result.$2 && result.$1 > 0;
        _stage = result.$1 == 0 ? AnilistSearchStage.empty : AnilistSearchStage.loaded;
      });
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() => _stage = AnilistSearchStage.error);
    }
  }

  /// Page [page] of the current search, added to the results. Answers how many came and
  /// whether more follow; nothing is added when [token] is no longer the current search.
  Future<(int, bool)> _fetch(int page, int token) async {
    if (_kind.isMedia) {
      final answer = await _service.search(_query.copyWith(search: _text), page: page, perPage: _perPage);
      if (mounted && token == _token) {
        final known = {for (final m in _items) m.id};
        _items.addAll(answer.items.where((m) => known.add(m.id)));
      }
      return (answer.items.length, answer.hasNext);
    }
    final answer = await _service.people(_kind, _text, page: page, perPage: _perPage);
    if (mounted && token == _token) {
      final known = {for (final h in _hits) h.id};
      _hits.addAll(answer.items.where((h) => known.add(h.id)));
    }
    return (answer.items.length, answer.hasNext);
  }

  Future<void> _loadMore() async {
    if (!_hasNext || _loadingMore || _stage != AnilistSearchStage.loaded) return;
    final token = _token;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    try {
      final (count, hasNext) = await _fetch(_page + 1, token);
      if (!mounted || token != _token) return;
      setState(() {
        _page++;
        _hasNext = hasNext && count > 0;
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

  bool get _hasResults => _stage != AnilistSearchStage.notStarted;

  /// Runs the search again with the current filters: with a text, with filters (titles) or on
  /// a browse page; with none of them, back to the screen before a search.
  void _rerun() {
    final text = _controller.text.trim();
    if (text.isNotEmpty || (_kind.isMedia && _query.hasFilters) || widget.browse) {
      _run(text, record: false);
      return;
    }
    _token++;
    setState(() {
      _text = '';
      _stage = AnilistSearchStage.notStarted;
      _items.clear();
      _hits.clear();
    });
  }

  void _pickKind(AnilistSearchKind kind) {
    if (kind == _kind) return;
    setState(() {
      _kind = kind;
      if (kind.isMedia) _query = _query.forCategory(kind == AnilistSearchKind.manga ? 'manga' : 'anime');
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
    _suggestions.value = AnilistSuggestions.idle;
    _token++;
    setState(() {
      _query = _query.cleared().copyWith(search: null);
      _text = '';
      _stage = AnilistSearchStage.notStarted;
      _items.clear();
      _hits.clear();
      _loadingMore = false;
      _moreFailed = false;
    });
  }

  Future<void> _openFilters() async {
    _focus.unfocus();
    final catalog = _catalog ?? await _loadCatalog();
    final adult = await _service.adultAllowed().catchError((_) => false);
    if (!mounted) return;
    final picked = await showAnilistFilterSheet(
      context,
      query: _query.copyWith(search: _controller.text.trim()),
      catalog: catalog,
      signedIn: _service.signedIn,
      adultAllowed: adult,
    );
    if (picked == null || !mounted) return;
    final next = picked.copyWith(search: null);
    if (next == _query) return;
    setState(() => _query = next);
    _rerun();
  }

  Future<void> _toggleGrid() async {
    setState(() => _grid = !_grid);
    try {
      await (await SharedPreferences.getInstance()).setString(_layoutKey, _grid ? 'grid' : 'list');
    } catch (_) {}
  }

  void _openMedia(AnilistMedia media) {
    _history.addRecent(media);
    openAnilistSearchTitle(context, category: media.category, id: media.id, title: media.title, coverUrl: media.coverUrl);
  }

  void _onEdited(AnilistSearchMedia edited) {
    final i = _items.indexWhere((m) => m.id == edited.id);
    if (i >= 0) setState(() => _items[i] = edited);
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
    final active = media ? activeAnilistFilters(_query, catalog: _catalog) : const <AnilistActiveFilter>[];
    final tag = _query.tag != null ? _catalog?.tagNamed(_query.tag!) : null;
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
                      tooltip: S.current.Srch_Go,
                      icon: const Icon(Icons.search_rounded),
                      onPressed: () => setState(() {
                        _stage = AnilistSearchStage.notStarted;
                        _focus.requestFocus();
                      }),
                    ),
                  if (tag != null)
                    IconButton(
                      tooltip: tag.name,
                      icon: const Icon(Icons.info_outline_rounded),
                      onPressed: () => showAnilistTagInfo(context, tag),
                    ),
                  IconButton(
                    key: const ValueKey('alx-search-layout'),
                    tooltip: _grid ? S.current.Srch_Display_List : S.current.Srch_Display_Grid,
                    onPressed: _toggleGrid,
                    icon: Icon(_grid ? Icons.view_agenda_outlined : Icons.grid_view_rounded),
                  ),
                  if (media)
                    IconButton(
                      key: const ValueKey('alx-search-filters'),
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
              key: const ValueKey('alx-search-field'),
              focusNode: _focus,
              controller: _controller,
              autofocus: _back && (widget.query.search ?? '').isEmpty && !widget.browse,
              onTapOutside: (_) => _focus.unfocus(),
              textInputAction: TextInputAction.search,
              onChanged: _onChanged,
              onSubmitted: (value) {
                if (value.trim().isNotEmpty || (_kind.isMedia && _query.hasFilters)) _run(value);
              },
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: S.current.Srch_Hint_In(AnilistLabels.kind(_kind)),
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
              key: const ValueKey('alx-search-clear'),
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

  /// Anime / Manga / Characters / Staff / Studios / Users: a tap searches that kind.
  Widget _pills(ThemeData theme) {
    final scheme = theme.colorScheme;
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        itemCount: AnilistSearchKind.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final kind = AnilistSearchKind.values[i];
          final selected = kind == _kind;
          return Material(
            key: ValueKey('alx-search-pill-${kind.name}'),
            color: selected ? scheme.inverseSurface : scheme.surfaceContainerHigh,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _pickKind(kind),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Center(
                  child: Text(
                    AnilistLabels.kind(kind),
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
  Widget _activeFilters(List<AnilistActiveFilter> active) {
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
      case AnilistSearchStage.notStarted:
        return AnilistSearchHomeView(
          history: _history,
          suggestions: _suggestions,
          onQuery: _run,
          onOpen: _openMedia,
        );
      case AnilistSearchStage.started:
        return const Align(
          alignment: Alignment.topCenter,
          child: Padding(padding: EdgeInsets.only(top: 60), child: CircularProgressIndicator()),
        );
      case AnilistSearchStage.empty:
        return _message(
          icon: Icons.search_off_rounded,
          title: S.current.Srch_No_Results,
          hint: S.current.Srch_No_Results_Hint,
        );
      case AnilistSearchStage.error:
        return _message(
          icon: Icons.cloud_off_rounded,
          title: S.current.Al_Load_Failed,
          action: FilledButton.tonalIcon(
            onPressed: () => _run(_text, record: false),
            icon: const Icon(Icons.refresh_rounded),
            label: Text(S.current.Srch_Retry),
          ),
        );
      case AnilistSearchStage.loaded:
        return _results(context);
    }
  }

  Widget _results(BuildContext context) {
    final sliver = _kind.isMedia
        ? anilistMediaResultsSliver(
            context,
            items: _items,
            grid: _grid,
            editable: _service.signedIn,
            onOpen: (item) => _openMedia(item.media),
            onEdited: _onEdited,
          )
        : anilistHitResultsSliver(hits: _hits, grid: _grid);
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 600 && !_moreFailed) _loadMore();
        return false;
      },
      child: CustomScrollView(
        key: PageStorageKey('alx-search-results-${_kind.name}'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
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
