import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/widgets/MAL/review/blocked_reviewers.dart';
import 'package:mywatchlist/widgets/MAL/review/review_item.dart';
import 'package:mywatchlist/widgets/MAL/review/review_logic.dart';
import 'package:mywatchlist/widgets/MAL/review/review_reactions.dart';
import 'package:mywatchlist/widgets/common/share_builder.dart';
import 'package:url_launcher/url_launcher.dart';

enum _ReviewOption { report, block, share }

/// Full review sheet combining Kasagi's flat user lockup with Niro's top bar
/// (`...` options, `"Review"`, `×` close), top emoji total pill, dynamic
/// blurred spoiler veil (synced with preview reveals), and bottom wrapped emoji
/// breakdown chips.
class ReviewDetailPage extends StatelessWidget {
  final AnimeReview review;
  final String category;
  final VoidCallback? onBlocked;

  const ReviewDetailPage({
    super.key,
    required this.review,
    this.category = 'anime',
    this.onBlocked,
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

  void _share(BuildContext context) {
    showShareBuilder(
      context,
      fields: reviewShareFields(review),
      subject: review.user?.username,
      title: S.current.Social_Review_Share,
    );
  }

  Future<void> _report() async {
    final raw = ReviewDetailPage.reportUrlFor(review);
    if (raw == null) return;
    final uri = Uri.tryParse(raw);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _block(BuildContext context) async {
    final username = review.user?.username?.trim();
    if (username == null || username.isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    await BlockedReviewers.instance.block(username);
    if (!context.mounted) return;
    onBlocked?.call();
    Navigator.of(context).maybePop();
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
      listenable: Listenable.merge([
        BlockedReviewers.instance,
        RevealedReviewSpoilers.instance,
      ]),
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        final locale = Localizations.localeOf(context).toString();
        final date = formatReviewDate(review.date, locale);
        final progress = review.episodesWatched;
        final reactions = sortedReactions(review.reactions);
        final flags = parseReviewFlags(review);
        final hideSpoiler = flags.isSpoiler && !RevealedReviewSpoilers.instance.isRevealed(review);
        final canShare = reviewShareFields(review).isNotEmpty;
        final canReport = ReviewDetailPage.reportUrlFor(review) != null;
        final username = review.user?.username?.trim();
        final canBlock = username != null && username.isNotEmpty;
        final isBlocked = BlockedReviewers.instance.isBlocked(username);
        final pillColor = isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest;
        final bodyStyle = theme.textTheme.bodyMedium?.copyWith(
          fontSize: 14.5,
          height: 1.58,
          color: scheme.onSurface.withValues(alpha: 0.94),
        );
        final bodyText = review.review?.trim() ?? '';

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 14),
                child: Row(
                  children: [
                    Material(
                      color: pillColor,
                      elevation: isDark ? 0 : 1.5,
                      shadowColor: Colors.black26,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: PopupMenuButton<_ReviewOption>(
                        tooltip: 'Options',
                        padding: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        onSelected: (option) {
                          switch (option) {
                            case _ReviewOption.report:
                              _report();
                            case _ReviewOption.block:
                              if (isBlocked && username != null) {
                                BlockedReviewers.instance.unblock(username);
                              } else {
                                _block(context);
                              }
                            case _ReviewOption.share:
                              _share(context);
                          }
                        },
                        itemBuilder: (_) => [
                          if (canReport)
                            const PopupMenuItem<_ReviewOption>(
                              value: _ReviewOption.report,
                              child: Row(
                                children: [
                                  Icon(Icons.flag_outlined, size: 19),
                                  SizedBox(width: 10),
                                  Flexible(child: Text('Report', overflow: TextOverflow.ellipsis)),
                                ],
                              ),
                            ),
                          if (canBlock)
                            PopupMenuItem<_ReviewOption>(
                              value: _ReviewOption.block,
                              child: Row(
                                children: [
                                  Icon(
                                    isBlocked ? Icons.check_circle_outline : Icons.block_rounded,
                                    size: 19,
                                  ),
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      isBlocked ? 'Unblock' : 'Block',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (canShare)
                            PopupMenuItem<_ReviewOption>(
                              value: _ReviewOption.share,
                              child: Row(
                                children: [
                                  const Icon(Icons.share_outlined, size: 19),
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      S.current.Social_Review_Share,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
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
                    ),
                    Expanded(
                      child: Text(
                        'Review',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Material(
                      color: pillColor,
                      elevation: isDark ? 0 : 1.5,
                      shadowColor: Colors.black26,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => Navigator.of(context).pop(),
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
                  ],
                ),
              ),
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
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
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
                if (totalReactionsCount(review.reactions) > 0) ...[
                  const SizedBox(height: 12),
                  ReviewEmojiSummary(
                    reactions: review.reactions,
                    showPill: true,
                    useColon: true,
                  ),
                ],
                const SizedBox(height: 14),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (hideSpoiler)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => RevealedReviewSpoilers.instance.reveal(review),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 120),
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: ImageFiltered(
                                        imageFilter: ui.ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                                        child: Text(bodyText, style: bodyStyle),
                                      ),
                                    ),
                                    Positioned.fill(
                                      child: ColoredBox(
                                        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 18, vertical: 20),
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
                                  ],
                                ),
                              ),
                            ),
                          )
                        else
                          SelectableText(bodyText, style: bodyStyle),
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
                                    padding:
                                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
                                        ? S.current.Social_Review_Chapters_Read(progress)
                                        : S.current.Social_Review_Episodes_Watched(progress),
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
        );
      },
    );
  }
}
