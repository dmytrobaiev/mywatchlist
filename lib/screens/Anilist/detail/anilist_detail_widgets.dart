import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_sections.dart' show anilistDetailPadding;
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart' show EntryGridCard;
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart' show EntryActions, EntryCardStyle;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_tab.dart' show dynamicGridCardHeightForWidth;

// Building blocks of the AniList title page, in the look of the MAL page's sections (copied,
// not shared: the MAL widgets take MAL models).

/// Words separated by small dots, centred (the MAL page's genres line); tappable with [onTap].
class AnilistDotWrap extends StatelessWidget {
  final List<String> words;
  final void Function(int index)? onTap;

  const AnilistDotWrap(this.words, {super.key, this.onTap});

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
    final style = TextStyle(fontSize: 12, color: scheme.primary);
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 2,
      children: [
        for (var i = 0; i < words.length; i++) ...[
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap == null ? null : () => onTap!(i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Text(words[i], style: style),
            ),
          ),
          if (i < words.length - 1) dot,
        ],
      ],
    );
  }
}

/// A long body folded to [collapsedHeight] behind a fade, with the MAL page's arrow to unfold.
class AnilistFoldedBody extends StatefulWidget {
  final Widget child;
  final bool foldable;
  final double collapsedHeight;

  const AnilistFoldedBody({super.key, required this.child, required this.foldable, this.collapsedHeight = 220});

  @override
  State<AnilistFoldedBody> createState() => _AnilistFoldedBodyState();
}

class _AnilistFoldedBodyState extends State<AnilistFoldedBody> {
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
/// cover with the list status, title and the line under it. Long press: [onEdit].
class AnilistEntryCardRow extends StatelessWidget {
  final List<ListEntryView> entries;
  final void Function(int index) onOpen;
  final void Function(int index)? onEdit;

  /// A last "View All (N)" item (MAL's Related row) opening every title.
  final VoidCallback? onSeeAll;

  static const double cardWidth = 122;
  static const double cardGap = 10;

  const AnilistEntryCardRow({super.key, required this.entries, required this.onOpen, this.onEdit, this.onSeeAll});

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
    final now = DateTime.now();
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: anilistDetailPadding),
        itemCount: entries.length + (onSeeAll == null ? 0 : 1),
        separatorBuilder: (_, __) => const SizedBox(width: cardGap),
        itemBuilder: (context, i) => i == entries.length
            ? SizedBox(
                height: height,
                child: Center(
                  child: AnilistTextLink(
                    key: const ValueKey('anilist-see-all'),
                    label: '${S.current.View_All} (${entries.length})',
                    onTap: onSeeAll!,
                  ),
                ),
              )
            : SizedBox(
                width: cardWidth,
                height: height,
                child: anilistDetailTitleCard(
                  context,
                  key: ValueKey('anilist-card-${entries[i].category}-${entries[i].id}-$i'),
                  entry: entries[i],
                  newGrid: newGrid,
                  now: now,
                  onOpen: () => onOpen(i),
                  onEdit: onEdit == null ? null : () => onEdit!(i),
                ),
              ),
      ),
    );
  }

  /// Whether the list's new comfortable grid is on (the card's look).
  static bool newGridOf(BuildContext context) => _newGrid(context);

  /// The height of a card [width] wide.
  static double cardHeight(BuildContext context, {double width = cardWidth}) => dynamicGridCardHeightForWidth(
        tileWidth: width,
        subType: DisplaySubType.comfortable,
        textScaler: MediaQuery.textScalerOf(context),
        newComfortableGrid: _newGrid(context),
      );
}

/// MAL's text link of a section title ("Watch order ›", "12 entries ›", "View All (93) ›"):
/// muted medium text and a chevron, 48 dp high.
class AnilistTextLink extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const AnilistTextLink({super.key, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 2),
                ExcludeSemantics(child: Icon(Icons.chevron_right_rounded, size: 20, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// THE title card of the AniList title page (Related, Recommendations and their "View all"):
/// every linked title is drawn here, so the page switches to another card in one place.
/// [footer] goes under the card (the votes of a recommendation).
Widget anilistDetailTitleCard(
  BuildContext context, {
  Key? key,
  required ListEntryView entry,
  required VoidCallback onOpen,
  VoidCallback? onEdit,
  bool? newGrid,
  DateTime? now,
  Widget? footer,
}) {
  final grid = newGrid ?? AnilistEntryCardRow.newGridOf(context);
  final card = EntryGridCard(
    key: key,
    entry: entry,
    subType: DisplaySubType.comfortable,
    style: EntryCardStyle(
      showStatus: true,
      showAiringInfo: false,
      newComfortableGrid: grid,
      gridShowsGenres: true,
      hideUserScoreAndProgress: true,
    ),
    now: now ?? DateTime.now(),
    actions: EntryActions(
      onOpen: (_) => onOpen(),
      onEdit: onEdit == null
          ? null
          : (_) {
              HapticFeedback.selectionClick();
              onEdit();
            },
      onStep: null,
      canStep: (_) => false,
      busy: EntryActions.idleBusy,
    ),
  );
  if (footer == null) return card;
  return Column(children: [Expanded(child: card), footer]);
}

/// Small dark label over a picture (the MAL episode card's badges).
class AnilistPictureBadge extends StatelessWidget {
  final String text;
  final Widget? icon;

  const AnilistPictureBadge({super.key, required this.text, this.icon});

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
const double anilistMediaCardWidth = 220;
const double anilistMediaPictureHeight = anilistMediaCardWidth * 9 / 16;

/// A 16:9 picture; [fallbackUrl] (the banner) dimmed, else a plain block with [number].
class AnilistWidePicture extends StatelessWidget {
  final String? url;
  final String? fallbackUrl;
  final int? number;
  final double width;
  final double height;
  final bool dimmed;

  const AnilistWidePicture({
    super.key,
    required this.url,
    this.fallbackUrl,
    this.number,
    this.width = anilistMediaCardWidth,
    this.height = anilistMediaPictureHeight,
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
    final shown = url ?? fallbackUrl;
    final picture = shown == null
        ? plain
        : AppImage(
            url: shown,
            width: width,
            height: height,
            borderRadius: radius,
            placeholderColor: scheme.surfaceContainerHighest,
            errorWidget: (_) => plain,
          );
    final dim = dimmed || (url == null && fallbackUrl != null);
    return SizedBox(
      width: width,
      height: height,
      child: dim
          ? Stack(fit: StackFit.expand, children: [
              picture,
              DecoratedBox(
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: radius),
              ),
              if (url == null && number != null)
                Center(
                  child: Text('$number',
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                ),
            ])
          : picture,
    );
  }
}

/// A row of media cards (episodes, videos) at the MAL page's height.
class AnilistCardRow extends StatelessWidget {
  final int count;
  final IndexedWidgetBuilder itemBuilder;
  final double height;

  const AnilistCardRow({
    super.key,
    required this.count,
    required this.itemBuilder,
    this.height = anilistMediaPictureHeight + 72,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: anilistDetailPadding),
          itemCount: count,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: itemBuilder,
        ),
      );
}

/// A horizontal strip built lazily.
class AnilistStrip extends StatelessWidget {
  final double height;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double spacing;

  const AnilistStrip({
    super.key,
    required this.height,
    required this.itemCount,
    required this.itemBuilder,
    this.spacing = 10,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: anilistDetailPadding),
          itemCount: itemCount,
          separatorBuilder: (_, __) => SizedBox(width: spacing),
          itemBuilder: itemBuilder,
        ),
      );
}

/// Pages of [rowsPerPage] rows swiped sideways, a slice of the next page showing (the MAL
/// page's characters grid).
class AnilistRowPages extends StatefulWidget {
  final int length;
  final Widget Function(int index) itemBuilder;
  final double itemHeight;
  final int rowsPerPage;
  final double viewportFraction;

  const AnilistRowPages({
    super.key,
    required this.length,
    required this.itemBuilder,
    required this.itemHeight,
    this.rowsPerPage = 3,
    this.viewportFraction = .79,
  });

  @override
  State<AnilistRowPages> createState() => _AnilistRowPagesState();
}

class _AnilistRowPagesState extends State<AnilistRowPages> {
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
/// it runs and on a failure. Give it a new key to load again.
class AnilistLazyLoad<T> extends StatefulWidget {
  final Future<T?> Function() load;
  final Widget Function(BuildContext context, T? value, bool done) builder;

  const AnilistLazyLoad({super.key, required this.load, required this.builder});

  @override
  State<AnilistLazyLoad<T>> createState() => _AnilistLazyLoadState<T>();
}

class _AnilistLazyLoadState<T> extends State<AnilistLazyLoad<T>> {
  T? _value;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    unawaited(widget.load().then((v) {
      if (mounted) {
        setState(() {
          _value = v;
          _done = true;
        });
      }
    }, onError: (Object _) {
      if (mounted) setState(() => _done = true);
    }));
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value, _done);
}

/// Placeholder block while a part loads (shared shimmer ticker).
class AnilistBlockSkeleton extends StatelessWidget {
  final double height;

  const AnilistBlockSkeleton({super.key, this.height = 120});

  @override
  Widget build(BuildContext context) {
    final color = AppColors.of(context).shimmerBase;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: anilistDetailPadding, vertical: 8),
      child: ShimmerColor(
        DecoratedBox(
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
          child: SizedBox(height: height, width: double.infinity),
        ),
      ),
    );
  }
}

/// One row of the information table: label on the left, value on the right ([child] replaces
/// the text).
class AnilistInfoRow extends StatelessWidget {
  final String label;
  final String? value;
  final Widget? child;

  const AnilistInfoRow(this.label, this.value, {super.key, this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: anilistDetailPadding + 10, vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
          Expanded(child: child ?? SelectableText(value ?? '', style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}

/// A centred line of a part (empty state, error with Retry).
class AnilistDetailMessage extends StatelessWidget {
  final String text;
  final VoidCallback? onRetry;
  final String? retryLabel;

  const AnilistDetailMessage(this.text, {super.key, this.onRetry, this.retryLabel});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Column(
        children: [
          Text(text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          if (onRetry != null && retryLabel != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.tonal(onPressed: onRetry, child: Text(retryLabel!)),
            ),
        ],
      ),
    );
  }
}

/// A circular track and, from the top clockwise, an arc over [value] of it with round ends.
class AnilistRingPainter extends CustomPainter {
  final double value;
  final Color color;
  final Color track;
  final double stroke;

  const AnilistRingPainter({required this.value, required this.color, required this.track, required this.stroke});

  @override
  void paint(Canvas canvas, Size size) {
    final arcRect = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(
      arcRect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    if (value <= 0) return;
    canvas.drawArc(
      arcRect,
      -math.pi / 2,
      2 * math.pi * value.clamp(0.0, 1.0),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(AnilistRingPainter old) =>
      old.value != value || old.track != track || old.stroke != stroke || old.color != color;
}

/// AniList's 0-100 score in a ring of [size] coloured on anilist.co's scale, [label] inside.
class AnilistScoreRing extends StatelessWidget {
  final int score;
  final Color color;
  final double size;
  final Widget label;

  const AnilistScoreRing({super.key, required this.score, required this.color, required this.label, this.size = 56});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: AnilistRingPainter(
          value: score / 100,
          color: color,
          track: color.withValues(alpha: dark ? 0.22 : 0.16),
          stroke: size / 11,
        ),
        child: Center(
          child: Padding(padding: EdgeInsets.all(size / 6), child: FittedBox(fit: BoxFit.scaleDown, child: label)),
        ),
      ),
    );
  }
}
