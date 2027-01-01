import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_images.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

/// Side margin of every section of the Kitsu Explore tab and search (MyAnimeList's).
const double kKitsuExplorePadding = 16;

/// Width of a title card in a strip of the Explore tab and the search home.
const double kKitsuStripCardWidth = 116;

/// Height of a strip of title cards (MyAnimeList's home card: the cover, 2:3).
double kitsuStripCardHeight(BuildContext context) => kKitsuStripCardWidth * 1.5 + 4;

/// Title row of a section (MyAnimeList's Explore): a regular-weight title and, when the
/// section has a full list, an arrow button that opens it.
class KitsuSectionHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onViewAll;

  const KitsuSectionHeader({super.key, required this.title, this.onViewAll});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(kKitsuExplorePadding, 20, kKitsuExplorePadding - 8, 6),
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
class KitsuSectionNote extends StatelessWidget {
  final bool failed;
  final VoidCallback? onRetry;

  const KitsuSectionNote({super.key, required this.failed, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kKitsuExplorePadding, vertical: 12),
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
class KitsuStrip extends StatelessWidget {
  final double height;
  final int count;
  final double gap;
  final IndexedWidgetBuilder itemBuilder;

  const KitsuStrip({super.key, required this.height, required this.count, required this.itemBuilder, this.gap = 10});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: kKitsuExplorePadding),
          itemCount: count,
          separatorBuilder: (_, __) => SizedBox(width: gap),
          itemBuilder: (context, i) => RepaintBoundary(child: itemBuilder(context, i)),
        ),
      );
}

/// Placeholder of a strip while it loads: one shared shimmer, theme colours.
class KitsuStripSkeleton extends StatelessWidget {
  final double itemWidth;
  final double itemHeight;

  /// Height of the whole strip; [itemHeight] by default.
  final double? height;

  const KitsuStripSkeleton({super.key, this.itemWidth = kKitsuStripCardWidth, required this.itemHeight, this.height});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ShimmerColor(
      SizedBox(
        height: height ?? itemHeight,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: kKitsuExplorePadding),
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

/// A rounded tonal tile with an icon and a label: a card without a picture.
class KitsuExploreTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double width;
  final double height;

  const KitsuExploreTile({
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

/// A category of a group sheet: MyAnimeList's tonal card without a picture, the name on it.
class KitsuTagTile extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const KitsuTagTile({super.key, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: scheme.onSecondaryContainer, fontSize: 14, height: 1.15),
            ),
          ),
        ),
      ),
    );
  }
}

/// MyAnimeList's Explore card: its bundled picture ([KitsuExploreImages]) under the
/// `imageScrim` token with the label centred on it. The picture is decoded at the card's size
/// (never above the 320 px source), so a row of cards scrolls without decoding full pictures.
/// Without a picture the card is a [KitsuExploreTile].
class KitsuPictureCard extends StatelessWidget {
  final String? asset;
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final double width;
  final double height;

  const KitsuPictureCard({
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
      return KitsuExploreTile(icon: icon, label: label, onTap: onTap, width: width, height: height);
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
              final decode = (w * ratio).round().clamp(32, KitsuExploreImages.sourceWidth);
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
class KitsuEntryCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? caption;
  final VoidCallback onTap;

  const KitsuEntryCard({super.key, required this.icon, required this.title, required this.onTap, this.caption});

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

/// Paints the status bar area with the app bar's colour, scrolled under or not (MyAnimeList's
/// Explore keeps the status bar tinted so no card is drawn under the clock).
class KitsuStatusBarScrim extends StatelessWidget {
  final ValueListenable<bool> scrolled;

  const KitsuStatusBarScrim({super.key, required this.scrolled});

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
/// section built again (tab left and opened again) sends nothing. With [hideWhenEmpty] an
/// empty answer draws nothing (with its header, through [builder] never being called).
class KitsuAsyncSection<T> extends StatefulWidget {
  final String reloadKey;
  final Future<T> Function() load;
  final bool Function(T data) isEmpty;
  final Widget Function(BuildContext context, T data) builder;
  final Widget skeleton;
  final bool hideWhenEmpty;

  const KitsuAsyncSection({
    super.key,
    required this.reloadKey,
    required this.load,
    required this.builder,
    required this.skeleton,
    required this.isEmpty,
    this.hideWhenEmpty = false,
  });

  @override
  State<KitsuAsyncSection<T>> createState() => _KitsuAsyncSectionState<T>();
}

class _KitsuAsyncSectionState<T> extends State<KitsuAsyncSection<T>> {
  late Future<T> _future = widget.load();

  @override
  void didUpdateWidget(KitsuAsyncSection<T> old) {
    super.didUpdateWidget(old);
    if (old.reloadKey != widget.reloadKey) _future = widget.load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return KitsuSectionNote(failed: true, onRetry: () => setState(() => _future = widget.load()));
        }
        if (!snapshot.hasData) return widget.skeleton;
        final data = snapshot.data as T;
        if (widget.isEmpty(data)) {
          return widget.hideWhenEmpty ? const SizedBox.shrink() : const KitsuSectionNote(failed: false);
        }
        return widget.builder(context, data);
      },
    );
  }
}
