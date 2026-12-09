import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/content_preferences.dart';
import 'package:mywatchlist/widgets/calendar/calendar_logic.dart';
import 'package:mywatchlist/widgets/calendar/calendar_tiles.dart'
    show CountdownLabel, NowDivider, SecondsClock, statusLabel;
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// Normalized status keys for the Niro-style airing schedule view.
abstract final class ScheduleStatusFilter {
  static const all = 'all';
  static const watching = 'watching';
  static const planToWatch = 'plan_to_watch';
  static const onHold = 'on_hold';
  static const dropped = 'dropped';
}

/// One scheduled episode rendered by [AiringScheduleView].
class AiringScheduleItem {
  final String keyId;
  final String title;
  final String imageUrl;
  final int episode;
  final int? numEpisodes;
  final DateTime airingAt;

  /// Normalized MAL-style status (`watching`, `plan_to_watch`, `on_hold`,
  /// `dropped`, `completed`), or null when not in the user's list.
  final String? statusKey;
  final VoidCallback onTap;
  final VoidCallback? onAddToCalendar;

  const AiringScheduleItem({
    required this.keyId,
    required this.title,
    required this.imageUrl,
    required this.episode,
    this.numEpisodes,
    required this.airingAt,
    this.statusKey,
    required this.onTap,
    this.onAddToCalendar,
  });
}

/// One day bucket in [AiringScheduleView].
class AiringScheduleDay {
  final DateTime date;
  final bool isToday;
  final List<AiringScheduleItem> items;

  const AiringScheduleDay({
    required this.date,
    required this.isToday,
    required this.items,
  });

  bool get isEmpty => items.isEmpty;
}

/// Shared Niro-inspired (#46, #50) airing schedule timeline used by both MAL
/// and AniList calendars.
///
/// Features:
/// - Compact top bar with circular back button, two-line header (`Title` /
///   current scope subtitle), My List ↔ All toggle button, and timezone/refresh
///   controls.
/// - Day-grouped vertical timeline with left node rail, time (`HH:mm`),
///   `Ep X : Title`, right cover thumbnail, and overlapping colored status pill.
/// - Bottom-right speed-dial filter FAB opening the status filter overlay
///   (`All`, `Watching`, `Plan To Watch`, `On Hold`, `Dropped`).
class AiringScheduleView extends StatefulWidget {
  const AiringScheduleView({
    super.key,
    required this.title,
    required this.days,
    required this.timezone,
    required this.clock,
    required this.listKnown,
    required this.onlyMyList,
    required this.activeStatus,
    required this.onToggleMyList,
    required this.onSelectStatus,
    required this.onTimezoneChanged,
    required this.onRefresh,
    this.onAnnounceNext,
    this.hasAnyUnfilteredItems = false,
  });

  final String title;
  final List<AiringScheduleDay> days;
  final TimezonePref timezone;
  final SecondsClock clock;
  final bool listKnown;
  final bool onlyMyList;

  /// One of [ScheduleStatusFilter] values (`all`, `watching`, `plan_to_watch`,
  /// `on_hold`, `dropped`).
  final String activeStatus;
  final ValueChanged<bool> onToggleMyList;
  final ValueChanged<String> onSelectStatus;
  final ValueChanged<TimezonePref> onTimezoneChanged;
  final Future<void> Function() onRefresh;
  final VoidCallback? onAnnounceNext;
  final bool hasAnyUnfilteredItems;

  @override
  State<AiringScheduleView> createState() => _AiringScheduleViewState();
}

class _AiringScheduleViewState extends State<AiringScheduleView> {
  final Set<DateTime> _folded = {};
  bool _filterMenuOpen = false;

  void _toggleDay(DateTime date) =>
      setState(() => _folded.contains(date) ? _folded.remove(date) : _folded.add(date));

  String _scopeSubtitle(BuildContext context) {
    final s = S.of(context);
    if (!widget.listKnown) return s.Kit_Status_All;
    if (widget.activeStatus != ScheduleStatusFilter.all) {
      return statusLabel(widget.activeStatus) ?? s.Kit_Status_All;
    }
    return widget.onlyMyList ? s.Alc_Filter_My_List : s.Kit_Status_All;
  }

  bool get _hasActiveStatusFilter =>
      widget.listKnown && widget.activeStatus != ScheduleStatusFilter.all;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.of(context);
    final empty = widget.days.every((d) => d.isEmpty);
    final now = DateTime.now();

    return Scaffold(
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                _ScheduleTopBar(
                  title: widget.title,
                  subtitle: _scopeSubtitle(context),
                  listKnown: widget.listKnown,
                  onlyMyList: widget.onlyMyList,
                  timezone: widget.timezone,
                  onToggleMyList: () => widget.onToggleMyList(!widget.onlyMyList),
                  onTimezoneChanged: widget.onTimezoneChanged,
                  onRefresh: () => widget.onRefresh(),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: widget.onRefresh,
                    child: empty
                        ? _buildEmptyState(context, s)
                        : _buildTimeline(context, now),
                  ),
                ),
              ],
            ),
          ),
          if (widget.listKnown && _filterMenuOpen)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _filterMenuOpen = false),
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.65),
                ),
              ),
            ),
          if (widget.listKnown)
            Positioned(
              right: 16,
              bottom: 16 + MediaQuery.paddingOf(context).bottom,
              child: _StatusFilterFab(
                open: _filterMenuOpen,
                activeStatus: widget.activeStatus,
                hasActiveFilter: _hasActiveStatusFilter,
                onToggle: () => setState(() => _filterMenuOpen = !_filterMenuOpen),
                onPick: (status) {
                  setState(() => _filterMenuOpen = false);
                  widget.onSelectStatus(status);
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, S s) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isFiltered =
        widget.listKnown && (widget.onlyMyList || _hasActiveStatusFilter) && widget.hasAnyUnfilteredItems;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(32, 96, 32, 96),
      children: [
        Icon(
          isFiltered ? Icons.filter_list_off_rounded : Icons.event_busy_outlined,
          size: 56,
          color: scheme.onSurfaceVariant,
        ),
        const SizedBox(height: 16),
        Text(
          isFiltered ? s.Cal_Empty_Filtered : s.Cal_Empty_Schedule,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        if (isFiltered) ...[
          const SizedBox(height: 20),
          Center(
            child: FilledButton.tonal(
              onPressed: () {
                widget.onSelectStatus(ScheduleStatusFilter.all);
                widget.onToggleMyList(false);
              },
              child: Text(s.Cal_Clear_Filter),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTimeline(BuildContext context, DateTime now) {
    final locale = Localizations.localeOf(context).toString();
    final rows = <_TimelineRow>[];
    for (final day in widget.days) {
      if (!day.isToday && day.isEmpty) continue;
      rows.add(_DayHeaderRow(day));
      if (_folded.contains(day.date)) continue;
      if (day.isToday) {
        final aired = day.items.where((e) => !e.airingAt.isAfter(now)).toList();
        final upcoming = day.items.where((e) => e.airingAt.isAfter(now)).toList();
        for (var i = 0; i < aired.length; i++) {
          rows.add(_EpisodeRow(
            aired[i],
            isFirst: i == 0,
            isLast: i == aired.length - 1 && upcoming.isEmpty,
            isAired: true,
          ));
        }
        if (aired.isNotEmpty || upcoming.isNotEmpty) {
          rows.add(const _NowLineRow());
        }
        for (var i = 0; i < upcoming.length; i++) {
          rows.add(_EpisodeRow(
            upcoming[i],
            isFirst: i == 0 && aired.isEmpty,
            isLast: i == upcoming.length - 1,
            isAired: false,
          ));
        }
      } else {
        for (var i = 0; i < day.items.length; i++) {
          rows.add(_EpisodeRow(
            day.items[i],
            isFirst: i == 0,
            isLast: i == day.items.length - 1,
            isAired: false,
          ));
        }
      }
    }

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            12,
            4,
            12,
            88 + MediaQuery.paddingOf(context).bottom,
          ),
          sliver: SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (context, index) => switch (rows[index]) {
              _DayHeaderRow(:final day) => _TimelineDayHeader(
                  date: day.date,
                  isToday: day.isToday,
                  count: day.items.length,
                  open: !_folded.contains(day.date),
                  locale: locale,
                  onToggle: () => _toggleDay(day.date),
                ),
              _NowLineRow() => NowDivider(
                  now: now,
                  timezone: widget.timezone,
                  onTap: widget.onAnnounceNext,
                ),
              _EpisodeRow(:final item, :final isFirst, :final isLast, :final isAired) =>
                _TimelineEpisodeCard(
                  key: ValueKey(item.keyId),
                  item: item,
                  timezone: widget.timezone,
                  clock: widget.clock,
                  showStatus: widget.listKnown,
                  isFirst: isFirst,
                  isLast: isLast,
                  isAired: isAired,
                ),
            },
          ),
        ),
      ],
    );
  }
}

sealed class _TimelineRow {
  const _TimelineRow();
}

class _DayHeaderRow extends _TimelineRow {
  final AiringScheduleDay day;
  const _DayHeaderRow(this.day);
}

class _NowLineRow extends _TimelineRow {
  const _NowLineRow();
}

class _EpisodeRow extends _TimelineRow {
  final AiringScheduleItem item;
  final bool isFirst;
  final bool isLast;
  final bool isAired;
  const _EpisodeRow(
    this.item, {
    required this.isFirst,
    required this.isLast,
    required this.isAired,
  });
}

class _ScheduleTopBar extends StatelessWidget {
  const _ScheduleTopBar({
    required this.title,
    required this.subtitle,
    required this.listKnown,
    required this.onlyMyList,
    required this.timezone,
    required this.onToggleMyList,
    required this.onTimezoneChanged,
    required this.onRefresh,
  });

  final String title;
  final String subtitle;
  final bool listKnown;
  final bool onlyMyList;
  final TimezonePref timezone;
  final VoidCallback onToggleMyList;
  final ValueChanged<TimezonePref> onTimezoneChanged;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.of(context);
    final canPop = Navigator.of(context).canPop();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        children: [
          if (canPop)
            _CircleActionButton(
              icon: Icons.chevron_left_rounded,
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () => Navigator.of(context).maybePop(),
            )
          else
            const SizedBox(width: 40),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          if (listKnown) ...[
            _CircleActionButton(
              icon: Icons.format_list_bulleted_rounded,
              tooltip: onlyMyList ? s.Alc_Filter_My_List : s.Kit_Status_All,
              active: onlyMyList,
              onPressed: onToggleMyList,
            ),
            const SizedBox(width: 6),
          ],
          PopupMenuButton<Object>(
            tooltip: s.Cal_Timezone,
            onSelected: (value) {
              if (value is TimezonePref) {
                onTimezoneChanged(value);
              } else if (value == 'refresh') {
                onRefresh();
              }
            },
            itemBuilder: (_) => [
              for (final option in [
                (TimezonePref.local, s.Prefs_Timezone_Local),
                (TimezonePref.jst, s.Prefs_Timezone_Jst),
                (TimezonePref.utc, s.Prefs_Timezone_Utc),
              ])
                CheckedPopupMenuItem<Object>(
                  value: option.$1,
                  checked: option.$1 == timezone,
                  child: Text(option.$2),
                ),
              const PopupMenuDivider(),
              PopupMenuItem<Object>(
                value: 'refresh',
                child: Row(
                  children: [
                    const Icon(Icons.refresh_rounded, size: 18),
                    const SizedBox(width: 10),
                    Text(s.Cal_Refresh),
                  ],
                ),
              ),
            ],
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.public_rounded, size: 20, color: scheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  const _CircleActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = active ? scheme.inverseSurface : scheme.surfaceContainerHigh;
    final fg = active ? scheme.onInverseSurface : scheme.onSurface;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, size: 22, color: fg),
          ),
        ),
      ),
    );
  }
}

class _TimelineDayHeader extends StatelessWidget {
  const _TimelineDayHeader({
    required this.date,
    required this.isToday,
    required this.count,
    required this.open,
    required this.locale,
    required this.onToggle,
  });

  final DateTime date;
  final bool isToday;
  final int count;
  final bool open;
  final String locale;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final weekday = toBeginningOfSentenceCase(DateFormat.EEEE(locale).format(date), locale) ?? '';
    final label = isToday ? '${S.of(context).Cal_Today} · $weekday' : weekday;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onToggle,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(44, 14, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            Text(
              '$count',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              open ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelineEpisodeCard extends StatelessWidget {
  const _TimelineEpisodeCard({
    super.key,
    required this.item,
    required this.timezone,
    required this.clock,
    required this.showStatus,
    required this.isFirst,
    required this.isLast,
    required this.isAired,
  });

  final AiringScheduleItem item;
  final TimezonePref timezone;
  final SecondsClock clock;
  final bool showStatus;
  final bool isFirst;
  final bool isLast;
  final bool isAired;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final shown = inTimezone(item.airingAt, timezone);
    final timeText = DateFormat('HH:mm').format(shown);
    final badge = showStatus && item.statusKey != null
        ? _statusVisual(context, item.statusKey!)
        : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Left timeline node + rail
            SizedBox(
              width: 36,
              child: Column(
                children: [
                  Expanded(
                    child: Container(
                      width: 2,
                      color: isFirst
                          ? Colors.transparent
                          : scheme.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: isAired ? scheme.onSurfaceVariant : scheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Container(
                      width: 2,
                      color: isLast
                          ? Colors.transparent
                          : scheme.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Main episode card
            Expanded(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Material(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(18),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: item.onTap,
                      onLongPress: item.onAddToCalendar,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 12, 16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        timeText,
                                        style: theme.textTheme.titleMedium?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: CountdownLabel(
                                          airingAt: item.airingAt,
                                          clock: clock,
                                          style: theme.textTheme.labelSmall?.copyWith(
                                            color: isAired
                                                ? scheme.onSurfaceVariant
                                                : scheme.primary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Ep ${item.episode} : ${item.title}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (item.onAddToCalendar != null)
                              IconButton(
                                tooltip: S.of(context).Cal_Add_Title,
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  Icons.add_alert_outlined,
                                  size: 19,
                                  color: scheme.onSurfaceVariant,
                                ),
                                onPressed: item.onAddToCalendar,
                              ),
                            const SizedBox(width: 4),
                            AppImage(
                              url: item.imageUrl,
                              width: 52,
                              height: 68,
                              borderRadius: BorderRadius.circular(10),
                              placeholderColor: scheme.surfaceContainerHighest,
                              semanticLabel: item.title,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (badge != null)
                    Positioned(
                      right: 12,
                      bottom: -8,
                      child: _ScheduleStatusPill(
                        label: badge.label,
                        icon: badge.icon,
                        color: badge.color,
                      ),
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

class _ScheduleStatusPill extends StatelessWidget {
  const _ScheduleStatusPill({
    required this.label,
    required this.icon,
    required this.color,
  });

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final bg = Color.alphaBlend(
      color.withValues(alpha: 0.22),
      Theme.of(context).colorScheme.surfaceContainerLowest,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
            Text(
              label.toUpperCase(),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: color,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusFilterFab extends StatelessWidget {
  const _StatusFilterFab({
    required this.open,
    required this.activeStatus,
    required this.hasActiveFilter,
    required this.onToggle,
    required this.onPick,
  });

  final bool open;
  final String activeStatus;
  final bool hasActiveFilter;
  final VoidCallback onToggle;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = S.of(context);
    final colors = AppColors.of(context);

    final options = <(String, String, IconData?, Color, Color)>[
      (
        ScheduleStatusFilter.all,
        s.Kit_Status_All,
        null,
        scheme.inverseSurface,
        scheme.onInverseSurface,
      ),
      (
        ScheduleStatusFilter.watching,
        s.Kit_Status_Watching,
        Icons.play_arrow_outlined,
        colors.watching.color.withValues(alpha: 0.28),
        colors.watching.color,
      ),
      (
        ScheduleStatusFilter.planToWatch,
        s.Kit_Status_Plan_To_Watch,
        Icons.bookmark_border_rounded,
        colors.planned.color.withValues(alpha: 0.28),
        colors.planned.color,
      ),
      (
        ScheduleStatusFilter.onHold,
        s.Kit_Status_On_Hold,
        Icons.pause_rounded,
        colors.onHold.color.withValues(alpha: 0.28),
        colors.onHold.color,
      ),
      (
        ScheduleStatusFilter.dropped,
        s.Kit_Status_Dropped,
        Icons.delete_outline_rounded,
        colors.dropped.color.withValues(alpha: 0.28),
        colors.dropped.color,
      ),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (open) ...[
          for (final opt in options)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _FilterSpeedDialPill(
                label: opt.$2,
                icon: opt.$3,
                backgroundColor: opt.$1 == ScheduleStatusFilter.all
                    ? opt.$4
                    : Color.alphaBlend(opt.$4, scheme.surfaceContainerLowest),
                foregroundColor: opt.$5,
                selected: activeStatus == opt.$1,
                onTap: () => onPick(opt.$1),
              ),
            ),
          const SizedBox(height: 6),
        ],
        Stack(
          clipBehavior: Clip.none,
          children: [
            FloatingActionButton(
              heroTag: 'airing_schedule_filter_fab',
              shape: const CircleBorder(),
              backgroundColor: scheme.surfaceContainerHighest,
              foregroundColor: scheme.onSurface,
              onPressed: onToggle,
              child: Icon(open ? Icons.close_rounded : Icons.filter_list_rounded),
            ),
            if (hasActiveFilter && !open)
              Positioned(
                right: 2,
                top: 2,
                child: Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: scheme.surface, width: 1.5),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _FilterSpeedDialPill extends StatelessWidget {
  const _FilterSpeedDialPill({
    required this.label,
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData? icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      shape: StadiumBorder(
        side: selected
            ? BorderSide(color: foregroundColor, width: 1.5)
            : BorderSide.none,
      ),
      elevation: 2,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 17, color: foregroundColor),
                const SizedBox(width: 8),
              ],
              Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: foregroundColor,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

({String label, IconData icon, Color color})? _statusVisual(
  BuildContext context,
  String statusKey,
) {
  final colors = AppColors.of(context);
  final label = statusLabel(statusKey);
  if (label == null) return null;
  return switch (statusKey) {
    'watching' => (
        label: label,
        icon: Icons.play_arrow_outlined,
        color: colors.watching.color,
      ),
    'plan_to_watch' => (
        label: label,
        icon: Icons.bookmark_border_rounded,
        color: colors.planned.color,
      ),
    'on_hold' => (
        label: label,
        icon: Icons.pause_rounded,
        color: colors.onHold.color,
      ),
    'dropped' => (
        label: label,
        icon: Icons.delete_outline_rounded,
        color: colors.dropped.color,
      ),
    'completed' => (
        label: label,
        icon: Icons.check_rounded,
        color: colors.completed.color,
      ),
    _ => null,
  };
}
