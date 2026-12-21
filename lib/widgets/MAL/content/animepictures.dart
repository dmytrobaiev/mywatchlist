import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

class AnimePictures extends StatefulWidget {
  static const double stripHeight = 280;
  static const double _minStripHeight = 200;
  static const double _maxAspectRatio = 4 / 3;
  static const double _horizontalPadding = 15;
  static const double _fallbackWidth = 155;

  /// Responsive strip height so 4:3 carousel tiles fit inside the screen's
  /// horizontal padding (`_horizontalPadding` on both sides) without clipping
  /// at the default scroll position, while wider screens cap at [stripHeight].
  static double stripHeightFor(double screenWidth) =>
      math.min(stripHeight, (screenWidth - _horizontalPadding * 2) * 3 / 4 - 14)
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
          : _CarouselPictureImage(
              provider: AppImage.provider(
                url,
                logicalHeight: height,
                devicePixelRatio: dpr,
                fit: BoxFit.contain,
              ),
              height: height,
              maxAspectRatio: AnimePictures._maxAspectRatio,
              placeholder: placeholder,
              errorBox: errorBox,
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

/// Renders a carousel picture at its natural aspect ratio when portrait/narrow,
/// and center-crops wide images (such as 16:9) to [maxAspectRatio] (4:3) while
/// leaving the underlying [provider] uncropped for fullscreen preview.
class _CarouselPictureImage extends StatefulWidget {
  final ImageProvider provider;
  final double height;
  final double maxAspectRatio;
  final Widget placeholder;
  final Widget errorBox;

  const _CarouselPictureImage({
    required this.provider,
    required this.height,
    required this.maxAspectRatio,
    required this.placeholder,
    required this.errorBox,
  });

  @override
  State<_CarouselPictureImage> createState() => _CarouselPictureImageState();
}

class _CarouselPictureImageState extends State<_CarouselPictureImage> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  double? _aspectRatio;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(_CarouselPictureImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider) {
      _aspectRatio = null;
      _resolve();
    }
  }

  void _resolve() {
    final nextStream = widget.provider.resolve(createLocalImageConfiguration(context));
    if (nextStream.key == _stream?.key) return;
    _detach();
    _stream = nextStream;
    _listener = ImageStreamListener(
      (info, _) {
        final h = info.image.height;
        if (h <= 0) return;
        final ratio = info.image.width / h;
        if (_aspectRatio != ratio && mounted) {
          setState(() => _aspectRatio = ratio);
        }
      },
      onError: (_, __) {},
    );
    _stream!.addListener(_listener!);
  }

  void _detach() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ratio = _aspectRatio;
    final cropWide = ratio != null && ratio > widget.maxAspectRatio + 0.01;
    final width = cropWide ? widget.height * widget.maxAspectRatio : null;
    return Image(
      image: widget.provider,
      width: width,
      height: widget.height,
      fit: cropWide ? BoxFit.cover : BoxFit.fitHeight,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return widget.placeholder;
      },
      errorBuilder: (_, __, ___) => widget.errorBox,
    );
  }
}
