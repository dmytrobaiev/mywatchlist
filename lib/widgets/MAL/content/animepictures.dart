import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

class AnimePictures extends StatefulWidget {
  static const double stripHeight = 220;
  static const double _minStripHeight = 160;
  static const double _horizontalPadding = 15;
  static const double _fallbackWidth = 155;

  /// Responsive strip height so 16:9 landscape pictures fit inside the screen's
  /// horizontal padding (`_horizontalPadding` on both sides) without clipping
  /// at the default scroll position, while wider screens cap at [stripHeight].
  static double stripHeightFor(double screenWidth) =>
      math.min(stripHeight, (screenWidth - _horizontalPadding * 2) * 9 / 16)
          .clamp(_minStripHeight, stripHeight)
          .toDouble();

  final List<Picture> pictures;
  const AnimePictures({super.key, required this.pictures});

  @override
  State<AnimePictures> createState() => _AnimePicturesState();
}

class _AnimePicturesState extends State<AnimePictures> {
  late final Object _heroPrefix = UniqueKey();

  @override
  Widget build(BuildContext context) {
    final pictures = widget.pictures;
    final scheme = Theme.of(context).colorScheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final height = AnimePictures.stripHeightFor(MediaQuery.sizeOf(context).width);
    final radius = BorderRadius.circular(10);

    final urls = <String>[];
    final heroTags = <Object>[];
    final placeholderProviders = <ImageProvider>[];
    final indexMap = <int, int>{};
    for (var i = 0; i < pictures.length; i++) {
      final url = pictures[i].large;
      if (url != null && url.isNotEmpty) {
        final idx = urls.length;
        indexMap[i] = idx;
        urls.add(url);
        heroTags.add('anime-picture-$_heroPrefix-$idx');
        placeholderProviders.add(
          AppImage.provider(
            url,
            logicalHeight: height,
            devicePixelRatio: dpr,
            fit: BoxFit.contain,
          ),
        );
      }
    }

    Widget pictureTile(int index) {
      final url = pictures[index].large;
      final urlIndex = indexMap[index];
      final placeholder = SizedBox(
        width: AnimePictures._fallbackWidth,
        height: height,
        child: ShimmerColor(
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: radius,
            ),
          ),
        ),
      );
      final errorBox = SizedBox(
        width: AnimePictures._fallbackWidth,
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: radius,
          ),
          child: Center(
            child: Icon(
              Icons.broken_image_outlined,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      );

      final Widget content = (url == null || url.isEmpty)
          ? errorBox
          : Image(
              image: AppImage.provider(
                url,
                logicalHeight: height,
                devicePixelRatio: dpr,
                fit: BoxFit.contain,
              ),
              height: height,
              fit: BoxFit.fitHeight,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (wasSynchronouslyLoaded || frame != null) return child;
                return placeholder;
              },
              errorBuilder: (_, __, ___) => errorBox,
            );

      final tile = ClipRRect(
        borderRadius: radius,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: urlIndex == null
                ? null
                : () => zoomInImageList(
                      context,
                      urls,
                      urlIndex,
                      heroTags,
                      placeholderProviders,
                    ),
            child: content,
          ),
        ),
      );
      if (urlIndex == null) return tile;
      return Hero(tag: heroTags[urlIndex], child: tile);
    }

    return SizedBox(
      height: height + 16,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: pictures.length,
        padding: const EdgeInsets.symmetric(
          horizontal: AnimePictures._horizontalPadding,
          vertical: 8,
        ),
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) => pictureTile(index),
      ),
    );
  }
}
