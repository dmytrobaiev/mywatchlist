import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart' hide SimklFormat;
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar_logic.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar_views.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart' show openSimklMedia;
import 'package:mywatchlist/widgets/Simkl/simkl_states.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// One episode of Simkl's calendar, joined with the user's list entry of its title.
@immutable
class SimklAiring {
  final SimklMedia media;
  final ListEntryView? entry;

  const SimklAiring(this.media, [this.entry]);

  /// Episode 1: the title premieres.
  bool get premiere => media.episode == 1;

  /// Simkl's `finale_type` of the calendar file, else the last episode of the user's entry.
  bool get finale {
    if (media.finale) return true;
    final e = entry;
    final n = media.episode;
    return e != null && n != null && e.total > 0 && n == e.total && n > 1;
  }
}

/// The day of [utc] in the time zone setting.
DateTime simklZoneDay(DateTime utc, {TimezonePref? zone}) {
  final t = SimklFormat.inZone(utc, zone: zone);
  return DateTime(t.year, t.month, t.day);
}

/// The calendar episodes airing on [day] (in the time zone setting), by air time, joined with
/// [list] (Simkl id to entry). [mine] keeps only titles of the list; [mineFirst] puts them before
/// the others, keeping the time order inside each group.
List<SimklAiring> simklAiringOn(
  List<SimklMedia> calendar,
  DateTime day, {
  Map<int, ListEntryView> list = const {},
  bool mine = false,
  bool mineFirst = false,
  TimezonePref? zone,
}) {
  final target = DateTime(day.year, day.month, day.day);
  final out = <SimklAiring>[
    for (final m in calendar)
      if (m.airDate case final at? when simklZoneDay(at, zone: zone) == target)
        if (!mine || list.containsKey(m.simklId)) SimklAiring(m, list[m.simklId]),
  ]..sort((a, b) => a.media.airDate!.compareTo(b.media.airDate!));
  if (!mineFirst) return out;
  return [...out.where((a) => a.entry != null), ...out.where((a) => a.entry == null)];
}

/// The signed-in user's list by Simkl id, or empty (signed out, dead session, network).
///
/// Without [service], the lists of [kinds] (by default every list of the account: shows, anime
/// and movies; Simkl ids are unique across them); a list that fails is left out.
Future<Map<int, ListEntryView>> simklListById({
  SimklListService? service,
  Iterable<SimklKind> kinds = SimklKind.values,
}) async {
  if (!simklSignedIn && service == null) return const {};
  final services = service != null ? [service] : [for (final k in kinds) SimklListService.of(k)];
  final lists = await Future.wait([
    for (final s in services) s.entries().catchError((Object _) => const <ListEntryView>[]),
  ]);
  return {
    for (final list in lists)
      for (final e in list) e.id: e,
  };
}

/// A small tonal badge (Premiere, Finale).
class SimklBadge extends StatelessWidget {
  final String label;
  final bool strong;

  const SimklBadge(this.label, {super.key, this.strong = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = strong ? scheme.tertiaryContainer : scheme.secondaryContainer;
    final fg = strong ? scheme.onTertiaryContainer : scheme.onSecondaryContainer;
    return DecoratedBox(
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        child: Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg)),
      ),
    );
  }
}

/// A calendar row: exact time (time zone setting), poster, title, episode, Premiere / Finale
/// badges and a dot in the list status colour when the title is on the user's list.
class SimklAiringTile extends StatelessWidget {
  final SimklAiring airing;
  final VoidCallback onTap;

  /// Long press: mark the aired episode watched (only given for a listed, aired episode).
  final VoidCallback? onLongPress;
  final DateTime? now;

  const SimklAiringTile({super.key, required this.airing, required this.onTap, this.onLongPress, this.now});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final m = airing.media;
    final at = m.airDate;
    final entry = airing.entry;
    final status = entry?.status;
    final aired = at != null && !at.isAfter(now ?? DateTime.now());
    final timeStyle = theme.textTheme.titleSmall?.copyWith(
      color: aired ? scheme.onSurfaceVariant : scheme.primary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
        child: Row(
          children: [
            SizedBox(width: 52, child: Text(at == null ? '' : SimklFormat.clock(at), style: timeStyle)),
            AppImage(
              url: m.posterUrl,
              width: 44,
              height: 64,
              borderRadius: BorderRadius.circular(8),
              placeholderColor: scheme.surfaceContainerHighest,
              semanticLabel: m.title,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (status != null) Icon(Icons.circle, size: 9, color: status.colors(context).color),
                      if (m.episode != null)
                        Text(
                          m.season != null ? 'S${m.season}E${m.episode}' : S.current.Sk_Episode_Short(m.episode!),
                          style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      if (airing.premiere) SimklBadge(S.current.Skr_Premiere),
                      if (airing.finale) SimklBadge(S.current.Skr_Finale, strong: true),
                      if (m.watchers != null && m.watchers! > 0)
                        Text(
                          S.current.Skr_Watchers(SimklFormat.compact(m.watchers!)),
                          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "My shows / All anime" switch (shown only with a Simkl account).
class SimklMineSwitch extends StatelessWidget {
  final bool mine;
  final ValueChanged<bool> onChanged;

  /// The catalogue listed: "All anime", "All shows" or "All movies".
  final SimklKind kind;

  const SimklMineSwitch({super.key, required this.mine, required this.onChanged, this.kind = SimklKind.anime});

  @override
  Widget build(BuildContext context) => SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(
            value: true,
            label: Text(kind == SimklKind.movie ? S.current.Skm_My_Movies : S.current.Skr_My_Shows),
          ),
          ButtonSegment(
            value: false,
            label: Text(switch (kind) {
              SimklKind.tv => S.current.Skm_All_Shows,
              SimklKind.anime => S.current.Skr_All_Anime,
              SimklKind.movie => S.current.Skm_All_Movies,
            }),
          ),
        ],
        selected: {mine},
        onSelectionChanged: (v) => onChanged(v.first),
      );
}

/// Simkl's calendar laid out like Simkl's own app: an Upcoming tab (the coming episodes by day
/// with a countdown) and a Calendar tab (the month as dots or as daily posters, or the week as
/// a strip over poster columns, with the selected day's list below). The filter pill switches
/// My shows / All (My shows first when signed in), search narrows by title, times follow the
/// time zone setting. Simkl's file covers yesterday and 33 days. A tap opens the native Simkl
/// page; a long press on an aired listed episode offers to mark it watched.
class SimklCalendarPage extends StatefulWidget {
  final SimklDiscoverService? service;
  final SimklListService? listService;
  final DateTime Function()? now;

  /// Where a title marked watched is recorded for the list tab and the detail badges
  /// (default: the shared cache).
  final ListStatusCache? statusCache;

  /// The calendar of shows, anime or movie releases.
  final SimklKind kind;

  /// False inside the Simkl app's calendar screen, which has its own app bar.
  final bool showAppBar;

  const SimklCalendarPage({
    super.key,
    this.service,
    this.listService,
    this.now,
    this.statusCache,
    this.kind = SimklKind.anime,
    this.showAppBar = true,
  });

  @override
  State<SimklCalendarPage> createState() => _SimklCalendarPageState();
}

class _SimklCalendarPageState extends State<SimklCalendarPage> with SingleTickerProviderStateMixin {
  /// Days of Simkl's calendar file after today.
  static const int _fileDays = 32;

  late final TabController _tabs = TabController(length: 2, vsync: this, initialIndex: 1);
  /// Today in the time zone setting; moves on at midnight (the ticker checks it).
  late DateTime _today = simklZoneDay(_nowTime().toUtc());
  late DateTime _day = _today;
  late DateTime _month = DateTime(_today.year, _today.month);
  late bool _mine = simklSignedIn || widget.listService != null;
  late Future<(List<SimklMedia>, Map<int, ListEntryView>)> _future = _load();
  final TextEditingController _search = TextEditingController();
  final GlobalKey _dayListKey = GlobalKey();
  String _query = '';
  Timer? _queryDebounce;
  bool _searching = false;
  int _posterPage = 0;
  Timer? _ticker;

  /// The time the countdowns read: only the rows listening to it rebuild each minute.
  late final ValueNotifier<DateTime> _clock = ValueNotifier(_nowTime());

  /// [_byDayOf]'s last answer and what it was computed from.
  Map<DateTime, List<SimklAiringGroup>> _byDay = const {};
  List<SimklMedia>? _byDayCalendar;
  Map<int, ListEntryView>? _byDayList;
  bool? _byDayMine;
  String? _byDayQuery;
  TimezonePref? _byDayZone;

  SimklDiscoverService get _service => widget.service ?? SimklDiscoverService.instance;
  bool get _hasList => simklSignedIn || widget.listService != null;
  SimklCalendarLayoutStore get _layout => SimklCalendarLayoutStore.instance;
  DateTime _nowTime() => (widget.now ?? DateTime.now)();
  DateTime get _firstDay => DateTime(_today.year, _today.month, _today.day - 1);

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTab);
    _layout.addListener(_rebuild);
    _layout.ensureLoaded();
    // The countdowns move on by the minute (a test clock stays still).
    if (widget.now == null) _ticker = Timer.periodic(const Duration(minutes: 1), (_) => _tick());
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

  /// On screen: the route is the top one and the page is not in a hidden tab.
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = (ModalRoute.isCurrentOf(context) ?? true) && TickerMode.of(context);
    // Back on screen: the countdowns catch up at once.
    if (visible && !_visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _tick());
    }
    _visible = visible;
  }

  /// A tab change notifies at its start and at its end: one rebuild, at the end.
  void _onTab() {
    if (!_tabs.indexIsChanging) _rebuild();
  }

  /// Each minute, while the calendar is on screen (not covered by another page, not a hidden
  /// tab): the countdowns move on, and the whole page only when the day changes.
  void _tick() {
    if (!mounted || !_visible) return;
    final now = _nowTime();
    final today = simklZoneDay(now.toUtc());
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

  /// The calendar by day, computed again only when the file, the list, the filter, the search
  /// or the time zone changed (it sorts and groups thousands of episodes).
  Map<DateTime, List<SimklAiringGroup>> _byDayOf((List<SimklMedia>, Map<int, ListEntryView>) data) {
    final mine = _mine && _hasList;
    final zone = Preferences.content.timezone;
    if (!identical(data.$1, _byDayCalendar) ||
        !identical(data.$2, _byDayList) ||
        mine != _byDayMine ||
        _query != _byDayQuery ||
        zone != _byDayZone) {
      _byDay = simklAiringsByDay(data.$1, list: data.$2, mine: mine, query: _query, zone: zone);
      _byDayCalendar = data.$1;
      _byDayList = data.$2;
      _byDayMine = mine;
      _byDayQuery = _query;
      _byDayZone = zone;
    }
    return _byDay;
  }

  /// The search narrows the calendar once the typing pauses.
  void _onQuery(String v) {
    _queryDebounce?.cancel();
    _queryDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted && v != _query) setState(() => _query = v);
    });
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<(List<SimklMedia>, Map<int, ListEntryView>)> _load() async {
    // Only the list of this calendar's kind: the other lists hold no title of its file.
    final list = simklListById(service: widget.listService, kinds: [widget.kind]);
    final calendar = await _service.calendar(kind: widget.kind);
    return (calendar, await list);
  }

  Future<void> _refresh() async {
    _service.cdn.invalidate();
    final next = _load();
    setState(() {
      _future = next;
    });
    try {
      await next;
    } catch (_) {}
  }

  SimklListService get _list => widget.listService ?? SimklListService.of(widget.kind);

  /// A listed title that came out and is not watched yet: an aired episode past the viewer's
  /// progress (a show's is checked once its place in the watch order is known), a released
  /// movie not completed.
  bool _canMark(SimklAiring a) {
    final e = a.entry;
    final at = a.media.airDate;
    if (e == null || e.status == null || at == null) return false;
    if (at.isAfter(_nowTime())) return false;
    if (widget.kind == SimklKind.movie) return e.status != ListEntryStatus.completed;
    final n = a.media.episode;
    if (n == null) return false;
    return widget.kind == SimklKind.tv || n > e.progress;
  }

  bool _canMarkGroup(SimklAiringGroup g) => _canMark(g.last);

  /// What the sheet offers: "Mark S2E5 watched", "Mark Ep. 5 watched", "Mark as watched".
  String _markLabel(SimklAiring a) {
    final m = a.media;
    if (widget.kind == SimklKind.movie) return S.current.Skm_Mark_Movie_Watched;
    if (widget.kind == SimklKind.tv && m.season != null) {
      return S.current.Skm_Mark_Episode_Watched('S${m.season}E${m.episode}');
    }
    return S.current.Skr_Mark_Watched(m.episode!);
  }

  /// Long press: asks, then marks the episode (and those before it) or the movie watched
  /// through the list service. Only on the viewer's confirmation.
  Future<void> _markWatched(SimklAiring a) async {
    final entry = a.entry;
    if (entry == null) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.check_rounded),
          title: Text(_markLabel(a)),
          subtitle: Text(a.media.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => Navigator.of(context).pop(true),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final int target;
      switch (widget.kind) {
        case SimklKind.movie:
          target = 1;
        case SimklKind.tv:
          final season = a.media.season ?? 1;
          final order = await _list.watchOrderOf(entry, season, a.media.episode!);
          // Already watched (or not on the show's list): nothing is taken off the history.
          if (order == null || order <= entry.progress) {
            messenger?.showSnackBar(SnackBar(content: Text(S.current.Skr_Watched)));
            return;
          }
          target = order;
        case SimklKind.anime:
          target = a.media.episode!;
      }
      final saved = await _list.setProgress(entry, target);
      // What the list tab and the detail badges read.
      final status = saved.status;
      if (status != null) {
        (widget.statusCache ?? ListStatusCache.instance).put(
          saved.id,
          CachedListStatus(
            status: status.malValue(isAnime: saved.isAnime),
            score: saved.score,
            progress: saved.progress,
            repeating: saved.repeating,
          ),
          category: saved.category,
          tracker: AccountType.simkl,
        );
      }
      final next = _future.then((d) => (d.$1, {...d.$2, saved.id: saved}));
      if (mounted) {
        setState(() {
          _future = next;
        });
      }
      messenger?.showSnackBar(SnackBar(
          content:
              Text(widget.kind == SimklKind.anime ? S.current.Sdp_Marked_Watched(target) : S.current.Skr_Watched)));
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(S.current.Sk_Edit_Failed)));
    }
  }

  String _dayLabel(DateTime d) {
    final diff =
        DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(_today.year, _today.month, _today.day)).inDays;
    if (diff == 0) return S.current.Scf_Window_Today;
    if (diff == 1) return S.current.Scf_Tomorrow;
    if (diff == -1) return S.current.Skr_Yesterday;
    return DateFormat.MMMEd(Intl.getCurrentLocale()).format(d);
  }

  String _filterLabel(bool mine) {
    if (mine) return widget.kind == SimklKind.movie ? S.current.Skm_My_Movies : S.current.Skr_My_Shows;
    return switch (widget.kind) {
      SimklKind.tv => S.current.Skm_All_Shows,
      SimklKind.anime => S.current.Skr_All_Anime,
      SimklKind.movie => S.current.Skm_All_Movies,
    };
  }

  /// The last day of the calendar: the latest air date, at least the file's 33 days.
  DateTime _lastDay(Map<DateTime, List<SimklAiringGroup>> byDay) {
    var last = DateTime(_today.year, _today.month, _today.day + _fileDays);
    for (final d in byDay.keys) {
      if (d.isAfter(last)) last = d;
    }
    return last;
  }

  DateTime _clamp(DateTime d, DateTime lastDay) {
    if (d.isBefore(_firstDay)) return _firstDay;
    if (d.isAfter(lastDay)) return lastDay;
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

  bool get _week => _layout.value == SimklCalendarLayout.week;

  void _step(int dir, DateTime lastDay) {
    if (_week) {
      _select(_clamp(DateTime(_day.year, _day.month, _day.day + 7 * dir), lastDay));
      return;
    }
    final month = DateTime(_month.year, _month.month + dir);
    final pick = month.year == _today.year && month.month == _today.month ? _today : _clamp(month, lastDay);
    setState(() {
      _month = month;
      _day = pick;
      _posterPage = 0;
    });
  }

  Future<void> _pickDate(DateTime lastDay) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _clamp(_day, lastDay),
      firstDate: _firstDay,
      lastDate: lastDay,
    );
    if (picked != null && mounted) _select(DateTime(picked.year, picked.month, picked.day));
  }

  void _openGroup(SimklAiringGroup g) => openSimklMedia(context, g.media);
  void _markGroup(SimklAiringGroup g) => _markWatched(g.last);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: widget.showAppBar ? null : Colors.transparent,
      appBar: widget.showAppBar ? AppBar(title: Text(S.current.Skr_Calendar)) : null,
      body: FutureBuilder<(List<SimklMedia>, Map<int, ListEntryView>)>(
        future: _future,
        builder: (context, snap) {
          final data = snap.hasError ? null : snap.data;
          final byDay = data == null ? const <DateTime, List<SimklAiringGroup>>{} : _byDayOf(data);
          final Widget body;
          if (snap.hasError) {
            body = SimklCalendarMessage(
              icon: Icons.cloud_off_outlined,
              text: S.current.Sk_Load_Failed,
              actionLabel: S.current.Hw_Retry,
              onAction: _refresh,
            );
          } else if (data == null) {
            body = const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
          } else {
            body = const SizedBox.shrink();
          }
          final ready = data != null && !snap.hasError;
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
                      if (_tabs.index == 1) ..._calendarSlivers(context, byDay, ready),
                      if (_tabs.index == 0 && ready) ..._upcomingSlivers(byDay),
                      if (!ready) SliverToBoxAdapter(child: body),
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

  /// "My shows ▾" filter, search and the ⋯ menu (daily posters).
  Widget _toolbar(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
      child: Row(
        children: [
          if (_hasList && !_searching)
            PopupMenuButton<bool>(
              key: const ValueKey('simkl-calendar-filter'),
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
          PopupMenuButton<SimklCalendarLayout>(
            tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (_) {
              final posters = _layout.lastMonth == SimklCalendarLayout.posters;
              _layout.pick(posters ? SimklCalendarLayout.dots : SimklCalendarLayout.posters);
              _tabs.index = 1;
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: SimklCalendarLayout.posters,
                checked: _layout.lastMonth == SimklCalendarLayout.posters,
                child: Text(S.current.Skca_Daily_Posters),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _calendarSlivers(BuildContext context, Map<DateTime, List<SimklAiringGroup>> byDay, bool ready) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final firstWeekday = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final lastDay = _lastDay(byDay);
    final locale = Intl.getCurrentLocale();
    final layout = _layout.value;
    final weekStart = simklWeekStart(_day, firstWeekday);
    final canBack = _week
        ? weekStart.isAfter(simklWeekStart(_firstDay, firstWeekday))
        : _month.isAfter(DateTime(_firstDay.year, _firstDay.month));
    final canNext = _week
        ? simklWeekStart(lastDay, firstWeekday).isAfter(weekStart)
        : DateTime(lastDay.year, lastDay.month).isAfter(_month);
    final monthName =
        _month.year == _today.year ? DateFormat.MMMM(locale).format(_month) : DateFormat.yMMMM(locale).format(_month);
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 4, 4),
      child: Row(
        children: [
          // The month name takes all the room the buttons leave (a Flexible next to a Spacer
          // only got half of it and cut "January" to "Jan...").
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Tooltip(
                message: _week ? S.current.Skca_Show_Month : S.current.Skca_Show_Week,
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: scheme.onSurface),
                  onPressed: () => _layout.pick(_week ? _layout.lastMonth : SimklCalendarLayout.week),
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
            onPressed: () => _pickDate(lastDay),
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
            onPressed: canBack ? () => _step(-1, lastDay) : null,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: _week ? S.current.Skca_Next_Week : S.current.Skca_Next_Month,
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: canNext ? () => _step(1, lastDay) : null,
          ),
        ],
      ),
    );
    final grid = simklMonthGrid(_month, firstWeekday);
    final pages = layout == SimklCalendarLayout.posters
        ? grid
            .where((d) => d.month == _month.month)
            .fold<int>(0, (n, d) => (byDay[d]?.length ?? 0) > n ? byDay[d]!.length : n)
        : 0;
    final page = pages == 0 ? 0 : _posterPage % pages;
    final groups = byDay[_day] ?? const <SimklAiringGroup>[];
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
                  key: const ValueKey('simkl-calendar-poster-next'),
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
          SimklCalendarLayout.dots => SimklMonthDots(
              month: _month,
              days: grid,
              byDay: byDay,
              selected: _day,
              today: _today,
              firstWeekday: firstWeekday,
              onSelect: _select,
            ),
          SimklCalendarLayout.posters => SimklMonthPosters(
              month: _month,
              days: grid,
              byDay: byDay,
              selected: _day,
              today: _today,
              firstDay: _firstDay,
              lastDay: lastDay,
              firstWeekday: firstWeekday,
              page: page,
              onSelect: (d) => _select(d, reveal: true),
            ),
          SimklCalendarLayout.week => SimklWeekStrip(
              weekStart: weekStart,
              byDay: byDay,
              selected: _day,
              today: _today,
              onSelect: _select,
            ),
        },
      ),
      if (ready && _week)
        SimklWeekPosters(
          weekStart: weekStart,
          byDay: byDay,
          selected: _day,
          onTap: _openGroup,
          onLongPress: _markGroup,
          canLongPress: _canMarkGroup,
        ),
      if (ready && !_week) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SimklDayHeader(
              key: _dayListKey,
              label: DateFormat.MMMMEEEEd(locale).format(_day),
              count: groups.length,
            ),
          ),
        ),
        if (groups.isEmpty)
          SliverToBoxAdapter(
            child: SimklCalendarMessage(icon: Icons.event_busy_outlined, text: S.current.Skca_Nothing_This_Day),
          )
        else
          SliverList.builder(
            itemCount: groups.length,
            itemBuilder: (context, i) => ValueListenableBuilder<DateTime>(
              valueListenable: _clock,
              builder: (context, now, _) => SimklCalendarRow(
                group: groups[i],
                now: now,
                onTap: () => _openGroup(groups[i]),
                onLongPress: _canMarkGroup(groups[i]) ? () => _markGroup(groups[i]) : null,
              ),
            ),
          ),
      ],
    ];
  }

  /// The coming episodes from now, by day ("TODAY · 6"), each with its countdown.
  List<Widget> _upcomingSlivers(Map<DateTime, List<SimklAiringGroup>> byDay) {
    final now = _nowTime();
    final rows = <Object>[];
    final days = byDay.keys.where((d) => !d.isBefore(_today)).toList()..sort();
    for (final d in days) {
      final coming = [
        for (final g in byDay[d]!)
          if (g.airDate != null && g.airDate!.isAfter(now)) g,
      ];
      if (coming.isEmpty) continue;
      rows.add((d, coming.length));
      rows.addAll(coming);
    }
    if (rows.isEmpty) {
      return [
        SliverToBoxAdapter(child: SimklCalendarMessage(icon: Icons.event_busy_outlined, text: S.current.Sk_Feed_Empty)),
      ];
    }
    return [
      SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (context, i) {
          final r = rows[i];
          if (r is SimklAiringGroup) {
            final dayLabel = _dayLabel(simklZoneDay(r.airDate!));
            return ValueListenableBuilder<DateTime>(
              valueListenable: _clock,
              builder: (context, now, _) => SimklCalendarRow(
                group: r,
                now: now,
                dayLabel: dayLabel,
                onTap: () => _openGroup(r),
              ),
            );
          }
          final (day, count) = r as (DateTime, int);
          return SimklDayHeader(
            label: _dayLabel(day) == DateFormat.MMMEd(Intl.getCurrentLocale()).format(day)
                ? DateFormat.MMMMEEEEd(Intl.getCurrentLocale()).format(day)
                : _dayLabel(day),
            count: count,
          );
        },
      ),
    ];
  }
}
