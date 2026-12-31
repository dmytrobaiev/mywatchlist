import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/score_reveal.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_look.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Fixed height of a list row per sub type (lets the list skip layout work), grown by
/// [scale] (by default the card size of the list preferences, 1 = built-in size).
double listRowExtent(DisplaySubType subType, {double? scale}) =>
    switch (subType) {
      DisplaySubType.compact => 88.0,
      DisplaySubType.spacious => 176.0,
      _ => 128.0,
    } *
    (scale ?? Preferences.list.cardScale);

/// One row of the list layout ([DisplaySubType.comfortable], compact or spacious).
class EntryListTile extends StatelessWidget {
  final ListEntryView entry;
  final DisplaySubType subType;
  final EntryActions actions;
  final EntryCardStyle style;
  final DateTime now;
  final String locale;

  /// A mark of the signed-in user's own entry (another user's list), after the status.
  final Widget? mark;

  const EntryListTile({
    super.key,
    required this.entry,
    required this.subType,
    required this.actions,
    required this.style,
    required this.now,
    required this.locale,
    this.mark,
  });

  @override
  Widget build(BuildContext context) =>
      AiringScheduleListener(entry: entry, builder: _build);

  Widget _build(BuildContext context) {
    if (subType == DisplaySubType.compact) {
      return Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => actions.onOpen(entry),
          onLongPress: actions.onEdit == null ? null : () => actions.onEdit!(entry),
          child: _compact(context),
        ),
      );
    }
    final body = switch (subType) {
      DisplaySubType.spacious => _rich(context, spacious: true),
      _ => _rich(context, spacious: false),
    };
    final radius = BorderRadius.circular(12);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Material(
        type: style.cardBackground ? MaterialType.canvas : MaterialType.transparency,
        color: style.cardBackground ? scheme.surfaceContainerLow : null,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: () => actions.onOpen(entry),
          onLongPress: actions.onEdit == null ? null : () => actions.onEdit!(entry),
          child: body,
        ),
      ),
    );
  }

  Widget _compact(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final look = ListEntryLookScope.of(context);
    final userScore = entry.status == null ? null : look.userScore(entry);
    final mean = look.meanScore(entry);
    final showMean = mean != null || style.showDashWhenNoScore;
    final countdown = airingDurationText(entry, now);
    final statusColor = entry.effectiveStatusColors(context)?.color;
    final scoreIconColor = style.colorScoreByStatus
        ? (statusColor ?? scheme.primary)
        : scheme.primary;
    final scoreTextColor = style.colorScoreByStatus
        ? (statusColor ?? scheme.primary)
        : scheme.onSurface;
    final coverW = 48.0 * style.coverWidthScale;
    final coverH = 68.0 * style.scale;

    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: coverW,
                  height: coverH,
                  child: Stack(
                    children: [
                      EntryCover(
                        entry: entry,
                        width: coverW,
                        height: coverH,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      if (entry.timesRewatched > 0)
                        PositionedDirectional(
                          top: 2,
                          end: 2,
                          child: RewatchPill(entry: entry, compact: true),
                        ),
                      if (mark == null)
                        PositionedDirectional(
                          bottom: 2,
                          end: 2,
                          child: EntryEpisodeBadges(
                            entry: entry,
                            now: now,
                            showReleased: false,
                            listen: false,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(height: 1.2),
                      ),
                      if (showMean ||
                          userScore != null ||
                          countdown != null ||
                          look.cardBadges(entry).isNotEmpty ||
                          (entry.category == 'anime' && entry.malId != null)) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            if (showMean)
                              MeanScore(
                                entry: entry,
                                fontSize: 12,
                                dashWhenUnknown: style.showDashWhenNoScore,
                              ),
                            if (showMean && userScore != null)
                              Text(
                                ' · ',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  height: 1.2,
                                ),
                              ),
                            if (userScore != null)
                              Semantics(
                                label: userScore.spoken ?? userScore.text,
                                excludeSemantics: true,
                                child: ScoreReveal(
                                  iconSize: 13,
                                  iconColor: scoreIconColor,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        userScore.icon ?? Icons.person_rounded,
                                        size: 13.5,
                                        color: scoreIconColor,
                                      ),
                                      const SizedBox(width: 2),
                                      Text(
                                        userScore.text,
                                        maxLines: 1,
                                        style: theme.textTheme.labelMedium?.copyWith(
                                          color: scoreTextColor,
                                          height: 1.1,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            if ((showMean || userScore != null) && countdown != null)
                              Text(
                                ' · ',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  height: 1.2,
                                ),
                              ),
                            if (countdown != null)
                              Flexible(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.schedule_rounded,
                                      size: 12,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 3),
                                    Flexible(
                                      child: Text(
                                        countdown,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                          height: 1.2,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            const SizedBox(width: 6),
                            EntryDubBadge(entry: entry, radius: 4),
                            EntryCardBadges(entry: entry, short: true),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (mark != null) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    height: coverH,
                    child: Align(
                      alignment: AlignmentDirectional.bottomEnd,
                      child: mark!,
                    ),
                  ),
                ],
                if (actions.onEdit != null ||
                    canShowEntryPlusOne(entry, actions)) ...[
                  const SizedBox(width: 10),
                  EntryCompactSquareActions(
                    entry: entry,
                    actions: actions,
                    height: coverH,
                  ),
                ],
              ],
            ),
          ),
        ),
        Divider(
          height: 1,
          thickness: 0.6,
          indent: 16,
          endIndent: 16,
          color: scheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ],
    );
  }

  Widget _rich(BuildContext context, {required bool spacious}) {
    final coverW = (spacious ? 112.0 : 84.0) * style.coverWidthScale;
    final coverH = (spacious ? 160.0 : 120.0) * style.scale;
    final airing = spacious ? airingText(entry, now, locale) : null;
    final compactCountdown =
        !spacious && style.showAiringInfo ? airingDurationText(entry, now) : null;
    final look = ListEntryLookScope.of(context);
    final showMean = look.meanScore(entry) != null || style.showDashWhenNoScore;
    final badges = <Widget>[
      if (style.showPriority && entry.priority > 0) PriorityPill(priority: entry.priority),
      if (compactCountdown != null) AiringCountdownPill(text: compactCountdown),
      if (look.cardBadges(entry).isNotEmpty) EntryCardBadges(entry: entry),
    ];
    final media = mediaLine(entry, includeCount: false);
    final genresLine = spacious && entry.genres.isNotEmpty
        ? entry.genres.take(4).join(', ')
        : null;
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: coverW,
            height: coverH,
            child: Stack(
              children: [
                EntryCover(entry: entry, width: coverW, height: coverH, large: spacious),
                PositionedDirectional(top: 4, start: 4, child: EntryDubBadge(entry: entry)),
                if (entry.timesRewatched > 0)
                  PositionedDirectional(top: 4, end: 4, child: RewatchPill(entry: entry)),
                // The row prints the progress: only the red "+N" badge.
                PositionedDirectional(
                  bottom: 4,
                  end: 4,
                  child: EntryEpisodeBadges(
                    entry: entry,
                    now: now,
                    showReleased: false,
                    listen: false,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The row has a fixed height: the top block gives up title lines, then the
                // airing line, then the media line rather than overflow (two-line titles at
                // large text sizes).
                Expanded(
                  child: _RowInfo(
                    badges: badges,
                    title: entry.title,
                    titleLines: spacious ? 3 : 2,
                    meanScore: showMean
                        ? MeanScore(
                            entry: entry,
                            fontSize: 12,
                            showMembers: spacious,
                            dashWhenUnknown: style.showDashWhenNoScore,
                          )
                        : null,
                    media: media,
                    genres: genresLine,
                    airing: airing,
                  ),
                ),
                Row(
                  children: [
                    if (entry.status != null) ...[
                      MyScorePill(
                        entry: entry,
                        statusColored: style.colorScoreByStatus,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: _EntryProgressPill(entry: entry, actions: actions),
                      ),
                    ),
                    if (mark != null) ...[
                      const SizedBox(width: 6),
                      mark!,
                    ],
                    if (actions.onEdit != null) ...[
                      const SizedBox(width: 6),
                      EntryStatusButton(
                        entry: entry,
                        actions: actions,
                        size: 42,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                EntryProgressBar(entry: entry),
                const SizedBox(height: 2),
              ],
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _EntryProgressPill extends StatelessWidget {
  final ListEntryView entry;
  final EntryActions actions;

  const _EntryProgressPill({required this.entry, required this.actions});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showPlusOne = canShowEntryPlusOne(entry, actions);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: showPlusOne
            ? const EdgeInsets.fromLTRB(10, 3, 3, 3)
            : const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ProgressText(
                entry: entry,
                style: theme.textTheme.labelMedium,
              ),
            ),
            if (showPlusOne) ...[
              const SizedBox(width: 6),
              EntryPlusOnePill(entry: entry, actions: actions),
            ],
          ],
        ),
      ),
    );
  }
}

/// The top of a list row: optional badges (collapsed when empty), the title,
/// the metadata line (`★ avg. score · media · year`, plus optional genres on
/// spacious rows) and the airing line, fitted to the height the row leaves.
class _RowInfo extends StatelessWidget {
  final List<Widget> badges;
  final String title;
  final int titleLines;
  final Widget? meanScore;
  final String media;
  final String? genres;
  final String? airing;

  const _RowInfo({
    required this.badges,
    required this.title,
    required this.titleLines,
    required this.meanScore,
    required this.media,
    required this.genres,
    required this.airing,
  });

  static double _lineHeight(TextStyle? style, TextScaler scaler, TextDirection direction) {
    final painter = TextPainter(
      text: TextSpan(text: 'Ag', style: style),
      textScaler: scaler,
      textDirection: direction,
      maxLines: 1,
    )..layout();
    final h = painter.height;
    painter.dispose();
    return h;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final titleStyle = theme.textTheme.titleSmall?.copyWith(height: 1.2);
    final mediaStyle = theme.textTheme.bodySmall?.copyWith(color: muted);
    final airingStyle = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary);
    final pillStyle = const TextStyle(fontSize: 10.5, height: 1.2);
    final hasBadges = badges.isNotEmpty;
    final hasMetaLine = meanScore != null || media.isNotEmpty;
    final hasGenres = genres != null && genres!.isNotEmpty;
    final totalMediaLines = (hasMetaLine ? 1 : 0) + (hasGenres ? 1 : 0);
    final badgeHeight = hasBadges
        ? [
            _lineHeight(pillStyle, scaler, dir) + 4,
            _lineHeight(theme.textTheme.labelMedium, scaler, dir),
            15.0,
          ].reduce((a, b) => a > b ? a : b)
        : 0.0;
    return LayoutBuilder(builder: (context, box) {
      final titleLine = _lineHeight(titleStyle, scaler, dir);
      final mediaLineH = _lineHeight(mediaStyle, scaler, dir);
      final airingLine = _lineHeight(airingStyle, scaler, dir) + 2;
      final room = box.maxHeight - 2 - (hasBadges ? badgeHeight + 4 : 0) - 2;
      var showAiring = airing != null;
      var lines = totalMediaLines;
      int titleFit() => ((room - lines * mediaLineH - (showAiring ? airingLine : 0)) / titleLine)
          .floor()
          .clamp(0, titleLines);
      if (titleFit() < 1) showAiring = false;
      while (titleFit() < 1 && lines > 0) {
        lines--;
      }
      final shownTitle = titleFit().clamp(1, titleLines);
      final showMeta = hasMetaLine && lines > 0;
      final showGenres = hasGenres && lines > (hasMetaLine ? 1 : 0);
      // Rounding never paints an overflow stripe: the block clips to the row instead.
      return UnconstrainedBox(
        constrainedAxis: Axis.horizontal,
        alignment: AlignmentDirectional.topStart,
        clipBehavior: Clip.hardEdge,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 2),
            if (hasBadges) ...[
              SizedBox(
                height: badgeHeight,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  clipBehavior: Clip.hardEdge,
                  children: badges,
                ),
              ),
              const SizedBox(height: 4),
            ],
            Text(title, maxLines: shownTitle, overflow: TextOverflow.ellipsis, style: titleStyle),
            if (showMeta) ...[
              const SizedBox(height: 3),
              if (meanScore != null && media.isNotEmpty)
                Row(
                  children: [
                    meanScore!,
                    Text(' · ', style: mediaStyle),
                    Expanded(
                      child: Text(
                        media,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: mediaStyle,
                      ),
                    ),
                  ],
                )
              else if (meanScore != null)
                meanScore!
              else
                Text(
                  media,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: mediaStyle,
                ),
            ],
            if (showGenres) ...[
              const SizedBox(height: 2),
              Text(
                genres!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: mediaStyle,
              ),
            ],
            if (showAiring) ...[
              const SizedBox(height: 2),
              Row(
                children: [
                  Icon(Icons.schedule_rounded, size: 13, color: theme.colorScheme.primary),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(airing!,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: airingStyle),
                  ),
                ],
              ),
            ],
          ],
        ),
      );
    });
  }
}

/// Corner radius of classic grid cards (DailyAL `AnimeGridCard.borderRadius`).
const double gridCardRadius = 6;

/// Corner radius of the redesigned Comfortable grid card (rounder poster).
const double gridCardNewRadius = 12;

/// Height of the score / status bar under a grid cover (DailyAL `smallHeight`).
const double gridCardBarHeight = 30;

/// Text scale allowed in grid cards: past it the cover would shrink too much.
const double _gridMaxTextScale = 1.3;

/// Height of the text block under a comfortable grid card (title and genres /
/// avg. score + members), so every card of a row has the same height.
double gridCardTextBlockHeight(
  TextScaler scaler, {
  int titleMaxLines = 1,
  bool compactSpacing = false,
}) {
  final s = scaler.clamp(maxScaleFactor: _gridMaxTextScale);
  final topPad = compactSpacing ? 5.0 : 10.0;
  final gap = compactSpacing ? 3.0 : 5.0;
  final bottomPad = compactSpacing ? 4.0 : 5.0;
  final subFontSize = compactSpacing ? 11.0 : 9.0;
  return topPad +
      s.scale(14) * _gridLineHeight * titleMaxLines +
      gap +
      s.scale(subFontSize) * _gridLineHeight +
      bottomPad;
}

const double _gridLineHeight = 1.3;

/// One cell of the grid layout, DailyAL's grid card ([DisplaySubType.comfortable],
/// the default), its compact card (title over the cover) or the cover alone.
///
/// The cell has the fixed extent of the grid; the cover takes what the fixed
/// bar and text block leave, so a long title never changes a card's height.
/// None of these cards print the progress, so the cover carries both episode
/// badges (released and not seen).
class EntryGridCard extends StatelessWidget {
  final ListEntryView entry;
  final DisplaySubType subType;
  final EntryActions actions;
  final EntryCardStyle style;
  final DateTime now;

  /// A mark of the signed-in user's own entry (another user's list), drawn on the cover.
  final Widget? mark;

  const EntryGridCard({
    super.key,
    required this.entry,
    required this.subType,
    required this.actions,
    required this.style,
    required this.now,
    this.mark,
  });

  void _edit() => actions.onEdit?.call(entry);

  VoidCallback? get _primaryStatusTap {
    final fn = actions.primaryStatusAction(entry);
    return fn == null ? null : () => fn(entry);
  }

  @override
  Widget build(BuildContext context) =>
      AiringScheduleListener(entry: entry, builder: _build);

  Widget _build(BuildContext context) {
    final card = switch (subType) {
      DisplaySubType.compact => _compact(context),
      DisplaySubType.cover_only_grid =>
        _cover(context, rounded: BorderRadius.circular(gridCardRadius)),
      _ => style.newComfortableGrid ? _comfortableNew(context) : _comfortable(context),
    };
    return Semantics(
      button: true,
      label: entry.title,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: _gridMaxTextScale,
        child: card,
      ),
    );
  }

  /// Cover with the episode badges, the airing band and the priority flag.
  /// [dubBelow] moves the dub badge down past a badge the caller draws at the top start.
  /// Set [showBottomBadges] to `false` when the caller draws its own bottom-start overlay.
  /// Set [showReleasedBadge] to `false` when the card already prints watch progress.
  /// Non-interactive overlays go in [extra] (under the tap highlight ripple);
  /// interactive overlays (e.g. [GridEditButton], score reveal pills) go in
  /// [interactiveExtra] so they sit above the card's [InkWell].
  Widget _cover(
    BuildContext context, {
    required BorderRadius rounded,
    List<Widget> extra = const [],
    List<Widget> interactiveExtra = const [],
    double dubBelow = 0,
    bool showBottomBadges = true,
    bool showReleasedBadge = true,
    bool showEpisodeBadges = true,
    bool showTopProgressBar = false,
    bool markTopRight = false,
    double markTopOffset = 0,
    bool topBadgesAtStart = false,
    bool includeInkWell = true,
  }) {
    final locale = Localizations.localeOf(context).toString();
    final airing = style.showAiringInfo ? airingText(entry, now, locale) : null;
    final compactAiring = airing == null
        ? null
        : (airingText(entry, now, locale, includeEpisode: false) ?? airing);
    final badgeTop = airing != null ? 22.0 : 7.0;
    final tokens = AppColors.of(context);
    final look = ListEntryLookScope.of(context);
    final isOverlayBottom = subType == DisplaySubType.compact ||
        (subType == DisplaySubType.comfortable && style.newComfortableGrid);
    final hasDub = entry.category == 'anime' && entry.malId != null;
    return ClipRRect(
      borderRadius: rounded,
      child: Stack(
        fit: StackFit.expand,
        children: [
          EntryCover(entry: entry, borderRadius: BorderRadius.zero, large: true),
          ...extra,
          if (airing != null)
            PositionedDirectional(
              top: 0,
              start: 0,
              end: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(color: tokens.imageScrim),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                  child: _AdaptiveGridAiringText(
                    fullText: airing,
                    compactText: compactAiring!,
                    style: TextStyle(fontSize: 10, height: 1.2, color: tokens.onImageScrim),
                  ),
                ),
              ),
            ),
          if (showTopProgressBar &&
              !style.hideUserScoreAndProgress &&
              entry.status != null &&
              progressRatio(entry) != null)
            PositionedDirectional(
              top: 0,
              start: 0,
              end: 0,
              child: EntryProgressBar(
                entry: entry,
                height: 4,
                borderRadius: BorderRadius.zero,
              ),
            ),
          if (topBadgesAtStart)
            PositionedDirectional(
              top: badgeTop,
              start: 5,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (entry.timesRewatched > 0) ...[
                    RewatchPill(entry: entry, short: true),
                    const SizedBox(height: 3),
                  ],
                  if (showEpisodeBadges) ...[
                    EntryEpisodeBadges(
                      entry: entry,
                      now: now,
                      showReleased: showReleasedBadge,
                      listen: false,
                    ),
                    if (hasDub) const SizedBox(height: 3),
                  ],
                  EntryDubBadge(entry: entry),
                ],
              ),
            )
          else ...[
            PositionedDirectional(
              top: badgeTop,
              end: markTopRight && mark != null ? 5 : 3,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (markTopRight && mark != null) ...[
                    mark!,
                    const SizedBox(height: 3),
                  ],
                  if (entry.timesRewatched > 0) ...[
                    RewatchPill(entry: entry, short: true),
                    const SizedBox(height: 3),
                  ],
                  if (showEpisodeBadges)
                    EntryEpisodeBadges(
                      entry: entry,
                      now: now,
                      showReleased: showReleasedBadge,
                      listen: false,
                    ),
                ],
              ),
            ),
            PositionedDirectional(
              top: badgeTop + dubBelow,
              start: 5,
              child: EntryDubBadge(entry: entry),
            ),
          ],
          // Cards with top-start badges place the other-user mark at top-end
          // (below any top-end score pill); Cover Only keeps its bottom-end spot.
          if (mark != null && (!markTopRight || topBadgesAtStart))
            PositionedDirectional(
              top: (markTopRight && topBadgesAtStart)
                  ? badgeTop + markTopOffset
                  : (isOverlayBottom ? badgeTop + 26 : null),
              bottom: (markTopRight && topBadgesAtStart) || isOverlayBottom ? null : 5,
              end: 5,
              child: mark!,
            ),
          if (showBottomBadges &&
              !isOverlayBottom &&
              ((style.showPriority && entry.priority > 0) ||
                  look.cardBadges(entry).isNotEmpty))
            PositionedDirectional(
              bottom: 5,
              start: 5,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (style.showPriority && entry.priority > 0) ...[
                    PriorityPill(priority: entry.priority),
                    const SizedBox(width: 4),
                  ],
                  EntryCardBadges(entry: entry, short: true),
                ],
              ),
            ),
          if (includeInkWell)
            // Foreground press/tap highlight visible over the cover and overlays.
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: rounded,
                  splashColor: AppColors.imageSplash,
                  highlightColor: AppColors.imageHighlight,
                  onTap: () => actions.onOpen(entry),
                  onLongPress: actions.onEdit == null ? null : _edit,
                ),
              ),
            ),
          ...interactiveExtra,
        ],
      ),
    );
  }

  Widget _gridTextBlock(
    BuildContext context, {
    int titleMaxLines = 1,
    bool compactSpacing = false,
  }) {
    final theme = Theme.of(context);
    final genres = entry.genres.take(3).join(', ');
    return SizedBox(
      height: gridCardTextBlockHeight(
        MediaQuery.textScalerOf(context),
        titleMaxLines: titleMaxLines,
        compactSpacing: compactSpacing,
      ),
      child: Padding(
        padding: EdgeInsets.only(top: compactSpacing ? 5 : 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.title,
              maxLines: titleMaxLines,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14, height: _gridLineHeight),
            ),
            SizedBox(height: compactSpacing ? 3 : 5),
            Text(
              genres,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 9, height: _gridLineHeight, color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  ({String text, bool hasMean, bool showScoreDash}) _scoreMembersInfo(BuildContext context) {
    final mean = ListEntryLookScope.of(context).meanScore(entry);
    final members = entry.members;
    final hasMean = mean != null;
    final hasMembers = members != null && members > 0;
    final showScoreDash = !hasMean && style.showDashWhenNoScore;
    final format = NumberFormat.compact(locale: Intl.getCurrentLocale());
    final text = [
      if (mean != null) mean.text,
      if (showScoreDash) '-',
      if (hasMembers) format.format(members),
    ].join(' | ');
    return (text: text, hasMean: hasMean, showScoreDash: showScoreDash);
  }

  Widget _scoreMembersPill(
    BuildContext context, {
    required ({String text, bool hasMean, bool showScoreDash}) info,
    required BorderRadius radius,
    required double top,
    bool atEnd = false,
  }) {
    final tokens = AppColors.of(context);
    return PositionedDirectional(
      top: top,
      start: atEnd ? null : 5,
      end: atEnd ? 5 : null,
      child: DecoratedBox(
        decoration: BoxDecoration(color: tokens.imageScrim, borderRadius: radius),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: ScoreReveal(
            iconSize: 11,
            iconColor: tokens.onImageScrim,
            hidden: (info.hasMean || info.showScoreDash) ? null : false,
            child: info.showScoreDash
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.star_rounded,
                        size: 11,
                        color: tokens.score.container,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        info.text,
                        style: TextStyle(
                          fontSize: 9,
                          height: 1.2,
                          color: tokens.onImageScrim,
                        ),
                      ),
                    ],
                  )
                : Text(
                    info.text,
                    style: TextStyle(
                      fontSize: 9,
                      height: 1.2,
                      color: tokens.onImageScrim,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  /// DailyAL's classic comfortable grid card: cover with Natural's top progress
  /// bar and top-start/top-end badge placement, score / status bar, one-line
  /// title, and one-line genres, with one unified card tap highlight.
  Widget _comfortable(BuildContext context) {
    const top = BorderRadius.vertical(top: Radius.circular(gridCardRadius));
    final cardRadius = BorderRadius.circular(gridCardRadius);
    final locale = Localizations.localeOf(context).toString();
    final hasAiring = style.showAiringInfo && airingText(entry, now, locale) != null;
    final badgeTop = hasAiring ? 22.0 : 7.0;
    final look = ListEntryLookScope.of(context);
    final myScore = (entry.status != null && !style.hideUserScoreAndProgress)
        ? look.userScore(entry)
        : null;
    final textHeight = gridCardTextBlockHeight(MediaQuery.textScalerOf(context));
    return ClipRRect(
      borderRadius: cardRadius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _cover(
                  context,
                  rounded: top,
                  showReleasedBadge: false,
                  showEpisodeBadges: mark == null && !style.hideUserScoreAndProgress,
                  showTopProgressBar: !style.hideUserScoreAndProgress,
                  markTopRight: true,
                  markTopOffset: myScore != null ? 26 : 0,
                  topBadgesAtStart: true,
                  includeInkWell: false,
                  extra: [
                    if (!style.hideUserScoreAndProgress && (entry.status != null || entry.total > 0))
                      PositionedDirectional(
                        start: 8,
                        end: 8,
                        // Above the priority / badge row when the cover has one.
                        bottom: ((style.showPriority && entry.priority > 0) || look.cardBadges(entry).isNotEmpty) ? 30 : 6,
                        child: _gridProgressText(context),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: gridCardBarHeight),
              _gridTextBlock(context),
            ],
          ),
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: cardRadius,
                splashColor: AppColors.imageSplash,
                highlightColor: AppColors.imageHighlight,
                onTap: () => actions.onOpen(entry),
                onLongPress: actions.onEdit == null ? null : _edit,
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: myScore == null
                    ? const SizedBox.shrink()
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          _myScoreCornerPill(
                            context,
                            score: myScore,
                            top: badgeTop,
                            atEnd: true,
                          ),
                        ],
                      ),
              ),
              GridCardBar(entry: entry, onEdit: _primaryStatusTap),
              SizedBox(height: textHeight),
            ],
          ),
        ],
      ),
    );
  }

  Widget _gridScoreMembersTextBlock(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final mean = ListEntryLookScope.of(context).meanScore(entry);
    final members = entry.members;
    final hasMean = mean != null;
    final showScoreDash = !hasMean && style.showDashWhenNoScore;
    final showScore = hasMean || showScoreDash;
    final hasMembers = members != null && members > 0;
    final format = NumberFormat.compact(locale: Intl.getCurrentLocale());
    final subStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 11,
      height: _gridLineHeight,
      color: muted,
    );

    return SizedBox(
      height: gridCardTextBlockHeight(
        MediaQuery.textScalerOf(context),
        titleMaxLines: 2,
        compactSpacing: true,
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14, height: _gridLineHeight),
            ),
            const SizedBox(height: 3),
            if (showScore || hasMembers)
              Row(
                children: [
                  if (showScore)
                    Flexible(
                      flex: hasMembers ? 0 : 1,
                      child: ScoreReveal(
                        iconSize: 11,
                        iconColor: muted,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              mean?.icon ?? Icons.star_rounded,
                              size: 12,
                              color: muted,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              mean?.text ?? '-',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: subStyle,
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (showScore && hasMembers) const SizedBox(width: 7),
                  if (hasMembers)
                    Flexible(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.people_alt_rounded,
                            size: 12,
                            color: muted,
                          ),
                          const SizedBox(width: 2.5),
                          Flexible(
                            child: Text(
                              format.format(members),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: subStyle,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// Redesigned Comfortable grid card: combines a rounder poster with
  /// top progress bar, top-start rewatch + episodes-left badges, top-end
  /// my-score pill, dropshadowed episode count (`10/12`), status button,
  /// and a footer with 2-line title + neutral avg. score & members line.
  Widget _comfortableNew(BuildContext context) {
    final radius = BorderRadius.circular(gridCardNewRadius);
    final locale = Localizations.localeOf(context).toString();
    final hasAiring = style.showAiringInfo && airingText(entry, now, locale) != null;
    final badgeTop = hasAiring ? 22.0 : 7.0;
    final onEdit = _primaryStatusTap;
    final showProgressCount =
        !style.hideUserScoreAndProgress && (entry.status != null || entry.total > 0);
    final look = ListEntryLookScope.of(context);
    final myScore = (entry.status != null && !style.hideUserScoreAndProgress)
        ? look.userScore(entry)
        : null;
    final hasExtraBadges =
        (style.showPriority && entry.priority > 0) || look.cardBadges(entry).isNotEmpty;
    final textHeight = gridCardTextBlockHeight(
      MediaQuery.textScalerOf(context),
      titleMaxLines: 2,
      compactSpacing: true,
    );
    return ClipRRect(
      borderRadius: radius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _cover(
                  context,
                  rounded: radius,
                  showBottomBadges: false,
                  showReleasedBadge: false,
                  showEpisodeBadges: mark == null && !style.hideUserScoreAndProgress,
                  showTopProgressBar: !style.hideUserScoreAndProgress,
                  markTopRight: true,
                  markTopOffset: myScore != null ? 26 : 0,
                  topBadgesAtStart: true,
                  includeInkWell: false,
                  extra: [
                    PositionedDirectional(
                      start: 0,
                      end: 0,
                      bottom: 0,
                      height: 44,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.0, 0.45, 1.0],
                            colors: [
                              Colors.black.withValues(alpha: 0.0),
                              Colors.black.withValues(alpha: 0.22),
                              Colors.black.withValues(alpha: 0.56),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (hasExtraBadges)
                      PositionedDirectional(
                        bottom: 28,
                        start: 6,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (style.showPriority && entry.priority > 0) ...[
                              PriorityPill(priority: entry.priority),
                              const SizedBox(width: 4),
                            ],
                            EntryCardBadges(entry: entry, short: true),
                          ],
                        ),
                      ),
                    if (showProgressCount)
                      PositionedDirectional(
                        start: 0,
                        end: 34,
                        bottom: 0,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 4, 6),
                          child: _gridProgressText(context),
                        ),
                      ),
                  ],
                ),
              ),
              style.gridShowsGenres
                  ? _gridTextBlock(context, titleMaxLines: 2, compactSpacing: true)
                  : _gridScoreMembersTextBlock(context),
            ],
          ),
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: radius,
                splashColor: AppColors.imageSplash,
                highlightColor: AppColors.imageHighlight,
                onTap: () => actions.onOpen(entry),
                onLongPress: actions.onEdit == null ? null : _edit,
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PositionedDirectional(
                      end: 0,
                      bottom: 0,
                      child: GridEditButton(
                        entry: entry,
                        onEdit: onEdit,
                        cornerRadius: gridCardNewRadius,
                      ),
                    ),
                    if (myScore != null)
                      _myScoreCornerPill(
                        context,
                        score: myScore,
                        top: badgeTop,
                        atEnd: true,
                      ),
                  ],
                ),
              ),
              SizedBox(height: textHeight),
            ],
          ),
        ],
      ),
    );
  }

  Widget _myScoreCornerPill(
    BuildContext context, {
    required ListScoreText score,
    required double top,
    bool atEnd = false,
  }) {
    final tokens = AppColors.of(context);
    return PositionedDirectional(
      top: top,
      start: atEnd ? null : 5,
      end: atEnd ? 5 : null,
      child: Semantics(
        label: score.spoken ?? S.current.UserList_My_Score_Value(entry.score),
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.imageScrim,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            child: ScoreReveal(
              iconSize: 12,
              iconColor: tokens.onImageScrim,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    score.icon ?? Icons.person_rounded,
                    size: 12,
                    color: tokens.onImageScrim,
                  ),
                  const SizedBox(width: 2.5),
                  Text(
                    score.text,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.15,
                      fontWeight: FontWeight.w600,
                      color: tokens.onImageScrim,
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

  /// Watched / total on the cover (white text with a soft shadow), as Natural
  /// prints it; the classic Comfortable grid shows it too.
  Widget _gridProgressText(BuildContext context) => Text(
        _newGridProgressLabel(entry),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          height: 1.15,
          fontWeight: FontWeight.w700,
          color: AppColors.of(context).onImageScrim,
          shadows: const [
            Shadow(offset: Offset(0, 1), blurRadius: 3.5, color: Color(0xB3000000)),
            Shadow(offset: Offset(0, 0.5), blurRadius: 1.5, color: Color(0x80000000)),
          ],
        ),
      );

  static String _newGridProgressLabel(ListEntryView entry) {
    if (entry.status != null) {
      final total = entry.total > 0 ? '${entry.total}' : '?';
      final raw = entry.isAnime
          ? S.current.UserList_Progress_Episodes('${entry.progress}', total)
          : S.current.UserList_Progress_Chapters('${entry.progress}', total);
      return raw.replaceAll(' / ', '/');
    }
    return entry.isAnime
        ? S.current.UserList_Episode_Count(entry.total)
        : S.current.UserList_Chapter_Count(entry.total);
  }

  /// DailyAL's compact grid card: the title on a scrim at the bottom of the
  /// cover, the edit button in the status colour, watch progress on top,
  /// rewatch/unseen/dub at top-start, and my score (or mean score / members)
  /// at top-end.
  Widget _compact(BuildContext context) {
    final tokens = AppColors.of(context);
    final radius = BorderRadius.circular(gridCardRadius);
    final info = _scoreMembersInfo(context);
    final locale = Localizations.localeOf(context).toString();
    final hasAiring = style.showAiringInfo && airingText(entry, now, locale) != null;
    final badgeTop = hasAiring ? 22.0 : 7.0;
    final onEdit = _primaryStatusTap;
    final look = ListEntryLookScope.of(context);
    final myScore = (entry.status != null && !style.hideUserScoreAndProgress)
        ? look.userScore(entry)
        : null;
    final showTopEndPill = myScore != null || info.text.isNotEmpty;
    return _cover(
      context,
      rounded: radius,
      showBottomBadges: false,
      showReleasedBadge: false,
      showEpisodeBadges: mark == null && !style.hideUserScoreAndProgress,
      showTopProgressBar: !style.hideUserScoreAndProgress,
      markTopRight: true,
      markTopOffset: showTopEndPill ? 26 : 0,
      topBadgesAtStart: true,
      extra: [
        // Static scrim (no blur) under the title, as DailyAL's fading effect.
        PositionedDirectional(
          start: 0,
          end: 0,
          bottom: 0,
          height: 80,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: tokens.bottomScrimGradient,
            ),
          ),
        ),
        PositionedDirectional(
          start: 0,
          end: 40,
          bottom: 0,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(5, 0, 5, 8),
            child: Text(
              entry.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, height: 1.2, color: tokens.onImageScrim),
            ),
          ),
        ),
      ],
      interactiveExtra: [
        PositionedDirectional(
          end: 0,
          bottom: 0,
          child: GridEditButton(entry: entry, onEdit: onEdit),
        ),
        if (myScore != null)
          _myScoreCornerPill(
            context,
            score: myScore,
            top: badgeTop,
            atEnd: true,
          )
        else if (info.text.isNotEmpty)
          _scoreMembersPill(
            context,
            info: info,
            radius: radius,
            top: badgeTop,
            atEnd: true,
          ),
      ],
    );
  }
}

/// The bar under a grid cover (DailyAL `AnimeCardBar`): ★ mean score at the
/// start ("-" when unknown, tap to reveal when scores are hidden), the status
/// chip with the edit pencil at the end. Tapping the bar opens the edit sheet.
class GridCardBar extends StatelessWidget {
  final ListEntryView entry;
  final VoidCallback? onEdit;

  const GridCardBar({super.key, required this.entry, required this.onEdit});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const radius = BorderRadius.vertical(bottom: Radius.circular(gridCardRadius));
    final status = entry.status;
    final look = ListEntryLookScope.of(context);
    final role = entry.effectiveStatusColors(context);
    final chipForeground = role?.onContainer ?? scheme.onSurface;
    return SizedBox(
      height: gridCardBarHeight,
      child: Material(
        // Flat surface instead of DailyAL's elevation 5: no blurred shadow per card.
        color: scheme.surfaceContainerHigh,
        borderRadius: radius,
        child: InkWell(
          onTap: onEdit,
          borderRadius: radius,
          child: Row(
            children: [
              const SizedBox(width: 10),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: MeanScore(entry: entry, fontSize: 11.5, dashWhenUnknown: true),
                ),
              ),
              const SizedBox(width: 5),
              Semantics(
                button: onEdit != null,
                label: status == null
                    ? S.current.UserList_Edit_Entry
                    : '${look.statusLabel(status, isAnime: entry.isAnime)}, ${S.current.UserList_Edit_Entry}',
                excludeSemantics: true,
                child: Container(
                  height: gridCardBarHeight,
                  decoration: BoxDecoration(
                    color: role?.container ?? scheme.surfaceContainerHighest,
                    borderRadius: const BorderRadiusDirectional.only(
                      bottomEnd: Radius.circular(gridCardRadius),
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (status != null) ...[
                        Text(
                          entry.repeating
                              ? (entry.isAnime ? 'RW' : 'RR')
                              : look.statusShortLabel(status, isAnime: entry.isAnime),
                          maxLines: 1,
                          style: TextStyle(
                              fontSize: 12, height: 1.2, fontWeight: FontWeight.w600, color: chipForeground),
                        ),
                        const SizedBox(width: 5),
                      ],
                      if (onEdit != null)
                        Icon(
                          listStatusIcon(status, repeating: entry.repeating),
                          size: 16,
                          color: chipForeground,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Minimal status button of the compact grid card: always uses the status
/// icon in the status colour (minimal footprint like the edit icon).
class GridEditButton extends StatelessWidget {
  final ListEntryView entry;
  final VoidCallback? onEdit;
  final double cornerRadius;

  const GridEditButton({
    super.key,
    required this.entry,
    required this.onEdit,
    this.cornerRadius = gridCardRadius,
  });

  @override
  Widget build(BuildContext context) {
    if (onEdit == null && entry.status == null) return const SizedBox.shrink();
    final tokens = AppColors.of(context);
    final role = entry.effectiveStatusColors(context);
    final background = role?.container ?? tokens.imageScrim;
    final foreground = role?.onContainer ?? tokens.onImageScrim;
    final status = entry.status;
    final look = ListEntryLookScope.of(context);
    final label = status == null
        ? S.current.UserList_Edit_Entry
        : onEdit != null
            ? '${look.statusLabel(status, isAnime: entry.isAnime)}, ${S.current.UserList_Edit_Entry}'
            : look.statusLabel(status, isAnime: entry.isAnime);
    final shape = BorderRadiusDirectional.only(
      topStart: Radius.circular(cornerRadius > gridCardRadius ? cornerRadius : gridCardRadius * 2),
      bottomEnd: Radius.circular(cornerRadius),
    );
    final icon = Center(
      child: Icon(
        listStatusIcon(status, repeating: entry.repeating),
        size: 16,
        color: foreground,
      ),
    );
    return Semantics(
      button: onEdit != null,
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        width: 30,
        height: 30,
        child: Material(
          color: background,
          borderRadius: shape,
          child: onEdit != null
              ? InkWell(
                  onTap: onEdit,
                  borderRadius: shape.resolve(Directionality.of(context)),
                  child: icon,
                )
              : icon,
        ),
      ),
    );
  }
}

/// Grid episode countdown text that strips the `"Ep. N · "` prefix whenever
/// the full string would overflow into ellipsis on narrow grid columns.
class _AdaptiveGridAiringText extends StatelessWidget {
  final String fullText;
  final String compactText;
  final TextStyle style;

  const _AdaptiveGridAiringText({
    required this.fullText,
    required this.compactText,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    if (fullText == compactText) {
      return Text(
        fullText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: style,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: fullText, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final fits = painter.width <= constraints.maxWidth;
        painter.dispose();
        return Text(
          fits ? fullText : compactText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: style,
        );
      },
    );
  }
}
