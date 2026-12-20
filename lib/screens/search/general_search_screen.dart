import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType, DisplayType, gotoPage;
import 'package:mywatchlist/enums.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/home_screen.dart' show ShellBackInterceptorScope;
import 'package:mywatchlist/screens/search/search_catalog.dart';
import 'package:mywatchlist/screens/search/search_filter_panel.dart';
import 'package:mywatchlist/screens/search/search_filters.dart';
import 'package:mywatchlist/screens/search/search_history.dart';
import 'package:mywatchlist/screens/search/search_home_view.dart';
import 'package:mywatchlist/screens/search/search_options.dart';
import 'package:mywatchlist/screens/search/search_queries.dart';
import 'package:mywatchlist/screens/search/search_service.dart';
import 'package:mywatchlist/screens/search/search_sources.dart';
import 'package:mywatchlist/screens/search/search_tiles.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/MAL/home/animegridcard.dart';
import 'package:mywatchlist/screens/seasonal/season_utils.dart' show SeasonKey;
import 'package:mywatchlist/screens/seasonal/seasonal_data.dart' show entryFromAnime;
import 'package:mywatchlist/screens/seasonal/seasonal_screen.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/list_sort_filter.dart' show ListDisplay;
import 'package:mywatchlist/widgets/common/scroll_chrome.dart';
import 'package:mywatchlist/widgets/common/smooth_collapse.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/user_list_tab.dart' show listGridDelegate, listGridPadding;

import 'package:mywatchlist/widgets/common/select/select.dart' show SelectOption, labelOf;
import 'package:mywatchlist/widgets/MAL/search/filtermodal.dart';

part 'search_active_filters.dart';
part 'search_bar_part.dart';
part 'search_logic.dart';
part 'search_results_part.dart';


/// Where the search is: before a search (history, autocomplete), running, with results, with none,
/// or failed.
enum SearchStage { notStarted, started, loaded, empty, error }

/// Search over anime, manga, characters, people, users, forum topics, articles, clubs and interest
/// stacks, with filters, special `#` queries, search by MyAnimeList id and autocomplete.
///
/// Other screens open it with the constructor or, more simply, with one of the entry points:
/// [byQuery], [byGenre], [byStudio], [byMagazine], [byTag], [bySeason], [byRanking],
/// [byMangaRanking], [bySuggested], [byUser]. `AppRoutes.openSearch` pushes it too.
class GeneralSearchScreen extends StatefulWidget {
  final String? searchQuery;
  final bool autoFocus;
  final bool showBackButton;
  final String category;

  /// Initial filters in the shape older callers use (genres by name, a producer or magazine,
  /// a news / featured tag). Read once, when the screen opens.
  final Map<String, FilterOption>? filterOutputs;

  /// Initial filters, typed. Wins over [filterOutputs] when both are given.
  final SearchFilters? filters;

  const GeneralSearchScreen({
    super.key,
    this.searchQuery,
    this.category = SearchCategory.anime,
    this.showBackButton = false,
    this.autoFocus = false,
    this.filterOutputs,
    this.filters,
  });

  // --- Entry points ---------------------------------------------------------------------------

  /// Searches [query] in [category] (all categories by default).
  static GeneralSearchScreen byQuery(
    String query, {
    String category = SearchCategory.all,
    bool showBackButton = true,
  }) =>
      GeneralSearchScreen(searchQuery: query, category: category, showBackButton: showBackButton);

  /// Anime or manga with the given genres. Names are matched in any spelling (`Slice_of_Life`,
  /// `Slice of Life`), [ids] are MyAnimeList genre ids, [excluded] are names to leave out.
  static GeneralSearchScreen byGenre({
    List<String> names = const [],
    List<int> ids = const [],
    List<String> excluded = const [],
    String category = SearchCategory.anime,
  }) {
    final manga = category == SearchCategory.manga;
    final include = <int>{
      ...SearchCatalog.genreIds(names, manga: manga),
      for (final id in ids)
        if (SearchCatalog.genresEng(manga: manga).containsKey(id)) id,
    }.toList();
    final exclude = SearchCatalog.genreIds(excluded, manga: manga).where((id) => !include.contains(id)).toList();
    return GeneralSearchScreen(
      category: manga ? SearchCategory.manga : SearchCategory.anime,
      showBackButton: true,
      filters: SearchFilters.empty.set(FilterKey.genresIn, include).set(FilterKey.genresOut, exclude),
    );
  }

  /// Anime of one studio (producer). [name] is shown when the id is not in the catalog.
  static GeneralSearchScreen byStudio({required int id, String? name}) => GeneralSearchScreen(
        category: SearchCategory.anime,
        showBackButton: true,
        filters: SearchFilters.empty
            .set(FilterKey.producer, id)
            .set(FilterKey.producerLabel, SearchCatalog.producerName(id) == null ? name : null),
      );

  /// Manga of one magazine. [name] is shown when the id is not in the catalog.
  static GeneralSearchScreen byMagazine({required int id, String? name}) => GeneralSearchScreen(
        category: SearchCategory.manga,
        showBackButton: true,
        filters: SearchFilters.empty
            .set(FilterKey.magazine, id)
            .set(FilterKey.magazineLabel, SearchCatalog.magazineName(id) == null ? name : null),
      );

  /// News or featured articles with one tag (the tag key, e.g. `Interview` or `New Anime`).
  static GeneralSearchScreen byTag(String tag, {bool news = false}) => GeneralSearchScreen(
        category: news ? SearchCategory.news : SearchCategory.featured,
        showBackButton: true,
        filters: SearchFilters.empty.set(FilterKey.tag, tag),
      );

  /// Anime of a season: displays `#<season>@<year>` preset backed by native filters.
  static GeneralSearchScreen bySeason(SeasonType season, int year) => GeneralSearchScreen(
        searchQuery: SpecialQuery.season(season, year),
        category: SearchCategory.anime,
        filters: SearchFilters.forSeason(season, year),
        showBackButton: true,
      );

  /// An anime ranking: displays `#<ranking>` preset backed by native filters.
  static GeneralSearchScreen byRanking(RankingType type) => GeneralSearchScreen(
        searchQuery: SpecialQuery.animeRanking(type),
        category: SearchCategory.anime,
        filters: SearchFilters.forAnimeRanking(type),
        showBackButton: true,
      );

  /// A manga ranking: displays `#<ranking>@manga` preset backed by native filters.
  static GeneralSearchScreen byMangaRanking(MangaRanking type) => GeneralSearchScreen(
        searchQuery: SpecialQuery.mangaRanking(type),
        category: SearchCategory.manga,
        filters: SearchFilters.forMangaRanking(type),
        showBackButton: true,
      );

  /// The signed-in user's suggestions (`anime` or `manga`).
  static GeneralSearchScreen bySuggested({String category = SearchCategory.anime}) =>
      GeneralSearchScreen(
        searchQuery: SpecialQuery.suggested(category),
        category: category,
        showBackButton: true,
      );

  /// MyAnimeList users matching [username].
  static GeneralSearchScreen byUser(String username) => GeneralSearchScreen(
        searchQuery: username,
        category: SearchCategory.user,
        showBackButton: true,
      );

  @override
  State<GeneralSearchScreen> createState() => _GeneralSearchScreenState();
}

class _GeneralSearchScreenState extends State<GeneralSearchScreen> with TickerProviderStateMixin {
  static const SearchService _service = SearchService();
  static const Duration _suggestDelay = Duration(milliseconds: 400);

  final FocusNode _focusNode = FocusNode();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ScrollChromeController _scrollChrome = ScrollChromeController();
  ValueNotifier<bool>? _shellNav;
  ShellBackInterceptorScope? _shellBackScope;
  VoidCallback? _unregisterShellBack;
  final SearchHistory _history = SearchHistory.instance;
  final ValueNotifier<SuggestionState> _suggestions = ValueNotifier(SuggestionState.idle);

  late String _category;
  late SearchFilters _filters;
  SearchDisplay _display = SearchDisplay.defaults;

  SearchStage _stage = SearchStage.notStarted;
  SearchStage _loadMoreStage = SearchStage.notStarted;

  /// Why the last search failed (shown by the error state).
  SearchFailureKind _failure = SearchFailureKind.source;
  SearchPage? _page;
  SearchRequest? _request;
  bool _showPanel = false;
  bool _specialQuery = false;
  bool _specialTagBackspace = false;
  String _lastQueryText = '';

  /// Bumped by every search / reset; an answer that comes back with an older value is dropped.
  int _searchToken = 0;
  int _suggestToken = 0;
  Timer? _suggestTimer;

  /// Tabs of the "all" view: one per category that has results.
  List<String> _allTabs = const [];
  TabController? _tabController;

  void _set(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  @override
  void initState() {
    super.initState();
    _category = widget.category;
    _filters = widget.filters?.forCategory(_category) ??
        SearchFilters.fromOutputs(widget.filterOutputs, category: _category);
    _loadDisplay();

    final initial = widget.searchQuery?.trim() ?? '';
    if (initial.isNotEmpty) {
      _lastQueryText = initial;
      _searchController.text = initial;
      _specialQuery =
          initial.startsWith('#') && SpecialQuery.parse(initial.substring(1)) != null;
      _specialTagBackspace = _specialQuery;
    }

    _searchController.addListener(_onTextChanged);
    _scrollController.addListener(_onScroll);
    _scrollChrome.addListener(_syncShellNav);

    if (widget.autoFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
    if (initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _runSearch(initial, replace: true);
      });
    } else if (_filters.isNotEmpty || SearchCategory.isBrowsable(_category)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _runSearch('');
      });
    }
  }

  Future<void> _loadDisplay() async {
    await _history.load();
    _set(() {
      _display = SearchDisplay(
        type: _history.displayType,
        subType: _history.displaySubType,
        gridColumns: _history.gridAxisCount,
        gridHeight: _history.gridHeight,
        saveHeightPerLayout: _history.saveHeightPerLayout,
        gridHeights: Map.unmodifiable(_history.gridHeights),
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shellNav = ShellNavVisibilityScope.maybeOf(context);
    final nextBackScope = ShellBackInterceptorScope.maybeOf(context);
    if (nextBackScope != _shellBackScope) {
      _unregisterShellBack?.call();
      _shellBackScope = nextBackScope;
      _unregisterShellBack = nextBackScope?.register(_handleShellBack);
    }
  }

  void _syncShellNav() {
    final nav = _shellNav;
    if (nav != null && nav.value != _scrollChrome.visible) {
      nav.value = _scrollChrome.visible;
    }
  }

  bool _handleShellBack() {
    if (_showPanel) {
      _scrollChrome.show();
      _set(() => _showPanel = false);
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    _unregisterShellBack?.call();
    _scrollChrome.removeListener(_syncShellNav);
    _scrollChrome.dispose();
    if (_shellNav != null) _shellNav!.value = true;
    _suggestTimer?.cancel();
    _searchController.removeListener(_onTextChanged);
    _scrollController.removeListener(_onScroll);
    _searchController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    _tabController?.dispose();
    _suggestions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scaffold = Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: Column(
        children: [
          _buildSearchBar(context),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (_showPanel) return false;
                      return _scrollChrome.handleNotification(n);
                    },
                    child: _buildBody(context, topPadding: _collapsibleSearchChromeHeight),
                  ),
                ),
                if (!_showPanel)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: _buildCollapsibleSearchChrome(context),
                  ),
                if (_showPanel)
                  Positioned.fill(
                    child: SearchFilterPanel(
                      category: _category,
                      filters: _filters,
                      display: _display,
                      onApply: _applyPanel,
                      onClose: () {
                        _scrollChrome.show();
                        _set(() => _showPanel = false);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    // When embedded inside the home shell tab, ShellBackInterceptorScope
    // intercepts predictive back so closing Filters never also triggers goHome().
    if (_shellBackScope != null) return scaffold;
    return PopScope(
      canPop: !_showPanel,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _showPanel) {
          _scrollChrome.show();
          _set(() => _showPanel = false);
        }
      },
      child: scaffold,
    );
  }
}
