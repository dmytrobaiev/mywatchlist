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

  bool get _isSpecialPage =>
      _specialQuery &&
      (_stage != SearchStage.notStarted ||
          (widget.searchQuery?.trim().startsWith('#') ?? false));

  Widget _buildSearchBar(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasText = _searchController.text.isNotEmpty;
    final canClear = hasText || _filters.isNotEmpty;
    final loadedAll = _category == SearchCategory.all && _stage == SearchStage.loaded && _allTabs.isNotEmpty;
    final isMedia = SearchCategory.isMedia(_category);
    return Material(
      color: theme.colorScheme.surface,
      elevation: 0,
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_isSpecialPage)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(4, 6, 8, 6),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                      icon: const BackButtonIcon(),
                      onPressed: widget.showBackButton
                          ? () => Navigator.maybePop(context)
                          : _clearAll,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        SpecialQuery.displayTitle(_searchController.text, S.current) ??
                            _searchController.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (isMedia) _buildLayoutToggleButton(theme),
                    _buildFilterButton(theme),
                  ],
                ),
              )
            else
              Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  widget.showBackButton ? 4 : 14,
                  6,
                  8,
                  6,
                ),
                child: Row(
                  children: [
                    if (widget.showBackButton)
                      IconButton(
                        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                        icon: const BackButtonIcon(),
                        onPressed: () => Navigator.maybePop(context),
                      ),
                    Expanded(
                      child: AnimatedBuilder(
                        animation: _shakeController,
                        builder: (context, child) {
                          final t = _shakeController.value;
                          final dx = t == 0.0 ? 0.0 : math.sin(t * math.pi * 4) * (1.0 - t) * 7.0;
                          return Transform.translate(offset: Offset(dx, 0), child: child);
                        },
                        child: Container(
                          height: 42,
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            children: [
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _focusNode.requestFocus(),
                                child: Padding(
                                  padding: const EdgeInsetsDirectional.only(start: 14, end: 8),
                                  child: Icon(
                                    Icons.search_rounded,
                                    size: 20,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              Expanded(child: _buildField(theme)),
                              if (canClear)
                                IconButton(
                                  tooltip: S.current.Srch_Clear,
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                  onPressed: _clearAll,
                                )
                              else
                                const SizedBox(width: 12),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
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
              Divider(
                height: 1,
                thickness: 0.5,
                color: scheme.outlineVariant.withValues(alpha: 0.35),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCollapsibleSearchChrome(BuildContext context) {
    final theme = Theme.of(context);
    final surface = theme.colorScheme.surface;
    if (_collapsibleSearchChromeHeight == 0) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: _scrollChrome,
      builder: (context, _) {
        final showCollapsible = _scrollChrome.visible;
        return SmoothCollapse(
          expanded: showCollapsible,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.55, 1.0],
                colors: [
                  surface.withValues(alpha: 0.92),
                  surface.withValues(alpha: 0.58),
                  surface.withValues(alpha: 0.0),
                ],
              ),
            ),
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
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCategoryPills(ThemeData theme) {
    final scheme = theme.colorScheme;
    final hideForums = Preferences.content.hideForumsInSearch;
    final hideClubs = Preferences.content.hideClubsInSearch;
    final categories = SearchCategory.values
        .where(
          (cat) =>
              cat != SearchCategory.all &&
              !(hideForums && cat == SearchCategory.forum) &&
              !(hideClubs && cat == SearchCategory.club),
        )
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

  Widget _buildField(ThemeData theme) {
    final scheme = theme.colorScheme;
    return TextField(
      focusNode: _focusNode,
      controller: _searchController,
      onTapOutside: (_) => _focusNode.unfocus(),
      textInputAction: TextInputAction.search,
      onSubmitted: (value) {
        if (value.trim().isNotEmpty || _filters.isNotEmpty || SearchCategory.isBrowsable(_category)) {
          _runSearch(value);
        }
      },
      style: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: _specialQuery ? FontWeight.bold : FontWeight.normal,
      ),
      decoration: InputDecoration(
        hintText: _category == SearchCategory.all
            ? S.current.Srch_Hint_All
            : S.current.Srch_Hint_In(SearchOptions.categoryLabel(_category)),
        hintStyle: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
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
