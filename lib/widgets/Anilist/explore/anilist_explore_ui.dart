import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/Anilist/cards/anilist_quick_add_flow.dart' show AnilistCardTitle;
import 'package:mywatchlist/widgets/Anilist/cards/anilist_title_card.dart' show AnilistCardCorner;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart' show AnilistPersonCard;
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/pages/Anilist/anilist_character_page.dart' show openAnilistCharacter;
import 'package:mywatchlist/pages/Anilist/anilist_staff_page.dart' show openAnilistStaff;
import 'package:mywatchlist/widgets/Anilist/explore/anilist_explore_images.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/pages/Anilist/anilist_media_page.dart' show openAnilistMediaPage;
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

/// Side margin of every section of the AniList Explore tab and search (MyAnimeList's).
const double kAnilistExplorePadding = 16;

/// Opens an AniList title of a strip: always the AniList title page.
void openAnilistExploreMedia(BuildContext context, AnilistMedia media) =>
    openAnilistMediaPage(context, id: media.id, title: media.title, coverUrl: media.coverUrl);

/// Title row of a section (MyAnimeList's Explore): a regular-weight title and, when the
/// section has a full list, an arrow button that opens it.
class AnilistSectionHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onViewAll;

  const AnilistSectionHeader({super.key, required this.title, this.onViewAll});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(kAnilistExplorePadding, 20, kAnilistExplorePadding - 8, 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        child: Row(
          children: [
            Expanded(
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleLarge),
            ),
            if (onViewAll != null)
              IconButton(
                onPressed: onViewAll,
                tooltip: S.current.View_All,
                icon: const Icon(Icons.arrow_forward_outlined),
              ),
          ],
        ),
      ),
    );
  }
}

/// A short note for an empty or failed section, with a retry button when it failed.
class AnilistSectionNote extends StatelessWidget {
  final bool failed;
  final VoidCallback? onRetry;

  const AnilistSectionNote({super.key, required this.failed, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kAnilistExplorePadding, vertical: 12),
      child: Row(
        children: [
          Icon(failed ? Icons.cloud_off_rounded : Icons.inbox_outlined, color: scheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              failed ? S.current.Explore_Section_Failed : S.current.Explore_Section_Empty,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
          if (failed && onRetry != null) TextButton(onPressed: onRetry, child: Text(S.current.Explore_Try_Again)),
        ],
      ),
    );
  }
}

/// A lazy horizontal list at the Explore margins.
class AnilistStrip extends StatelessWidget {
  final double height;
  final int count;
  final double gap;
  final IndexedWidgetBuilder itemBuilder;

  const AnilistStrip({super.key, required this.height, required this.count, required this.itemBuilder, this.gap = 10});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: kAnilistExplorePadding),
          itemCount: count,
          separatorBuilder: (_, __) => SizedBox(width: gap),
          itemBuilder: (context, i) => RepaintBoundary(child: itemBuilder(context, i)),
        ),
      );
}

/// MyAnimeList's poster card over an AniList title: the cover (2:3), two lines of title and
/// a detail line (the episode airing, else AniList's score and the year).
class AnilistPosterCard extends StatelessWidget {
  final AnilistMedia media;
  final double width;
  final VoidCallback? onTap;

  const AnilistPosterCard({super.key, required this.media, this.width = cardWidth, this.onTap});

  static const double cardWidth = 116;
  static const double aspect = 1.5;

  /// Height of a strip of cards of [width]: cover, two title lines and the detail line.
  static double heightFor(BuildContext context, [double width = cardWidth]) =>
      width * aspect + 20 + MediaQuery.textScalerOf(context).scale(46);

  String? _detail() {
    final next = media.nextEpisode;
    final at = media.nextAiringAt;
    if (next != null && at != null) {
      final local = at.toLocal();
      final time = '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
      return '${S.current.Al_Episode_Short(next)} · $time';
    }
    final score = media.score;
    final parts = [
      if (score != null) '${(score * 10).round()}%',
      if (media.format != null) AnilistLabels.format(media.format!),
      if (media.seasonYear != null) '${media.seasonYear}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final detail = _detail();
    return Semantics(
      button: true,
      label: media.title,
      child: InkWell(
        onTap: onTap ?? () => openAnilistExploreMedia(context, media),
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // MyAnimeList's card corner: "+" off the list, the status once listed.
              Stack(children: [
                AppImage(
                  url: media.coverUrl,
                  width: width,
                  height: width * aspect,
                  borderRadius: BorderRadius.circular(10),
                  placeholderColor: scheme.surfaceContainerHighest,
                  semanticLabel: media.title,
                ),
                PositionedDirectional(
                  end: 0,
                  bottom: 0,
                  child: AnilistCardCorner(
                    title: AnilistCardTitle(
                      id: media.id,
                      category: media.category,
                      title: media.title,
                      coverUrl: media.coverUrl,
                      format: media.format,
                      total: media.isAnime ? media.episodes : media.chapters,
                    ),
                    radius: 10,
                  ),
                ),
              ]),
              const SizedBox(height: 6),
              Text(media.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge),
              if (detail != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Every title card of the AniList Explore tab and search (recent titles) is built here, so
/// they all switch together to the shared AniList title card. A tap opens the AniList title
/// page ([openAnilistMediaPage] through [openAnilistExploreMedia]) unless [onTap] is given.
Widget anilistExploreTitleCard(
  BuildContext context,
  AnilistMedia media, {
  Key? key,
  double width = AnilistPosterCard.cardWidth,
  VoidCallback? onTap,
}) =>
    AnilistPosterCard(key: key, media: media, width: width, onTap: onTap);

/// Height of a strip of [anilistExploreTitleCard]s.
double anilistExploreTitleCardHeight(BuildContext context) => AnilistPosterCard.heightFor(context);

/// Placeholder of a strip while it loads: one shared shimmer, theme colours.
class AnilistStripSkeleton extends StatelessWidget {
  final double itemWidth;
  final double itemHeight;

  /// Height of the whole strip; the cover's row height by default.
  final double? height;

  const AnilistStripSkeleton({
    super.key,
    this.itemWidth = AnilistPosterCard.cardWidth,
    this.itemHeight = AnilistPosterCard.cardWidth * AnilistPosterCard.aspect,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ShimmerColor(
      SizedBox(
        height: height ?? AnilistPosterCard.heightFor(context),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: kAnilistExplorePadding),
          itemCount: 6,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, __) => Align(
            alignment: Alignment.topCenter,
            child: DecoratedBox(
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
              child: SizedBox(width: itemWidth, height: itemHeight),
            ),
          ),
        ),
      ),
    );
  }
}

/// A rounded tonal tile with an icon and a label: a category card without a picture.
class AnilistExploreTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double width;
  final double height;

  const AnilistExploreTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.width = 148,
    this.height = 92,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      height: height,
      child: Material(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: scheme.onSecondaryContainer, size: 24),
                const Spacer(),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: scheme.onSecondaryContainer, fontSize: 14, height: 1.15),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// MyAnimeList's Explore card: its bundled picture ([AnilistExploreImages]) under the
/// `imageScrim` token with the label centred on it. The picture is decoded at the card's size
/// (never above the 320 px source), so a row of cards scrolls without decoding full pictures.
/// Without a picture the card is an [AnilistExploreTile].
class AnilistPictureCard extends StatelessWidget {
  final String? asset;
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final double width;
  final double height;

  const AnilistPictureCard({
    super.key,
    required this.asset,
    required this.label,
    required this.icon,
    required this.onTap,
    this.width = cardWidth,
    this.height = cardHeight,
  });

  static const double cardWidth = 140;
  static const double cardHeight = 104;

  @override
  Widget build(BuildContext context) {
    final asset = this.asset;
    if (asset == null) {
      return AnilistExploreTile(icon: icon, label: label, onTap: onTap, width: width, height: height);
    }
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppColors.of(context);
    return SizedBox(
      width: width,
      height: height,
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            LayoutBuilder(builder: (context, constraints) {
              final ratio = MediaQuery.devicePixelRatioOf(context);
              final w = constraints.maxWidth.isFinite ? constraints.maxWidth : width;
              final decode = (w * ratio).round().clamp(32, AnilistExploreImages.sourceWidth);
              return Image.asset(
                asset,
                fit: BoxFit.cover,
                cacheWidth: decode,
                excludeFromSemantics: true,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              );
            }),
            ColoredBox(color: tokens.imageScrim),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  // MyAnimeList's card title: regular weight, 15.
                  style: TextStyle(color: tokens.onImageScrim, fontSize: 15, height: 1.15),
                ),
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                splashColor: AppColors.imageSplash,
                highlightColor: AppColors.imageHighlight,
                onTap: onTap,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A wide entry card (MyAnimeList's studios entry): icon, title, optional caption, chevron.
class AnilistEntryCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? caption;
  final VoidCallback onTap;

  const AnilistEntryCard({super.key, required this.icon, required this.title, required this.onTap, this.caption});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(9),
                  child: Icon(icon, size: 22, color: scheme.onSecondaryContainer),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                    if (caption != null)
                      Text(
                        caption!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// A character or staff member as MyAnimeList's person tile: picture, name, favourites.
class AnilistPersonTile extends StatelessWidget {
  final AnilistPersonCard person;
  final double width;
  final double imageHeight;

  const AnilistPersonTile({super.key, required this.person, this.width = 110, this.imageHeight = 156});

  /// Height of a strip of tiles: the picture, the gap and two lines of name.
  static double heightFor(BuildContext context, {double imageHeight = 156}) =>
      imageHeight + 8 + MediaQuery.textScalerOf(context).scale(36);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final p = person.person;
    final fav = p.favourites;
    final tokens = AppColors.of(context);
    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => person.isStaff ? openAnilistStaff(context, p.id) : openAnilistCharacter(context, p.id),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                AppImage(
                  url: p.imageUrl,
                  width: width,
                  height: imageHeight,
                  borderRadius: BorderRadius.circular(12),
                  placeholderColor: scheme.surfaceContainerHighest,
                  person: true,
                ),
                if (fav != null && fav > 0)
                  PositionedDirectional(
                    bottom: 6,
                    start: 6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: tokens.imageScrim, borderRadius: BorderRadius.circular(8)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.favorite_rounded, size: 11, color: tokens.danger.color),
                            const SizedBox(width: 3),
                            Text(
                              anilistCompact(fav),
                              style: TextStyle(color: tokens.onImageScrim, fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// A strip of [AnilistPersonTile]s.
class AnilistPeopleStrip extends StatelessWidget {
  final List<AnilistPersonCard> items;

  const AnilistPeopleStrip({super.key, required this.items});

  @override
  Widget build(BuildContext context) => AnilistStrip(
        height: AnilistPersonTile.heightFor(context),
        count: items.length,
        itemBuilder: (context, i) => AnilistPersonTile(person: items[i]),
      );
}

/// A count in the app language's compact form ("12K").
String anilistCompact(num value) {
  if (value < 1000) return '${value.round()}';
  if (value < 1000000) {
    final k = value / 1000;
    return '${k >= 100 ? k.round() : (k * 10).round() / 10}K'.replaceAll('.0K', 'K');
  }
  final m = value / 1000000;
  return '${(m * 10).round() / 10}M'.replaceAll('.0M', 'M');
}

/// Paints the status bar area with the app bar's colour, scrolled under or not (MyAnimeList's
/// Explore keeps the status bar tinted so no card is drawn under the clock).
class AnilistStatusBarScrim extends StatelessWidget {
  final ValueListenable<bool> scrolled;

  const AnilistStatusBarScrim({super.key, required this.scrolled});

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.paddingOf(context).top;
    if (height <= 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final bar = theme.appBarTheme;
    final base = bar.backgroundColor ?? theme.colorScheme.surface;
    final tint = bar.surfaceTintColor;
    final under = tint == null ? base : ElevationOverlay.applySurfaceTint(base, tint, bar.scrolledUnderElevation ?? 3);
    return IgnorePointer(
      child: ValueListenableBuilder<bool>(
        valueListenable: scrolled,
        builder: (context, isScrolled, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: height,
          color: isScrolled ? under : base,
        ),
      ),
    );
  }
}

/// Loads a section when it is first built (a sliver builds it only near the viewport, so a
/// section below the fold costs nothing until the user scrolls to it) and shows [skeleton],
/// the data, an empty note, or a failure with "Try again" (MyAnimeList's `AsyncSection`).
/// [load] is asked again when [reloadKey] changes; it reads the shared cache first, so a
/// section built again (tab left and opened again) sends nothing.
class AnilistAsyncSection<T> extends StatefulWidget {
  final String reloadKey;
  final Future<T> Function() load;
  final bool Function(T data) isEmpty;
  final Widget Function(BuildContext context, T data) builder;
  final Widget skeleton;

  const AnilistAsyncSection({
    super.key,
    required this.reloadKey,
    required this.load,
    required this.builder,
    required this.skeleton,
    required this.isEmpty,
  });

  @override
  State<AnilistAsyncSection<T>> createState() => _AnilistAsyncSectionState<T>();
}

class _AnilistAsyncSectionState<T> extends State<AnilistAsyncSection<T>> {
  late Future<T> _future = widget.load();

  @override
  void didUpdateWidget(AnilistAsyncSection<T> old) {
    super.didUpdateWidget(old);
    if (old.reloadKey != widget.reloadKey) _future = widget.load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AnilistSectionNote(failed: true, onRetry: () => setState(() => _future = widget.load()));
        }
        if (!snapshot.hasData) return widget.skeleton;
        final data = snapshot.data as T;
        if (widget.isEmpty(data)) return const AnilistSectionNote(failed: false);
        return widget.builder(context, data);
      },
    );
  }
}
