part of 'general_search_screen.dart';

/// The bar on top: back or clear, the search field, quick List/Grid toggle,
/// the filter button, category pills (excluding All), and active filter chips.
extension _SearchBar on _GeneralSearchScreenState {
  bool get _hasCollapsibleCategoryPills {
    final loadedAll = _category == SearchCategory.all &&
        _stage == SearchStage.loaded &&
        _allTabs.isNotEmpty;
    return !loadedAll && !_specialQuery;
  }

  bool get _hasCollapsibleActiveFilters => _filters.isNotEmpty && !_specialQuery;

  double get _collapsibleSearchChromeHeight {
    var h = 0.0;
    if (_hasCollapsibleCategoryPills) h += 44.0;
    if (_hasCollapsibleActiveFilters) h += 44.0;
    return h;
  }

  Widget _buildSearchBar(BuildContext context) {
    final theme = Theme.of(context);
    final hasText = _searchController.text.isNotEmpty;
    final loadedAll = _category == SearchCategory.all && _stage == SearchStage.loaded && _allTabs.isNotEmpty;
    final isMedia = SearchCategory.isMedia(_category);
    return Material(
      color: theme.colorScheme.surface,
      elevation: 1,
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  _buildLeading(hasText),
                  if (_specialQuery) _buildSpecialTag(theme),
                  Expanded(child: _buildField()),
                  if (isMedia) _buildLayoutToggleButton(theme),
                  _buildFilterButton(theme),
                ],
              ),
            ),
            // Hidden under an open panel, as in DailyAL: the panel's category tab replaces them.
            if (loadedAll)
              TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  for (final tab in _allTabs) Tab(text: SearchOptions.categoryLabel(tab)),
                ],
              )
            else if (_collapsibleSearchChromeHeight == 0)
              const Divider(height: 1, thickness: 0.5),
          ],
        ),
      ),
    );
  }

  Widget _buildCollapsibleSearchChrome(BuildContext context) {
    final theme = Theme.of(context);
    if (_collapsibleSearchChromeHeight == 0) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: _scrollChrome,
      builder: (context, _) {
        final showCollapsible = _scrollChrome.visible;
        return SmoothCollapse(
          expanded: showCollapsible,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: Material(
            color: theme.colorScheme.surface,
            elevation: 1,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_hasCollapsibleCategoryPills) _buildCategoryPills(theme),
                if (_hasCollapsibleActiveFilters)
                  _ActiveFilters(
                    filters: _filters,
                    category: _category,
                    onRemove: _removeFilter,
                    onRemoveGenre: _setGenreOff,
                  ),
                const Divider(height: 1, thickness: 0.5),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCategoryPills(ThemeData theme) {
    final scheme = theme.colorScheme;
    final categories = SearchCategory.values
        .where((cat) => cat != SearchCategory.all)
        .toList(growable: false);
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final cat = categories[index];
          final selected = cat == _category;
          return Material(
            color: selected ? scheme.inverseSurface : scheme.surfaceContainerHigh,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _selectCategoryQuick(cat),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Center(
                  child: Text(
                    SearchOptions.categoryLabel(cat),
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

  Widget _buildLayoutToggleButton(ThemeData theme) {
    return IconButton(
      tooltip: _display.isGrid ? S.current.Srch_Display_List : S.current.Srch_Display_Grid,
      onPressed: _toggleDisplayLayout,
      icon: Icon(_display.isGrid ? Icons.view_agenda_outlined : Icons.grid_view_rounded),
    );
  }

  Widget _buildLeading(bool hasText) {
    if (hasText || _filters.isNotEmpty) {
      return IconButton(
        tooltip: S.current.Srch_Clear,
        icon: const Icon(Icons.close_rounded),
        onPressed: _clearAll,
      );
    }
    if (widget.showBackButton) {
      return IconButton(
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        icon: const BackButtonIcon(),
        onPressed: () => Navigator.maybePop(context),
      );
    }
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 12),
      child: Icon(Icons.search_rounded),
    );
  }

  Widget _buildSpecialTag(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      margin: const EdgeInsets.only(right: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        S.current.Srch_Special,
        style: theme.textTheme.bodySmall?.copyWith(
          fontStyle: FontStyle.italic,
          fontWeight: FontWeight.bold,
          color: theme.colorScheme.onPrimaryContainer,
        ),
      ),
    );
  }

  Widget _buildField() {
    return TextField(
      focusNode: _focusNode,
      controller: _searchController,
      textInputAction: TextInputAction.search,
      onSubmitted: (value) {
        if (value.trim().isNotEmpty || _filters.isNotEmpty || SearchCategory.isBrowsable(_category)) {
          _runSearch(value);
        }
      },
      style: TextStyle(fontWeight: _specialQuery ? FontWeight.bold : FontWeight.normal),
      decoration: InputDecoration(
        hintText: _category == SearchCategory.all
            ? S.current.Srch_Hint_All
            : S.current.Srch_Hint_In(SearchOptions.categoryLabel(_category)),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
      ),
    );
  }

  Widget _buildFilterButton(ThemeData theme) {
    final count = _specialQuery ? 0 : _filters.activeCount;
    return IconButton(
      tooltip: S.current.Srch_Tab_Filter,
      onPressed: () async {
        _focusNode.unfocus();
        _scrollChrome.show();
        final result = await showSearchFilterSheet(
          context,
          category: _category,
          filters: _filters,
          display: _display,
        );
        if (result != null && mounted) _applyPanel(result);
      },
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text('$count'),
        child: Icon(count > 0 ? Icons.filter_alt_rounded : Icons.filter_alt_outlined),
      ),
    );
  }
}
