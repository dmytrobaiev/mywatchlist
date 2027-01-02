import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/preferences.dart' show TimezonePref;
import 'package:mywatchlist/widgets/calendar/calendar_logic.dart';
import 'package:mywatchlist/widgets/calendar/calendar_models.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// Seconds since the epoch, updated once a second by the calendar screen; the
/// countdowns of the visible rows listen to it.
typedef SecondsClock = ValueListenable<int>;

/// "in 2 d 4 h", "in 3 h 12 min" or "in 4 min 05 s" until [airingAt]; "Aired"
/// once it has passed.
String countdownText(DateTime airingAt, DateTime now) {
  final delta = airingAt.difference(now);
  if (delta.isNegative || delta == Duration.zero) return S.current.Cal_Aired;
  final p = splitDuration(delta);
  if (p.days > 0) return S.current.Cal_In_Days_Hours(p.days, p.hours);
  if (p.hours > 0) return S.current.Cal_In_Hours_Minutes(p.hours, p.minutes);
  return S.current.Cal_In_Minutes_Seconds(p.minutes, p.seconds);
}

/// A countdown label that follows [clock].
class CountdownLabel extends StatelessWidget {
  final DateTime airingAt;
  final SecondsClock clock;
  final TextStyle? style;

  const CountdownLabel({super.key, required this.airingAt, required this.clock, this.style});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: clock,
      builder: (_, seconds, __) => Text(
        countdownText(airingAt, DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true)),
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// Label of a MAL list status (`watching`...), from the shared kit strings.
String? _statusLabel(String? status) => switch (status) {
      'watching' => S.current.Kit_Status_Watching,
      'plan_to_watch' => S.current.Kit_Status_Plan_To_Watch,
      'completed' => S.current.Kit_Status_Completed,
      'on_hold' => S.current.Kit_Status_On_Hold,
      'dropped' => S.current.Kit_Status_Dropped,
      _ => null,
    };

/// One episode of the week: round cover
/// with the air time under it, the title, the episode and its countdown, the
/// user's list status and an add-to-calendar button (hidden once aired).
class EpisodeTile extends StatelessWidget {
  final CalendarEntry entry;
  final TimezonePref timezone;
  final SecondsClock clock;
  final bool showStatus;
  final VoidCallback onOpen;

  /// Null hides the button (an episode that already aired).
  final VoidCallback? onAddToCalendar;

  const EpisodeTile({
    super.key,
    required this.entry,
    required this.timezone,
    required this.clock,
    required this.showStatus,
    required this.onOpen,
    this.onAddToCalendar,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final shown = inTimezone(entry.airingAt, timezone);
    final time = '${DateFormat('HH:mm').format(shown)} ${timezoneLabel(timezone)}';
    final label = showStatus ? _statusLabel(entry.listStatus) : null;
    final episode = entry.numEpisodes == null
        ? S.current.Cal_Episode_Short(entry.episode)
        : S.current.Cal_Episode_Of_Total(entry.episode, entry.numEpisodes!);
    final small = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);

    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 4, 8),
        child: Row(
          children: [
            SizedBox(
              width: 76,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppImage(
                    url: entry.imageUrl,
                    width: 60,
                    height: 60,
                    borderRadius: BorderRadius.circular(30),
                    placeholderColor: scheme.surfaceContainerHighest,
                    semanticLabel: entry.title,
                  ),
                  const SizedBox(height: 8),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          time,
                          maxLines: 1,
                          style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSecondaryContainer),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    entry.title,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w400),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(episode, style: small),
                      CountdownLabel(
                        airingAt: entry.airingAt,
                        clock: clock,
                        style: theme.textTheme.labelSmall?.copyWith(color: scheme.primary),
                      ),
                      if (label != null) _StatusBadge(label: label),
                    ],
                  ),
                ],
              ),
            ),
            if (onAddToCalendar != null)
              IconButton(
                tooltip: S.current.Cal_Add_Title,
                icon: const Icon(Icons.add_alert_outlined),
                onPressed: onAddToCalendar,
              )
            else
              const SizedBox(width: 48),
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;

  const _StatusBadge({required this.label});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// Header of one day of the week: an arrow, the
/// weekday and the number of episodes shown. Tapping it folds the day.
class DayHeader extends StatelessWidget {
  final DateTime date;
  final int count;
  final bool open;
  final VoidCallback onToggle;

  const DayHeader({
    super.key,
    required this.date,
    required this.count,
    required this.open,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final weekday = toBeginningOfSentenceCase(DateFormat.EEEE(locale).format(date), locale);
    return Semantics(
      button: true,
      expanded: open,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                open ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_right,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text('$weekday ($count)', style: theme.textTheme.titleMedium),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The "now" line of today's list: the current time of the chosen zone on a rule.
/// Tapping it calls [onTap] (the screen announces the next show).
class NowDivider extends StatelessWidget {
  final DateTime now;
  final TimezonePref timezone;
  final VoidCallback? onTap;

  const NowDivider({super.key, required this.now, required this.timezone, this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = inTimezone(now, timezone);
    final text = '${DateFormat('HH:mm').format(shown)} ${timezoneLabel(timezone)}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Row(children: [
          Expanded(child: Divider(color: scheme.primary, thickness: 1.5)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text(
              text,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          Expanded(child: Divider(color: scheme.primary, thickness: 1.5)),
        ]),
      ),
    );
  }
}
