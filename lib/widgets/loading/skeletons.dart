import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

/// Unified skeleton primitives and presets built on the shared [ShimmerClock].
///
/// Rules for 120 Hz fluidity and visual fidelity:
/// - Every preset applies a **single** [ShimmerColor] at the section/list boundary
///   (never one `ShaderMaskLayer` per list item).
/// - Every bone reads `AppColors.of(context).shimmerBase` (never `onSurface`,
///   `dividerColor`, or `scaffoldBackgroundColor`).
/// - Never wrap an opaque [Card] or [Material] inside [ShimmerColor] (because
///   `BlendMode.srcIn` floods opaque backgrounds into solid slabs); instead, place
///   [ShimmerColor] *inside* cards or wrap transparent containers.

/// Rounded rectangular skeleton bone.
class SkeletonBox extends StatelessWidget {
  final double? width;
  final double? height;
  final double radius;

  const SkeletonBox({
    super.key,
    this.width,
    this.height,
    this.radius = 8,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.of(context).shimmerBase,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Single-line text skeleton bone.
class SkeletonLine extends StatelessWidget {
  final double width;
  final double height;

  const SkeletonLine({
    super.key,
    this.width = double.infinity,
    this.height = 14,
  });

  @override
  Widget build(BuildContext context) =>
      SkeletonBox(width: width, height: height, radius: 4);
}

/// Circular avatar / icon skeleton bone.
class SkeletonCircle extends StatelessWidget {
  final double size;

  const SkeletonCircle({super.key, required this.size});

  @override
  Widget build(BuildContext context) =>
      SkeletonBox(width: size, height: size, radius: size / 2);
}

/// Rounded chip / pill skeleton bone.
class SkeletonPill extends StatelessWidget {
  final double width;
  final double height;

  const SkeletonPill({super.key, required this.width, this.height = 22});

  @override
  Widget build(BuildContext context) =>
      SkeletonBox(width: width, height: height, radius: height / 2);
}

/// Natural multi-line paragraph skeleton (e.g. synopses, bios, descriptions).
class SkeletonParagraph extends StatelessWidget {
  final int lines;
  final EdgeInsetsGeometry padding;

  const SkeletonParagraph({
    super.key,
    this.lines = 4,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
  });

  static const List<double> _widthFactors = [1.0, 0.94, 0.88, 0.62, 0.96, 0.78];

  @override
  Widget build(BuildContext context) {
    return ShimmerColor(
      Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < lines; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              FractionallySizedBox(
                widthFactor: _widthFactors[i % _widthFactors.length],
                child: const SkeletonLine(height: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 10-bar score distribution skeleton matching `ScoreBars` (scores 1–10).
class SkeletonScoreBars extends StatelessWidget {
  final double maxBarHeight;

  const SkeletonScoreBars({super.key, this.maxBarHeight = 140});

  static const List<double> _ratios = [
    0.16,
    0.10,
    0.12,
    0.18,
    0.28,
    0.44,
    0.68,
    0.92,
    0.78,
    0.58,
  ];

  @override
  Widget build(BuildContext context) {
    return ShimmerColor(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: SizedBox(
          height: maxBarHeight + 28,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < _ratios.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        SkeletonBox(
                          width: double.infinity,
                          height: maxBarHeight * _ratios[i],
                          radius: 5,
                        ),
                        const SizedBox(height: 8),
                        const SkeletonLine(width: 14, height: 10),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal carousel skeleton with cover + title/meta bones (one [ShimmerColor]).
class SkeletonMediaRow extends StatelessWidget {
  final int itemCount;
  final double height;
  final double cardWidth;
  final bool showMeta;
  final EdgeInsetsGeometry padding;

  const SkeletonMediaRow({
    super.key,
    this.itemCount = 5,
    this.height = 220,
    this.cardWidth = 120,
    this.showMeta = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  @override
  Widget build(BuildContext context) {
    final textReserve = showMeta ? 42.0 : 24.0;
    final coverHeight = (height - textReserve).clamp(60.0, height);
    return ShimmerColor(
      SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: padding,
          itemCount: itemCount,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, __) => SizedBox(
            width: cardWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: cardWidth, height: coverHeight, radius: 12),
                const SizedBox(height: 8),
                SkeletonLine(width: cardWidth * 0.88, height: 12),
                if (showMeta) ...[
                  const SizedBox(height: 6),
                  SkeletonLine(width: cardWidth * 0.56, height: 10),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal Interest Stack card skeleton (cover stack on left + text column on right).
class SkeletonStackRow extends StatelessWidget {
  final int itemCount;
  final double width;
  final double height;
  final EdgeInsetsGeometry padding;

  const SkeletonStackRow({
    super.key,
    this.itemCount = 3,
    this.width = 310,
    this.height = 210,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  @override
  Widget build(BuildContext context) {
    return ShimmerColor(
      SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: padding,
          itemCount: itemCount,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, __) => SizedBox(
            width: width,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 108, height: height - 24, radius: 10),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(height: 4),
                        SkeletonLine(height: 16),
                        SizedBox(height: 6),
                        SkeletonLine(width: 110, height: 16),
                        SizedBox(height: 10),
                        SkeletonLine(width: 85, height: 12),
                        SizedBox(height: 14),
                        SkeletonLine(height: 12),
                        SizedBox(height: 6),
                        SkeletonLine(width: 130, height: 12),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Vertical list skeleton for media rows (Search, Seasonal list, Weekly list).
class SkeletonMediaList extends StatelessWidget {
  final int itemCount;
  final bool compact;
  final EdgeInsetsGeometry padding;
  final bool shrinkWrap;

  const SkeletonMediaList({
    super.key,
    this.itemCount = 7,
    this.compact = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    this.shrinkWrap = false,
  });

  @override
  Widget build(BuildContext context) {
    final coverW = compact ? 56.0 : 78.0;
    final coverH = compact ? 80.0 : 112.0;
    return ShimmerColor(
      ListView.separated(
        shrinkWrap: shrinkWrap,
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        itemCount: itemCount,
        separatorBuilder: (_, __) => const SizedBox(height: 14),
        itemBuilder: (_, __) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonBox(width: coverW, height: coverH, radius: 8),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  const SkeletonLine(width: 82, height: 12),
                  const SizedBox(height: 8),
                  const SkeletonLine(height: 16),
                  const SizedBox(height: 6),
                  const SkeletonLine(width: 150, height: 15),
                  if (!compact) ...[
                    const SizedBox(height: 10),
                    const SkeletonLine(width: 120, height: 12),
                    const SizedBox(height: 10),
                    const Row(
                      children: [
                        SkeletonPill(width: 58, height: 20),
                        SizedBox(width: 6),
                        SkeletonPill(width: 68, height: 20),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grid skeleton matching poster cards (Search grid, Seasonal grid, Weekly grid).
class SkeletonMediaGrid extends StatelessWidget {
  final int itemCount;
  final int crossAxisCount;
  final double childAspectRatio;
  final EdgeInsetsGeometry padding;
  final bool shrinkWrap;

  const SkeletonMediaGrid({
    super.key,
    this.itemCount = 9,
    this.crossAxisCount = 3,
    this.childAspectRatio = 0.62,
    this.padding = const EdgeInsets.all(12),
    this.shrinkWrap = false,
  });

  @override
  Widget build(BuildContext context) {
    return ShimmerColor(
      GridView.builder(
        shrinkWrap: shrinkWrap,
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: crossAxisCount,
          crossAxisSpacing: 10,
          mainAxisSpacing: 12,
          childAspectRatio: childAspectRatio,
        ),
        itemCount: itemCount,
        itemBuilder: (_, __) => const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: SkeletonBox(width: double.infinity, radius: 10)),
            SizedBox(height: 6),
            SkeletonLine(height: 12),
            SizedBox(height: 4),
            SkeletonLine(width: 64, height: 10),
          ],
        ),
      ),
    );
  }
}

/// Cast & Staff list skeleton (character left + voice actor right) using 1 [ShimmerColor].
class SkeletonCastList extends StatelessWidget {
  final int itemCount;
  final bool showVoiceActor;

  const SkeletonCastList({
    super.key,
    this.itemCount = 8,
    this.showVoiceActor = true,
  });

  @override
  Widget build(BuildContext context) {
    return ShimmerColor(
      ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        itemCount: itemCount,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, __) => Row(
          children: [
            const SkeletonBox(width: 60, height: 80, radius: 8),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonLine(width: 110, height: 14),
                  SizedBox(height: 8),
                  SkeletonLine(width: 64, height: 12),
                ],
              ),
            ),
            if (showVoiceActor) ...[
              const SizedBox(width: 8),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SkeletonLine(width: 104, height: 14),
                    SizedBox(height: 8),
                    SkeletonLine(width: 62, height: 12),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              const SkeletonBox(width: 60, height: 80, radius: 8),
            ],
          ],
        ),
      ),
    );
  }
}

/// Weekly calendar skeleton with day headers and airing rows (single [ShimmerColor]).
class SkeletonCalendar extends StatelessWidget {
  final int days;
  final int rowsPerDay;

  const SkeletonCalendar({
    super.key,
    this.days = 2,
    this.rowsPerDay = 3,
  });

  @override
  Widget build(BuildContext context) {
    return ShimmerColor(
      ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          for (var d = 0; d < days; d++) ...[
            if (d > 0) const SizedBox(height: 20),
            const SkeletonLine(width: 132, height: 16),
            const SizedBox(height: 12),
            for (var r = 0; r < rowsPerDay; r++) ...[
              if (r > 0) const SizedBox(height: 12),
              const Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SkeletonBox(width: 60, height: 84, radius: 10),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonLine(height: 15),
                        SizedBox(height: 8),
                        Row(
                          children: [
                            SkeletonPill(width: 64, height: 20),
                            SizedBox(width: 8),
                            SkeletonLine(width: 78, height: 12),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Studios directory grid skeleton (single [ShimmerColor]).
class SkeletonStudiosGrid extends StatelessWidget {
  final int itemCount;
  final int crossAxisCount;

  const SkeletonStudiosGrid({
    super.key,
    this.itemCount = 9,
    this.crossAxisCount = 3,
  });

  @override
  Widget build(BuildContext context) {
    return ShimmerColor(
      GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: crossAxisCount,
          crossAxisSpacing: 12,
          mainAxisSpacing: 14,
          childAspectRatio: 0.78,
        ),
        itemCount: itemCount,
        itemBuilder: (_, __) => const Column(
          children: [
            Expanded(child: SkeletonBox(width: double.infinity, radius: 14)),
            SizedBox(height: 8),
            SkeletonLine(width: 80, height: 13),
            SizedBox(height: 4),
            SkeletonLine(width: 52, height: 11),
          ],
        ),
      ),
    );
  }
}

/// Detail/profile screen skeleton (portrait/square hero header + title + tabs + body).
class SkeletonDetailPage extends StatelessWidget {
  final bool hasTabs;
  final double heroWidth;
  final double heroHeight;
  final bool centeredHero;

  const SkeletonDetailPage({
    super.key,
    this.hasTabs = true,
    this.heroWidth = 132,
    this.heroHeight = 186,
    this.centeredHero = false,
  });

  @override
  Widget build(BuildContext context) {
    return ShimmerColor(
      SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (centeredHero) ...[
              Center(child: SkeletonBox(width: heroWidth, height: heroHeight, radius: 14)),
              const SizedBox(height: 16),
              const Center(child: SkeletonLine(width: 190, height: 22)),
              const SizedBox(height: 8),
              const Center(child: SkeletonLine(width: 120, height: 14)),
              const SizedBox(height: 12),
              const Center(child: SkeletonPill(width: 96, height: 26)),
            ] else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: heroWidth, height: heroHeight, radius: 12),
                  const SizedBox(width: 16),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(height: 4),
                        SkeletonLine(height: 20),
                        SizedBox(height: 8),
                        SkeletonLine(width: 130, height: 20),
                        SizedBox(height: 12),
                        SkeletonLine(width: 100, height: 14),
                        SizedBox(height: 12),
                        Row(
                          children: [
                            SkeletonPill(width: 68, height: 24),
                            SizedBox(width: 8),
                            SkeletonPill(width: 74, height: 24),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            if (hasTabs) ...[
              const SizedBox(height: 22),
              const Row(
                children: [
                  SkeletonLine(width: 64, height: 15),
                  SizedBox(width: 24),
                  SkeletonLine(width: 76, height: 15),
                  SizedBox(width: 24),
                  SkeletonLine(width: 68, height: 15),
                ],
              ),
            ],
            const SizedBox(height: 20),
            const SkeletonLine(height: 13),
            const SizedBox(height: 8),
            const SkeletonLine(height: 13),
            const SizedBox(height: 8),
            const FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: 0.85,
              child: SkeletonLine(height: 13),
            ),
            const SizedBox(height: 8),
            const FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: 0.6,
              child: SkeletonLine(height: 13),
            ),
            const SizedBox(height: 22),
            const Row(
              children: [
                SkeletonBox(width: 72, height: 104, radius: 8),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonLine(height: 15),
                      SizedBox(height: 8),
                      SkeletonLine(width: 110, height: 13),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Vertical Interest Stack list skeleton (used by `InterestStacksAllBody`).
class SkeletonStackList extends StatelessWidget {
  final int itemCount;

  const SkeletonStackList({super.key, this.itemCount = 5});

  @override
  Widget build(BuildContext context) {
    return ShimmerColor(
      ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        itemCount: itemCount,
        separatorBuilder: (_, __) => const SizedBox(height: 16),
        itemBuilder: (_, __) => const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonBox(width: 100, height: 150, radius: 10),
            SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: 4),
                  SkeletonLine(height: 17),
                  SizedBox(height: 6),
                  SkeletonLine(width: 140, height: 17),
                  SizedBox(height: 10),
                  SkeletonLine(width: 96, height: 13),
                  SizedBox(height: 14),
                  SkeletonLine(height: 12),
                  SizedBox(height: 6),
                  SkeletonLine(width: 160, height: 12),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Vertical Recommendation pair list skeleton (used by `ContentFullRecommendation`).
class SkeletonRecommendationList extends StatelessWidget {
  final int itemCount;

  const SkeletonRecommendationList({super.key, this.itemCount = 4});

  @override
  Widget build(BuildContext context) {
    return ShimmerColor(
      ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        itemCount: itemCount,
        separatorBuilder: (_, __) => const SizedBox(height: 18),
        itemBuilder: (_, __) => const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SkeletonBox(width: 76, height: 108, radius: 8),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonLine(height: 16),
                      SizedBox(height: 8),
                      SkeletonLine(width: 120, height: 13),
                      SizedBox(height: 10),
                      SkeletonPill(width: 72, height: 22),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: 10),
            SkeletonLine(height: 12),
            SizedBox(height: 6),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: 0.72,
              child: SkeletonLine(height: 12),
            ),
          ],
        ),
      ),
    );
  }
}
