import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

/// Title row of a Simkl home section, drawn like MyAnimeList's home headers: the title, then
/// (for Simkl's own charts, as its terms ask) "on Simkl" or another [source] ("on TMDB"), and
/// the "View all" arrow when [onTap] opens the whole list. The whole row is the tap target.
class SimklHomeHeader extends StatelessWidget {
  final String title;
  final bool onSimkl;

  /// Where the list comes from, after the title (ignored with [onSimkl]).
  final String? source;
  final VoidCallback? onTap;

  const SimklHomeHeader({super.key, required this.title, this.onSimkl = false, this.source, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.titleLarge;
    final source = onSimkl ? S.current.Skr_On_Simkl : this.source;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          // The title takes all the room the source leaves (a Spacer next to it would take
          // half of it and wrap a short title).
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: style, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ),
                ),
                if (source != null) ...[
                  const SizedBox(width: 6),
                  Text(source, style: style?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ],
            ),
          ),
          if (onTap != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: Icon(
                Icons.arrow_forward_rounded,
                size: 22,
                color: scheme.onSurfaceVariant,
                semanticLabel: S.current.Hw_View_All,
              ),
            ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}

/// A Simkl title on the home, drawn like MyAnimeList's compact home card: the cover with the
/// title over a bottom scrim, Simkl's score and watchers top-start, an optional band along the
/// top (air time, next episode), an optional progress bar and an optional action bottom-end.
class SimklHomeCard extends StatelessWidget {
  final String title;
  final String? posterUrl;
  final double? rating;
  final int? watchers;

  /// Text of the top band (air time, next episode, countdown).
  final String? band;

  /// Watched part (0-1), drawn along the top of the cover.
  final double? progress;

  /// Bottom-end action (mark the next episode watched).
  final Widget? action;
  final VoidCallback onTap;

  static const double radius = 6;

  const SimklHomeCard({
    super.key,
    required this.title,
    required this.onTap,
    this.posterUrl,
    this.rating,
    this.watchers,
    this.band,
    this.progress,
    this.action,
  });

  /// The card of a catalogue title.
  factory SimklHomeCard.media(SimklMedia media, {Key? key, required VoidCallback onTap, String? band}) =>
      SimklHomeCard(
        key: key,
        title: media.title,
        posterUrl: media.posterUrl,
        rating: media.rating,
        watchers: media.watchers,
        band: band,
        onTap: onTap,
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppColors.of(context);
    final borderRadius = BorderRadius.circular(radius);
    final band = this.band;
    final progress = this.progress;
    final badgeTop = band != null ? 22.0 : 6.0;
    return Padding(
      padding: const EdgeInsets.only(top: 4, left: 6, right: 6),
      child: Stack(
        fit: StackFit.expand,
        children: [
          AppImage(
            url: posterUrl,
            borderRadius: borderRadius,
            placeholderColor: scheme.surfaceContainerHighest,
            semanticLabel: title,
          ),
          PositionedDirectional(
            start: 0,
            end: 0,
            bottom: 0,
            height: 84,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(radius)),
                  gradient: tokens.bottomScrimGradient,
                ),
              ),
            ),
          ),
          if (band != null)
            PositionedDirectional(
              top: 0,
              start: 0,
              end: 0,
              height: 20,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: tokens.imageScrim,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(radius)),
                  ),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(band, maxLines: 1, style: TextStyle(color: tokens.onImageScrim, fontSize: 10)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (progress != null)
            PositionedDirectional(
              top: band != null ? 20 : 0,
              start: 2,
              end: 2,
              height: 3,
              child: IgnorePointer(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(value: progress.clamp(0.0, 1.0), minHeight: 3),
                ),
              ),
            ),
          if (rating != null || (watchers ?? 0) > 0)
            PositionedDirectional(
              top: badgeTop,
              start: 5,
              child: _ScoreBadge(rating: rating, watchers: watchers),
            ),
          Positioned.fill(
            child: Semantics(
              button: true,
              label: title,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: borderRadius,
                  splashColor: AppColors.imageSplash,
                  highlightColor: AppColors.imageHighlight,
                  onTap: onTap,
                ),
              ),
            ),
          ),
          PositionedDirectional(
            start: 0,
            end: 0,
            bottom: 0,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: IgnorePointer(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(6, 0, 6, 6),
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.onImageScrim,
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ),
                ),
                if (action != null) action!,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Simkl's score and watchers on the cover, like MyAnimeList's score and members badge.
class _ScoreBadge extends StatelessWidget {
  final double? rating;
  final int? watchers;

  const _ScoreBadge({this.rating, this.watchers});

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.of(context);
    final soft = tokens.onImageScrim.withValues(alpha: 0.75);
    final text = TextStyle(color: tokens.onImageScrim, fontSize: 11, fontWeight: FontWeight.w500, height: 1.1);
    final rating = this.rating;
    final watchers = this.watchers;
    return DecoratedBox(
      decoration: BoxDecoration(color: tokens.imageScrim, borderRadius: BorderRadius.circular(SimklHomeCard.radius)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (rating != null) ...[
              Icon(Icons.star_rounded, size: 12, color: tokens.score.container),
              const SizedBox(width: 2),
              Text(SimklFormat.score(rating), style: text),
            ],
            if (rating != null && watchers != null && watchers > 0) const SizedBox(width: 6),
            if (watchers != null && watchers > 0) ...[
              Icon(Icons.people_alt_outlined, size: 11, color: soft),
              const SizedBox(width: 2),
              Text(SimklFormat.compact(watchers), style: text),
            ],
          ],
        ),
      ),
    );
  }
}

/// A horizontal row of home cards with MyAnimeList's home row metrics: [cardHeight] tall with
/// 8 of padding, each card [cardWidth] wide plus its own 12 of side padding. Built lazily.
class SimklHomeRow extends StatelessWidget {
  final int itemCount;
  final double cardWidth;
  final double cardHeight;
  final Widget Function(BuildContext context, int index) itemBuilder;

  const SimklHomeRow({
    super.key,
    required this.itemCount,
    required this.cardWidth,
    required this.cardHeight,
    required this.itemBuilder,
  });

  /// A row of catalogue titles; a tap opens [onTap].
  factory SimklHomeRow.media(
    List<SimklMedia> items, {
    Key? key,
    required double cardWidth,
    required double cardHeight,
    required void Function(SimklMedia media) onTap,
    String? Function(SimklMedia media)? band,
  }) =>
      SimklHomeRow(
        key: key,
        itemCount: items.length,
        cardWidth: cardWidth,
        cardHeight: cardHeight,
        itemBuilder: (context, i) => SimklHomeCard.media(
          items[i],
          key: ValueKey('${items[i].kind.name}:${items[i].simklId}'),
          band: band?.call(items[i]),
          onTap: () => onTap(items[i]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      height: cardHeight,
      padding: const EdgeInsets.all(8),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: itemCount,
        itemExtent: cardWidth + 12,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        itemBuilder: itemBuilder,
      ),
    );
  }
}

/// Placeholder of a home row while it loads (one shared shimmer).
class SimklHomeRowSkeleton extends StatelessWidget {
  final double cardWidth;
  final double cardHeight;

  const SimklHomeRowSkeleton({super.key, required this.cardWidth, required this.cardHeight});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ShimmerColor(
      Container(
        height: cardHeight,
        padding: const EdgeInsets.all(8),
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 6,
          itemExtent: cardWidth + 12,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          itemBuilder: (_, __) => Padding(
            padding: const EdgeInsets.only(top: 4, left: 6, right: 6),
            child: DecoratedBox(
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(SimklHomeCard.radius)),
            ),
          ),
        ),
      ),
    );
  }
}
