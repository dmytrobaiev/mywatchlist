import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/content_preferences.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_logic.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart' show AnilistScorePill;
import 'package:mywatchlist/widgets/common/app_image.dart';

/// Horizontal 7-day selector strip highlighting today and showing episode counts per day.
class AnilistCalendarDayStrip extends StatelessWidget {
  const AnilistCalendarDayStrip({
    super.key,
    required this.days,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<AnilistCalendarDay> days;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    return SizedBox(
      height: 82,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        itemCount: days.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) => _DayPill(
          key: ValueKey('anilist-calendar-day-$index'),
          day: days[index],
          selected: index == selectedIndex,
          locale: locale,
          onTap: () => onSelect(index),
        ),
      ),
    );
  }
}

class _DayPill extends StatelessWidget {
  const _DayPill({
    super.key,
    required this.day,
    required this.selected,
    required this.locale,
    required this.onTap,
  });

  final AnilistCalendarDay day;
  final bool selected;
  final String locale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.of(context);
    final count = day.items.length;

    final Color bg;
    final Color fg;
    final Color secondaryFg;
    final BorderSide? border;

    if (selected) {
      bg = scheme.primary;
      fg = scheme.onPrimary;
      secondaryFg = scheme.onPrimary.withValues(alpha: 0.85);
      border = null;
    } else if (day.isToday) {
      bg = scheme.primaryContainer;
      fg = scheme.onPrimaryContainer;
      secondaryFg = scheme.onPrimaryContainer.withValues(alpha: 0.8);
      border = BorderSide(color: scheme.primary.withValues(alpha: 0.55));
    } else {
      bg = scheme.surfaceContainerHigh;
      fg = count > 0 ? scheme.onSurface : scheme.onSurfaceVariant;
      secondaryFg = scheme.onSurfaceVariant;
      border = null;
    }

    final weekday = DateFormat.E(locale).format(day.date);
    final topLabel = day.isToday ? s.Alc_Today : weekday;

    return Semantics(
      button: true,
      selected: selected,
      label: '$topLabel ${day.date.day}, ${s.Alc_Day_Episodes(count)}',
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: border ?? BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 68,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    topLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: secondaryFg,
                      fontWeight: day.isToday || selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${day.date.day}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    count > 0 ? '$count' : '–',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: secondaryFg,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "My list" / "All" segmented toggle for signed-in AniList users.
class AnilistCalendarFilterBar extends StatelessWidget {
  const AnilistCalendarFilterBar({
    super.key,
    required this.onlyMyList,
    required this.onChanged,
  });

  final bool onlyMyList;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return SegmentedButton<bool>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment<bool>(
          value: true,
          label: Text(s.Alc_Filter_My_List),
          icon: const Icon(Icons.bookmark_outline_rounded, size: 18),
        ),
        ButtonSegment<bool>(
          value: false,
          label: Text(s.Alc_Filter_All),
          icon: const Icon(Icons.public_rounded, size: 18),
        ),
      ],
      selected: {onlyMyList},
      onSelectionChanged: (selection) {
        if (selection.isNotEmpty) onChanged(selection.first);
      },
    );
  }
}

/// One scheduled episode row on the AniList calendar: exact air time, live countdown, cover via
/// [AppImage], title, AniList % score pill, format, Premiere/Finale badges, and list status badge.
class AnilistCalendarTile extends StatelessWidget {
  const AnilistCalendarTile({
    super.key,
    required this.item,
    required this.timezone,
    required this.clock,
    required this.onTap,
  });

  final AnilistCalendarItem item;
  final TimezonePref timezone;
  final ValueListenable<DateTime> clock;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.of(context);
    final media = item.media;
    final status = item.status;
    final statusRole = status?.colors(context);
    final statusCode = item.anilistStatusCode;
    final score = media.score;
    final format = media.format;

    final episodeText = media.episodes != null && media.episodes! > 0
        ? s.Alc_Episode_Of_Total(item.episode, media.episodes!)
        : s.Al_Episode_Short(item.episode);

    final tileBg = statusRole != null ? scheme.surfaceContainerLow : scheme.surface;
    final tileBorder = statusRole != null
        ? BorderSide(color: statusRole.color.withValues(alpha: 0.45), width: 1)
        : BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45), width: 1);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      child: Material(
        color: tileBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: tileBorder,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 64,
                  child: ValueListenableBuilder<DateTime>(
                    valueListenable: clock,
                    builder: (context, now, _) {
                      final aired = !item.at.toUtc().isAfter(now.toUtc());
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatAnilistAirTime(item.at, timezone),
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: aired ? scheme.onSurfaceVariant : scheme.primary,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            formatAnilistCountdown(item.at, now),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: aired ? scheme.onSurfaceVariant : scheme.secondary,
                              height: 1.15,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                AppImage(
                  url: media.coverUrl,
                  width: 52,
                  height: 74,
                  borderRadius: BorderRadius.circular(10),
                  placeholderColor: scheme.surfaceContainerHighest,
                  semanticLabel: media.title,
                  errorWidget: (_) => ColoredBox(
                    color: scheme.surfaceContainerHighest,
                    child: Icon(Icons.image_not_supported_outlined,
                        size: 20, color: scheme.onSurfaceVariant),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        media.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _TonalBadge(
                            label: episodeText,
                            background: scheme.secondaryContainer,
                            foreground: scheme.onSecondaryContainer,
                          ),
                          if (format != null && format.isNotEmpty)
                            Text(
                              AnilistLabels.format(format),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          if (score != null)
                            AnilistScorePill(score: (score * 10).round()),
                          if (item.isPremiere)
                            _TonalBadge(
                              label: s.Alc_Premiere,
                              background: scheme.tertiaryContainer,
                              foreground: scheme.onTertiaryContainer,
                            ),
                          if (item.isFinale)
                            _TonalBadge(
                              label: s.Alc_Finale,
                              background: scheme.tertiaryContainer,
                              foreground: scheme.onTertiaryContainer,
                            ),
                          if (statusRole != null && statusCode != null)
                            _TonalBadge(
                              label: AnilistLabels.listStatus(statusCode, anime: true),
                              background: statusRole.container,
                              foreground: statusRole.onContainer,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TonalBadge extends StatelessWidget {
  const _TonalBadge({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
        ),
      ),
    );
  }
}
