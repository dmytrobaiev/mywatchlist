import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_media_page.dart' show openAnilistMediaPage;
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_logic.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_source.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_views.dart';

export 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_logic.dart'
    show anilistInZone, anilistDayStart, anilistListStatus;

/// AniList's airing calendar on MyAnimeList's calendar layout (the one the Simkl app uses):
/// an Upcoming tab (the coming episodes by day, each with its countdown) and a Calendar tab
/// (the month as dots or daily posters, or the week as a strip over poster columns, with the
/// selected day's list below). Signed in, the "My titles" pill keeps the titles the viewer
/// watches, plans, paused or rewatches; search narrows by title (250 ms after the typing
/// stops); times follow the time zone setting.
///
/// Data: `Page.airingSchedules` by week ([AnilistCalendarSource]: batched, kept 15 min, never
/// polled). The countdowns tick once a minute, only while the page is on screen. A tap opens
/// the AniList title page; a long press on an aired episode past the viewer's progress asks,
/// then saves that progress on AniList.
class AnilistCalendarPage extends StatefulWidget {
  /// Signed-in state and the adult setting (tests pass their own).
  final AnilistDiscoverService? service;
  final AnilistCalendarSource? source;
  final AnilistListWrite? write;
  final ListStatusCache? statusCache;
  final DateTime Function()? now;
  final TimezonePref? zone;

  const AnilistCalendarPage({
    super.key,
    this.service,
    this.source,
    this.write,
    this.statusCache,
    this.now,
    this.zone,
  });

  @override
  State<AnilistCalendarPage> createState() => _AnilistCalendarPageState();
}

class _AnilistCalendarPageState extends State<AnilistCalendarPage> with SingleTickerProviderStateMixin {
  /// How far the calendar goes back and ahead of the current month.
  static const int _monthsBack = 3;
  static const int _monthsAhead = 6;

  late final AnilistCalendarSource _source = widget.source ??
      (widget.service != null ? AnilistCalendarSource(discover: widget.service) : AnilistCalendarSource.instance);
  late final TabController _tabs = TabController(length: 2, vsync: this, initialIndex: 1);
  late final TimezonePref _zone = widget.zone ?? Preferences.content.timezone;

  late DateTime _today = anilistZoneDay(_nowTime().toUtc(), _zone);
  late DateTime _day = _today;
  late DateTime _month = DateTime(_today.year, _today.month);
  late bool _mine = _source.signedIn;

  final TextEditingController _search = TextEditingController();
  final GlobalKey _dayListKey = GlobalKey();
  String _query = '';
  Timer? _queryDebounce;
  bool _searching = false;
  int _posterPage = 0;
  Timer? _ticker;
  bool _visible = true;

  /// The time the countdowns read: only the rows listening to it rebuild each minute.
  late final ValueNotifier<DateTime> _clock = ValueNotifier(_nowTime());

  /// The weeks on screen and their load.
  String? _weeksKey;
  Future<List<AnilistCalendarEpisode>>? _future;
  List<AnilistCalendarEpisode>? _peeked;

  /// [_byDayOf]'s last answer and what it was computed from.
  Map<DateTime, List<AnilistAiringGroup>> _byDay = const {};
  List<AnilistCalendarEpisode>? _byDayFrom;
  String? _byDayQuery;

  AnilistCalendarLayoutStore get _layout => AnilistCalendarLayoutStore.instance;
  DateTime _nowTime() => (widget.now ?? DateTime.now)();
  bool get _signedIn => _source.signedIn;
  bool get _week => _layout.value == AnilistCalendarLayout.week;
  DateTime get _firstMonth => DateTime(_today.year, _today.month - _monthsBack);
  DateTime get _lastMonth => DateTime(_today.year, _today.month + _monthsAhead);
  DateTime get _firstDay => _firstMonth;
  DateTime get _lastDay => DateTime(_lastMonth.year, _lastMonth.month + 1, 0);

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTab);
    _layout.addListener(_rebuild);
    _layout.ensureLoaded();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _queryDebounce?.cancel();
    _layout.removeListener(_rebuild);
    _tabs.removeListener(_onTab);
    _tabs.dispose();
    _search.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = (ModalRoute.isCurrentOf(context) ?? true) && TickerMode.of(context);
    _visible = visible;
    _syncTicker();
  }

  /// The minute ticker runs only while the page is on screen (a test clock stays still).
  void _syncTicker() {
    if (widget.now != null) return;
    if (_visible && _ticker == null) {
      _ticker = Timer.periodic(const Duration(minutes: 1), (_) => _tick());
      // Back on screen: the countdowns catch up at once.
      WidgetsBinding.instance.addPostFrameCallback((_) => _tick());
    } else if (!_visible) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  void _tick() {
    if (!mounted || !_visible) return;
    final now = _nowTime();
    final today = anilistZoneDay(now.toUtc(), _zone);
    if (today != _today) {
      setState(() {
        if (_day == _today) {
          _day = today;
          _month = DateTime(today.year, today.month);
        }
        _today = today;
      });
    }
    _clock.value = now;
  }

  void _onTab() {
    if (!_tabs.indexIsChanging) _rebuild();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// The week starts the current view needs.
  List<DateTime> _neededWeeks(int firstWeekday) {
    if (_tabs.index == 0) {
      final start = anilistWeekStart(_today, firstWeekday);
      return [start, DateTime(start.year, start.month, start.day + 7)];
    }
    if (_week) return [anilistWeekStart(_day, firstWeekday)];
    final grid = anilistMonthGrid(_month, firstWeekday);
    return [for (var i = 0; i < grid.length; i += 7) grid[i]];
  }

  Future<List<AnilistCalendarEpisode>> _futureFor(List<DateTime> weeks, {bool force = false}) {
    final mine = _mine && _signedIn;
    final key = '$mine|${weeks.map((d) => d.millisecondsSinceEpoch).join(',')}';
    if (force || key != _weeksKey || _future == null) {
      _weeksKey = key;
      // Weeks read less than 30 minutes ago show at once: no spinner, no request.
      _peeked = force ? null : _source.peekWeeks(weeks, mine: mine, zone: _zone);
      _future = _source.weeks(weeks, mine: mine, zone: _zone);
    }
    return _future!;
  }

  Future<void> _refresh() async {
    _source.clear();
    final firstWeekday = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final next = _futureFor(_neededWeeks(firstWeekday), force: true);
    setState(() {});
    try {
      await next;
    } catch (_) {}
  }

  /// The episodes by day, computed again only when the data or the search changed.
  Map<DateTime, List<AnilistAiringGroup>> _byDayOf(List<AnilistCalendarEpisode> data) {
    if (!identical(data, _byDayFrom) || _query != _byDayQuery) {
      _byDay = anilistAiringsByDay(data, zone: _zone, query: _query);
      _byDayFrom = data;
      _byDayQuery = _query;
    }
    return _byDay;
  }

  void _onQuery(String v) {
    _queryDebounce?.cancel();
    _queryDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted && v != _query) setState(() => _query = v);
    });
  }

  AnilistListWrite get _write => widget.write ?? AnilistListWrite.instance;

  /// An aired episode of a title on the viewer's list, past their progress.
  bool _canMark(AnilistAiringGroup g) {
    final e = g.entry;
    if (e == null || !_signedIn) return false;
    if (g.last.at.isAfter(_nowTime())) return false;
    return g.last.episode > e.progress;
  }

  /// Long press: asks, then saves the episode as the progress (Planning and Paused move to
  /// Watching, the last episode to Completed).
  Future<void> _mark(AnilistAiringGroup g) async {
    final entry = g.entry;
    if (entry == null) return;
    final ep = g.last;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.check_rounded),
          title: Text(S.current.Skr_Mark_Watched(ep.episode)),
          subtitle: Text(ep.media.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => Navigator.of(context).pop(true),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final total = ep.media.episodes;
    final status = total != null && total > 0 && ep.episode >= total
        ? 'COMPLETED'
        : entry.status == 'PLANNING' || entry.status == 'PAUSED'
            ? 'CURRENT'
            : null;
    try {
      final saved = await _write.save(AnilistEntryInput(id: entry.id, progress: ep.episode, status: status));
      final next = AnilistCalendarEntry.fromJson(saved) ??
          AnilistCalendarEntry(id: entry.id, status: status ?? entry.status, progress: ep.episode, score: entry.score);
      _source.updateEntry(ep.media.id, next);
      final listStatus = anilistListStatus(next.status);
      if (listStatus != null) {
        (widget.statusCache ?? ListStatusCache.instance).put(
          ep.media.id,
          CachedListStatus(
            status: listStatus.malValue(isAnime: true),
            score: next.score.round(),
            progress: next.progress,
            repeating: next.status == 'REPEATING',
          ),
          category: 'anime',
          tracker: AccountType.anilist,
        );
      }
      if (!mounted) return;
      final firstWeekday = MaterialLocalizations.of(context).firstDayOfWeekIndex;
      _futureFor(_neededWeeks(firstWeekday), force: true);
      setState(() {});
      messenger?.showSnackBar(SnackBar(content: Text(S.current.Sdp_Marked_Watched(ep.episode))));
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(S.current.Sk_Edit_Failed)));
    }
  }

  void _open(AnilistAiringGroup g) {
    final m = g.first.media;
    openAnilistMediaPage(context, id: m.id, title: m.title, coverUrl: m.coverUrl);
  }

  String _dayLabel(DateTime d) {
    final diff =
        DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(_today.year, _today.month, _today.day)).inDays;
    if (diff == 0) return S.current.Scf_Window_Today;
    if (diff == 1) return S.current.Scf_Tomorrow;
    if (diff == -1) return S.current.Skr_Yesterday;
    return DateFormat.MMMEd(Intl.getCurrentLocale()).format(d);
  }

  String _filterLabel(bool mine) => mine ? S.current.Alco_My_Titles : S.current.Skr_All_Anime;

  DateTime _clamp(DateTime d) {
    if (d.isBefore(_firstDay)) return _firstDay;
    if (d.isAfter(_lastDay)) return _lastDay;
    return d;
  }

  void _select(DateTime d, {bool reveal = false}) {
    setState(() {
      _day = d;
      _month = DateTime(d.year, d.month);
    });
    if (reveal) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _dayListKey.currentContext;
        if (ctx != null && ctx.mounted) {
          Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250), curve: Curves.easeOutCubic);
        }
      });
    }
  }

  void _step(int dir) {
    if (_week) {
      _select(_clamp(DateTime(_day.year, _day.month, _day.day + 7 * dir)));
      return;
    }
    final month = DateTime(_month.year, _month.month + dir);
    setState(() {
      _month = month;
      _day = month.year == _today.year && month.month == _today.month ? _today : _clamp(month);
      _posterPage = 0;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _clamp(_day),
      firstDate: _firstDay,
      lastDate: _lastDay,
    );
    if (picked != null && mounted) _select(DateTime(picked.year, picked.month, picked.day));
  }

  @override
  Widget build(BuildContext context) {
    final firstWeekday = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final future = _futureFor(_neededWeeks(firstWeekday));
    return Scaffold(
      appBar: AppBar(title: Text(S.current.Skr_Calendar)),
      body: FutureBuilder<List<AnilistCalendarEpisode>>(
        key: ValueKey(_weeksKey),
        future: future,
        initialData: _peeked,
        builder: (context, snap) {
          final waiting = snap.connectionState != ConnectionState.done && !snap.hasData;
          final data = snap.hasError || waiting ? null : snap.data;
          final byDay = data == null ? const <DateTime, List<AnilistAiringGroup>>{} : _byDayOf(data);
          final ready = data != null;
          final Widget status = snap.hasError && !waiting
              ? AnilistCalendarMessage(
                  icon: Icons.cloud_off_outlined,
                  text: S.current.Alc_Failed,
                  actionLabel: S.current.Hw_Retry,
                  onAction: _refresh,
                )
              : const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
          return Column(
            children: [
              TabBar(
                controller: _tabs,
                tabs: [Tab(text: S.current.Smp_Status_Upcoming), Tab(text: S.current.Skr_Calendar)],
              ),
              _toolbar(context),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _refresh,
                  child: CustomScrollView(
                    key: ValueKey(_tabs.index),
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      if (_tabs.index == 1) ..._calendarSlivers(context, byDay, ready, firstWeekday),
                      if (_tabs.index == 0 && ready) ..._upcomingSlivers(byDay),
                      if (!ready) SliverToBoxAdapter(child: status),
                      SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// "My titles ▾" filter, search and the ⋯ menu (daily posters).
  Widget _toolbar(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
      child: Row(
        children: [
          if (_signedIn && !_searching)
            PopupMenuButton<bool>(
              key: const ValueKey('anilist-calendar-filter'),
              tooltip: S.current.Skca_Titles_Filter,
              initialValue: _mine,
              onSelected: (v) => setState(() => _mine = v),
              itemBuilder: (_) => [
                for (final v in [true, false]) PopupMenuItem(value: v, child: Text(_filterLabel(v))),
              ],
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.calendar_view_month_outlined, size: 18, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Text(_filterLabel(_mine), style: theme.textTheme.labelLarge),
                    Icon(Icons.arrow_drop_down_rounded, color: scheme.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          if (_searching)
            Expanded(
              child: TextField(
                controller: _search,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: S.current.Search,
                  prefixIcon: const Icon(Icons.search_rounded),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                ),
                onChanged: _onQuery,
              ),
            )
          else
            const Spacer(),
          IconButton(
            tooltip: _searching ? MaterialLocalizations.of(context).closeButtonTooltip : S.current.Search,
            icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) {
                _queryDebounce?.cancel();
                _search.clear();
                _query = '';
              }
            }),
          ),
          PopupMenuButton<AnilistCalendarLayout>(
            tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (_) {
              final posters = _layout.lastMonth == AnilistCalendarLayout.posters;
              _layout.pick(posters ? AnilistCalendarLayout.dots : AnilistCalendarLayout.posters);
              _tabs.index = 1;
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: AnilistCalendarLayout.posters,
                checked: _layout.lastMonth == AnilistCalendarLayout.posters,
                child: Text(S.current.Skca_Daily_Posters),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _calendarSlivers(
    BuildContext context,
    Map<DateTime, List<AnilistAiringGroup>> byDay,
    bool ready,
    int firstWeekday,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = Intl.getCurrentLocale();
    final layout = _layout.value;
    final weekStart = anilistWeekStart(_day, firstWeekday);
    final canBack = _week ? weekStart.isAfter(anilistWeekStart(_firstDay, firstWeekday)) : _month.isAfter(_firstMonth);
    final canNext = _week ? anilistWeekStart(_lastDay, firstWeekday).isAfter(weekStart) : _lastMonth.isAfter(_month);
    final monthName =
        _month.year == _today.year ? DateFormat.MMMM(locale).format(_month) : DateFormat.yMMMM(locale).format(_month);
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Tooltip(
                message: _week ? S.current.Skca_Show_Month : S.current.Skca_Show_Week,
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: scheme.onSurface),
                  onPressed: () => _layout.pick(_week ? _layout.lastMonth : AnilistCalendarLayout.week),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          monthName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Icon(_week ? Icons.expand_more_rounded : Icons.expand_less_rounded),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: S.current.Skca_Go_To_Date,
            icon: const Icon(Icons.edit_calendar_outlined),
            onPressed: _pickDate,
          ),
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: scheme.surfaceContainerHigh,
              foregroundColor: _day == _today ? scheme.primary : scheme.onSurface,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () => _select(_today),
            child: Text(S.current.Today),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: _week ? S.current.Skca_Previous_Week : S.current.Skca_Previous_Month,
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: canBack ? () => _step(-1) : null,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: _week ? S.current.Skca_Next_Week : S.current.Skca_Next_Month,
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: canNext ? () => _step(1) : null,
          ),
        ],
      ),
    );
    final grid = anilistMonthGrid(_month, firstWeekday);
    final pages = layout == AnilistCalendarLayout.posters
        ? grid
            .where((d) => d.month == _month.month)
            .fold<int>(0, (n, d) => (byDay[d]?.length ?? 0) > n ? byDay[d]!.length : n)
        : 0;
    final page = pages == 0 ? 0 : _posterPage % pages;
    final groups = byDay[_day] ?? const <AnilistAiringGroup>[];
    return [
      SliverToBoxAdapter(child: header),
      if (pages > 1)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
            child: Row(
              children: [
                Text(S.current.Skca_Daily_Posters,
                    style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
                const Spacer(),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.chevron_left_rounded),
                  onPressed: () => setState(() => _posterPage = (page - 1 + pages) % pages),
                ),
                Text('${page + 1} / $pages', style: theme.textTheme.labelLarge),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.chevron_right_rounded),
                  onPressed: () => setState(() => _posterPage = (page + 1) % pages),
                ),
              ],
            ),
          ),
        ),
      SliverToBoxAdapter(
        child: switch (layout) {
          AnilistCalendarLayout.dots => AnilistMonthDots(
              month: _month,
              days: grid,
              byDay: byDay,
              selected: _day,
              today: _today,
              firstWeekday: firstWeekday,
              onSelect: _select,
            ),
          AnilistCalendarLayout.posters => AnilistMonthPosters(
              month: _month,
              days: grid,
              byDay: byDay,
              selected: _day,
              today: _today,
              firstDay: _firstDay,
              lastDay: _lastDay,
              firstWeekday: firstWeekday,
              page: page,
              onSelect: (d) => _select(d, reveal: true),
            ),
          AnilistCalendarLayout.week => AnilistWeekStrip(
              weekStart: weekStart,
              byDay: byDay,
              selected: _day,
              today: _today,
              onSelect: _select,
            ),
        },
      ),
      if (ready && _week)
        AnilistWeekPosters(
          weekStart: weekStart,
          byDay: byDay,
          selected: _day,
          onTap: _open,
          onLongPress: _mark,
          canLongPress: _canMark,
        ),
      if (ready && !_week) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: AnilistDayHeader(
              key: _dayListKey,
              label: DateFormat.MMMMEEEEd(locale).format(_day),
              count: groups.length,
            ),
          ),
        ),
        if (groups.isEmpty)
          SliverToBoxAdapter(
            child: AnilistCalendarMessage(
              icon: Icons.event_busy_outlined,
              text: _mine && _signedIn ? S.current.Alc_Empty_Mine : S.current.Alc_Empty,
            ),
          )
        else
          SliverList.builder(
            itemCount: groups.length,
            itemBuilder: (context, i) => ValueListenableBuilder<DateTime>(
              valueListenable: _clock,
              builder: (context, now, _) => AnilistCalendarRow(
                group: groups[i],
                now: now,
                zone: _zone,
                onTap: () => _open(groups[i]),
                onLongPress: _canMark(groups[i]) ? () => _mark(groups[i]) : null,
              ),
            ),
          ),
      ],
    ];
  }

  /// The coming episodes from now, by day ("TODAY · 6"), each with its countdown.
  List<Widget> _upcomingSlivers(Map<DateTime, List<AnilistAiringGroup>> byDay) {
    final now = _nowTime();
    final rows = <Object>[];
    final days = byDay.keys.where((d) => !d.isBefore(_today)).toList()..sort();
    for (final d in days) {
      final coming = [
        for (final g in byDay[d]!)
          if (g.at.isAfter(now)) g,
      ];
      if (coming.isEmpty) continue;
      rows.add((d, coming.length));
      rows.addAll(coming);
    }
    if (rows.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: AnilistCalendarMessage(
            icon: Icons.event_busy_outlined,
            text: _mine && _signedIn ? S.current.Alc_Empty_Mine : S.current.Sk_Feed_Empty,
          ),
        ),
      ];
    }
    final locale = Intl.getCurrentLocale();
    return [
      SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (context, i) {
          final r = rows[i];
          if (r is AnilistAiringGroup) {
            final dayLabel = _dayLabel(anilistZoneDay(r.at, _zone));
            return ValueListenableBuilder<DateTime>(
              valueListenable: _clock,
              builder: (context, now, _) => AnilistCalendarRow(
                group: r,
                now: now,
                zone: _zone,
                dayLabel: dayLabel,
                onTap: () => _open(r),
              ),
            );
          }
          final (day, count) = r as (DateTime, int);
          final label = _dayLabel(day);
          return AnilistDayHeader(
            label: label == DateFormat.MMMEd(locale).format(day) ? DateFormat.MMMMEEEEd(locale).format(day) : label,
            count: count,
          );
        },
      ),
    ];
  }
}
