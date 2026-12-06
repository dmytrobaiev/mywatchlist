import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_logic.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_tile.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_links.dart' show openAnilistTitle;
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart' show anilistErrorText;
import 'package:mywatchlist/widgets/calendar/calendar_logic.dart' show timezoneLabel;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

export 'anilist_calendar_logic.dart';
export 'anilist_calendar_tile.dart';

/// Opens the native AniList weekly airing calendar.
Future<void> openAnilistCalendar(BuildContext context) =>
    AppRoutes.push<void>(context, const AnilistCalendarPage());

/// Callback signature for opening an AniList title from a calendar row (defaults to
/// [openAnilistTitle]).
typedef AnilistCalendarTitleOpener = Future<void> Function(
  BuildContext context, {
  required String category,
  required int id,
  String? title,
  String? coverUrl,
});

/// AniList's 7-day weekly airing schedule built on [AnilistDiscoverService.airingRange]:
/// - 7-day strip highlighting today and opening on today or the first non-empty day.
/// - "My list" / "All" filter matching the signed-in AniList user's Watching and Planning anime
///   via [AnilistListService], gracefully defaulting to "All" when signed out or empty.
/// - Honours [Preferences.content.timezone] (local / JST / UTC) with an in-bar switcher.
/// - Tapping a row opens the native AniList title page via [openAnilistTitle].
class AnilistCalendarPage extends StatefulWidget {
  const AnilistCalendarPage({
    super.key,
    this.discoverService,
    this.listService,
    this.signedIn,
    this.timezone,
    this.clock,
    this.initialOnlyMyList,
    this.onOpenTitle,
    this.maxPages = 15,
  });

  /// Injectable services and seams for tests; production defaults use the app singletons.
  final AnilistDiscoverService? discoverService;
  final AnilistListService? listService;
  final bool? signedIn;
  final TimezonePref? timezone;
  final DateTime Function()? clock;
  final bool? initialOnlyMyList;
  final AnilistCalendarTitleOpener? onOpenTitle;
  final int maxPages;

  @override
  State<AnilistCalendarPage> createState() => _AnilistCalendarPageState();
}

enum _CalendarPhase { loading, ready, error }

class _AnilistCalendarPageState extends State<AnilistCalendarPage> {
  AnilistDiscoverService get _discover => widget.discoverService ?? AnilistDiscoverService.instance;
  AnilistListService get _lists => widget.listService ?? AnilistListService.instance;
  bool get _isSignedIn => widget.signedIn ?? _discover.signedIn;
  DateTime _now() => (widget.clock ?? DateTime.now)();

  late TimezonePref _timezone = widget.timezone ?? Preferences.content.timezone;
  late bool _onlyMyList = widget.initialOnlyMyList ?? false;
  late final ValueNotifier<DateTime> _clockTick = ValueNotifier<DateTime>(_now());

  Timer? _minuteTimer;
  StreamSubscription<AppPreferences>? _prefsSub;

  _CalendarPhase _phase = _CalendarPhase.loading;
  Object? _error;
  List<AnilistAiring> _airings = const [];
  Map<int, ListEntryView> _listByMediaId = const {};
  List<AnilistCalendarDay> _days = const [];
  int _selectedDay = 0;
  bool _userPickedDay = false;
  bool _userPickedFilter = false;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _days = buildAnilistCalendarDays(
      const [],
      now: _now(),
      timezone: _timezone,
    );
    if (widget.timezone == null) {
      _prefsSub = Preferences.bloc?.stream.listen((prefs) {
        final nextTz = prefs.content.timezone;
        if (nextTz != _timezone && mounted) {
          _applyTimezone(nextTz, persist: false);
        }
      });
    }
    _minuteTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) _clockTick.value = _now();
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _minuteTimer?.cancel();
    unawaited(_prefsSub?.cancel());
    _clockTick.dispose();
    super.dispose();
  }

  void _applyTimezone(TimezonePref next, {required bool persist}) {
    if (next == _timezone) return;
    final now = _now();
    final regrouped = buildAnilistCalendarDays(
      _airings,
      now: now,
      timezone: next,
      listByMediaId: _listByMediaId,
      onlyMyList: _onlyMyList,
    );
    setState(() {
      _timezone = next;
      _userPickedDay = false;
      _days = regrouped;
      _selectedDay = pickInitialAnilistCalendarDay(regrouped);
    });
    if (persist) {
      Preferences.bloc?.add(ContentPreferencesChanged((p) => p.copyWith(timezone: next)));
    }
    unawaited(_load());
  }

  Future<Map<int, ListEntryView>> _loadUserList({required bool force}) async {
    if (!_isSignedIn) return const {};
    try {
      final entries = await _lists.all('anime', force: force);
      return {for (final e in entries) e.id: e};
    } catch (_) {
      // A failed or expired list read never blocks the public airing schedule.
      return const {};
    }
  }

  Future<void> _load({bool force = false}) async {
    final token = ++_loadToken;
    final now = _now();
    final timezone = _timezone;
    final window = anilistCalendarWindow(now, timezone);

    if (_phase != _CalendarPhase.ready) {
      setState(() {
        _phase = _CalendarPhase.loading;
        _error = null;
      });
    }

    try {
      final listFuture = _loadUserList(force: force);
      final airings = await _discover.airingRange(
        window.fromUtc,
        window.toUtc,
        maxPages: widget.maxPages,
      );
      final listMap = await listFuture;
      if (!mounted || token != _loadToken) return;

      final onlyMyList = _userPickedFilter
          ? _onlyMyList
          : (widget.initialOnlyMyList ??
              (_isSignedIn &&
                  hasAnilistMyListMatches(
                    airings,
                    listMap,
                    now: now,
                    timezone: timezone,
                  )));

      final days = buildAnilistCalendarDays(
        airings,
        now: now,
        timezone: timezone,
        listByMediaId: listMap,
        onlyMyList: onlyMyList,
      );

      final selectedDay = _userPickedDay
          ? _selectedDay.clamp(0, days.isEmpty ? 0 : days.length - 1)
          : pickInitialAnilistCalendarDay(days);

      _clockTick.value = now;
      setState(() {
        _airings = airings;
        _listByMediaId = listMap;
        _onlyMyList = onlyMyList;
        _days = days;
        _selectedDay = selectedDay;
        _phase = _CalendarPhase.ready;
        _error = null;
      });
    } catch (e) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _phase = _CalendarPhase.error;
        _error = e;
      });
    }
  }

  void _setOnlyMyList(bool value) {
    if (value == _onlyMyList) return;
    final now = _now();
    final nextDays = buildAnilistCalendarDays(
      _airings,
      now: now,
      timezone: _timezone,
      listByMediaId: _listByMediaId,
      onlyMyList: value,
    );
    var nextDay = _selectedDay.clamp(0, nextDays.isEmpty ? 0 : nextDays.length - 1);
    if (nextDays.isNotEmpty &&
        nextDays[nextDay].isEmpty &&
        nextDays.any((d) => d.isNotEmpty)) {
      nextDay = pickInitialAnilistCalendarDay(nextDays);
    }
    setState(() {
      _userPickedFilter = true;
      _onlyMyList = value;
      _days = nextDays;
      _selectedDay = nextDay;
    });
  }

  void _selectDay(int index) {
    if (index == _selectedDay || index < 0 || index >= _days.length) return;
    setState(() {
      _userPickedDay = true;
      _selectedDay = index;
    });
  }

  void _openItem(AnilistCalendarItem item) {
    final opener = widget.onOpenTitle ?? openAnilistTitle;
    unawaited(
      opener(
        context,
        category: item.media.category,
        id: item.media.id,
        title: item.media.title,
        coverUrl: item.media.coverUrl,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.Alc_Title),
        actions: [
          PopupMenuButton<TimezonePref>(
            tooltip: s.Cal_Timezone,
            icon: const Icon(Icons.public),
            onSelected: (pref) => _applyTimezone(pref, persist: true),
            itemBuilder: (_) => [
              for (final option in [
                (TimezonePref.local, s.Prefs_Timezone_Local),
                (TimezonePref.jst, s.Prefs_Timezone_Jst),
                (TimezonePref.utc, s.Prefs_Timezone_Utc),
              ])
                CheckedPopupMenuItem<TimezonePref>(
                  value: option.$1,
                  checked: option.$1 == _timezone,
                  child: Text(option.$2),
                ),
            ],
          ),
          IconButton(
            tooltip: s.Cal_Refresh,
            icon: const Icon(Icons.refresh),
            onPressed: () => unawaited(_load(force: true)),
          ),
        ],
      ),
      body: switch (_phase) {
        _CalendarPhase.loading => const _CalendarSkeleton(),
        _CalendarPhase.error => _CalendarErrorState(
            error: _error,
            onRetry: () => unawaited(_load(force: true)),
          ),
        _CalendarPhase.ready => _buildReadyBody(context),
      },
    );
  }

  Widget _buildReadyBody(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = Localizations.localeOf(context).toString();
    final currentDay = _days.isNotEmpty
        ? _days[_selectedDay.clamp(0, _days.length - 1)]
        : AnilistCalendarDay(
            date: anilistCalendarWindow(_now(), _timezone).startDay,
            isToday: true,
            items: const [],
          );
    final allDaysEmpty = _days.every((d) => d.isEmpty);
    final hasAnyAllItems = _airings.isNotEmpty;
    final tzName = timezoneLabel(_timezone, _now());
    final dayTitle = currentDay.isToday
        ? '${s.Alc_Today} · ${DateFormat.MMMEd(locale).format(currentDay.date)}'
        : DateFormat.MMMMEEEEd(locale).format(currentDay.date);

    return RefreshIndicator(
      onRefresh: () => _load(force: true),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: AnilistCalendarDayStrip(
              days: _days,
              selectedIndex: _selectedDay,
              onSelect: _selectDay,
            ),
          ),
          if (_isSignedIn)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                child: AnilistCalendarFilterBar(
                  onlyMyList: _onlyMyList,
                  onChanged: _setOnlyMyList,
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      dayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      child: Text(
                        '${s.Alc_Day_Episodes(currentDay.items.length)} · $tzName',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (allDaysEmpty && _onlyMyList && hasAnyAllItems)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _CalendarEmptyMessage(
                icon: Icons.filter_list_off_rounded,
                title: s.Alc_Empty_My_List_Week,
                actionLabel: s.Alc_Show_All,
                onAction: () => _setOnlyMyList(false),
              ),
            )
          else if (allDaysEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _CalendarEmptyMessage(
                icon: Icons.event_busy_outlined,
                title: s.Alc_Empty_Schedule,
                description: s.Alc_Empty_Schedule_Desc,
              ),
            )
          else if (currentDay.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _CalendarEmptyMessage(
                icon: Icons.event_available_outlined,
                title: _onlyMyList ? s.Alc_Empty_My_List_Day : s.Alc_Empty_Day,
                actionLabel: _onlyMyList ? s.Alc_Show_All : null,
                onAction: _onlyMyList ? () => _setOnlyMyList(false) : null,
              ),
            )
          else
            SliverList.builder(
              itemCount: currentDay.items.length,
              itemBuilder: (context, index) {
                final item = currentDay.items[index];
                return AnilistCalendarTile(
                  key: ValueKey('al-cal-${item.media.id}-${item.episode}-${item.at.millisecondsSinceEpoch}'),
                  item: item,
                  timezone: _timezone,
                  clock: _clockTick,
                  onTap: () => _openItem(item),
                );
              },
            ),
          SliverToBoxAdapter(
            child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom),
          ),
        ],
      ),
    );
  }
}

class _CalendarEmptyMessage extends StatelessWidget {
  const _CalendarEmptyMessage({
    required this.icon,
    required this.title,
    this.description,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? description;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 52, color: scheme.onSurfaceVariant),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(color: scheme.onSurface),
          ),
          if (description != null) ...[
            const SizedBox(height: 8),
            Text(
              description!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 18),
            FilledButton.tonal(
              onPressed: onAction,
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

class _CalendarErrorState extends StatelessWidget {
  const _CalendarErrorState({
    required this.error,
    required this.onRetry,
  });

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final detail = error != null ? anilistErrorText(error!) : s.Alc_Error_Desc;
    return Center(
      child: _CalendarEmptyMessage(
        icon: Icons.cloud_off_outlined,
        title: s.Alc_Error_Title,
        description: detail,
        actionLabel: s.Al_Retry,
        onAction: onRetry,
      ),
    );
  }
}

/// Static placeholder rows while the schedule loads (no per-frame animation overhead).
class _CalendarSkeleton extends StatelessWidget {
  const _CalendarSkeleton();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHigh;
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
      itemCount: 7,
      itemBuilder: (_, index) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(14),
          ),
          child: SizedBox(height: index == 0 ? 70 : 94, width: double.infinity),
        ),
      ),
    );
  }
}
