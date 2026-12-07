import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

Widget loadingCardList({
  double? containerHeight,
  double height = 150.0,
  double width = 100.0,
  Axis axis = Axis.horizontal,
  int itemCount = 6,
  EdgeInsetsGeometry listPadding = EdgeInsets.zero,
  bool showTextLines = true,
}) {
  return ShimmerColor(
    SizedBox(
      height: containerHeight,
      child: ListView.builder(
        scrollDirection: axis,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: itemCount,
        padding: listPadding,
        itemBuilder: (context, index) => LoadingCard(
          height: height,
          width: width,
          showTextLines: showTextLines,
        ),
      ),
    ),
  );
}

class LoadingCard extends StatelessWidget {
  final double height;
  final double width;
  final bool showTextLines;

  // ignore: use_super_parameters
  const LoadingCard({
    Key? key,
    this.height = 150.0,
    this.width = 100.0,
    this.showTextLines = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final base = AppColors.of(context).shimmerBase;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: SizedBox(
        width: width,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hasBoundedHeight = constraints.hasBoundedHeight;
            final showLines = showTextLines &&
                (!hasBoundedHeight || constraints.maxHeight >= 92);
            final cover = Container(
              width: width,
              height: hasBoundedHeight ? null : height,
              decoration: BoxDecoration(
                color: base,
                borderRadius: BorderRadius.circular(12),
              ),
            );
            return Column(
              mainAxisAlignment: MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasBoundedHeight) Expanded(child: cover) else cover,
                if (showLines) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: width * 0.85,
                    height: 11,
                    decoration: BoxDecoration(
                      color: base,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    width: width * 0.52,
                    height: 10,
                    decoration: BoxDecoration(
                      color: base,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 4),
                ] else
                  const SizedBox(height: 8),
              ],
            );
          },
        ),
      ),
    );
  }
}
