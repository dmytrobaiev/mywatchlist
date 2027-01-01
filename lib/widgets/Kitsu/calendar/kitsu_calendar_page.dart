import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_calendar_source.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind;
import 'package:mywatchlist/user/Kitsu/kitsu_list_statuses.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Kitsu/calendar/kitsu_calendar_logic.dart';
import 'package:mywatchlist/widgets/Kitsu/calendar/kitsu_calendar_views.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus;

/// Kitsu's release calendar on MyAnimeList's calendar layout (the one the AniList and Simkl
/// apps use): an Upcoming tab (the coming episodes by day, each with its countdown, then the
/// followed titles Kitsu gives no date for) and a Calendar tab (the month as dots or daily
/// posters, or the week as a strip over poster columns, with the selected day's list below).
/// Signed in, the "My titles" pill keeps the Watching and Plan to watch titles; search narrows by
/// title (250 ms after the typing stops); times follow the time zone setting.
///
/// Kitsu has no schedule: see [KitsuCalendarSource] for what the days are built from (kept an
/// hour, never polled). The countdowns tick once a minute, only while the page is on screen. A
/// tap opens the Kitsu title page; a long press on an aired episode past the viewer's progress
/// asks, then saves that progress on Kitsu.
class KitsuCalendarPage extends StatefulWidget {
  final KitsuCalendarSource? source;
  final KitsuMyLibrary? library;
  final ListStatusCache? statusCache;
  final DateTime Function()? now;
  final TimezonePref? zone;

  const KitsuCalendarPage({super.key, this.source, this.library, this.statusCache, this.now, this.zone});

  @override
  State<KitsuCalendarPage> createState() => _KitsuCalendarPageState();
}

class _KitsuCalendarPageState extends State<KitsuCalendarPage> with SingleTickerProviderStateMixin {
  /// How far the calendar goes back and ahead of the current month (what Kitsu's dates cover).
  static const int _monthsBack = 3;
  static const int _monthsAhead = 6;

  late final KitsuCalendarSource _source = widget.source ?? KitsuCalendarSource.instance;
  late final TabController _tabs = TabController(length: 2, vsync: this);
  late final TimezonePref _zone = widget.zone ?? Preferences.content.timezone;

  late DateTime _today = kitsuZoneDay(_nowTime().toUtc(), _zone);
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

  bool? _futureMine;
  Future<KitsuCalendarData>? _future;
  KitsuCalendarData? _peeked;

  /// [_byDayOf]'s last answer and what it was computed from.
  Map<DateTime, List<KitsuAiringGroup>> _byDay = const {};
  KitsuCalendarData? _byDayFrom;
  String? _byDayQuery;

  KitsuCalendarLayoutStore get _layout => KitsuCalendarLayoutStore.instance;
  DateTime _nowTime() => (widget.now ?? DateTime.now)();
  bool get _signedIn => _source.signedIn;
  bool get _week => _layout.value == KitsuCalendarLayout.week;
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
    _visible = (ModalRoute.isCurrentOf(context) ?? true) && TickerMode.of(context);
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
    final today = kitsuZoneDay(now.toUtc(), _zone);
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

  Future<KitsuCalendarData> _futureFor({bool force = false}) {
    final mine = _mine && _signedIn;
    if (force || mine != _futureMine || _future == null) {
      _futureMine = mine;
      // Data read less than an hour ago shows at once: no spinner, no request.
      _peeked = force ? null : _source.peek(mine: mine);
      _future = _source.load(mine: mine, force: force);
    }
    return _future!;
  }

  Future<void> _refresh() async {
    final next = _futureFor(force: true);
    setState(() {});
    try {
      await next;
    } catch (_) {}
  }

  /// The episodes by day, computed again only when the data or the search changed.
  Map<DateTime, List<KitsuAiringGroup>> _byDayOf(KitsuCalendarData data) {
    if (!identical(data, _byDayFrom) || _query != _byDayQuery) {
      _byDay = kitsuAiringsByDay(data.episodes, zone: _zone, query: _query);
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

  KitsuMyLibrary get _library => widget.library ?? KitsuMyLibrary.instance;

  /// An aired episode of a title on the viewer's list, past their progress.
  bool _canMark(KitsuAiringGroup g) {
    final e = g.entry;
    final ep = g.last.episode;
    if (e == null || ep == null || !_signedIn) return false;
    if (g.last.at.isAfter(_nowTime())) return false;
    return ep > e.progress;
  }

  /// Long press: asks, then saves the episode as the progress through the library write
  /// (Plan to watch and On hold move to Watching, the last episode to Completed).
  Future<void> _mark(KitsuAiringGroup g) async {
    final entry = g.entry;
    final ep = g.last;
    final number = ep.episode;
    if (entry == null || number == null) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.check_rounded),
          title: Text(S.current.Skr_Mark_Watched(number)),
          subtitle: Text(ep.media.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => Navigator.of(context).pop(true),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final total = ep.media.episodes;
    final ListEntryStatus? status = total > 0 && number >= total
        ? ListEntryStatus.completed
        : entry.status == ListEntryStatus.planned || entry.status == ListEntryStatus.onHold
            ? ListEntryStatus.current
            : null;
    try {
      final saved = await _library.update(entry.id, progress: number, status: status);
      final next = entry.copyWith(status: saved.status, progress: saved.progress);
      await _source.updateEntry(ep.media.id, next);
      KitsuListStatuses.put(
        ep.media.id,
        category: 'anime',
        status: next.status,
        score: next.score,
        progress: next.progress,
        repeating: next.repeating,
        cache: widget.statusCache,
      );
      if (!mounted) return;
      // The kept data already holds the new entry: shown again with no request.
      setState(() => _future = null);
      messenger?.showSnackBar(SnackBar(content: Text(S.current.Sdp_Marked_Watched(number))));
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(S.current.Sk_Edit_Failed)));
    }
  }

  void _open(KitsuCalendarTitle m) => openKitsuTitle(
        context,
        kind: KitsuMediaKind.anime,
        id: '${m.id}',
        slug: m.slug,
        title: m.title,
        posterUrl: m.posterUrl,
      );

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
    final future = _futureFor();
    return Scaffold(
      appBar: AppBar(title: Text(S.current.Skr_Calendar)),
      body: FutureBuilder<KitsuCalendarData>(
        key: ValueKey(_future),
        future: future,
        initialData: _peeked,
        builder: (context, snap) {
          final waiting = snap.connectionState != ConnectionState.done && !snap.hasData;
          final data = snap.hasError || waiting ? null : snap.data;
          final byDay = data == null ? const <DateTime, List<KitsuAiringGroup>>{} : _byDayOf(data);
          final ready = data != null;
          final Widget status = snap.hasError && !waiting
              ? KitsuCalendarMessage(
                  icon: Icons.cloud_off_outlined,
                  text: _mine && _signedIn ? S.current.Kcal_Failed : S.current.Kc_Error_Title,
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
                      if (_tabs.index == 0 && ready) ..._upcomingSlivers(byDay, data),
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
              key: const ValueKey('kitsu-calendar-filter'),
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
          PopupMenuButton<KitsuCalendarLayout>(
            tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (_) {
              final posters = _layout.lastMonth == KitsuCalendarLayout.posters;
              _layout.pick(posters ? KitsuCalendarLayout.dots : KitsuCalendarLayout.posters);
              _tabs.index = 1;
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: KitsuCalendarLayout.posters,
                checked: _layout.lastMonth == KitsuCalendarLayout.posters,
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
    Map<DateTime, List<KitsuAiringGroup>> byDay,
    bool ready,
    int firstWeekday,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = Intl.getCurrentLocale();
    final layout = _layout.value;
    final weekStart = kitsuWeekStart(_day, firstWeekday);
    final canBack = _week ? weekStart.isAfter(kitsuWeekStart(_firstDay, firstWeekday)) : _month.isAfter(_firstMonth);
    final canNext = _week ? kitsuWeekStart(_lastDay, firstWeekday).isAfter(weekStart) : _lastMonth.isAfter(_month);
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
                  onPressed: () => _layout.pick(_week ? _layout.lastMonth : KitsuCalendarLayout.week),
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
    final grid = kitsuMonthGrid(_month, firstWeekday);
    final pages = layout == KitsuCalendarLayout.posters
        ? grid
            .where((d) => d.month == _month.month)
            .fold<int>(0, (n, d) => (byDay[d]?.length ?? 0) > n ? byDay[d]!.length : n)
        : 0;
    final page = pages == 0 ? 0 : _posterPage % pages;
    final groups = byDay[_day] ?? const <KitsuAiringGroup>[];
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
          KitsuCalendarLayout.dots => KitsuMonthDots(
              month: _month,
              days: grid,
              byDay: byDay,
              selected: _day,
              today: _today,
              firstWeekday: firstWeekday,
              onSelect: _select,
            ),
          KitsuCalendarLayout.posters => KitsuMonthPosters(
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
          KitsuCalendarLayout.week => KitsuWeekStrip(
              weekStart: weekStart,
              byDay: byDay,
              selected: _day,
              today: _today,
              onSelect: _select,
            ),
        },
      ),
      if (ready && _week)
        KitsuWeekPosters(
          weekStart: weekStart,
          byDay: byDay,
          selected: _day,
          onTap: (g) => _open(g.first.media),
          onLongPress: _mark,
          canLongPress: _canMark,
        ),
      if (ready && !_week) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: KitsuDayHeader(
              key: _dayListKey,
              label: DateFormat.MMMMEEEEd(locale).format(_day),
              count: groups.length,
            ),
          ),
        ),
        if (groups.isEmpty)
          SliverToBoxAdapter(
            child: KitsuCalendarMessage(
              icon: Icons.event_busy_outlined,
              text: _mine && _signedIn ? S.current.Kcal_Empty : S.current.Alc_Empty,
            ),
          )
        else
          SliverList.builder(
            itemCount: groups.length,
            itemBuilder: (context, i) => ValueListenableBuilder<DateTime>(
              valueListenable: _clock,
              builder: (context, now, _) => KitsuCalendarRow(
                group: groups[i],
                now: now,
                zone: _zone,
                onTap: () => _open(groups[i].first.media),
                onLongPress: _canMark(groups[i]) ? () => _mark(groups[i]) : null,
              ),
            ),
          ),
      ],
    ];
  }

  /// The coming episodes from now, by day ("TODAY · 6"), each with its countdown; then the
  /// followed titles Kitsu gives no date for.
  List<Widget> _upcomingSlivers(Map<DateTime, List<KitsuAiringGroup>> byDay, KitsuCalendarData data) {
    final now = _nowTime();
    final rows = <Object>[];
    final days = byDay.keys.where((d) => !d.isBefore(_today)).toList()..sort();
    for (final d in days) {
      final coming = [
        for (final g in byDay[d]!)
          if (g.exact ? g.at.isAfter(now) : true) g,
      ];
      if (coming.isEmpty) continue;
      rows.add((d, coming.length));
      rows.addAll(coming);
    }
    final q = _query.trim().toLowerCase();
    final undated = [
      for (final u in data.undated)
        if (q.isEmpty || u.media.title.toLowerCase().contains(q)) u,
    ];
    if (undated.isNotEmpty) {
      rows.add(S.current.Kso_No_Date_Header);
      rows.addAll(undated);
    }
    if (rows.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: KitsuCalendarMessage(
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
          if (r is KitsuAiringGroup) {
            final dayLabel = _dayLabel(kitsuEpisodeDay(r.first, _zone));
            return ValueListenableBuilder<DateTime>(
              valueListenable: _clock,
              builder: (context, now, _) => KitsuCalendarRow(
                group: r,
                now: now,
                zone: _zone,
                dayLabel: dayLabel,
                onTap: () => _open(r.first.media),
              ),
            );
          }
          if (r is KitsuUndatedTitle) return KitsuUndatedRow(title: r, onTap: () => _open(r.media));
          if (r is String) return KitsuDayHeader(label: r, count: undated.length);
          final (day, count) = r as (DateTime, int);
          final label = _dayLabel(day);
          return KitsuDayHeader(
            label: label == DateFormat.MMMEd(locale).format(day) ? DateFormat.MMMMEEEEd(locale).format(day) : label,
            count: count,
          );
        },
      ),
    ];
  }
}
