import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_models.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

/// TMDB's department names in the app's language (unknown ones as TMDB writes them).
String simklDepartmentLabel(String department) => switch (department) {
      'Acting' => S.current.Skpe_Dept_Acting,
      'Directing' => S.current.Skpe_Dept_Directing,
      'Writing' => S.current.Skpe_Dept_Writing,
      'Production' => S.current.Skpe_Dept_Production,
      'Creator' => S.current.Skpe_Dept_Creator,
      'Sound' => S.current.Skpe_Dept_Sound,
      'Camera' => S.current.Skpe_Dept_Camera,
      'Editing' => S.current.Skpe_Dept_Editing,
      'Art' => S.current.Skpe_Dept_Art,
      'Visual Effects' => S.current.Skpe_Dept_Visual_Effects,
      'Costume & Make-Up' => S.current.Skpe_Dept_Costume,
      'Lighting' => S.current.Skpe_Dept_Lighting,
      'Crew' => S.current.Skpe_Dept_Crew,
      _ => department,
    };

/// Final state of a Simkl person or cast section with nothing to show: an empty state
/// ([onRetry] null) or an error with a Retry button (the look of the MAL sections' message).
class SimklPersonMessage extends StatelessWidget {
  final IconData? icon;
  final String message;
  final VoidCallback? onRetry;
  final double height;

  const SimklPersonMessage({super.key, this.icon, required this.message, this.onRetry, this.height = 160});

  factory SimklPersonMessage.error({Key? key, String? message, required VoidCallback onRetry, double height = 160}) =>
      SimklPersonMessage(
        key: key,
        icon: Icons.cloud_off_outlined,
        message: message ?? S.current.Skpe_Load_Failed,
        onRetry: onRetry,
        height: height,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final retry = onRetry;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 36, color: retry != null ? scheme.error : scheme.onSurfaceVariant),
                const SizedBox(height: 10),
              ],
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (retry != null) ...[
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: retry,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(S.current.Skpe_Retry),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A person without a picture: simkl.com's own "guest" silhouette (circle or rounded box).
class SimklPersonPlaceholder extends StatelessWidget {
  final BorderRadius? radius;

  const SimklPersonPlaceholder({super.key, this.radius});

  /// The Simkl app's "no picture" kaomoji (holding a SIMKL sign), like MAL's own.
  static const String asset = 'assets/images/no-picture-kaomoji-simkl.png';

  @override
  Widget build(BuildContext context) {
    // The kaomoji has a white background: the whole shape is white.
    final image = ColoredBox(
      color: Colors.white,
      child: Image.asset(asset, fit: BoxFit.contain, cacheWidth: 256),
    );
    return radius == null
        ? ClipOval(child: SizedBox.expand(child: image))
        : ClipRRect(borderRadius: radius!, child: SizedBox.expand(child: image));
  }
}

/// A title without a poster.
class SimklPosterPlaceholder extends StatelessWidget {
  final bool tv;

  const SimklPosterPlaceholder({super.key, this.tv = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(child: Icon(tv ? Icons.tv_rounded : Icons.movie_outlined, color: scheme.onSurfaceVariant)),
    );
  }
}

/// Loading look of the person page (the MAL person page's skeleton).
class SimklPersonSkeleton extends StatelessWidget {
  const SimklPersonSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    Widget bar(double w, double h, {double radius = 6}) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)),
        );
    return ShimmerColor(
      SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 220,
                child: Center(
                  child: Container(
                    width: 196,
                    height: 196,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: Column(children: [bar(190, 24), const SizedBox(height: 8), bar(110, 16)]),
              ),
              const SizedBox(height: 28),
              bar(120, 20),
              const SizedBox(height: 12),
              bar(double.infinity, 14),
              const SizedBox(height: 8),
              bar(double.infinity, 14),
              const SizedBox(height: 8),
              bar(220, 14),
              const SizedBox(height: 28),
              bar(160, 18),
              const SizedBox(height: 12),
              SizedBox(
                height: 176,
                child: Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          children: [
                            Expanded(
                              child: Container(
                                width: double.infinity,
                                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                            const SizedBox(height: 8),
                            bar(76, 12),
                            const SizedBox(height: 5),
                            bar(54, 10),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Round picture carousel of the header (auto-plays, tap opens the zoomable gallery), like the
/// MAL person page. It owns its page controller and timer.
class SimklPersonGallery extends StatefulWidget {
  final List<String> pictures;
  final String heroPrefix;

  /// True while the header is scrolled away: the auto-play waits.
  final ValueListenable<bool>? paused;

  const SimklPersonGallery({super.key, required this.pictures, this.heroPrefix = 'simkl-person', this.paused});

  @override
  State<SimklPersonGallery> createState() => _SimklPersonGalleryState();
}

class _SimklPersonGalleryState extends State<SimklPersonGallery> {
  final PageController _controller = PageController(viewportFraction: 0.55);
  Timer? _timer;
  int _index = 0;
  int? _previewIndex;

  /// On screen in the current route with tickers on (read in [build]).
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void didUpdateWidget(SimklPersonGallery old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.pictures, widget.pictures)) _restart();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _restart() {
    _timer?.cancel();
    final count = widget.pictures.length;
    if (count <= 1) return;
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !_controller.hasClients || _previewIndex != null) return;
      // Off screen: under another route, in a muted subtree, or scrolled away.
      if (!_visible || (widget.paused?.value ?? false)) return;
      _controller.animateToPage(
        (_index + 1) % count,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    _visible = TickerMode.valuesOf(context).enabled && (ModalRoute.of(context)?.isCurrent ?? true);
    final scheme = Theme.of(context).colorScheme;
    final pictures = widget.pictures;
    if (pictures.isEmpty) {
      return const SizedBox(
        height: 220,
        child: Center(child: SizedBox.square(dimension: 196, child: SimklPersonPlaceholder())),
      );
    }
    final heroTags = [for (var i = 0; i < pictures.length; i++) '${widget.heroPrefix}-$i'];
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final providers = [
      for (final p in pictures)
        AppImage.provider(p, logicalWidth: 196, logicalHeight: 196, devicePixelRatio: dpr, fit: BoxFit.cover),
    ];
    return GestureDetector(
      onTap: () {
        setState(() => _previewIndex = _index);
        zoomInImageList(
          context,
          pictures,
          _index,
          heroTags,
          providers,
          (next) {
            if (!mounted) return;
            setState(() {
              _index = next;
              _previewIndex = next;
            });
            if (_controller.hasClients) _controller.jumpToPage(next);
          },
          () {
            if (mounted) setState(() => _previewIndex = null);
          },
        );
      },
      child: SizedBox(
        height: 220,
        child: PageView.builder(
          controller: _controller,
          itemCount: pictures.length,
          onPageChanged: (i) => _index = i,
          itemBuilder: (context, i) => Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: Opacity(
                  opacity: _previewIndex == i ? 0.0 : 1.0,
                  child: Hero(
                    tag: heroTags[i],
                    placeholderBuilder: (context, size, child) =>
                        _previewIndex == i ? SizedBox.fromSize(size: size) : child,
                    child: ClipOval(
                      child: AppImage(
                        url: pictures[i],
                        width: 196,
                        height: 196,
                        fit: BoxFit.cover,
                        alignment: const Alignment(0, -0.5),
                        placeholderColor: scheme.surfaceContainerHighest,
                        errorWidget: (_) => const SimklPersonPlaceholder(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Section title with its count and optional trailing buttons (the MAL person page's header).
class SimklSectionHeader extends StatelessWidget {
  final String title;
  final int? count;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const SimklSectionHeader({
    super.key,
    required this.title,
    this.count,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 20, 4, 4),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                text: title,
                children: [
                  if (count != null)
                    TextSpan(
                      text: '  ${NumberFormat.decimalPattern().format(count)}',
                      style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                ],
              ),
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (trailing case final t?) t,
        ],
      ),
    );
  }
}

/// The detail line of a credit: year, role, episode count.
String simklCreditSubtitle(SimklTmdbCredit c, {bool withYear = true}) => [
      if (withYear && c.year != null) '${c.year}',
      if (c.roleLine.isNotEmpty) c.roleLine,
      if (c.isTv && (c.episodeCount ?? 0) > 0) S.current.Skpe_Episodes(c.episodeCount!),
    ].join(' · ');

/// A credit as a poster card (grid cells and the "Known for" row): poster, title, year · role.
class SimklCreditGridCard extends StatelessWidget {
  final SimklTmdbCredit credit;
  final VoidCallback onTap;

  const SimklCreditGridCard({super.key, required this.credit, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final subtitle = simklCreditSubtitle(credit);
    return Semantics(
      button: true,
      label: credit.title,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: AppImage(
                  url: credit.posterUrl,
                  width: 96,
                  height: 136,
                  fit: BoxFit.cover,
                  placeholderColor: scheme.surfaceContainerHighest,
                  errorWidget: (_) => SizedBox(width: 96, height: 136, child: SimklPosterPlaceholder(tv: credit.isTv)),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                credit.title,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium,
              ),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A credit as a list card (the MAL voice role card): poster on the left, year badge, title,
/// role and episode count, chevron.
class SimklCreditListCard extends StatelessWidget {
  final SimklTmdbCredit credit;
  final VoidCallback onTap;

  const SimklCreditListCard({super.key, required this.credit, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final detail = simklCreditSubtitle(credit, withYear: false);
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 56,
                  height: 80,
                  child: AppImage(
                    url: credit.posterUrl,
                    width: 56,
                    height: 80,
                    fit: BoxFit.cover,
                    placeholderColor: scheme.surfaceContainerHighest,
                    errorWidget: (_) => SimklPosterPlaceholder(tv: credit.isTv),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        [
                          if (credit.year != null) '${credit.year}',
                          credit.isTv ? S.current.Skpe_Shows : S.current.Skpe_Movies,
                        ].join(' · ').toUpperCase(),
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      credit.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (detail.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// The 60 x 80 portrait of the cast list, rounded like the MAL cast page's.
class SimklCastPicture extends StatelessWidget {
  final String? url;
  final double width;
  final double height;
  final VoidCallback? onTap;
  final String? semanticLabel;

  const SimklCastPicture({
    super.key,
    required this.url,
    this.width = 60,
    this.height = 80,
    this.onTap,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(8);
    final picture = ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        width: width,
        height: height,
        child: url == null
            ? SimklPersonPlaceholder(radius: radius)
            : AppImage(
                url: url,
                width: width,
                height: height,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                placeholderColor: scheme.surfaceContainerHighest,
                semanticLabel: semanticLabel,
                errorWidget: (_) => SimklPersonPlaceholder(radius: radius),
              ),
      ),
    );
    if (onTap == null) return picture;
    return GestureDetector(onTap: onTap, child: picture);
  }
}
