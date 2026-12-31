import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/ui/features/calendar/widgets/airing_schedule.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';
import 'package:mywatchlist/ui/core/widgets/common/dub_icon.dart';
import 'package:mywatchlist/ui/core/widgets/common/score_reveal.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_look.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_query.dart';

/// What a card can do with its entry; built once per list, shared by every card.
@immutable
class EntryActions {
  final void Function(ListEntryView entry) onOpen;
  final void Function(ListEntryView entry)? onEdit;

  /// Optional silent quick-add callback invoked when tapping the `+` button on
  /// an unlisted card (`entry.status == null`). Long-pressing the card still
  /// invokes [onEdit] to open Quick Edit directly.
  final void Function(ListEntryView entry)? onQuickAdd;

  /// +1 / -1 episode (chapter); null hides the buttons.
  final void Function(ListEntryView entry, int delta)? onStep;
  final bool Function(ListEntryView entry) canStep;

  /// Ids with a write in progress (their buttons show a spinner).
  final ValueListenable<Set<int>> busy;

  /// Shared empty busy-set listenable for read-only / non-busy callers.
  static final ValueListenable<Set<int>> idleBusy =
      ValueNotifier<Set<int>>(const <int>{});

  const EntryActions({
    required this.onOpen,
    required this.onEdit,
    this.onQuickAdd,
    required this.onStep,
    required this.canStep,
    required this.busy,
  });

  /// Primary action for tapping the status / `+` button of [entry]: quick-adds
  /// unlisted cards when [onQuickAdd] is provided and the user's Add-to-List
  /// preference is [QuickAddAction.addToList], otherwise opens [onEdit].
  void Function(ListEntryView entry)? primaryStatusAction(ListEntryView entry) {
    if (entry.status == null &&
        onQuickAdd != null &&
        Preferences.content.quickAddAction == QuickAddAction.addToList) {
      return onQuickAdd;
    }
    return onEdit;
  }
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

  /// Show `★ -` when an anime/manga item has no mean score (Search cards).
  final bool showDashWhenNoScore;

  /// Tint the list owner's score pill using their list status color
  /// (enabled on other-user profile lists where status badges are hidden).
  final bool colorScoreByStatus;

  /// When true, the redesigned Comfortable grid card displays `entry.genres`
  /// (used by Related cards to display relation type & format) below the title
  /// instead of avg. score and members.
  final bool gridShowsGenres;

  /// When true, grid cards hide the user's score pill, episode/progress count,
  /// unseen episode badge, and top progress bar (used on Related cards).
  final bool hideUserScoreAndProgress;

  final double? _scale;
  final bool? _newComfortableGrid;

  /// Size factor of the list rows: the given one, else the list preferences' card size
  /// (the same value [listRowExtent] reads, so a row always fits its slot).
  double get scale => _scale ?? Preferences.list.cardScale;

  /// Whether the redesigned Comfortable grid card (A/B test) is active.
  bool get newComfortableGrid =>
      _newComfortableGrid ?? Preferences.list.newComfortableGrid;

  /// Width factor of a list cover: half of [scale]'s growth, so a larger card gives its text
  /// room too (the cover grows mostly in height and is cropped to fit).
  double get coverWidthScale => 1 + (scale - 1) / 2;

  const EntryCardStyle({
    this.showStatus = true,
    this.showPriority = false,
    this.showAiringInfo = false,
    this.cardBackground = false,
    this.showDashWhenNoScore = false,
    this.colorScoreByStatus = false,
    this.gridShowsGenres = false,
    this.hideUserScoreAndProgress = false,
    double? scale,
    bool? newComfortableGrid,
  })  : _scale = scale,
        _newComfortableGrid = newComfortableGrid;

  factory EntryCardStyle.fromPreferences(
    GeneralPreferences general, {
    required bool showStatus,
    bool showDashWhenNoScore = false,
    bool colorScoreByStatus = false,
    double? scale,
    bool? newComfortableGrid,
  }) =>
      EntryCardStyle(
        scale: scale,
        newComfortableGrid: newComfortableGrid,
        showStatus: showStatus,
        showPriority: general.showPriority,
        showAiringInfo: general.showAiringInfo,
        cardBackground: general.showAnimeMangaCard,
        showDashWhenNoScore: showDashWhenNoScore,
        colorScoreByStatus: colorScoreByStatus,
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

/// Standard status icon used across My List Quick Edit buttons, compact grid,
/// and other-user list marks.
IconData listStatusIcon(ListEntryStatus? status, {bool repeating = false}) {
  if (repeating) return Icons.replay_rounded;
  return switch (status) {
    ListEntryStatus.current => Icons.play_arrow_rounded,
    ListEntryStatus.completed => Icons.check_rounded,
    ListEntryStatus.planned => Icons.bookmark_rounded,
    ListEntryStatus.onHold => Icons.pause_rounded,
    ListEntryStatus.dropped => Icons.close_rounded,
    null => Icons.add_rounded,
  };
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
    final role = entry.effectiveStatusColors(context)!;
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

/// Compact replay badge ("↻ ×2") when the user went through the title again
/// ([ListEntryView.timesRewatched] > 0), with the full "Rewatched ×2" /
/// "Reread ×2" wording exposed to screen readers.
class RewatchPill extends StatelessWidget {
  final ListEntryView entry;
  final bool short;
  final bool compact;

  const RewatchPill({
    super.key,
    required this.entry,
    this.short = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final count = entry.timesRewatched;
    if (count <= 0) return const SizedBox.shrink();
    final text = entry.isAnime ? S.current.Ltf_Rewatched(count) : S.current.Ltf_Reread(count);
    final role = AppColors.of(context).completed;
    final Widget pill;
    if (compact) {
      pill = DecoratedBox(
        decoration: BoxDecoration(
          color: role.container,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.replay_rounded, size: 8.5, color: role.onContainer),
              const SizedBox(width: 1),
              Text(
                '×$count',
                maxLines: 1,
                style: TextStyle(
                  fontSize: 8.5,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: role.onContainer,
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      pill = EntryPill(
        label: '×$count',
        icon: Icons.replay_rounded,
        background: role.container,
        foreground: role.onContainer,
      );
    }
    return Semantics(label: text, excludeSemantics: true, child: pill);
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
/// (the real schedule, LiveChart then AniList, or the total once finished); for an
/// airing anime the badge rebuilds when the schedule loads.
class EntryEpisodeBadges extends StatefulWidget {
  final ListEntryView entry;
  final DateTime now;
  final bool showReleased;

  /// Set to `false` when an ancestor [AiringScheduleListener] already listens
  /// to [AiringSchedule.instance], avoiding a duplicate subscription per card.
  final bool listen;

  const EntryEpisodeBadges({
    super.key,
    required this.entry,
    required this.now,
    this.showReleased = true,
    this.listen = true,
  });

  @override
  State<EntryEpisodeBadges> createState() => _EntryEpisodeBadgesState();
}

class _EntryEpisodeBadgesState extends State<EntryEpisodeBadges> {
  bool get _usesSchedule =>
      widget.listen &&
      widget.entry.isAnime &&
      widget.entry.malId != null &&
      widget.entry.releaseState == ReleaseState.releasing;

  @override
  void initState() {
    super.initState();
    if (_usesSchedule) requestAiringSchedule(widget.entry.malId);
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
    if (_airing) requestAiringSchedule(widget.entry.malId);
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
/// fresh), and its fallback source for [malId] when the season does not list it
/// (batched); after a failure it is asked again at most every 5 minutes, so a
/// scrolling list never hammers the backend.
void requestAiringSchedule([int? malId]) {
  final schedule = AiringSchedule.instance;
  final now = DateTime.now();
  final last = _lastScheduleRequest;
  if (!schedule.isLoaded && last != null && now.difference(last) < const Duration(minutes: 5)) {
    return;
  }
  _lastScheduleRequest = now;
  final loading = schedule.ensureLoaded();
  if (malId != null) loading.then((_) => schedule.request(malId));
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

/// Stadium pill wrapping [MyScore] in list layouts (same visual style as the
/// episodes pill). When [statusColored] is true (other-user profiles), the pill
/// takes the list owner's status container/onContainer colors.
class MyScorePill extends StatelessWidget {
  final ListEntryView entry;
  final bool statusColored;
  final bool compact;

  const MyScorePill({
    super.key,
    required this.entry,
    this.statusColored = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    if (entry.status == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final role = statusColored ? entry.effectiveStatusColors(context) : null;
    final bg = role?.container ?? scheme.surfaceContainerHigh;
    final fg = role?.onContainer;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: compact
            ? const EdgeInsets.symmetric(horizontal: 7, vertical: 2)
            : const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: MyScore(
          entry: entry,
          fontSize: compact ? 11 : 12,
          color: fg,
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

/// Compact slash progress string (`10/12` or `10/?`) for poster overlays.
String shortProgressCount(ListEntryView e) {
  final total = e.total > 0 ? '${e.total}' : '?';
  return '${e.progress}/$total';
}

/// Progress badge text with visual emphasis on the current episode/chapter
/// count (`10`/12 ep.).
class ProgressText extends StatelessWidget {
  final ListEntryView entry;
  final TextStyle? style;

  const ProgressText({super.key, required this.entry, this.style});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final base = style ?? theme.textTheme.labelMedium;
    final muted = base?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w500,
    );
    final accent = base?.copyWith(
      color: scheme.onSurface,
      fontWeight: FontWeight.w800,
    );

    final raw = progressText(entry).replaceAll(' / ', '/');
    final current = '${entry.progress}';
    final idx = raw.indexOf(current);
    if (idx < 0) {
      return Text(raw, maxLines: 1, overflow: TextOverflow.ellipsis, style: base);
    }
    final before = raw.substring(0, idx);
    final after = raw.substring(idx + current.length);
    return Text.rich(
      TextSpan(
        style: muted,
        children: [
          if (before.isNotEmpty) TextSpan(text: before),
          TextSpan(text: current, style: accent),
          if (after.isNotEmpty) TextSpan(text: after),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// "TV · 24 ep. · 2024" style line: media type, optional total count, and year.
String mediaLine(ListEntryView e, {bool includeCount = true}) {
  final parts = <String>[
    if (e.mediaType != null) mediaTypeLabel(e.mediaType!),
    if (includeCount && e.total > 0)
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

/// Bare compact relative duration (`5d 13h`, `19h 43m`, `25m`), or null when
/// [e] has no upcoming episode.
String? airingDurationText(ListEntryView e, DateTime now) {
  final next = e.upcomingAiring(now);
  if (next == null) return null;
  final wait = next.difference(now.toUtc());
  if (wait.inDays > 0) return '${wait.inDays}d ${wait.inHours % 24}h';
  if (wait.inHours > 0) return '${wait.inHours}h ${wait.inMinutes % 60}m';
  final mins = wait.inMinutes < 1 ? 1 : wait.inMinutes;
  return '${mins}m';
}

/// Minimal tinted pill badge (`[🕒 5d 13h]`) for comfortable list rows.
class AiringCountdownPill extends StatelessWidget {
  final String text;
  const AiringCountdownPill({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.schedule_rounded,
            size: 11.5,
            color: scheme.onPrimaryContainer,
          ),
          const SizedBox(width: 3),
          Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onPrimaryContainer,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact relative countdown only (`in 5d 18h`, `in 4h 12m`, `in 25m`), or
/// null when [e] has no upcoming episode.
String? airingCountdownText(ListEntryView e, DateTime now) {
  final next = e.upcomingAiring(now);
  if (next == null) return null;
  final wait = next.difference(now.toUtc());
  return wait.inDays > 0
      ? S.current.UserList_In_Days_Hours(wait.inDays, wait.inHours % 24)
      : wait.inHours > 0
          ? S.current.UserList_In_Hours_Minutes(wait.inHours, wait.inMinutes % 60)
          : S.current.UserList_In_Minutes(wait.inMinutes < 1 ? 1 : wait.inMinutes);
}

String? airingText(
  ListEntryView e,
  DateTime now,
  String locale, {
  bool includeEpisode = true,
}) {
  final next = e.upcomingAiring(now);
  if (next == null) return null;
  final shown = _inTimezone(next, now);
  final when = DateFormat('E HH:mm', locale).format(shown);
  final released = e.releasedCount(now);
  final countdown = airingCountdownText(e, now)!;
  final episode = released == null ? null : released + 1;
  final head = includeEpisode && episode != null && (e.total <= 0 || episode <= e.total)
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
  final BorderRadiusGeometry? borderRadius;

  const EntryProgressBar({
    super.key,
    required this.entry,
    this.height = 3.5,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final ratio = progressRatio(entry);
    if (ratio == null || entry.status == null) return SizedBox(height: height);
    final scheme = Theme.of(context).colorScheme;
    return LinearProgressIndicator(
      value: ratio,
      minHeight: height,
      borderRadius: borderRadius ?? BorderRadius.circular(height),
      backgroundColor: scheme.surfaceContainerHighest,
      color: entry.effectiveStatusColors(context)?.color ?? scheme.primary,
    );
  }
}

/// Whether [EntryPlusOnePill] should be shown for [entry] (hidden when the
/// entry cannot step, is already at its known total, or is not yet released
/// with an unknown episode/chapter count `0/?`).
bool canShowEntryPlusOne(ListEntryView entry, EntryActions actions) {
  final onStep = actions.onStep;
  if (onStep == null || !actions.canStep(entry)) return false;
  if (entry.releaseState == ReleaseState.notYetReleased && entry.total == 0) {
    return false;
  }
  if (entry.total > 0 && entry.progress >= entry.total) return false;
  return true;
}

({Color bg, Color fg}) _statusActionColors(BuildContext context, ListEntryView entry) {
  final scheme = Theme.of(context).colorScheme;
  final role = entry.effectiveStatusColors(context);
  return (
    bg: entry.repeating
        ? (role?.container ?? scheme.surfaceContainerHighest)
        : (role?.color ?? scheme.surfaceContainerHighest),
    fg: entry.repeating
        ? (role?.onContainer ?? scheme.onSurface)
        : (role?.onColor ?? scheme.onSurface),
  );
}

/// Standalone circular status-colored edit button (Niro #59) placed at the
/// trailing edge of list rows.
class EntryStatusButton extends StatelessWidget {
  final ListEntryView entry;
  final EntryActions actions;
  final double size;

  const EntryStatusButton({
    super.key,
    required this.entry,
    required this.actions,
    this.size = 42,
  });

  @override
  Widget build(BuildContext context) {
    final tapAction = actions.primaryStatusAction(entry);
    if (tapAction == null) return const SizedBox.shrink();
    final colors = _statusActionColors(context, entry);
    final icon = listStatusIcon(entry.status, repeating: entry.repeating);

    return ValueListenableBuilder<Set<int>>(
      valueListenable: actions.busy,
      builder: (context, busy, _) {
        final isBusy = busy.contains(entry.id);
        return Tooltip(
          message: S.current.UserList_Edit_Entry,
          child: Material(
            color: colors.bg,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: isBusy ? null : () => tapAction(entry),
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
                            color: colors.fg,
                          ),
                        )
                      : Icon(icon, size: size * 0.54, color: colors.fg),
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
/// Never shows a loading state or disables between taps so users can rapidly
/// increment multiple episodes in a single second.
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
    if (!canShowEntryPlusOne(entry, actions)) return const SizedBox.shrink();
    final onStep = actions.onStep!;
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: S.current.UserList_Plus_One,
      child: Material(
        color: scheme.inverseSurface,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onStep(entry, 1),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
            child: Text(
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
  }
}

/// Stacked trailing circular buttons for Compact list rows: tonal `+1` circle
/// on top (always rapid-tap responsive with no loading state) and
/// status-colored circle on the bottom, fitting within the poster [height]
/// (`32×32` circles with a 4 dp gap at 1× scale). When `+1` is unavailable,
/// the single circular status button stays vertically centered.
class EntryCompactSquareActions extends StatelessWidget {
  final ListEntryView entry;
  final EntryActions actions;
  final double height;

  const EntryCompactSquareActions({
    super.key,
    required this.entry,
    required this.actions,
    this.height = 68.0,
  });

  @override
  Widget build(BuildContext context) {
    final showPlusOne = canShowEntryPlusOne(entry, actions);
    final tapAction = actions.primaryStatusAction(entry);
    final canEdit = tapAction != null;
    if (!showPlusOne && !canEdit) return const SizedBox.shrink();

    const double gap = 4.0;
    final double buttonSize = ((height - gap) / 2).clamp(24.0, 48.0);
    final scheme = Theme.of(context).colorScheme;
    final colors = _statusActionColors(context, entry);
    final icon = listStatusIcon(entry.status, repeating: entry.repeating);
    final iconSize = (buttonSize * 0.58).clamp(16.0, 22.0);

    Widget buildPlusOne() => Tooltip(
          message: S.current.UserList_Plus_One,
          child: Material(
            key: const ValueKey('compact-plus-one'),
            color: scheme.surfaceContainerHighest,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => actions.onStep!(entry, 1),
              child: SizedBox(
                width: buttonSize,
                height: buttonSize,
                child: Center(
                  child: Text(
                    '+1',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                  ),
                ),
              ),
            ),
          ),
        );

    Widget buildStatus() => ValueListenableBuilder<Set<int>>(
          valueListenable: actions.busy,
          builder: (context, busy, _) {
            final isBusy = busy.contains(entry.id);
            return Tooltip(
              message: S.current.UserList_Edit_Entry,
              child: Material(
                key: const ValueKey('compact-status-button'),
                color: colors.bg,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: isBusy ? null : () => tapAction!(entry),
                  child: SizedBox(
                    width: buttonSize,
                    height: buttonSize,
                    child: Center(
                      child: isBusy
                          ? SizedBox(
                              width: iconSize * 0.8,
                              height: iconSize * 0.8,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.fg,
                              ),
                            )
                          : Icon(icon, size: iconSize, color: colors.fg),
                    ),
                  ),
                ),
              ),
            );
          },
        );

    if (showPlusOne && canEdit) {
      return SizedBox(
        width: buttonSize,
        height: height,
        child: Column(
          children: [
            buildPlusOne(),
            const SizedBox(height: gap),
            buildStatus(),
          ],
        ),
      );
    }
    return SizedBox(
      width: buttonSize,
      height: height,
      child: Center(
        child: canEdit ? buildStatus() : buildPlusOne(),
      ),
    );
  }
}

/// Connected Material 3 split pill for Compact list rows: tonal `+1` on the
/// leading half (always responsive with no loading state) and status-colored
/// icon button on the trailing half, separated by a 2 dp gap. Collapses cleanly
/// to a circular [EntryStatusButton] when `+1` is unavailable.
class EntryCompactSplitAction extends StatelessWidget {
  final ListEntryView entry;
  final EntryActions actions;
  final double height;

  const EntryCompactSplitAction({
    super.key,
    required this.entry,
    required this.actions,
    this.height = 36,
  });

  @override
  Widget build(BuildContext context) {
    final showPlusOne = canShowEntryPlusOne(entry, actions);
    final tapAction = actions.primaryStatusAction(entry);
    final canEdit = tapAction != null;
    if (!showPlusOne && !canEdit) return const SizedBox.shrink();
    if (!showPlusOne) {
      return EntryStatusButton(entry: entry, actions: actions, size: height);
    }
    if (!canEdit) {
      return EntryPlusOnePill(entry: entry, actions: actions);
    }

    final scheme = Theme.of(context).colorScheme;
    final colors = _statusActionColors(context, entry);
    final icon = listStatusIcon(entry.status, repeating: entry.repeating);
    final outerR = Radius.circular(height / 2);
    const innerR = Radius.circular(4);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: S.current.UserList_Plus_One,
          child: Material(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadiusDirectional.only(
              topStart: outerR,
              bottomStart: outerR,
              topEnd: innerR,
              bottomEnd: innerR,
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => actions.onStep!(entry, 1),
              child: SizedBox(
                height: height,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 12, end: 10),
                  child: Center(
                    child: Text(
                      '+1',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        ValueListenableBuilder<Set<int>>(
          valueListenable: actions.busy,
          builder: (context, busy, _) {
            final isBusy = busy.contains(entry.id);
            return Tooltip(
              message: S.current.UserList_Edit_Entry,
              child: Material(
                color: colors.bg,
                borderRadius: BorderRadiusDirectional.only(
                  topStart: innerR,
                  bottomStart: innerR,
                  topEnd: outerR,
                  bottomEnd: outerR,
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: isBusy ? null : () => tapAction(entry),
                  child: SizedBox(
                    width: height + 2,
                    height: height,
                    child: Center(
                      child: isBusy
                          ? SizedBox(
                              width: height * 0.42,
                              height: height * 0.42,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.fg,
                              ),
                            )
                          : Icon(icon, size: height * 0.54, color: colors.fg),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Legacy wrapper preserved for grid/shared callers; renders the Niro #59
/// inline `+1` pill and circular status button.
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
    final showPlus = canShowEntryPlusOne(entry, actions);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showPlus) EntryPlusOnePill(entry: entry, actions: actions),
        if (actions.onEdit != null) ...[
          if (showPlus) const SizedBox(width: 8),
          EntryStatusButton(
            entry: entry,
            actions: actions,
            size: compact ? 34 : 38,
          ),
        ],
      ],
    );
  }
}
