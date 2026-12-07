import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind;
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart' show KitsuSessionExpired;
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/Kitsu/calendar/kitsu_calendar_logic.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_login_dialog.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart' show openKitsuTitle;
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart' show KitsuMediaFormat;
import 'package:mywatchlist/widgets/calendar/airing_schedule.dart' show AiringSchedule;
import 'package:mywatchlist/widgets/calendar/calendar_logic.dart' show timezoneLabel;
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/loading/skeletons.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus;

/// Kitsu calendar: upcoming episodes over the next 7 days from the user's Kitsu library
/// (Currently watching / Want to watch), using GraphQL `Anime.nextRelease` with optional
/// LiveChart enrichment by MAL id.
///
/// Respects the app time zone preference (`Preferences.current.content.timezone`), never opens
/// on an empty day when another day in the week has items, and opens each title on its native
/// `KitsuMediaPage` via `openKitsuTitle`.
class KitsuCalendarPage extends StatefulWidget {
  final KitsuLibrary? library;
  final AiringSchedule? schedule;
  final DateTime Function()? now;

  /// Test seam: override Kitsu signed-in status instead of reading [UserManager.instance].
  final bool? signedIn;

  /// Test seam: override time zone preference instead of reading [Preferences].
  final TimezonePref? timezone;

  /// Optional override for tapping a row; defaults to [openKitsuTitle].
  final void Function(BuildContext context, KitsuCalendarEntry entry)? onOpenEntry;

  const KitsuCalendarPage({
    super.key,
    this.library,
    this.schedule,
    this.now,
    this.signedIn,
    this.timezone,
    this.onOpenEntry,
  });

  @override
  State<KitsuCalendarPage> createState() => _KitsuCalendarPageState();
}

enum _LoadPhase { signedOut, loading, ready, failed }

class _KitsuCalendarPageState extends State<KitsuCalendarPage> {
  final ScrollController _dayScrollController = ScrollController();
  StreamSubscription<AppPreferences>? _prefsSub;

  late TimezonePref _timezone = widget.timezone ?? Preferences.current.content.timezone;
  _LoadPhase _phase = _LoadPhase.loading;
  List<KitsuCalendarEntry> _entries = const [];
  KitsuCalendarFilter _filter = KitsuCalendarFilter.all;
  int _selectedDay = 0;
  int _loadGeneration = 0;

  KitsuLibrary get _library => widget.library ?? KitsuLibrary.instance;
  DateTime _now() => (widget.now ?? DateTime.now)().toUtc();
  bool get _signedIn =>
      widget.signedIn ?? UserManager.instance.isAuthenticated(AccountType.kitsu);

  @override
  void initState() {
    super.initState();
    if (widget.signedIn == null) {
      UserManager.instance.addListener(_onAccountChanged);
    }
    if (widget.timezone == null) {
      _prefsSub = Preferences.bloc?.stream.listen((prefs) {
        if (!mounted || prefs.content.timezone == _timezone) return;
        setState(() {
          _timezone = prefs.content.timezone;
          _reselectNonEmptyDay();
        });
      });
    }
    if (_signedIn) {
      unawaited(_load());
    } else {
      _phase = _LoadPhase.signedOut;
    }
  }

  @override
  void dispose() {
    if (widget.signedIn == null) {
      UserManager.instance.removeListener(_onAccountChanged);
    }
    unawaited(_prefsSub?.cancel());
    _dayScrollController.dispose();
    super.dispose();
  }

  void _onAccountChanged() {
    if (!mounted) return;
    if (_signedIn && _phase == _LoadPhase.signedOut) {
      unawaited(_load(refresh: true));
    } else if (!_signedIn && _phase != _LoadPhase.signedOut) {
      _loadGeneration++;
      setState(() {
        _phase = _LoadPhase.signedOut;
        _entries = const [];
        _selectedDay = 0;
      });
    }
  }

  void _reselectNonEmptyDay() {
    final days = buildKitsuWeek(
      _entries,
      now: _now(),
      timezone: _timezone,
      filter: _filter,
    );
    _selectedDay = pickKitsuInitialDay(days, preferred: _selectedDay);
  }

  Future<void> _load({bool refresh = false}) async {
    if (!_signedIn) {
      if (mounted) {
        setState(() {
          _phase = _LoadPhase.signedOut;
          _entries = const [];
          _selectedDay = 0;
        });
      }
      return;
    }
    final gen = ++_loadGeneration;
    if (mounted && (!refresh || _phase != _LoadPhase.ready)) {
      setState(() => _phase = _LoadPhase.loading);
    }
    try {
      final loaded = await _library.calendarEntries(
        refreshSchedule: refresh,
        schedule: widget.schedule,
        now: _now(),
      );
      if (!mounted || gen != _loadGeneration) return;
      final days = buildKitsuWeek(
        loaded,
        now: _now(),
        timezone: _timezone,
        filter: _filter,
      );
      setState(() {
        _entries = loaded;
        _phase = _LoadPhase.ready;
        _selectedDay = pickKitsuInitialDay(days, preferred: refresh ? _selectedDay : 0);
      });
    } on KitsuSessionExpired {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _phase = _LoadPhase.signedOut;
        _entries = const [];
        _selectedDay = 0;
      });
    } catch (_) {
      if (!mounted || gen != _loadGeneration) return;
      if (_phase != _LoadPhase.ready) {
        setState(() => _phase = _LoadPhase.failed);
      }
    }
  }

  void _setTimezone(TimezonePref next) {
    if (next == _timezone) return;
    setState(() {
      _timezone = next;
      _reselectNonEmptyDay();
    });
    if (widget.timezone == null) {
      Preferences.bloc?.add(ContentPreferencesChanged((p) => p.copyWith(timezone: next)));
    }
  }

  void _setFilter(KitsuCalendarFilter next) {
    if (next == _filter) return;
    setState(() {
      _filter = next;
      _reselectNonEmptyDay();
    });
  }

  Future<void> _signIn() async {
    final ok = await KitsuLoginDialog.show(context);
    if (!mounted || !ok) return;
    await _load(refresh: true);
  }

  void _openEntry(BuildContext context, KitsuCalendarEntry entry) {
    final override = widget.onOpenEntry;
    if (override != null) {
      override(context, entry);
      return;
    }
    unawaited(openKitsuTitle(
      context,
      kind: KitsuMediaKind.anime,
      id: entry.mediaId,
      slug: entry.slug,
      title: entry.title,
      posterUrl: entry.posterUrl,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final locale = Localizations.localeOf(context).toString();
    return Scaffold(
      appBar: AppBar(
        title: Text(s.Kcal_Title),
        actions: [
          PopupMenuButton<TimezonePref>(
            tooltip: s.Kcal_Timezone,
            icon: const Icon(Icons.public_rounded),
            onSelected: _setTimezone,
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
            tooltip: s.Kcal_Refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _phase == _LoadPhase.loading || _phase == _LoadPhase.signedOut
                ? null
                : () => unawaited(_load(refresh: true)),
          ),
        ],
      ),
      body: _buildBody(context, locale),
    );
  }

  Widget _buildBody(BuildContext context, String locale) {
    final s = S.current;
    switch (_phase) {
      case _LoadPhase.signedOut:
        return _EmptyMessage(
          icon: Icons.calendar_month_outlined,
          title: s.Kcal_Signed_Out_Title,
          body: s.Kcal_Signed_Out_Body,
          actionLabel: s.Kcal_Sign_In_Action,
          actionIcon: Icons.login_rounded,
          onAction: () => unawaited(_signIn()),
        );
      case _LoadPhase.loading:
        return const SkeletonCalendar();
      case _LoadPhase.failed:
        return _EmptyMessage(
          icon: Icons.cloud_off_outlined,
          title: s.Kcal_Load_Error,
          actionLabel: s.Kcal_Retry,
          actionIcon: Icons.refresh_rounded,
          onAction: () => unawaited(_load(refresh: true)),
        );
      case _LoadPhase.ready:
        return _buildLoaded(context, locale);
    }
  }

  Widget _buildLoaded(BuildContext context, String locale) {
    final s = S.current;
    final now = _now();
    final allDays = buildKitsuWeek(
      _entries,
      now: now,
      timezone: _timezone,
      filter: KitsuCalendarFilter.all,
    );
    final watchingDays = buildKitsuWeek(
      _entries,
      now: now,
      timezone: _timezone,
      filter: KitsuCalendarFilter.watching,
    );
    final plannedDays = buildKitsuWeek(
      _entries,
      now: now,
      timezone: _timezone,
      filter: KitsuCalendarFilter.planned,
    );

    final days = switch (_filter) {
      KitsuCalendarFilter.all => allDays,
      KitsuCalendarFilter.watching => watchingDays,
      KitsuCalendarFilter.planned => plannedDays,
    };
    final allTotal = countKitsuWeekEntries(allDays);
    final watchingTotal = countKitsuWeekEntries(watchingDays);
    final plannedTotal = countKitsuWeekEntries(plannedDays);
    final filteredTotal = countKitsuWeekEntries(days);

    final dayIndex = _selectedDay.clamp(0, days.length - 1);
    final selectedDay = days[dayIndex];
    final fullDate = DateFormat.yMMMMEEEEd(locale).format(selectedDay.date);
    final tz = timezoneLabel(_timezone, now);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(
              height: 76,
              child: ListView.separated(
                controller: _dayScrollController,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                itemCount: days.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, i) => _DayChip(
                  day: days[i],
                  dayOffset: i,
                  selected: i == dayIndex,
                  locale: locale,
                  onTap: () => setState(() => _selectedDay = i),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  _FilterChipItem(
                    label: s.Kcal_Filter_All,
                    count: allTotal,
                    selected: _filter == KitsuCalendarFilter.all,
                    onSelected: () => _setFilter(KitsuCalendarFilter.all),
                  ),
                  _FilterChipItem(
                    label: s.Kcal_Filter_Watching,
                    count: watchingTotal,
                    selected: _filter == KitsuCalendarFilter.watching,
                    onSelected: () => _setFilter(KitsuCalendarFilter.watching),
                  ),
                  _FilterChipItem(
                    label: s.Kcal_Filter_Planned,
                    count: plannedTotal,
                    selected: _filter == KitsuCalendarFilter.planned,
                    onSelected: () => _setFilter(KitsuCalendarFilter.planned),
                  ),
                ],
              ),
            ),
          ),
          if (filteredTotal > 0)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$fullDate · $tz',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      s.Kcal_Episode_Count(selectedDay.entries.length),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (allTotal == 0)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _EmptyMessage(
                icon: Icons.event_busy_outlined,
                title: s.Kcal_Empty_Title,
                body: s.Kcal_Empty_Body,
              ),
            )
          else if (filteredTotal == 0)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _EmptyMessage(
                icon: Icons.filter_list_off_rounded,
                title: s.Kcal_Filter_Empty,
                actionLabel: s.Kcal_Show_All,
                onAction: () => _setFilter(KitsuCalendarFilter.all),
              ),
            )
          else if (selectedDay.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _EmptyMessage(
                icon: Icons.event_available_outlined,
                title: s.Kcal_Day_Empty,
              ),
            )
          else
            SliverList.separated(
              itemCount: selectedDay.entries.length,
              separatorBuilder: (_, __) => Divider(
                height: 1,
                indent: 86,
                endIndent: 16,
                color: scheme.outlineVariant,
              ),
              itemBuilder: (context, index) {
                final entry = selectedDay.entries[index];
                return KitsuCalendarTile(
                  entry: entry,
                  timezone: _timezone,
                  now: now,
                  locale: locale,
                  onTap: () => _openEntry(context, entry),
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

class _DayChip extends StatelessWidget {
  final KitsuCalendarDay day;
  final int dayOffset;
  final bool selected;
  final String locale;
  final VoidCallback onTap;

  const _DayChip({
    required this.day,
    required this.dayOffset,
    required this.selected,
    required this.locale,
    required this.onTap,
  });

  String _topLabel() {
    if (dayOffset == 0) return S.current.Kcal_Today;
    if (dayOffset == 1) return S.current.Kcal_Tomorrow;
    return DateFormat.E(locale).format(day.date);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasItems = day.isNotEmpty;

    final bg = selected
        ? scheme.primaryContainer
        : hasItems
            ? scheme.surfaceContainerHigh
            : scheme.surfaceContainerLow;
    final fg = selected
        ? scheme.onPrimaryContainer
        : hasItems
            ? scheme.onSurface
            : scheme.onSurfaceVariant;
    final borderColor = selected ? scheme.primary : scheme.outlineVariant;
    final countBg = selected ? scheme.primary : scheme.secondaryContainer;
    final countFg = selected ? scheme.onPrimary : scheme.onSecondaryContainer;

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor, width: selected ? 1.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 74),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _topLabel(),
                  maxLines: 1,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      DateFormat.MMMd(locale).format(day.date),
                      maxLines: 1,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: fg,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (hasItems) ...[
                      const SizedBox(width: 5),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: countBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          child: Text(
                            '${day.entries.length}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: countFg,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onSelected;

  const _FilterChipItem({
    required this.label,
    required this.count,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final text = count > 0 ? '$label ($count)' : label;
    return ChoiceChip(
      label: Text(text),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onSelected(),
    );
  }
}

/// One scheduled episode row on the Kitsu calendar.
class KitsuCalendarTile extends StatelessWidget {
  final KitsuCalendarEntry entry;
  final TimezonePref timezone;
  final DateTime now;
  final String? locale;
  final VoidCallback onTap;

  const KitsuCalendarTile({
    super.key,
    required this.entry,
    required this.timezone,
    required this.now,
    required this.onTap,
    this.locale,
  });

  String _statusLabel() => entry.status == ListEntryStatus.current
      ? S.current.Kcal_Filter_Watching
      : S.current.Kcal_Filter_Planned;

  String? _episodeOrProgressLabel() {
    final ep = entry.nextEpisodeNumber;
    final total = entry.episodeCount;
    if (ep != null) {
      return total != null && total > 0
          ? S.current.Kcal_Episode_Of_Total(ep, total)
          : S.current.Kcal_Episode_Short(ep);
    }
    if (entry.progress > 0) {
      return total != null && total > 0
          ? S.current.Kcal_Progress_Of_Total(entry.progress, total)
          : S.current.Kcal_Progress_Only(entry.progress);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final release = entry.nextRelease;
    final aired = release != null && !release.toUtc().isAfter(now.toUtc());
    final statusColor = entry.status.colors(context).color;
    final epLabel = _episodeOrProgressLabel();
    final rating = entry.averageRating;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 58,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    release == null
                        ? ''
                        : kitsuCalendarClock(release, timezone, locale: locale),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: aired ? scheme.onSurfaceVariant : scheme.primary,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    timezoneLabel(timezone, now),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            AppImage(
              url: entry.posterUrl,
              width: 48,
              height: 70,
              borderRadius: BorderRadius.circular(8),
              placeholderColor: scheme.surfaceContainerHighest,
              semanticLabel: entry.title,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.circle, size: 8, color: statusColor),
                          const SizedBox(width: 4),
                          Text(
                            _statusLabel(),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      if (epLabel != null)
                        Text(
                          epLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      if (release != null)
                        Text(
                          kitsuCalendarCountdown(release, now),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: aired ? scheme.onSurfaceVariant : scheme.primary,
                            fontWeight: aired ? FontWeight.w400 : FontWeight.w600,
                          ),
                        ),
                      if (rating != null)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.score.container,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            child: Text(
                              KitsuMediaFormat.score(rating),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.score.onContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 20, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _EmptyMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  const _EmptyMessage({
    required this.icon,
    required this.title,
    this.body,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: scheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            if (body != null) ...[
              const SizedBox(height: 8),
              Text(
                body!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              actionIcon != null
                  ? FilledButton.icon(
                      onPressed: onAction,
                      icon: Icon(actionIcon, size: 18),
                      label: Text(actionLabel!),
                    )
                  : FilledButton(
                      onPressed: onAction,
                      child: Text(actionLabel!),
                    ),
            ],
          ],
        ),
      ),
    );
  }
}
