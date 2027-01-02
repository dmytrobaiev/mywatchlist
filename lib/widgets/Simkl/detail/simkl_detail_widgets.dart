import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/edit/simkl_entry_actions.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart' show EntryGridCard;
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart' show EntryActions, EntryCardStyle;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_tab.dart' show dynamicGridCardHeightForWidth;

// Building blocks of the Simkl title page, in the look of the MAL page's sections (copied, not
// shared: the MAL widgets take MAL models).

/// Words separated by small dots, centred (the MAL page's genres line). Not tappable.
class SimklDotWrap extends StatelessWidget {
  final List<String> words;
  final TextStyle? style;

  const SimklDotWrap(this.words, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    if (words.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final dot = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: SizedBox(
        width: 3,
        height: 3,
        child: DecoratedBox(decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle)),
      ),
    );
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 2,
      children: [
        for (var i = 0; i < words.length; i++) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(words[i], style: style ?? TextStyle(fontSize: 12, color: scheme.primary)),
          ),
          if (i < words.length - 1) dot,
        ],
      ],
    );
  }
}

/// A long body folded to [collapsedHeight] behind a fade, with the MAL page's arrow to unfold.
class SimklFoldedBody extends StatefulWidget {
  final Widget child;
  final bool foldable;
  final double collapsedHeight;

  const SimklFoldedBody({super.key, required this.child, required this.foldable, this.collapsedHeight = 220});

  @override
  State<SimklFoldedBody> createState() => _SimklFoldedBodyState();
}

class _SimklFoldedBodyState extends State<SimklFoldedBody> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final open = _open || !widget.foldable;
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: const Cubic(0.23, 1, 0.32, 1),
            alignment: Alignment.topCenter,
            child: open
                ? widget.child
                : SizedBox(
                    height: widget.collapsedHeight,
                    width: double.infinity,
                    child: Stack(
                      children: [
                        OverflowBox(
                          alignment: Alignment.topCenter,
                          minHeight: 0,
                          maxHeight: 4000,
                          child: widget.child,
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [bg.withValues(alpha: 0), bg],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        if (widget.foldable)
          SizedBox(
            height: 40,
            child: IconButton(
              onPressed: () => setState(() => _open = !_open),
              padding: EdgeInsets.zero,
              color: scheme.onSurfaceVariant,
              icon: Icon(open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down),
            ),
          ),
      ],
    );
  }
}

/// A horizontal row of the list's grid cards (the MAL page's Related / Recommendations row):
/// poster with the list status, title and the line under it.
class SimklEntryCardRow extends StatelessWidget {
  final List<ListEntryView> entries;
  final void Function(int index) onOpen;

  /// Long press: the list editor of the title (null: none).
  final void Function(int index)? onEdit;

  /// The "+" of a title off the list (Simkl's "Add to list action"); [onEdit] when null.
  final void Function(int index)? onQuickAdd;
  final double horizPadding;

  /// A last "View All (N)" card calls it, after at most [maxItems] cards (the MAL Related row's,
  /// on every row: the full page is always reachable); null: every card is drawn, no last card.
  final VoidCallback? onSeeAll;
  final int maxItems;

  static const double cardWidth = 122;
  static const double cardGap = 10;

  /// Cards drawn before the "View All" card (the MAL Related row's).
  static const int defaultMaxItems = 12;

  const SimklEntryCardRow({
    super.key,
    required this.entries,
    required this.onOpen,
    this.onEdit,
    this.onQuickAdd,
    this.horizPadding = 15,
    this.onSeeAll,
    this.maxItems = defaultMaxItems,
  });

  static bool _newGrid(BuildContext context) {
    try {
      return context.select((PreferencesBloc b) => b.state.list.newComfortableGrid);
    } on Object {
      return Preferences.list.newComfortableGrid;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final newGrid = _newGrid(context);
    final height = dynamicGridCardHeightForWidth(
      tileWidth: cardWidth,
      subType: DisplaySubType.comfortable,
      textScaler: MediaQuery.textScalerOf(context),
      newComfortableGrid: newGrid,
    );
    final style = EntryCardStyle(
      showStatus: true,
      showAiringInfo: false,
      newComfortableGrid: newGrid,
      gridShowsGenres: true,
      hideUserScoreAndProgress: true,
    );
    final now = DateTime.now();
    final seeAll = onSeeAll != null;
    final visible = seeAll && entries.length > maxItems ? maxItems : entries.length;
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: horizPadding),
        itemCount: visible + (seeAll ? 1 : 0),
        separatorBuilder: (_, __) => const SizedBox(width: cardGap),
        itemBuilder: (context, i) {
          if (i == visible) return SimklSeeAllCard(height: height, count: entries.length, onTap: onSeeAll!);
          return SizedBox(
            width: cardWidth,
            height: height,
            child: EntryGridCard(
              key: ValueKey('simkl-card-${entries[i].category}-${entries[i].id}-$i'),
              entry: entries[i],
              subType: DisplaySubType.comfortable,
              style: style,
              now: now,
              actions: SimklEntryActions(
                onOpen: (_) => onOpen(i),
                onEdit: onEdit == null
                    ? null
                    : (_) {
                        HapticFeedback.selectionClick();
                        onEdit!(i);
                      },
                onQuickAdd: onQuickAdd == null ? null : (_) => onQuickAdd!(i),
                onStep: null,
                canStep: (_) => false,
                busy: EntryActions.idleBusy,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// End of a long row: "View All (93)" and a chevron in the style of the "Watch order" link of
/// the section title, centred on the cards' height (no card around it; the MAL Related row's).
class SimklSeeAllCard extends StatelessWidget {
  final double height;
  final int count;
  final VoidCallback onTap;

  const SimklSeeAllCard({super.key, required this.height, required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return SizedBox(
      height: height,
      child: Center(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${S.current.View_All} ($count)',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right_rounded, size: 20, color: cs.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small dark label over a picture (the MAL episode card's badges).
class SimklPictureBadge extends StatelessWidget {
  final String text;
  final Widget? icon;

  const SimklPictureBadge({super.key, required this.text, this.icon});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: .65),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[icon!, const SizedBox(width: 2)],
            Text(text,
                style: Theme.of(context)
                    .textTheme
                    .labelMedium
                    ?.copyWith(color: Colors.white, fontWeight: FontWeight.bold)),
          ]),
        ),
      );
}

/// Width of the episode and video cards; pictures are 16:9 (the MAL page's media cards).
const double simklMediaCardWidth = 220;
const double simklMediaPictureHeight = simklMediaCardWidth * 9 / 16;

/// A 16:9 picture, a plain block (with [number]) when there is none.
class SimklWidePicture extends StatelessWidget {
  final String? url;
  final int? number;
  final double width;
  final double height;
  final bool dimmed;

  const SimklWidePicture({
    super.key,
    required this.url,
    this.number,
    this.width = simklMediaCardWidth,
    this.height = simklMediaPictureHeight,
    this.dimmed = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const radius = BorderRadius.all(Radius.circular(8));
    final plain = DecoratedBox(
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: radius),
      child: number == null
          ? const SizedBox.expand()
          : Center(
              child: Text('$number',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: scheme.onSurfaceVariant)),
            ),
    );
    final picture = url == null
        ? plain
        : AppImage(
            url: url,
            width: width,
            height: height,
            borderRadius: radius,
            placeholderColor: scheme.surfaceContainerHighest,
            errorWidget: (_) => plain,
          );
    return SizedBox(
      width: width,
      height: height,
      child: dimmed
          ? Stack(fit: StackFit.expand, children: [
              picture,
              DecoratedBox(
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: radius),
              ),
            ])
          : picture,
    );
  }
}

/// A row of media cards (episodes, videos, seasons) at the MAL page's height.
class SimklCardRow extends StatelessWidget {
  final int count;
  final IndexedWidgetBuilder itemBuilder;
  final double height;
  final double horizPadding;

  const SimklCardRow({
    super.key,
    required this.count,
    required this.itemBuilder,
    this.height = simklMediaPictureHeight + 72,
    this.horizPadding = 15,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: horizPadding),
          itemCount: count,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: itemBuilder,
        ),
      );
}

/// A video card: picture with the play button, the title under it. Tap plays it; a long press
/// copies the link (the MAL page's video card).
class SimklVideoCard extends StatelessWidget {
  final String? thumbnail;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final String url;

  const SimklVideoCard({
    super.key,
    required this.thumbnail,
    required this.title,
    required this.onTap,
    required this.url,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: simklMediaCardWidth,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        onLongPress: () => Clipboard.setData(ClipboardData(text: url)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(alignment: Alignment.center, children: [
              SimklWidePicture(url: thumbnail),
              DecoratedBox(
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), shape: BoxShape.circle),
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.play_arrow_rounded, size: 36, color: Colors.white),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
            if (subtitle != null)
              Text(subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

/// The MAL page's pictures strip: tiles at the strip's height (portraits whole, wide ones
/// cropped to 4:3), a tap opens the zoomable gallery.
class SimklPictureStrip extends StatefulWidget {
  final List<String> thumbnails;

  /// The full-size pictures of the gallery, same order.
  final List<String> originals;

  const SimklPictureStrip({super.key, required this.thumbnails, required this.originals});

  static double heightFor(double screenWidth) =>
      math.min(280.0, (screenWidth - 30) * 3 / 4 - 14).clamp(200.0, 280.0).toDouble();

  @override
  State<SimklPictureStrip> createState() => _SimklPictureStripState();
}

class _SimklPictureStripState extends State<SimklPictureStrip> {
  final Object _prefix = UniqueKey();

  @override
  Widget build(BuildContext context) {
    final height = SimklPictureStrip.heightFor(MediaQuery.sizeOf(context).width);
    final scheme = Theme.of(context).colorScheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final urls = widget.thumbnails;
    return SizedBox(
      height: height + 16,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
        itemCount: urls.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          final provider = AppImage.provider(urls[i], logicalHeight: height, devicePixelRatio: dpr, fit: BoxFit.cover);
          return Hero(
            tag: (_prefix, i),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: height * 4 / 3),
                    child: Image(
                      image: provider,
                      height: height,
                      fit: BoxFit.cover,
                      frameBuilder: (_, child, frame, sync) => sync || frame != null
                          ? child
                          : ShimmerColor(SizedBox(
                              width: 155, height: height, child: ColoredBox(color: scheme.surfaceContainerHighest))),
                      errorBuilder: (_, __, ___) => SizedBox(
                        width: 155,
                        height: height,
                        child: ColoredBox(
                          color: scheme.surfaceContainerHighest,
                          child: Icon(Icons.broken_image_outlined, color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        splashColor: AppColors.imageSplash,
                        highlightColor: AppColors.imageHighlight,
                        onTap: () => zoomInImageList(
                          context,
                          widget.originals,
                          i,
                          [for (var j = 0; j < widget.originals.length; j++) (_prefix, j)],
                          [
                            for (var j = 0; j < widget.originals.length; j++)
                              AppImage.provider(widget.thumbnails[j],
                                  logicalHeight: height, devicePixelRatio: dpr, fit: BoxFit.contain),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Pages of [rowsPerPage] rows swiped sideways, a slice of the next page showing (the MAL
/// page's characters grid).
class SimklRowPages extends StatefulWidget {
  final int length;
  final Widget Function(int index) itemBuilder;
  final double itemHeight;
  final int rowsPerPage;
  final double viewportFraction;

  const SimklRowPages({
    super.key,
    required this.length,
    required this.itemBuilder,
    required this.itemHeight,
    this.rowsPerPage = 3,
    this.viewportFraction = .79,
  });

  @override
  State<SimklRowPages> createState() => _SimklRowPagesState();
}

class _SimklRowPagesState extends State<SimklRowPages> {
  late final PageController _controller = PageController(viewportFraction: widget.viewportFraction);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final length = widget.length;
    final perPage = widget.rowsPerPage;
    final pages = (length / perPage).ceil();
    final rowsShown = pages == 1 ? length : perPage;
    return SizedBox(
      height: rowsShown * widget.itemHeight,
      child: PageView.builder(
        itemCount: pages,
        controller: _controller,
        padEnds: false,
        itemBuilder: (context, page) {
          final rows = page == pages - 1 && length % perPage != 0 ? length % perPage : perPage;
          return Padding(
            padding: const EdgeInsetsDirectional.only(start: 15, end: 12),
            child: Column(
              children: [
                for (var i = 0; i < rows; i++)
                  SizedBox(height: widget.itemHeight, child: widget.itemBuilder(page * perPage + i)),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Loads [load] once built (when the section comes near the screen); [builder] gets null while
/// it runs and on a failure. When [initial] gives a value (already loaded), it is shown at once and
/// nothing is loaded: built again after a scroll, the block keeps its height. Give it a new
/// key to load again.
class SimklLazyLoad<T> extends StatefulWidget {
  final Future<T?> Function() load;
  final Widget Function(BuildContext context, T? value, bool done) builder;
  final T? Function()? initial;

  const SimklLazyLoad({super.key, required this.load, required this.builder, this.initial});

  @override
  State<SimklLazyLoad<T>> createState() => _SimklLazyLoadState<T>();
}

class _SimklLazyLoadState<T> extends State<SimklLazyLoad<T>> {
  T? _value;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial?.call();
    if (initial != null) {
      _value = initial;
      _done = true;
      return;
    }
    unawaited(widget.load().then((v) {
      if (mounted) setState(() {
        _value = v;
        _done = true;
      });
    }, onError: (Object _) {
      if (mounted) setState(() => _done = true);
    }));
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value, _done);
}
