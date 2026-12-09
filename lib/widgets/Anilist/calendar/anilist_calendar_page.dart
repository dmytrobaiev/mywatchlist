import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_logic.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_tile.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_links.dart' show openAnilistTitle;
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart' show anilistErrorText;
import 'package:mywatchlist/widgets/calendar/airing_schedule_view.dart';
import 'package:mywatchlist/widgets/loading/skeletons.dart';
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

/// AniList's 7-day weekly airing schedule built on [AnilistDiscoverService.airingRange]
/// rendered with the shared Niro-inspired [AiringScheduleView].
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
  String _statusFilter = ScheduleStatusFilter.all;
  late final ValueNotifier<int> _secondsTick =
      ValueNotifier<int>(_now().millisecondsSinceEpoch ~/ 1000);

  Timer? _secondTimer;
  StreamSubscription<AppPreferences>? _prefsSub;

  _CalendarPhase _phase = _CalendarPhase.loading;
  Object? _error;
  List<AnilistAiring> _airings = const [];
  Map<int, ListEntryView> _listByMediaId = const {};
  List<AnilistCalendarDay> _days = const [];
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
    _secondTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) _secondsTick.value = _now().millisecondsSinceEpoch ~/ 1000;
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _secondTimer?.cancel();
    unawaited(_prefsSub?.cancel());
    _secondsTick.dispose();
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
      onlyMyList: false,
    );
    setState(() {
      _timezone = next;
      _days = regrouped;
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
        onlyMyList: false,
      );

      _secondsTick.value = now.millisecondsSinceEpoch ~/ 1000;
      setState(() {
        _airings = airings;
        _listByMediaId = listMap;
        _onlyMyList = onlyMyList;
        _days = days;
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
    setState(() {
      _userPickedFilter = true;
      _onlyMyList = value;
      if (!value) _statusFilter = ScheduleStatusFilter.all;
    });
  }

  void _setStatusFilter(String status) {
    setState(() {
      _userPickedFilter = true;
      _statusFilter = status;
      if (status != ScheduleStatusFilter.all) {
        _onlyMyList = true;
      } else {
        _onlyMyList = false;
      }
    });
  }

  static String? _normalizedStatus(ListEntryStatus? status) => switch (status) {
        ListEntryStatus.current => 'watching',
        ListEntryStatus.planned => 'plan_to_watch',
        ListEntryStatus.onHold => 'on_hold',
        ListEntryStatus.dropped => 'dropped',
        ListEntryStatus.completed => 'completed',
        null => null,
      };

  bool _matchesItem(AnilistCalendarItem item) {
    if (!_isSignedIn) return true;
    final key = _normalizedStatus(item.status);
    if (_statusFilter != ScheduleStatusFilter.all) {
      return key == _statusFilter;
    }
    if (_onlyMyList) {
      return item.isOnList;
    }
    return true;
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
    if (_phase == _CalendarPhase.loading) {
      return Scaffold(
        appBar: AppBar(title: Text(s.Alc_Title)),
        body: const SkeletonCalendar(),
      );
    }
    if (_phase == _CalendarPhase.error) {
      return Scaffold(
        appBar: AppBar(title: Text(s.Alc_Title)),
        body: _CalendarErrorState(
          error: _error,
          onRetry: () => unawaited(_load(force: true)),
        ),
      );
    }

    final viewDays = <AiringScheduleDay>[
      for (final day in _days)
        AiringScheduleDay(
          date: day.date,
          isToday: day.isToday,
          items: [
            for (final item in day.items)
              if (_matchesItem(item))
                AiringScheduleItem(
                  keyId:
                      'al-cal-${item.media.id}-${item.episode}-${item.at.millisecondsSinceEpoch}',
                  title: item.media.title,
                  imageUrl: item.media.coverUrl,
                  episode: item.episode,
                  numEpisodes: item.media.episodes,
                  airingAt: item.at,
                  statusKey: _normalizedStatus(item.status),
                  onTap: () => _openItem(item),
                ),
          ],
        ),
    ];

    return AiringScheduleView(
      title: s.Alc_Title,
      days: viewDays,
      timezone: _timezone,
      clock: _secondsTick,
      listKnown: _isSignedIn,
      onlyMyList: _onlyMyList,
      activeStatus: _statusFilter,
      hasAnyUnfilteredItems: _airings.isNotEmpty,
      onToggleMyList: _setOnlyMyList,
      onSelectStatus: _setStatusFilter,
      onTimezoneChanged: (pref) => _applyTimezone(pref, persist: true),
      onRefresh: () => _load(force: true),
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final detail = error != null ? anilistErrorText(error!) : s.Alc_Error_Desc;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.cloud_off_outlined, size: 52, color: scheme.onSurfaceVariant),
            const SizedBox(height: 14),
            Text(
              s.Alc_Error_Title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: 8),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 18),
            FilledButton.tonal(
              onPressed: onRetry,
              child: Text(s.Al_Retry),
            ),
          ],
        ),
      ),
    );
  }
}
