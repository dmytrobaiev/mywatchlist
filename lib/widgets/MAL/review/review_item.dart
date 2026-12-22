import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/section_states.dart' show RoundAvatar;
import 'package:mywatchlist/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/widgets/MAL/review/blocked_reviewers.dart';
import 'package:mywatchlist/widgets/MAL/review/review_logic.dart';
import 'package:mywatchlist/widgets/MAL/review/review_reactions.dart';
import 'package:mywatchlist/widgets/MAL/review/user_link.dart';
import 'package:mywatchlist/widgets/common/score_reveal.dart';

/// The star and the score of a review (used by profile review/update lists).
/// A hidden score (preference) is replaced by an eye that reveals it on tap.
class ReviewScoreBadge extends StatelessWidget {
  final int? score;
  final double size;

  const ReviewScoreBadge({super.key, required this.score, this.size = 24});

  @override
  Widget build(BuildContext context) {
    final value = score ?? 0;
    return ScoreReveal(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset('assets/images/star.png', height: size * 0.92),
          const SizedBox(width: 6),
          Text(
            value > 0 ? '$value' : '-',
            style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.bold,
              color: value > 0
                  ? Theme.of(context).colorScheme.onSurface
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Normalizes review text for preview cards while preserving paragraph breaks:
/// converts CRLF/CR to LF and collapses runs of 3+ blank lines to a single
/// blank line (`\n\n`).
String normalizeReviewPreviewText(String? raw) {
  if (raw == null) return '';
  return raw
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp(r'\n[ \t]*\n(?:[ \t]*\n)+'), '\n\n')
      .trim();
}

/// Helper returning the text range `(start, end)` covered by [metric] in [painter].
TextRange _metricLineRange(TextPainter painter, TextLineMetricsCompat metric, int textLength) {
  final pos = painter.getPositionForOffset(
    Offset(0, metric.baseline - metric.ascent * 0.2),
  );
  final boundary = painter.getLineBoundary(pos);
  return TextRange(
    start: boundary.start.clamp(0, textLength),
    end: boundary.end.clamp(0, textLength),
  );
}

/// Formats [text] for a preview box of [maxWidth] and [maxLines].
///
/// Flutter's `TextOverflow.ellipsis` silently drops `…` when truncation lands
/// on an empty line or immediately before a blank paragraph separator (`\n\n`).
/// By laying out without `maxLines`/`ellipsis` we can inspect the true lines:
/// - If the last visible line (`maxLines - 1`) is blank, we step back to the
///   last non-empty line and append `\n…` so the ellipsis sits on its own line.
/// - If the last visible line is non-empty and the very next hidden line
///   (`maxLines`) is blank (a hard break into an empty line right at the
///   cutoff), we also append `\n…` so the ellipsis is never silently dropped.
String formatReviewPreviewForBox(
  String text, {
  required TextStyle style,
  required double maxWidth,
  required int maxLines,
  TextScaler textScaler = TextScaler.noScaling,
  TextDirection textDirection = TextDirection.ltr,
}) {
  if (text.isEmpty || maxLines <= 0 || maxWidth <= 0) return text;
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: textDirection,
    textScaler: textScaler,
  )..layout(maxWidth: maxWidth);

  final metrics = painter.computeLineMetrics();
  if (metrics.length <= maxLines) return text;

  bool isBlankLine(int index) {
    final m = metrics[index];
    if (m.width <= 0.5) return true;
    final range = _metricLineRange(
      painter,
      (baseline: m.baseline, ascent: m.ascent),
      text.length,
    );
    return text.substring(range.start, range.end).trim().isEmpty;
  }

  final lastLineIndex = maxLines - 1;
  final lastIsBlank = isBlankLine(lastLineIndex);
  final nextIsBlank = !lastIsBlank && isBlankLine(maxLines);
  if (!lastIsBlank && !nextIsBlank) return text;

  var targetLine = lastIsBlank ? lastLineIndex - 1 : lastLineIndex;
  while (targetLine >= 0 && isBlankLine(targetLine)) {
    targetLine--;
  }
  if (targetLine < 0) return '…';

  final target = metrics[targetLine];
  final range = _metricLineRange(
    painter,
    (baseline: target.baseline, ascent: target.ascent),
    text.length,
  );
  final prefix = text.substring(0, range.end).trimRight();
  return prefix.isEmpty ? '…' : '$prefix\n…';
}

typedef TextLineMetricsCompat = ({double baseline, double ascent});

/// Parsed tag metadata extracted from [AnimeReview].
({String? recommendation, bool isPreliminary, bool isSpoiler}) parseReviewFlags(
    AnimeReview review) {
  String? recommendation;
  var hasPrelimTag = false;
  var hasSpoilerTag = false;
  for (final raw in review.tags ?? const <String>[]) {
    final trimmed = raw.trim();
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('preliminary')) {
      hasPrelimTag = true;
    } else if (lower.startsWith('spoiler')) {
      hasSpoilerTag = true;
    } else if (lower == 'recommended' ||
        lower == 'mixed feelings' ||
        lower == 'not recommended') {
      recommendation ??= trimmed;
    }
  }
  return (
    recommendation: recommendation,
    isPreliminary: review.isPreliminary == true || hasPrelimTag,
    isSpoiler: review.isSpoiler == true || hasSpoilerTag,
  );
}

Color recommendationColor(BuildContext context, String recommendation) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return switch (recommendation.toLowerCase()) {
    'recommended' => isDark ? const Color(0xFF56C98C) : const Color(0xFF238654),
    'mixed feelings' => isDark ? const Color(0xFFF0B94A) : const Color(0xFFB87B14),
    'not recommended' => isDark ? const Color(0xFFF07280) : const Color(0xFFC43B4B),
    _ => Theme.of(context).colorScheme.onSurfaceVariant,
  };
}

/// Kasagi-style reviewer header lockup used by both [ReviewItem] and
/// [ReviewDetailPage]:
/// - Left: avatar + stacked two rows
///   - Line 1: `username` + `★ score` on left, relative time (`1mo`) on right
///   - Line 2: `Recommended` text on left, `EP X` / `Preliminary` + `Spoiler` pills on right
class ReviewUserLockup extends StatelessWidget {
  final AnimeReview review;
  final String category;
  final double avatarSize;
  final bool large;

  const ReviewUserLockup({
    super.key,
    required this.review,
    this.category = 'anime',
    this.avatarSize = 38,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final username = review.user?.username;
    final name =
        (username == null || username.isEmpty) ? S.current.Social_Review_Anonymous : username;
    final linkable = isLinkableUser(username);
    final flags = parseReviewFlags(review);
    final relTime = formatReviewRelativeTime(review.date);
    final score = review.score ?? 0;
    final progress = review.episodesWatched;
    final prelimLabel = (progress != null && progress > 0)
        ? (category == 'manga' ? 'CH $progress' : 'EP $progress')
        : S.current.Social_Review_Preliminary;
    final hasSecondRow = flags.recommendation != null || flags.isPreliminary || flags.isSpoiler;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Semantics(
          button: linkable,
          label: linkable ? S.current.Social_Open_Profile(name) : name,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: linkable ? () => openMalUser(context, username) : null,
            child: RoundAvatar(url: review.user?.images?.jpg?.imageUrl, size: avatarSize),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: linkable ? () => openMalUser(context, username) : null,
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontSize: large ? 15 : 14,
                                fontWeight: FontWeight.w600,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ),
                        if (score > 0) ...[
                          const SizedBox(width: 6),
                          ScoreReveal(
                            iconSize: large ? 14 : 13,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.star_rounded,
                                  size: large ? 15 : 14,
                                  color: const Color(0xFFF5B400),
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  '$score',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontSize: large ? 13.5 : 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurface,
                                    height: 1.15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (relTime.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      relTime,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
              if (hasSecondRow) ...[
                const SizedBox(height: 3),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: flags.recommendation != null
                          ? Text(
                              flags.recommendation!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: large ? 12.5 : 12,
                                fontWeight: FontWeight.w500,
                                color: recommendationColor(context, flags.recommendation!),
                                height: 1.2,
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    if (flags.isPreliminary || flags.isSpoiler) ...[
                      const SizedBox(width: 6),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (flags.isPreliminary)
                            Semantics(
                              label: S.current.Social_Review_Preliminary,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                  child: Text(
                                    prelimLabel,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurfaceVariant,
                                      height: 1.1,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (flags.isPreliminary && flags.isSpoiler) const SizedBox(width: 5),
                          if (flags.isSpoiler)
                            ReviewTag(text: S.current.Social_Review_Spoiler, color: scheme.error),
                        ],
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A small coloured label ("Spoiler", "Preliminary").
class ReviewTag extends StatelessWidget {
  final String text;
  final Color color;
  final bool large;

  const ReviewTag({super.key, required this.text, required this.color, this.large = false});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: large ? 8 : 7, vertical: large ? 3 : 2.5),
        child: Text(
          text,
          style: TextStyle(
            fontSize: large ? 11.5 : 10.5,
            color: color,
            fontWeight: FontWeight.w600,
            height: 1.1,
          ),
        ),
      ),
    );
  }
}

/// Compact emoji reaction cluster (`👍 😂 🤔 5`) used on the card footer and
/// sheet header.
class ReviewEmojiSummary extends StatelessWidget {
  final Reactions? reactions;
  final bool showPill;
  final bool useColon;

  const ReviewEmojiSummary({
    super.key,
    required this.reactions,
    this.showPill = false,
    this.useColon = false,
  });

  @override
  Widget build(BuildContext context) {
    final total = totalReactionsCount(reactions);
    if (total <= 0) return const SizedBox.shrink();
    final top = sortedReactions(reactions).take(3).toList();
    final emojis = top.isEmpty ? '👍' : top.map((e) => e.$1.emoji).join(' ');
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = useColon ? '$emojis: $total' : '$emojis $total';

    final content = Text(
      label,
      maxLines: 1,
      style: theme.textTheme.labelMedium?.copyWith(
        fontSize: showPill ? 13 : 12,
        fontWeight: FontWeight.w500,
        color: scheme.onSurfaceVariant,
      ),
    );
    if (!showPill) return content;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: content,
      ),
    );
  }
}

/// Compact review card combining Kasagi's header lockup with Niro's ellipsis
/// body, bottom-left "Read more", and bottom-right emoji total. Blocked
/// reviewers render as a muted placeholder card with a one-tap Unblock button.
class ReviewItem extends StatelessWidget {
  final AnimeReview review;
  final VoidCallback onTap;
  final String category;

  const ReviewItem({
    super.key,
    required this.review,
    required this.onTap,
    this.category = 'anime',
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        BlockedReviewers.instance,
        RevealedReviewSpoilers.instance,
      ]),
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final username = review.user?.username?.trim();
        final isBlocked = BlockedReviewers.instance.isBlocked(username);

        if (isBlocked) {
          return Card(
            margin: const EdgeInsetsDirectional.only(end: 10, bottom: 4, top: 4),
            elevation: 0,
            color: scheme.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.block_rounded, size: 24, color: scheme.onSurfaceVariant),
                    const SizedBox(height: 8),
                    Text(
                      'Blocked user',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    if (username != null && username.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Review from $username is hidden',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        ),
                        onPressed: () => BlockedReviewers.instance.unblock(username),
                        child: const Text('Unblock'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }

        final flags = parseReviewFlags(review);
        final hideSpoiler = flags.isSpoiler && !RevealedReviewSpoilers.instance.isRevealed(review);
        final bodyStyle = theme.textTheme.bodyMedium?.copyWith(
          fontSize: 13.5,
          height: 1.45,
          color: scheme.onSurface.withValues(alpha: 0.92),
        );
        final lineHeight = (bodyStyle?.fontSize ?? 13.5) * (bodyStyle?.height ?? 1.45);
        final previewText = normalizeReviewPreviewText(review.review);

        return Card(
          margin: const EdgeInsetsDirectional.only(end: 10, bottom: 4, top: 4),
          elevation: 0,
          color: scheme.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ReviewUserLockup(review: review, category: category),
                  const SizedBox(height: 11),
                  Expanded(
                    child: hideSpoiler
                        ? GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => RevealedReviewSpoilers.instance.reveal(review),
                            child: Container(
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.visibility_off_outlined,
                                    size: 20,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Contains spoilers · Tap to reveal',
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : LayoutBuilder(
                            builder: (context, constraints) {
                              final scaler = MediaQuery.textScalerOf(context);
                              final scaledLineHeight = lineHeight * scaler.scale(1.0);
                              final maxLines =
                                  (constraints.maxHeight / scaledLineHeight).floor().clamp(1, 10);
                              final resolvedStyle = bodyStyle ??
                                  theme.textTheme.bodyMedium ??
                                  const TextStyle(fontSize: 13.5, height: 1.45);
                              final displayText = formatReviewPreviewForBox(
                                previewText,
                                style: resolvedStyle,
                                maxWidth: constraints.maxWidth,
                                maxLines: maxLines,
                                textScaler: scaler,
                                textDirection: Directionality.of(context),
                              );
                              if (displayText.endsWith('\n…')) {
                                final prefix =
                                    displayText.substring(0, displayText.length - 2);
                                final prefixPainter = TextPainter(
                                  text: TextSpan(text: prefix, style: resolvedStyle),
                                  textDirection: Directionality.of(context),
                                  textScaler: scaler,
                                )..layout(maxWidth: constraints.maxWidth);
                                final prefixLines = prefixPainter.computeLineMetrics().length;
                                if (prefixLines >= maxLines) {
                                  // Cutoff fell immediately before a blank line:
                                  // draw the ellipsis on its own line in the gap
                                  // above "Read more" without overflowing or
                                  // being clipped by maxLines.
                                  return Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Text(
                                        prefix,
                                        maxLines: maxLines,
                                        overflow: TextOverflow.clip,
                                        style: resolvedStyle,
                                      ),
                                      PositionedDirectional(
                                        start: 0,
                                        top: maxLines * scaledLineHeight - 6,
                                        child: Text(
                                          '…',
                                          style: resolvedStyle.copyWith(height: 1.0),
                                        ),
                                      ),
                                    ],
                                  );
                                }
                                return Text(
                                  displayText,
                                  maxLines: maxLines,
                                  overflow: TextOverflow.clip,
                                  style: resolvedStyle,
                                );
                              }
                              return Text(
                                displayText,
                                maxLines: maxLines,
                                overflow: TextOverflow.ellipsis,
                                style: resolvedStyle,
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Semantics(
                        button: true,
                        label: S.current.Dp_Open_Review,
                        excludeSemantics: true,
                        child: Text(
                          'Read more',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const Spacer(),
                      ReviewEmojiSummary(reactions: review.reactions),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
