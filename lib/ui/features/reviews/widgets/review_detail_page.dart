import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_popup_menu.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/ui/core/text/mal_content_linkifier.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/blocked_reviewers.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_item.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_logic.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_reactions.dart';
import 'package:mywatchlist/ui/core/widgets/common/share_builder.dart';
import 'package:url_launcher/url_launcher.dart';

enum _ReviewOption { report, block, share }

/// Shared pinned header for the full review sheet: close button (`×`) on the
/// left (matching the Episodes sheet), centered `"Review"` title (with optional
/// page position), and `...` options menu (Report, Block/Unblock, Share) on the
/// right bound to the currently visible [review].
class ReviewSheetTopBar extends StatelessWidget {
  final AnimeReview? review;
  final VoidCallback onClose;
  final VoidCallback? onBlocked;
  final int? currentIndex;
  final int? totalCount;
  final bool hasMore;

  const ReviewSheetTopBar({
    super.key,
    required this.review,
    required this.onClose,
    this.onBlocked,
    this.currentIndex,
    this.totalCount,
    this.hasMore = false,
  });

  void _share(BuildContext context, AnimeReview r) {
    showShareBuilder(
      context,
      fields: reviewShareFields(r),
      subject: r.user?.username,
      title: S.current.Social_Review_Share,
    );
  }

  Future<void> _report(AnimeReview r) async {
    final raw = ReviewDetailPage.reportUrlFor(r);
    if (raw == null) return;
    final uri = Uri.tryParse(raw);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _block(BuildContext context, AnimeReview r) async {
    final username = r.user?.username?.trim();
    if (username == null || username.isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    await BlockedReviewers.instance.block(username);
    if (!context.mounted) return;
    onBlocked?.call();
    onClose();
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Blocked reviews from $username'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => BlockedReviewers.instance.unblock(username),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: BlockedReviewers.instance,
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        final pillColor = isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest;
        final r = review;
        final canShare = r != null && reviewShareFields(r).isNotEmpty;
        final canReport = r != null && ReviewDetailPage.reportUrlFor(r) != null;
        final username = r?.user?.username?.trim();
        final canBlock = username != null && username.isNotEmpty;
        final isBlocked = BlockedReviewers.instance.isBlocked(username);
        final hasMenu = r != null && (canReport || canBlock || canShare);
        final showCounter =
            currentIndex != null && totalCount != null && totalCount! > 1 && currentIndex! < totalCount!;

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Material(
                color: pillColor,
                elevation: isDark ? 0 : 1.5,
                shadowColor: Colors.black26,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onClose,
                  child: Tooltip(
                    message: S.current.Social_Close,
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Review',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        height: 1.15,
                      ),
                    ),
                    if (showCounter) ...[
                      const SizedBox(height: 1),
                      Text(
                        '${currentIndex! + 1} / ${totalCount!}${hasMore ? '+' : ''}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (hasMenu)
                Material(
                  color: pillColor,
                  elevation: isDark ? 0 : 1.5,
                  shadowColor: Colors.black26,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: AppPopupMenu<_ReviewOption>(
                    tooltip: 'Options',
                    onSelected: (option) {
                      switch (option) {
                        case _ReviewOption.report:
                          _report(r);
                        case _ReviewOption.block:
                          if (isBlocked && username != null) {
                            BlockedReviewers.instance.unblock(username);
                          } else {
                            _block(context, r);
                          }
                        case _ReviewOption.share:
                          _share(context, r);
                      }
                    },
                    itemBuilder: (_) => [
                      if (canReport)
                        const AppMenuItem<_ReviewOption>(
                          value: _ReviewOption.report,
                          icon: Icons.flag_outlined,
                          label: 'Report',
                        ),
                      if (canBlock)
                        AppMenuItem<_ReviewOption>(
                          value: _ReviewOption.block,
                          icon: isBlocked ? Icons.check_circle_outline : Icons.block_rounded,
                          label: isBlocked ? 'Unblock' : 'Block',
                          destructive: !isBlocked,
                        ),
                      if (canShare)
                        AppMenuItem<_ReviewOption>(
                          value: _ReviewOption.share,
                          icon: Icons.share_outlined,
                          label: S.current.Social_Review_Share,
                        ),
                    ],
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(
                        Icons.more_horiz_rounded,
                        size: 21,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                )
              else
                const SizedBox(width: 40, height: 40),
            ],
          ),
        );
      },
    );
  }
}

/// Full review page combining Kasagi's flat user lockup, top emoji total pill,
/// viewport-centered blurred spoiler veil (synced with preview reveals), and
/// bottom wrapped emoji breakdown chips. When hosted inside the pager sheet,
/// [showTopBar] is `false` because the pager pins [ReviewSheetTopBar] above the
/// [PageView].
class ReviewDetailPage extends StatelessWidget {
  final AnimeReview review;
  final String category;
  final VoidCallback? onBlocked;
  final bool showTopBar;
  final ScrollPhysics? scrollPhysics;
  final String? mediaTitle;
  final VoidCallback? onMediaTap;

  const ReviewDetailPage({
    super.key,
    required this.review,
    this.category = 'anime',
    this.onBlocked,
    this.showTopBar = true,
    this.scrollPhysics,
    this.mediaTitle,
    this.onMediaTap,
  });

  /// Builds the external MyAnimeList review report URL.
  static String? reportUrlFor(AnimeReview review) {
    final id = review.malId;
    if (id != null && id > 0) {
      return 'https://myanimelist.net/modules.php?go=report&type=review&id=$id';
    }
    final url = review.url?.trim();
    return (url != null && url.isNotEmpty) ? url : null;
  }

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
        final locale = Localizations.localeOf(context).toString();
        final date = formatReviewDate(review.date, locale);
        final relTime = formatReviewRelativeTime(review.date);
        final hasReactions = totalReactionsCount(review.reactions) > 0;
        final progress = review.episodesWatched;
        final reactions = sortedReactions(review.reactions);
        final flags = parseReviewFlags(review);
        final hideSpoiler = flags.isSpoiler && !RevealedReviewSpoilers.instance.isRevealed(review);
        final username = review.user?.username?.trim();
        final isBlocked = BlockedReviewers.instance.isBlocked(username);
        final bodyStyle = theme.textTheme.bodyMedium?.copyWith(
          fontSize: 14.5,
          height: 1.58,
          color: scheme.onSurface.withValues(alpha: 0.94),
        );
        final bodyText = review.review?.trim() ?? '';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showTopBar)
              ReviewSheetTopBar(
                review: review,
                onClose: () => Navigator.of(context).maybePop(),
                onBlocked: onBlocked,
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isBlocked)
                      Expanded(
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.block_rounded, size: 32, color: scheme.onSurfaceVariant),
                              const SizedBox(height: 10),
                              Text(
                                'Blocked user',
                                style: theme.textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              if (username != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Review from $username is hidden',
                                  style: theme.textTheme.bodyMedium
                                      ?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                                const SizedBox(height: 14),
                                FilledButton.tonal(
                                  onPressed: () => BlockedReviewers.instance.unblock(username),
                                  child: const Text('Unblock'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      )
                    else ...[
                      ReviewUserLockup(
                        review: review,
                        category: category,
                        avatarSize: 44,
                        large: true,
                      ),
                      if (mediaTitle != null && mediaTitle!.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onMediaTap,
                            child: Text(
                              mediaTitle!.trim(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (hasReactions || relTime.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (hasReactions)
                              ReviewEmojiSummary(
                                reactions: review.reactions,
                                showPill: true,
                                useColon: true,
                              ),
                            const Spacer(),
                            if (relTime.isNotEmpty)
                              Text(
                                relTime,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),
                      Expanded(
                        child: hideSpoiler
                            ? LayoutBuilder(
                                builder: (context, constraints) {
                                  final veilHeight = constraints.maxHeight.isFinite
                                      ? constraints.maxHeight.clamp(160.0, double.infinity)
                                      : 260.0;
                                  return SingleChildScrollView(
                                    physics: scrollPhysics ??
                                        const AlwaysScrollableScrollPhysics(
                                          parent: ClampingScrollPhysics(),
                                        ),
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => RevealedReviewSpoilers.instance.reveal(review),
                                      child: SizedBox(
                                        width: double.infinity,
                                        height: veilHeight,
                                        child: ClipRRect(
                                          borderRadius: const BorderRadius.vertical(
                                            top: Radius.circular(16),
                                          ),
                                          child: Stack(
                                            fit: StackFit.expand,
                                            alignment: Alignment.center,
                                            children: [
                                              ImageFiltered(
                                                imageFilter:
                                                    ui.ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                                                child: Text(
                                                  MalContentLinkifier.formatPlainTextForDisplay(
                                                    bodyText,
                                                  ),
                                                  style: bodyStyle,
                                                  overflow: TextOverflow.clip,
                                                ),
                                              ),
                                              ColoredBox(
                                                color: scheme.surfaceContainerHighest
                                                    .withValues(alpha: 0.62),
                                              ),
                                              DecoratedBox(
                                                decoration: BoxDecoration(
                                                  gradient: LinearGradient(
                                                    begin: Alignment.topCenter,
                                                    end: Alignment.bottomCenter,
                                                    stops: const [0.0, 0.55, 0.86, 1.0],
                                                    colors: [
                                                      scheme.surfaceContainerLow
                                                          .withValues(alpha: 0.0),
                                                      scheme.surfaceContainerLow
                                                          .withValues(alpha: 0.0),
                                                      scheme.surfaceContainerLow
                                                          .withValues(alpha: 0.65),
                                                      scheme.surfaceContainerLow,
                                                    ],
                                                  ),
                                                ),
                                              ),
                                              Center(
                                                child: Padding(
                                                  padding: const EdgeInsets.symmetric(
                                                      horizontal: 20, vertical: 20),
                                                  child: Column(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        Icons.visibility_off_outlined,
                                                        size: 28,
                                                        color: scheme.onSurfaceVariant,
                                                      ),
                                                      const SizedBox(height: 10),
                                                      Text(
                                                        'This review contains spoilers',
                                                        textAlign: TextAlign.center,
                                                        style: theme.textTheme.titleSmall?.copyWith(
                                                          fontWeight: FontWeight.w600,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 4),
                                                      Text(
                                                        'Tap to reveal',
                                                        style: theme.textTheme.bodySmall?.copyWith(
                                                          color: scheme.onSurfaceVariant,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              )
                            : SingleChildScrollView(
                                physics: scrollPhysics,
                                padding: const EdgeInsets.only(bottom: 24),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    LinkifiedUserText(
                                      bodyText,
                                      style: bodyStyle,
                                      selectable: true,
                                    ),
                                    if (reactions.isNotEmpty) ...[
                                      const SizedBox(height: 20),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: [
                                          for (final (kind, count) in reactions)
                                            DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: scheme.surfaceContainerHighest,
                                                borderRadius: BorderRadius.circular(10),
                                              ),
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(
                                                    horizontal: 10, vertical: 6),
                                                child: Text(
                                                  '${kind.emoji} ${kind.label}: $count',
                                                  style: theme.textTheme.labelMedium?.copyWith(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w500,
                                                    color: scheme.onSurface,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                    if (date.isNotEmpty || (progress != null && progress > 0)) ...[
                                      const SizedBox(height: 18),
                                      Divider(
                                        height: 1,
                                        thickness: 0.5,
                                        color: scheme.outlineVariant.withValues(alpha: 0.35),
                                      ),
                                      const SizedBox(height: 10),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          if (date.isNotEmpty)
                                            Text(
                                              date,
                                              style: theme.textTheme.bodySmall?.copyWith(
                                                color: scheme.onSurfaceVariant,
                                              ),
                                            ),
                                          if (progress != null && progress > 0)
                                            Flexible(
                                              child: Text(
                                                category == 'manga'
                                                    ? S.current
                                                        .Social_Review_Chapters_Read(progress)
                                                    : S.current
                                                        .Social_Review_Episodes_Watched(progress),
                                                overflow: TextOverflow.ellipsis,
                                                style: theme.textTheme.bodySmall?.copyWith(
                                                  color: scheme.onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
