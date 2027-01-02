import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_logic.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// "18:30" of [at] in [zone] (the time zone setting).
String anilistClock(DateTime at, TimezonePref zone) =>
    DateFormat.Hm(Intl.getCurrentLocale()).format(anilistInZone(at, zone));

String _count(int n) => NumberFormat.decimalPattern(Intl.getCurrentLocale()).format(n);

/// A small tonal badge (Premiere, Finale).
class AnilistCalendarBadge extends StatelessWidget {
  final String label;
  final bool strong;

  const AnilistCalendarBadge(this.label, {super.key, this.strong = false});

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

/// Tap and long press handlers of a calendar title.
typedef AnilistGroupAction = void Function(AnilistAiringGroup group);

/// A centred icon and line (empty day, load failure) with an optional action.
class AnilistCalendarMessage extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  const AnilistCalendarMessage({super.key, required this.icon, required this.text, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 10),
          Text(text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          if (actionLabel != null) ...[
            const SizedBox(height: 10),
            FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

/// A section heading of the day lists: "SUNDAY, DEC 6" on the left, the count on the right.
class AnilistDayHeader extends StatelessWidget {
  final String label;
  final int count;

  const AnilistDayHeader({super.key, required this.label, required this.count});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      letterSpacing: 0.8,
      fontWeight: FontWeight.w600,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Row(
        children: [
          Expanded(child: Text(label.toUpperCase(), style: style)),
          Text(_count(count), style: style),
        ],
      ),
    );
  }
}

/// The big countdown of a row: "2 / DAYS", "6 / HOURS", "35 / MIN" (the colour warms as the
/// air time nears), or the air time once it is past.
class AnilistCountdown extends StatelessWidget {
  final DateTime at;
  final DateTime now;
  final TimezonePref zone;

  /// Episodes dropped together ("10 eps"), shown when more than one.
  final int episodes;

  const AnilistCountdown({super.key, required this.at, required this.now, required this.zone, this.episodes = 1});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = anilistCountdown(at, now);
    final Color color;
    final String value;
    final String unit;
    if (c == null) {
      color = scheme.onSurfaceVariant;
      value = anilistClock(at, zone);
      unit = S.current.Aired;
    } else {
      color = switch (c.$2) {
        AnilistCountdownUnit.minutes => scheme.error,
        AnilistCountdownUnit.hours => scheme.tertiary,
        AnilistCountdownUnit.days => scheme.primary,
      };
      value = _count(c.$1);
      unit = anilistCountdownUnitLabel(c);
    }
    final big = theme.textTheme.headlineSmall?.copyWith(
      color: color,
      fontWeight: FontWeight.w700,
      height: 1.05,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final small = theme.textTheme.labelSmall?.copyWith(color: color, letterSpacing: 0.6, fontWeight: FontWeight.w600);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 56),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value, style: c == null ? big?.copyWith(fontSize: (big.fontSize ?? 24) * 0.75) : big),
              Text(unit.toUpperCase(), style: small),
            ],
          ),
        ),
        if (episodes > 1)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4),
            child: Text(
              S.current.Srch_Episodes_Short(episodes).toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

/// A title of a day list or of Upcoming: poster, title, episode · day · time, what is left to
/// watch and the network, Premiere / Finale badges, and the countdown on the end side.
class AnilistCalendarRow extends StatelessWidget {
  final AnilistAiringGroup group;
  final DateTime now;

  /// "Today", "Tomorrow", "Sat, Dec 5": shown in Upcoming, where days follow each other.
  final String? dayLabel;
  final TimezonePref zone;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const AnilistCalendarRow({
    super.key,
    required this.group,
    required this.now,
    required this.zone,
    required this.onTap,
    this.onLongPress,
    this.dayLabel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final m = group.first.media;
    final at = group.at;
    final status = anilistListStatus(group.entry?.status);
    final muted = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final line1 = [
      group.episodeLabel,
      if (dayLabel != null) dayLabel!,
      anilistClock(at, zone),
    ].join(' \u00b7 ');
    final behind = group.behind;
    final line2 = [
      if (behind != null && behind > 1) S.current.Skca_To_Watch(behind),
    ].join(' \u00b7 ');
    final premiere = group.premiere ? S.current.Skr_Premiere : null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                AppImage(
                  url: m.coverUrl,
                  width: 48,
                  height: 70,
                  borderRadius: BorderRadius.circular(8),
                  placeholderColor: scheme.surfaceContainerHighest,
                  semanticLabel: m.title,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(line1, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                      if (line2.isNotEmpty || status != null || premiere != null || group.finale) ...[
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (status != null) Icon(Icons.circle, size: 9, color: status.colors(context).color),
                            if (line2.isNotEmpty) Text(line2, style: muted),
                            if (premiere != null) AnilistCalendarBadge(premiere),
                            if (group.finale) AnilistCalendarBadge(S.current.Skr_Finale, strong: true),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AnilistCountdown(at: at, now: now, zone: zone, episodes: group.length),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The weekday names of a grid row, from the locale's first day of the week: "SUN" … "SAT".
class AnilistWeekdayRow extends StatelessWidget {
  final int firstWeekday;

  const AnilistWeekdayRow({super.key, required this.firstWeekday});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = DateTime(2023, 1, 1); // a Sunday
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Text(
              DateFormat.E(Intl.getCurrentLocale())
                  .format(base.add(Duration(days: (firstWeekday + i) % 7)))
                  .toUpperCase(),
              textAlign: TextAlign.center,
              style:
                  theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, letterSpacing: 0.6),
            ),
          ),
      ],
    );
  }
}

/// Dots under a date: one per title (status colour when listed), "+N" past three.
class _Dots extends StatelessWidget {
  final List<AnilistAiringGroup> groups;

  const _Dots(this.groups);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (groups.isEmpty) return const SizedBox(height: 12);
    final shown = groups.length > 3 ? 2 : groups.length;
    return SizedBox(
      height: 12,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final g in groups.take(shown))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Icon(Icons.circle, size: 5, color: anilistListStatus(g.entry?.status)?.colors(context).color ?? scheme.outline),
            ),
          // "+298" on an "All anime" day: shrunk to the narrow week cell rather than overflowing.
          if (groups.length > shown)
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '+${groups.length - shown}',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 9, color: scheme.onSurfaceVariant),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A date chip of the dots grid and of the week strip: selected = filled, today = outlined.
class _DateCell extends StatelessWidget {
  final DateTime day;
  final bool selected;
  final bool today;
  final bool faded;
  final String? weekday;
  final List<AnilistAiringGroup> groups;
  final VoidCallback? onTap;

  const _DateCell({
    required this.day,
    required this.selected,
    required this.today,
    required this.groups,
    this.faded = false,
    this.weekday,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = selected
        ? scheme.onPrimaryContainer
        : today
            ? scheme.primary
            : faded
                ? scheme.onSurfaceVariant.withValues(alpha: 0.45)
                : scheme.onSurface;
    return Semantics(
      selected: selected,
      button: true,
      label: DateFormat.yMMMMEEEEd(Intl.getCurrentLocale()).format(day),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: selected ? scheme.primaryContainer : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: today && !selected ? BorderSide(color: scheme.primary, width: 1.5) : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (weekday != null)
                    Text(weekday!, style: theme.textTheme.labelSmall?.copyWith(color: fg, letterSpacing: 0.6)),
                  Text(
                    '${day.day}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: fg,
                      fontWeight: selected || today ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  _Dots(groups),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The month as a classic grid: each date with its dots, the other months' days faded.
class AnilistMonthDots extends StatelessWidget {
  final DateTime month;
  final List<DateTime> days;
  final Map<DateTime, List<AnilistAiringGroup>> byDay;
  final DateTime selected;
  final DateTime today;
  final int firstWeekday;
  final ValueChanged<DateTime> onSelect;

  const AnilistMonthDots({
    super.key,
    required this.month,
    required this.days,
    required this.byDay,
    required this.selected,
    required this.today,
    required this.firstWeekday,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          AnilistWeekdayRow(firstWeekday: firstWeekday),
          const SizedBox(height: 4),
          for (var w = 0; w < days.length; w += 7)
            Row(
              children: [
                for (final d in days.sublist(w, w + 7))
                  Expanded(
                    child: _DateCell(
                      day: d,
                      selected: d == selected,
                      today: d == today,
                      faded: d.month != month.month,
                      groups: byDay[d] ?? const [],
                      onTap: () => onSelect(d),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The month as "Daily posters": each date of the month shows the [page]th title airing that
/// day (a "1 / 8" pager) with the day's count; empty days inside the calendar's range are
/// rounded placeholders.
class AnilistMonthPosters extends StatelessWidget {
  final DateTime month;
  final List<DateTime> days;
  final Map<DateTime, List<AnilistAiringGroup>> byDay;
  final DateTime selected;
  final DateTime today;
  final DateTime firstDay;
  final DateTime lastDay;
  final int firstWeekday;
  final int page;
  final ValueChanged<DateTime> onSelect;

  const AnilistMonthPosters({
    super.key,
    required this.month,
    required this.days,
    required this.byDay,
    required this.selected,
    required this.today,
    required this.firstDay,
    required this.lastDay,
    required this.firstWeekday,
    required this.page,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          AnilistWeekdayRow(firstWeekday: firstWeekday),
          const SizedBox(height: 4),
          for (var w = 0; w < days.length; w += 7)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final d in days.sublist(w, w + 7))
                  Expanded(
                    child: d.month != month.month ? const SizedBox.shrink() : _posterCell(context, d),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _posterCell(BuildContext context, DateTime d) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final all = byDay[d] ?? const <AnilistAiringGroup>[];
    // Titles with a poster come first, so a day does not open on an empty tile.
    final groups = [
      ...all.where((g) => g.first.media.coverUrl != null),
      ...all.where((g) => g.first.media.coverUrl == null),
    ];
    final isToday = d == today;
    final isSelected = d == selected;
    final inRange = !d.isBefore(firstDay) && !d.isAfter(lastDay);
    final g = groups.isEmpty ? null : groups[page % groups.length];
    final label = Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isToday ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          child: Text(
            d.day.toString().padLeft(2, '0'),
            style: theme.textTheme.labelSmall?.copyWith(
              color: isToday ? scheme.onPrimary : scheme.onSurfaceVariant,
              fontWeight: isToday || isSelected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
    final radius = BorderRadius.circular(8);
    Widget poster;
    if (g != null) {
      poster = Stack(
        fit: StackFit.expand,
        children: [
          AppImage(
            url: g.first.media.coverUrl,
            borderRadius: radius,
            placeholderColor: scheme.surfaceContainerHighest,
            semanticLabel: g.first.media.title,
          ),
          if (groups.length > 1)
            PositionedDirectional(
              top: 3,
              end: 3,
              child: Container(
                constraints: const BoxConstraints(minWidth: 16),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: scheme.surface.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${groups.length}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(fontSize: 10, color: scheme.onSurface),
                ),
              ),
            ),
        ],
      );
    } else if (inRange) {
      poster = DecoratedBox(decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: radius));
    } else {
      poster = const SizedBox.shrink();
    }
    return Semantics(
      selected: isSelected,
      button: true,
      label: DateFormat.yMMMMEEEEd(Intl.getCurrentLocale()).format(d),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: InkWell(
          borderRadius: radius,
          onTap: () => onSelect(d),
          child: Column(
            children: [
              label,
              AspectRatio(
                aspectRatio: 2 / 3,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: isSelected ? Border.all(color: scheme.primary, width: 2) : null,
                  ),
                  child: poster,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The week as a strip of seven dates (weekday, number, dots).
class AnilistWeekStrip extends StatelessWidget {
  final DateTime weekStart;
  final Map<DateTime, List<AnilistAiringGroup>> byDay;
  final DateTime selected;
  final DateTime today;
  final ValueChanged<DateTime> onSelect;

  const AnilistWeekStrip({
    super.key,
    required this.weekStart,
    required this.byDay,
    required this.selected,
    required this.today,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final locale = Intl.getCurrentLocale();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          for (var i = 0; i < 7; i++)
            Builder(builder: (context) {
              final d = DateTime(weekStart.year, weekStart.month, weekStart.day + i);
              return Expanded(
                child: _DateCell(
                  day: d,
                  weekday: DateFormat.E(locale).format(d).toUpperCase(),
                  selected: d == selected,
                  today: d == today,
                  groups: byDay[d] ?? const [],
                  onTap: () => onSelect(d),
                ),
              );
            }),
        ],
      ),
    );
  }
}

/// The week's titles as seven poster columns, one per day, the selected day's column tinted.
///
/// A sliver laid out by rows (row i = the i-th title of each day), so only the rows on screen
/// are built: an "All anime" day can hold hundreds of titles.
class AnilistWeekPosters extends StatelessWidget {
  final DateTime weekStart;
  final Map<DateTime, List<AnilistAiringGroup>> byDay;
  final DateTime selected;
  final AnilistGroupAction onTap;
  final AnilistGroupAction? onLongPress;
  final bool Function(AnilistAiringGroup group) canLongPress;

  const AnilistWeekPosters({
    super.key,
    required this.weekStart,
    required this.byDay,
    required this.selected,
    required this.onTap,
    required this.canLongPress,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final days = [for (var i = 0; i < 7; i++) DateTime(weekStart.year, weekStart.month, weekStart.day + i)];
    final columns = [for (final d in days) byDay[d] ?? const <AnilistAiringGroup>[]];
    final rows = columns.fold<int>(0, (n, c) => c.length > n ? c.length : n);
    final tint = scheme.primaryContainer.withValues(alpha: 0.45);
    const radius = Radius.circular(10);
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      sliver: SliverList.builder(
        itemCount: rows,
        itemBuilder: (context, r) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  padding: EdgeInsets.only(top: r == 0 ? 2 : 0, bottom: r == rows - 1 ? 2 : 0),
                  decoration: BoxDecoration(
                    color: days[i] == selected ? tint : null,
                    borderRadius: BorderRadius.vertical(
                      top: r == 0 ? radius : Radius.zero,
                      bottom: r == rows - 1 ? radius : Radius.zero,
                    ),
                  ),
                  // An empty cell keeps the row's height, so the selected column's tint is whole.
                  child: r < columns[i].length
                      ? _poster(scheme, columns[i][r])
                      : const Padding(padding: EdgeInsets.all(2), child: AspectRatio(aspectRatio: 2 / 3)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _poster(ColorScheme scheme, AnilistAiringGroup g) => Padding(
        padding: const EdgeInsets.all(2),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => onTap(g),
          onLongPress: onLongPress != null && canLongPress(g) ? () => onLongPress!(g) : null,
          child: AspectRatio(
            aspectRatio: 2 / 3,
            child: AppImage(
              url: g.first.media.coverUrl,
              borderRadius: BorderRadius.circular(8),
              placeholderColor: scheme.surfaceContainerHighest,
              semanticLabel: g.first.media.title,
            ),
          ),
        ),
      );
}
