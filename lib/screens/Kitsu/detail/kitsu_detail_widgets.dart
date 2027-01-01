import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_sections.dart' show kitsuDetailPadding;
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

// Building blocks of the Kitsu title page, in the look of the MAL page's sections (copied, not
// shared: the MAL widgets take MAL models).

/// Words separated by small dots, centred (the MAL page's genres line); tappable with [onTap].
class KitsuDotWrap extends StatelessWidget {
  final List<String> words;
  final void Function(int index)? onTap;

  const KitsuDotWrap(this.words, {super.key, this.onTap});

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
class KitsuFoldedBody extends StatefulWidget {
  final Widget child;
  final bool foldable;
  final double collapsedHeight;

  const KitsuFoldedBody({super.key, required this.child, required this.foldable, this.collapsedHeight = 220});

  @override
  State<KitsuFoldedBody> createState() => _KitsuFoldedBodyState();
}

class _KitsuFoldedBodyState extends State<KitsuFoldedBody> {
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
              tooltip: open ? S.current.Kmp_Show_Less : S.current.Kmp_Show_More,
              icon: Icon(open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down),
            ),
          ),
      ],
    );
  }
}

/// MAL's text link of a section title ("Watch order ›", "12 entries ›", "View All (93) ›"):
/// muted medium text and a chevron, 48 dp high.
class KitsuTextLink extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const KitsuTextLink({super.key, required this.label, required this.onTap});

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

/// Small dark label over a picture (the MAL episode card's badges).
class KitsuPictureBadge extends StatelessWidget {
  final String text;
  final Widget? icon;

  const KitsuPictureBadge({super.key, required this.text, this.icon});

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
const double kitsuMediaCardWidth = 220;
const double kitsuMediaPictureHeight = kitsuMediaCardWidth * 9 / 16;

/// A 16:9 picture; [fallbackUrl] (the cover) dimmed, else a plain block with [number].
class KitsuWidePicture extends StatelessWidget {
  final String? url;
  final String? fallbackUrl;
  final int? number;
  final double width;
  final double height;
  final bool dimmed;

  const KitsuWidePicture({
    super.key,
    required this.url,
    this.fallbackUrl,
    this.number,
    this.width = kitsuMediaCardWidth,
    this.height = kitsuMediaPictureHeight,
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
class KitsuCardRow extends StatelessWidget {
  final int count;
  final IndexedWidgetBuilder itemBuilder;
  final double height;

  const KitsuCardRow({
    super.key,
    required this.count,
    required this.itemBuilder,
    this.height = kitsuMediaPictureHeight + 72,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        height: MediaQuery.textScalerOf(context).scale(height - kitsuMediaPictureHeight) + kitsuMediaPictureHeight,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: kitsuDetailPadding),
          itemCount: count,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: itemBuilder,
        ),
      );
}

/// Pages of [rowsPerPage] rows swiped sideways, a slice of the next page showing (the MAL
/// page's characters grid).
class KitsuRowPages extends StatefulWidget {
  final int length;
  final Widget Function(int index) itemBuilder;
  final double itemHeight;
  final int rowsPerPage;
  final double viewportFraction;

  const KitsuRowPages({
    super.key,
    required this.length,
    required this.itemBuilder,
    required this.itemHeight,
    this.rowsPerPage = 3,
    this.viewportFraction = .79,
  });

  @override
  State<KitsuRowPages> createState() => _KitsuRowPagesState();
}

class _KitsuRowPagesState extends State<KitsuRowPages> {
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
/// it runs and on a failure. Give it a new key to load again. With [initial] (an answer already
/// kept) it shows that at once and loads nothing.
class KitsuLazyLoad<T> extends StatefulWidget {
  final Future<T?> Function() load;
  final Widget Function(BuildContext context, T? value, bool done) builder;
  final T? initial;

  const KitsuLazyLoad({super.key, required this.load, required this.builder, this.initial});

  @override
  State<KitsuLazyLoad<T>> createState() => _KitsuLazyLoadState<T>();
}

class _KitsuLazyLoadState<T> extends State<KitsuLazyLoad<T>> {
  late T? _value = widget.initial;
  late bool _done = widget.initial != null;

  @override
  void initState() {
    super.initState();
    if (_done) return;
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
class KitsuBlockSkeletonBox extends StatelessWidget {
  final double height;

  const KitsuBlockSkeletonBox({super.key, this.height = 120});

  @override
  Widget build(BuildContext context) {
    final color = AppColors.of(context).shimmerBase;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kitsuDetailPadding, vertical: 8),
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
class KitsuDetailInfoRow extends StatelessWidget {
  final String label;
  final String? value;
  final Widget? child;

  const KitsuDetailInfoRow(this.label, this.value, {super.key, this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kitsuDetailPadding + 10, vertical: 5),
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
class KitsuDetailMessage extends StatelessWidget {
  final String text;
  final VoidCallback? onRetry;
  final String? retryLabel;

  const KitsuDetailMessage(this.text, {super.key, this.onRetry, this.retryLabel});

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
class KitsuRingPainter extends CustomPainter {
  final double value;
  final Color color;
  final Color track;
  final double stroke;

  const KitsuRingPainter({required this.value, required this.color, required this.track, required this.stroke});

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
  bool shouldRepaint(KitsuRingPainter old) =>
      old.value != value || old.track != track || old.stroke != stroke || old.color != color;
}

/// Kitsu's approval (0-100) in a ring of [size], [label] inside.
class KitsuScoreRing extends StatelessWidget {
  final int score;
  final Color color;
  final double size;
  final Widget label;

  const KitsuScoreRing({super.key, required this.score, required this.color, required this.label, this.size = 56});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: KitsuRingPainter(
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

/// Small rounded label (the header's type / season / status chips).
class KitsuChipLabel extends StatelessWidget {
  final String text;
  final AppColorRole? role;

  const KitsuChipLabel(this.text, {super.key, this.role});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final r = role;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: r?.container ?? scheme.surfaceContainerHigh.withValues(alpha: .85),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          text,
          style: theme.textTheme.labelSmall?.copyWith(
            color: r?.onContainer ?? scheme.onSurface,
            fontWeight: r == null ? null : FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
