import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_feeds.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_states.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The whole list behind a section of the Simkl Explore tab: one catalogue, one list at a time
/// (a poster grid, or Simkl's calendar rows for the schedule): trending (today, week, month) and
/// the airing schedule (movies: the releases) from Simkl's CDN, new premieres, coming soon, best
/// titles and the paged genre browse from the API. Movies have no premieres and no best list.
/// The chips switch the list; each list has its own options row (period, day, bucket, genre,
/// sort, and the format of anime).
class SimklFeedBrowsePage extends StatefulWidget {
  const SimklFeedBrowsePage({super.key, required this.initial, this.service});

  /// The list it opens on, with its options (the section's).
  final SimklFeedQuery initial;

  /// Test hook; defaults to the shared Simkl discover service.
  final SimklDiscoverService? service;

  @override
  State<SimklFeedBrowsePage> createState() => _SimklFeedBrowsePageState();
}

enum _Load { loading, ready, failed }

/// The loaded pages of one query.
class _Pages {
  final List<SimklMedia> items;
  final int page;
  final bool hasMore;

  const _Pages(this.items, this.page, this.hasMore);
}

class _SimklFeedBrowsePageState extends State<SimklFeedBrowsePage> {
  final Map<SimklFeedQuery, _Pages> _loaded = {};

  /// The options last picked per feed, so switching feeds keeps them.
  final Map<SimklFeed, SimklFeedQuery> _perFeed = {};
  late SimklFeedQuery _query = widget.initial;
  _Load _feedState = _Load.loading;
  /// The queries whose next page is loading, or failed to: each list keeps its own.
  final Set<SimklFeedQuery> _loadingMore = {};
  final Set<SimklFeedQuery> _moreFailed = {};
  int _token = 0;

  /// The user's list by Simkl id, for the schedule (My shows, status dots, finale badges).
  Map<int, ListEntryView> _list = const {};
  bool _mine = false;

  SimklDiscoverService get _service => widget.service ?? SimklDiscoverService.instance;

  SimklKind get _kind => _query.kind;

  @override
  void initState() {
    super.initState();
    _loadFeed();
  }

  /// The user's list of the catalogue, read only for the schedule (the one list that shows it).
  bool _listAsked = false;

  void _loadList() {
    if (_listAsked || _query.feed != SimklFeed.airing || !simklSignedIn) return;
    _listAsked = true;
    simklListByIdOf([_kind]).then((list) {
      if (mounted) setState(() => _list = list);
    });
  }

  Future<void> _loadFeed({bool force = false}) async {
    final query = _query;
    _loadList();
    // Any older load is now stale, even when this list is served from memory.
    final token = ++_token;
    if (!force) {
      final kept = _loaded[query];
      final cached = kept == null ? HomeSectionCache.fresh<List<SimklMedia>>(query.cacheKey, const Duration(minutes: 30)) : null;
      if (kept != null || cached != null) {
        _loaded[query] ??= _Pages(cached!, 1, query.paged && cached.length >= SimklDiscoverService.pageSize);
        setState(() => _feedState = _Load.ready);
        return;
      }
    } else {
      _service.cdn.invalidate();
    }
    setState(() {
      _feedState = _Load.loading;
      _moreFailed.remove(query);
    });
    try {
      final page = await query.load(_service);
      HomeSectionCache.put(query.cacheKey, page.items);
      if (!mounted || token != _token) return;
      setState(() {
        _loaded[query] = _Pages(page.items, 1, page.hasMore);
        _feedState = _Load.ready;
      });
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() => _feedState = _Load.failed);
    }
  }

  /// Next page of the genre browse; started when the end of the grid is built.
  Future<void> _loadMore() async {
    final query = _query;
    final current = _loaded[query];
    if (_loadingMore.contains(query) || current == null || !current.hasMore) return;
    setState(() {
      _loadingMore.add(query);
      _moreFailed.remove(query);
    });
    try {
      final next = await query.load(_service, page: current.page + 1);
      if (!mounted) return;
      final seen = {for (final m in current.items) m.simklId};
      setState(() {
        _loaded[query] = _Pages(
          [...current.items, for (final m in next.items) if (seen.add(m.simklId)) m],
          current.page + 1,
          next.hasMore,
        );
        _loadingMore.remove(query);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingMore.remove(query);
        _moreFailed.add(query);
      });
    }
  }

  void _pick(SimklFeedQuery query) {
    if (query == _query) return;
    _perFeed[_query.feed] = _query;
    _query = query;
    _loadFeed();
  }

  void _pickFeed(SimklFeed feed) {
    if (feed == _query.feed) return;
    _pick(_perFeed[feed] ?? SimklFeedQuery(feed, kind: _kind));
  }

  @override
  Widget build(BuildContext context) {
    final pages = _loaded[_query];
    final items = pages?.items ?? const <SimklMedia>[];
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => _loadFeed(force: true),
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              floating: true,
              snap: true,
              title: Text(simklKindLabel(_kind)),
            ),
            SliverToBoxAdapter(
              child: _ChipRow(children: [
                for (final feed in SimklFeed.of(_kind))
                  ChoiceChip(
                    label: Text(feed.exploreTitleOf(_kind)),
                    selected: feed == _query.feed,
                    onSelected: (_) => _pickFeed(feed),
                  ),
              ]),
            ),
            SliverToBoxAdapter(child: _OptionsRow(query: _query, onPick: _pick)),
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            ..._content(context, _feedState, items, pages),
            SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
          ],
        ),
      ),
    );
  }

  /// The schedule of the picked day as Simkl's calendar rows: exact time, Premiere / Finale
  /// badges, the user's status; My shows / All anime once the list is known.
  List<Widget> _schedule(BuildContext context, List<SimklMedia> items) {
    final rows = [
      for (final m in items)
        if (!_mine || _list.containsKey(m.simklId)) SimklAiring(m, _list[m.simklId]),
    ];
    return [
      if (_list.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 0, 15, 8),
            child: SimklMineSwitch(kind: _kind, mine: _mine, onChanged: (v) => setState(() => _mine = v)),
          ),
        ),
      if (rows.isEmpty)
        SliverToBoxAdapter(
          child: HomeMessage(icon: Icons.event_busy_outlined, text: S.of(context).Sk_Feed_Empty),
        )
      else
        SliverList.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) => SimklAiringTile(
            airing: rows[i],
            onTap: () => openSimklMedia(context, rows[i].media, service: _service),
          ),
        ),
    ];
  }

  List<Widget> _content(BuildContext context, _Load state, List<SimklMedia> items, _Pages? pages) {
    final s = S.of(context);
    switch (state) {
      case _Load.loading:
        return const [
          SliverToBoxAdapter(child: Padding(padding: EdgeInsets.only(top: 24), child: SimklRowSkeleton())),
        ];
      case _Load.failed:
        return [
          SliverToBoxAdapter(
            child: HomeMessage(
              icon: Icons.cloud_off_outlined,
              text: s.Sk_Load_Failed,
              actionLabel: s.Skpe_Retry,
              onAction: () => _loadFeed(force: true),
            ),
          ),
        ];
      case _Load.ready:
        if (items.isEmpty) {
          return [
            SliverToBoxAdapter(
              child: HomeMessage(
                icon: Icons.movie_filter_outlined,
                text: s.Sk_Feed_Empty,
              ),
            ),
          ];
        }
        if (_query.feed == SimklFeed.airing) return _schedule(context, items);
        return [
          SimklMediaGrid(items: items, onTap: (media) => openSimklMedia(context, media, service: _service)),
          if (pages != null && pages.hasMore)
            SliverToBoxAdapter(
              child: _moreFailed.contains(_query)
                  ? HomeMessage(
                      icon: Icons.cloud_off_outlined,
                      text: s.Sk_Load_Failed,
                      actionLabel: s.Skpe_Retry,
                      onAction: _loadMore,
                    )
                  : _LoadMore(key: ValueKey('${_query.cacheKey}:${pages.page}'), onShown: _loadMore),
            ),
        ];
    }
  }
}

/// Spinner at the end of a paged grid; asks for the next page once it is built (slivers are
/// built only near the viewport, so this runs when the user nears the end).
class _LoadMore extends StatefulWidget {
  const _LoadMore({super.key, required this.onShown});

  final VoidCallback onShown;

  @override
  State<_LoadMore> createState() => _LoadMoreState();
}

class _LoadMoreState extends State<_LoadMore> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onShown();
    });
  }

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3))),
      );
}

/// A horizontal row of chips, padded like the rest of the page.
class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 48,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 15),
          itemCount: children.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) => Center(child: children[i]),
        ),
      );
}

/// The options of the selected list: format first (API lists), then period (trending), day
/// (schedule), bucket (best), or genre and sort (genres).
class _OptionsRow extends StatelessWidget {
  const _OptionsRow({required this.query, required this.onPick});

  final SimklFeedQuery query;
  final ValueChanged<SimklFeedQuery> onPick;

  @override
  Widget build(BuildContext context) {
    final chips = <Widget>[
      if (query.hasFormat)
        _MenuChip<SimklFormat>(
          label: SimklFeedLabels.format(query.format),
          values: SimklFormat.values,
          selected: query.format,
          labelOf: SimklFeedLabels.format,
          onPick: (f) => onPick(query.copyWith(format: f)),
        ),
      ...switch (query.feed) {
        SimklFeed.trending => [
            for (final w in SimklTrendingWindow.values)
              _option(SimklFeedLabels.window(w), query.window == w, () => onPick(query.copyWith(window: w))),
          ],
        SimklFeed.airing => [
            if (query.kind == SimklKind.anime)
            ActionChip(
              avatar: const Icon(Icons.calendar_month_outlined, size: 18),
              label: Text(S.current.Skr_Calendar),
              visualDensity: VisualDensity.compact,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SimklCalendarPage()),
              ),
            ),
            for (var d = 0; d < simklScheduleDays; d++)
              _option(SimklFeedLabels.day(d), query.dayOffset == d, () => onPick(query.copyWith(dayOffset: d))),
          ],
        SimklFeed.best => [
            for (final b in SimklBest.values)
              _option(SimklFeedLabels.best(b), query.best == b, () => onPick(query.copyWith(best: b))),
          ],
        SimklFeed.genres => [
            _MenuChip<String>(
              label: SimklFeedLabels.genre(query.genre),
              values: simklGenresOf(query.kind),
              selected: query.genre,
              labelOf: SimklFeedLabels.genre,
              onPick: (g) => onPick(query.copyWith(genre: g)),
            ),
            _MenuChip<SimklGenreSort>(
              label: SimklFeedLabels.sort(query.sort),
              values: SimklGenreSort.values,
              selected: query.sort,
              labelOf: SimklFeedLabels.sort,
              onPick: (v) => onPick(query.copyWith(sort: v)),
            ),
          ],
        SimklFeed.premieres || SimklFeed.soon => const <Widget>[],
      },
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return _ChipRow(children: chips);
  }

  static Widget _option(String label, bool selected, VoidCallback onTap) => ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => onTap(),
      );
}

/// A chip that opens a menu of [values]; a long list (genres) scrolls inside the menu.
class _MenuChip<T> extends StatelessWidget {
  const _MenuChip({
    super.key,
    required this.label,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onPick,
  });

  final String label;
  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MenuAnchor(
      style: MenuStyle(
        maximumSize: WidgetStatePropertyAll(Size(280, MediaQuery.sizeOf(context).height * 0.6)),
      ),
      menuChildren: [
        for (final value in values)
          MenuItemButton(
            leadingIcon: Icon(
              value == selected ? Icons.check_rounded : null,
              size: 20,
              color: scheme.primary,
            ),
            onPressed: () => onPick(value),
            child: Text(labelOf(value)),
          ),
      ],
      builder: (context, controller, _) => ActionChip(
        label: Text(label),
        avatar: Icon(Icons.arrow_drop_down_rounded, color: scheme.onSurfaceVariant),
        visualDensity: VisualDensity.compact,
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}
