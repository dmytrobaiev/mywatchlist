import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/calendar/airing_schedule.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/dub_icon.dart';
import 'package:mywatchlist/widgets/common/score_reveal.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_look.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/list_query.dart';

/// What a card can do with its entry; built once per list, shared by every card.
@immutable
class EntryActions {
  final void Function(ListEntryView entry) onOpen;
  final void Function(ListEntryView entry)? onEdit;

  /// +1 / -1 episode (chapter); null hides the buttons.
  final void Function(ListEntryView entry, int delta)? onStep;
  final bool Function(ListEntryView entry) canStep;

  /// Ids with a write in progress (their buttons show a spinner).
  final ValueListenable<Set<int>> busy;

  const EntryActions({
    required this.onOpen,
    required this.onEdit,
    required this.onStep,
    required this.canStep,
    required this.busy,
  });
}

/// List-wide card options, read once per list from the preferences.
@immutable
class EntryCardStyle {
  /// The status badge is shown (the "All" tab; a status tab already says it).
  final bool showStatus;
  final bool showPriority;
  final bool showAiringInfo;

  /// Cards drawn on a surface card (DAL `showAnimeMangaCard`).
  final bool cardBackground;

  const EntryCardStyle({
    this.showStatus = true,
    this.showPriority = false,
    this.showAiringInfo = false,
    this.cardBackground = false,
  });

  factory EntryCardStyle.fromPreferences(GeneralPreferences general, {required bool showStatus}) =>
      EntryCardStyle(
        showStatus: showStatus,
        showPriority: general.showPriority,
        showAiringInfo: general.showAiringInfo,
        cardBackground: general.showAnimeMangaCard,
      );
}

/// Cover of [entry] decoded at the slot size.
class EntryCover extends StatelessWidget {
  final ListEntryView entry;
  final double? width;
  final double? height;
  final BorderRadius borderRadius;
  final bool large;

  const EntryCover({
    super.key,
    required this.entry,
    this.width,
    this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    return AppImage(
      url: large ? (entry.largeImageUrl ?? entry.imageUrl) : (entry.imageUrl ?? entry.largeImageUrl),
      width: width,
      height: height,
      borderRadius: borderRadius,
      placeholderColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      semanticLabel: entry.title,
    );
  }
}

/// The dub pill over an anime cover (the "Show dub icon" setting and MyDubList decide, in
/// [DubStatusBadge]). Nothing for manga or an entry without a MyAnimeList id.
class EntryDubBadge extends StatelessWidget {
  final ListEntryView entry;
  final double radius;
  const EntryDubBadge({super.key, required this.entry, this.radius = 6});

  @override
  Widget build(BuildContext context) {
    if (entry.category != 'anime' || entry.malId == null) return const SizedBox.shrink();
    return DubStatusBadge(animeId: entry.malId, radius: radius);
  }
}

/// Small rounded label.
class EntryPill extends StatelessWidget {
  final String label;
  final Color background;
  final Color foreground;
  final IconData? icon;

  const EntryPill({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: const BorderRadius.all(Radius.circular(6)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 11, color: foreground),
              const SizedBox(width: 3),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 10.5, height: 1.2, fontWeight: FontWeight.w600, color: foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The entry's list status as a coloured pill. When [includeRewatch] is true
/// and the entry is completed with `timesRewatched > 0`, merges the replay
/// counter (`Completed ↻ ×N`) into the same pill.
class StatusPill extends StatelessWidget {
  final ListEntryView entry;
  final bool includeRewatch;
  const StatusPill({super.key, required this.entry, this.includeRewatch = false});

  @override
  Widget build(BuildContext context) {
    final status = entry.status;
    if (status == null) return const SizedBox.shrink();
    final role = status.colors(context);
    final label = entry.repeating
        ? (entry.isAnime ? S.current.Edit_Rewatching : S.current.Edit_Rereading)
        : ListEntryLookScope.of(context).statusLabel(status, isAnime: entry.isAnime);
    final mergeRewatch = includeRewatch &&
        !entry.repeating &&
        status == ListEntryStatus.completed &&
        entry.timesRewatched > 0;
    if (!mergeRewatch) {
      return EntryPill(
        label: label,
        icon: entry.repeating ? Icons.replay_rounded : null,
        background: role.container,
        foreground: role.onContainer,
      );
    }
    final count = entry.timesRewatched;
    final rewatchText = entry.isAnime
        ? S.current.Ltf_Rewatched(count)
        : S.current.Ltf_Reread(count);
    final textStyle = TextStyle(
      fontSize: 10.5,
      height: 1.2,
      fontWeight: FontWeight.w600,
      color: role.onContainer,
    );
    return Semantics(
      label: '$label, $rewatchText',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: role.container,
          borderRadius: const BorderRadius.all(Radius.circular(6)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textStyle,
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.replay_rounded, size: 11, color: role.onContainer),
              const SizedBox(width: 2),
              Text('×$count', style: textStyle),
            ],
          ),
        ),
      ),
    );
  }
}

/// "High" / "Medium" priority pill (nothing for low).
class PriorityPill extends StatelessWidget {
  final int priority;
  const PriorityPill({super.key, required this.priority});

  @override
  Widget build(BuildContext context) {
    if (priority <= 0) return const SizedBox.shrink();
    final tokens = AppColors.of(context);
    final role = priority >= 2 ? tokens.danger : tokens.warning;
    return EntryPill(
      label: priorityLabel(priority),
      icon: Icons.flag_rounded,
      background: role.container,
      foreground: role.onContainer,
    );
  }
}

/// "Rewatched ×2" / "Reread ×2" when the user went through the title again
/// ([ListEntryView.timesRewatched] > 0). [short] draws only the replay icon and
/// "×2" (grid covers), with the full text for screen readers.
class RewatchPill extends StatelessWidget {
  final ListEntryView entry;
  final bool short;
  const RewatchPill({super.key, required this.entry, this.short = false});

  @override
  Widget build(BuildContext context) {
    final count = entry.timesRewatched;
    if (count <= 0) return const SizedBox.shrink();
    final text = entry.isAnime ? S.current.Ltf_Rewatched(count) : S.current.Ltf_Reread(count);
    final role = AppColors.of(context).completed;
    final pill = EntryPill(
      label: short ? '×$count' : text,
      icon: Icons.replay_rounded,
      background: role.container,
      foreground: role.onContainer,
    );
    return short ? Semantics(label: text, excludeSemantics: true, child: pill) : pill;
  }
}

/// The episode badges of a cover, DailyAL's rule: a red "+N" badge for the
/// released episodes (chapters) the user has not watched yet and, when
/// [showReleased] is set, a blue badge with the number released so far
/// (hidden when it equals the red one, i.e. nothing watched yet). Nothing when
/// caught up or when the released count is unknown.
///
/// Cards that already print the progress ("4 / 12 ep.") pass
/// `showReleased: false`; the others (grid cards, layouts without the progress
/// field) show both. The released count comes from [ListEntryView.releasedCount]
/// (calendar schedule first, then the weekly estimate, then the total); for an
/// airing anime the badge rebuilds when the schedule loads.
class EntryEpisodeBadges extends StatefulWidget {
  final ListEntryView entry;
  final DateTime now;
  final bool showReleased;

  const EntryEpisodeBadges({
    super.key,
    required this.entry,
    required this.now,
    this.showReleased = true,
  });

  @override
  State<EntryEpisodeBadges> createState() => _EntryEpisodeBadgesState();
}

class _EntryEpisodeBadgesState extends State<EntryEpisodeBadges> {
  bool get _usesSchedule =>
      widget.entry.isAnime &&
      widget.entry.malId != null &&
      widget.entry.releaseState == ReleaseState.releasing;

  @override
  void initState() {
    super.initState();
    if (_usesSchedule) requestAiringSchedule();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.entry.status == null) return const SizedBox.shrink();
    if (!_usesSchedule) return _badges(context);
    return ListenableBuilder(
      listenable: AiringSchedule.instance,
      builder: (context, _) => _badges(context),
    );
  }

  Widget _badges(BuildContext context) {
    final e = widget.entry;
    final released = e.releasedCount(widget.now);
    if (released == null) return const SizedBox.shrink();
    final unseen = released - e.progress;
    if (unseen <= 0) return const SizedBox.shrink();
    final tokens = AppColors.of(context);
    final showReleased = widget.showReleased && released != unseen;
    final format = NumberFormat.compact(locale: Intl.getCurrentLocale());
    final label = e.isAnime
        ? S.current.UserList_Unseen_Count(unseen)
        : S.current.Lcd_Unread_Count(unseen);
    return Semantics(
      label: showReleased
          ? '${e.isAnime ? S.current.Lcd_Aired_Count(released) : S.current.Lcd_Released_Chapters(released)}, $label'
          : label,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showReleased) ...[
            _EpisodeBadge(
              text: format.format(released),
              // DailyAL's solid blue / red with white bold text, the same in
              // light, dark and black (status chip shades, >= 3:1 bold).
              background: tokens.completed.container,
              foreground: tokens.completed.onContainer,
            ),
            const SizedBox(width: 3),
          ],
          _EpisodeBadge(
            text: '+${format.format(unseen)}',
            background: tokens.dropped.container,
            foreground: tokens.dropped.onContainer,
          ),
        ],
      ),
    );
  }
}

class _EpisodeBadge extends StatelessWidget {
  final String text;
  final Color background;
  final Color foreground;

  const _EpisodeBadge({required this.text, required this.background, required this.foreground});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: const BorderRadius.all(Radius.circular(4)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Text(
          text,
          maxLines: 1,
          textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
          style: TextStyle(fontSize: 10, height: 1.1, fontWeight: FontWeight.w700, color: foreground),
        ),
      ),
    );
  }
}

/// Rebuilds [builder] when the calendar's [AiringSchedule] loads, for an
/// airing anime only (its countdown can come from that schedule), and asks
/// the schedule to load once.
class AiringScheduleListener extends StatefulWidget {
  final ListEntryView entry;
  final WidgetBuilder builder;
  const AiringScheduleListener({super.key, required this.entry, required this.builder});

  @override
  State<AiringScheduleListener> createState() => _AiringScheduleListenerState();
}

class _AiringScheduleListenerState extends State<AiringScheduleListener> {
  bool get _airing =>
      widget.entry.isAnime && widget.entry.releaseState == ReleaseState.releasing;

  @override
  void initState() {
    super.initState();
    if (_airing) {
      final malId = widget.entry.malId;
      if (malId != null && malId > 0) {
        AiringSchedule.instance.requestMalId(malId);
      } else {
        requestAiringSchedule();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_airing) return widget.builder(context);
    return ListenableBuilder(
      listenable: AiringSchedule.instance,
      builder: (context, _) => widget.builder(context),
    );
  }
}

DateTime? _lastScheduleRequest;

/// Asks the calendar's [AiringSchedule] to load (shared request, no-op while
/// fresh); after a failure it is asked again at most every 5 minutes, so a
/// scrolling list never hammers the backend.
void requestAiringSchedule() {
  final schedule = AiringSchedule.instance;
  final now = DateTime.now();
  final last = _lastScheduleRequest;
  if (!schedule.isLoaded && last != null && now.difference(last) < const Duration(minutes: 5)) {
    return;
  }
  _lastScheduleRequest = now;
  schedule.ensureLoaded();
}

/// Star + mean score of every user (hidden behind [ScoreReveal] when the
/// "Hide score" preference is on, as in DailyAL).
class MeanScore extends StatelessWidget {
  final ListEntryView entry;
  final double fontSize;
  final bool showMembers;

  /// Shows "-" when the entry has no mean score instead of nothing (grid bar, as DailyAL).
  final bool dashWhenUnknown;

  const MeanScore({
    super.key,
    required this.entry,
    this.fontSize = 12,
    this.showMembers = false,
    this.dashWhenUnknown = false,
  });

  @override
  Widget build(BuildContext context) {
    final mean = ListEntryLookScope.of(context).meanScore(entry);
    if (mean == null && !dashWhenUnknown) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final members = entry.members;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(mean?.icon ?? Icons.star_rounded,
            size: fontSize + 3, color: AppColors.of(context).score.color),
        const SizedBox(width: 2),
        Flexible(
          child: Text(mean?.text ?? '-',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(fontSize: fontSize)),
        ),
        if (showMembers && members != null && members > 0) ...[
          const SizedBox(width: 4),
          Text('(${NumberFormat.compact().format(members)})',
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ],
    );
    final spoken = mean?.spoken;
    return ScoreReveal(
      iconSize: fontSize + 2,
      child: spoken == null ? row : Semantics(label: spoken, excludeSemantics: true, child: row),
    );
  }
}

/// The user's own score ("—" when not scored).
class MyScore extends StatelessWidget {
  final ListEntryView entry;
  final double fontSize;

  /// Text and icon colour (default: theme).
  final Color? color;
  const MyScore({super.key, required this.entry, this.fontSize = 13, this.color});

  @override
  Widget build(BuildContext context) {
    if (entry.status == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final score = ListEntryLookScope.of(context).userScore(entry);
    return Semantics(
      label: score == null ? S.current.UserList_Not_Scored : (score.spoken ?? score.text),
      excludeSemantics: true,
      child: ScoreReveal(
        iconSize: fontSize + 1,
        iconColor: color,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(score?.icon ?? Icons.person_rounded,
                size: fontSize + 1, color: color ?? theme.colorScheme.primary),
            const SizedBox(width: 2),
            Flexible(
              child: Text(score?.text ?? '–',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge
                      ?.copyWith(fontSize: fontSize, fontWeight: FontWeight.w700, color: color)),
            ),
          ],
        ),
      ),
    );
  }
}

/// The tracker's own marks of [entry] ([ListEntryLook.cardBadges], the user's Kitsu
/// reaction). [short] draws the icons alone (grid covers, compact rows); the full text is
/// in a tooltip and for screen readers either way.
class EntryCardBadges extends StatelessWidget {
  final ListEntryView entry;
  final bool short;

  /// Widest a labelled badge gets before its text is cut.
  final double maxWidth;

  const EntryCardBadges({super.key, required this.entry, this.short = false, this.maxWidth = 180});

  @override
  Widget build(BuildContext context) {
    final badges = ListEntryLookScope.of(context).cardBadges(entry);
    if (badges.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < badges.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Tooltip(
            message: badges[i].detail,
            child: Semantics(
              label: badges[i].detail,
              excludeSemantics: true,
              child: short
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: const BorderRadius.all(Radius.circular(6)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(badges[i].icon, size: 12, color: scheme.onSecondaryContainer),
                      ),
                    )
                  : ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxWidth),
                      child: EntryPill(
                        label: badges[i].label,
                        icon: badges[i].icon,
                        background: scheme.secondaryContainer,
                        foreground: scheme.onSecondaryContainer,
                      ),
                    ),
            ),
          ),
        ],
      ],
    );
  }
}

/// "12 / 24 ep." or "34 / ? ch. · 3 vol."
String progressText(ListEntryView e) {
  final total = e.total > 0 ? '${e.total}' : '?';
  if (e.isAnime) return S.current.UserList_Progress_Episodes('${e.progress}', total);
  final chapters = S.current.UserList_Progress_Chapters('${e.progress}', total);
  if (e.progressVolumes <= 0) return chapters;
  return '$chapters · ${S.current.UserList_Progress_Volumes('${e.progressVolumes}')}';
}

/// "TV · 24 ep. · 2024" style line: media type and size.
String mediaLine(ListEntryView e) {
  final parts = <String>[
    if (e.mediaType != null) mediaTypeLabel(e.mediaType!),
    if (e.total > 0)
      e.isAnime
          ? S.current.UserList_Episode_Count(e.total)
          : (e.totalVolumes > 0
              ? S.current.UserList_Volume_Count(e.totalVolumes)
              : S.current.UserList_Chapter_Count(e.total)),
    if ((e.releaseStart?.length ?? 0) >= 4) e.releaseStart!.substring(0, 4),
  ];
  return parts.join(' · ');
}

/// Progress of [e] from 0 to 1, or null when the total is unknown.
double? progressRatio(ListEntryView e) {
  if (e.total <= 0) return null;
  return (e.progress / e.total).clamp(0.0, 1.0);
}

/// Short next-episode countdown for Comfortable list badges: "2d 4h", "3h 15m", "45m".
String? shortAiringCountdown(ListEntryView e, DateTime now) {
  final next = e.upcomingAiring(now);
  if (next == null) return null;
  final wait = next.difference(now.toUtc());
  if (wait.isNegative) return null;
  if (wait.inDays > 0) {
    return S.current.UserList_Short_Days_Hours(wait.inDays, wait.inHours % 24);
  }
  if (wait.inHours > 0) {
    return S.current.UserList_Short_Hours_Minutes(wait.inHours, wait.inMinutes % 60);
  }
  final mins = wait.inMinutes < 1 ? 1 : wait.inMinutes;
  return '${mins}m';
}

/// Compact icon + timer badge shown in the Comfortable list badge row for
/// currently airing anime (e.g. clock icon + "2d 4h").
class CompactAiringBadge extends StatelessWidget {
  final ListEntryView entry;
  final DateTime now;

  const CompactAiringBadge({super.key, required this.entry, required this.now});

  @override
  Widget build(BuildContext context) {
    if (!entry.isAnime || entry.releaseState != ReleaseState.releasing) {
      return const SizedBox.shrink();
    }
    final text = shortAiringCountdown(entry, now);
    if (text == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.schedule_rounded, size: 12, color: scheme.primary),
        const SizedBox(width: 3),
        Text(
          text,
          maxLines: 1,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.primary,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// Compact airing line for grid cover bands: "Fri 10:00 · in 5d 2h".
String? gridAiringText(ListEntryView e, DateTime now, String locale) {
  final next = e.upcomingAiring(now);
  if (next == null) return null;
  final shown = _inTimezone(next, now);
  final when = DateFormat('E HH:mm', locale).format(shown);
  final short = shortAiringCountdown(e, now);
  if (short == null) return when;
  return '$when · in $short';
}

/// Next episode of an airing anime: "Ep. 8 · Sat 23:30 · in 2 d 4 h".
String? airingText(ListEntryView e, DateTime now, String locale) {
  final next = e.upcomingAiring(now);
  if (next == null) return null;
  final shown = _inTimezone(next, now);
  final when = DateFormat('E HH:mm', locale).format(shown);
  final released = e.releasedCount(now);
  final wait = next.difference(now.toUtc());
  final countdown = wait.inDays > 0
      ? S.current.UserList_In_Days_Hours(wait.inDays, wait.inHours % 24)
      : wait.inHours > 0
          ? S.current.UserList_In_Hours_Minutes(wait.inHours, wait.inMinutes % 60)
          : S.current.UserList_In_Minutes(wait.inMinutes < 1 ? 1 : wait.inMinutes);
  final episode = released == null ? null : released + 1;
  final head = episode != null && (e.total <= 0 || episode <= e.total)
      ? '${S.current.UserList_Episode_Short(episode)} · '
      : '';
  return '$head$when · $countdown';
}

/// [utc] shown in the time zone of the preferences (local, JST or UTC).
DateTime _inTimezone(DateTime utc, DateTime now) => switch (Preferences.content.timezone) {
      TimezonePref.utc => utc.toUtc(),
      TimezonePref.jst => utc.toUtc().add(const Duration(hours: 9)),
      TimezonePref.local => utc.toLocal(),
    };

/// Thin determinate progress bar (no animation).
class EntryProgressBar extends StatelessWidget {
  final ListEntryView entry;
  final double height;
  const EntryProgressBar({super.key, required this.entry, this.height = 3});

  @override
  Widget build(BuildContext context) {
    final ratio = progressRatio(entry);
    if (ratio == null || entry.status == null) return SizedBox(height: height);
    final scheme = Theme.of(context).colorScheme;
    // Rounded by the indicator itself: no clip layer per row.
    return LinearProgressIndicator(
      value: ratio,
      minHeight: height,
      borderRadius: BorderRadius.circular(height),
      backgroundColor: scheme.surfaceContainerHighest,
      color: entry.status?.colors(context).color ?? scheme.primary,
    );
  }
}

/// Single circular colored status button (Niro #59) that opens Quick Edit.
class EntryStatusButton extends StatelessWidget {
  final ListEntryView entry;
  final EntryActions actions;
  final double size;

  const EntryStatusButton({
    super.key,
    required this.entry,
    required this.actions,
    this.size = 40,
  });

  @override
  Widget build(BuildContext context) {
    if (actions.onEdit == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final colors = AppColors.of(context);
    final (Color bg, Color fg, IconData icon) = switch (entry.status) {
      ListEntryStatus.current => (
          colors.watching.color,
          colors.watching.onColor,
          Icons.play_arrow_outlined,
        ),
      ListEntryStatus.completed => (
          colors.completed.color,
          colors.completed.onColor,
          Icons.check_rounded,
        ),
      ListEntryStatus.planned => (
          colors.planned.color,
          colors.planned.onColor,
          Icons.bookmark_border_rounded,
        ),
      ListEntryStatus.onHold => (
          colors.onHold.color,
          colors.onHold.onColor,
          Icons.pause_rounded,
        ),
      ListEntryStatus.dropped => (
          colors.dropped.color,
          colors.dropped.onColor,
          Icons.close_rounded,
        ),
      null => (
          scheme.surfaceContainerHighest,
          scheme.onSurface,
          Icons.add_rounded,
        ),
    };

    return ValueListenableBuilder<Set<int>>(
      valueListenable: actions.busy,
      builder: (context, busy, _) {
        final isBusy = busy.contains(entry.id);
        return Tooltip(
          message: S.current.UserList_Edit_Entry,
          child: Material(
            color: bg,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: isBusy ? null : () => actions.onEdit!(entry),
              child: SizedBox(
                width: size,
                height: size,
                child: Center(
                  child: isBusy
                      ? SizedBox(
                          width: size * 0.42,
                          height: size * 0.42,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: fg,
                          ),
                        )
                      : Icon(icon, size: size * 0.54, color: fg),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Inline `+1` pill button placed next to the episode/chapter counter (Niro #59).
class EntryPlusOnePill extends StatelessWidget {
  final ListEntryView entry;
  final EntryActions actions;

  const EntryPlusOnePill({
    super.key,
    required this.entry,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final onStep = actions.onStep;
    final canStep = onStep != null && actions.canStep(entry);
    final atEnd = entry.total > 0 && entry.progress >= entry.total;
    if (!canStep || atEnd) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<Set<int>>(
      valueListenable: actions.busy,
      builder: (context, busy, _) {
        final isBusy = busy.contains(entry.id);
        return Tooltip(
          message: S.current.UserList_Plus_One,
          child: Material(
            color: scheme.inverseSurface,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: isBusy ? null : () => onStep(entry, 1),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
                child: isBusy
                    ? SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.onInverseSurface,
                        ),
                      )
                    : Text(
                        '+1',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: scheme.onInverseSurface,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Legacy wrapper preserved for grid/shared callers; renders the Niro #59
/// circular status button (plus inline `+1` when requested).
class EntryStepper extends StatelessWidget {
  final ListEntryView entry;
  final EntryActions actions;
  final bool compact;

  const EntryStepper({
    super.key,
    required this.entry,
    required this.actions,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        EntryPlusOnePill(entry: entry, actions: actions),
        if (actions.onEdit != null) ...[
          const SizedBox(width: 8),
          EntryStatusButton(
            entry: entry,
            actions: actions,
            size: compact ? 32 : 38,
          ),
        ],
      ],
    );
  }
}
