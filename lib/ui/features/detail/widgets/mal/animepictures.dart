import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';
import 'package:mywatchlist/ui/core/widgets/common/image_preview.dart';
import 'package:mywatchlist/ui/core/widgets/loading/shimmercolor.dart';

/// Horizontal strip of official pictures; tapping one opens the fullscreen
/// preview, which flies back to the tile of the picture it was closed on.
class AnimePictures extends StatefulWidget {
  static const double stripHeight = 280;
  static const double _minStripHeight = 200;
  static const double _maxAspectRatio = 4 / 3;
  static const double _horizontalPadding = 15;

  /// Responsive strip height so 4:3 carousel tiles fit inside the screen's
  /// horizontal padding (`_horizontalPadding` on both sides) without clipping
  /// at the default scroll position, while wider screens cap at [stripHeight].
  static double stripHeightFor(double screenWidth) => math
      .min(stripHeight, (screenWidth - _horizontalPadding * 2) * 3 / 4 - 14)
      .clamp(_minStripHeight, stripHeight)
      .toDouble();

  final List<Picture> pictures;
  const AnimePictures({super.key, required this.pictures});

  @override
  State<AnimePictures> createState() => _AnimePicturesState();
}

class _AnimePicturesState extends State<AnimePictures> {
  final Object _heroPrefix = UniqueKey();
  final ScrollController _scrollController = ScrollController();

  /// Keeps a tile's state while its [Hero] moves it in and out of the
  /// placeholder, and locates it for centering.
  final Map<int, GlobalKey> _tileKeys = {};

  /// Picture shown by the preview, null when it is closed.
  int? _previewIndex;

  /// Whether the preview was swiped away from the tile it was opened on.
  bool _swiped = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Object _heroTag(int index) => (_heroPrefix, index);

  void _openPreview(
    int index,
    List<String> urls,
    List<ImageProvider> providers,
  ) {
    // Ignore taps until the previous preview has finished closing.
    if (_previewIndex != null) return;
    // Hides nothing yet: the Hero empties the tile once its flight is on screen.
    setState(() => _previewIndex = index);
    zoomInImageList(
      context,
      urls,
      index,
      [for (var i = 0; i < urls.length; i++) _heroTag(i)],
      providers,
      (page) {
        if (!mounted) return;
        setState(() {
          _previewIndex = page;
          _swiped = true;
        });
        _centerTile(page);
      },
      () {
        if (!mounted) return;
        setState(() {
          _previewIndex = null;
          _swiped = false;
        });
      },
    );
  }

  /// Centers a tile so the closing flight has somewhere to land. The preview
  /// moves one picture at a time, so the next tile is always already built.
  void _centerTile(int index) {
    final tile = _tileKeys[index]?.currentContext?.findRenderObject();
    if (tile == null || !_scrollController.hasClients) return;
    // The strip's own position: the page around it must not scroll.
    unawaited(_scrollController.position.ensureVisible(tile, alignment: 0.5));
  }

  @override
  Widget build(BuildContext context) {
    final height = AnimePictures.stripHeightFor(
      MediaQuery.sizeOf(context).width,
    );
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final urls = [
      for (final picture in widget.pictures)
        if (picture.large case final url? when url.isNotEmpty) url,
    ];
    // Shared by the tiles and the preview's first frame, so it is already cached.
    final providers = [
      for (final url in urls)
        AppImage.provider(
          url,
          logicalHeight: height,
          devicePixelRatio: dpr,
          fit: BoxFit.contain,
        ),
    ];

    return SizedBox(
      height: height + 16,
      child: ListView.separated(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: AnimePictures._horizontalPadding,
          vertical: 8,
        ),
        itemCount: urls.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, index) => _buildTile(index, urls, providers, height),
      ),
    );
  }

  Widget _buildTile(
    int index,
    List<String> urls,
    List<ImageProvider> providers,
    double height,
  ) {
    final tile = ClipRRect(
      key: _tileKeys.putIfAbsent(index, GlobalKey.new),
      borderRadius: BorderRadius.circular(10),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          _PictureThumbnail(provider: providers[index], height: height),
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                splashColor: AppColors.imageSplash,
                highlightColor: AppColors.imageHighlight,
                onTap: () => _openPreview(index, urls, providers),
              ),
            ),
          ),
        ],
      ),
    );
    final previewed = _previewIndex == index;

    return Hero(
      tag: _heroTag(index),
      // Built while the Hero holds this slot: during a flight, and on the
      // tapped tile for as long as the preview is open.
      placeholderBuilder: (_, size, __) => SizedBox.fromSize(
        size: size,
        child: Visibility.maintain(visible: !previewed, child: tile),
      ),
      // A tile reached by swiping has no placeholder, so empty it here. The
      // tapped tile must not be hidden here: that would blank it for a frame
      // before the flight appears.
      child: Visibility.maintain(visible: !(previewed && _swiped), child: tile),
    );
  }
}

/// A picture at the strip's height: portrait ones keep their aspect ratio, wide
/// ones are center-cropped to 4:3. The preview still shows them uncropped.
class _PictureThumbnail extends StatelessWidget {
  static const double _fallbackWidth = 155;

  const _PictureThumbnail({required this.provider, required this.height});

  final ImageProvider provider;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    Widget fallback([Widget? child]) => SizedBox(
      width: _fallbackWidth,
      height: height,
      child: ColoredBox(color: scheme.surfaceContainerHighest, child: child),
    );

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: height * AnimePictures._maxAspectRatio,
      ),
      child: Image(
        image: provider,
        height: height,
        fit: BoxFit.cover,
        frameBuilder: (_, child, frame, wasSynchronouslyLoaded) =>
            wasSynchronouslyLoaded || frame != null
            ? child
            : ShimmerColor(fallback()),
        errorBuilder: (_, __, ___) => fallback(
          Center(
            child: Icon(
              Icons.broken_image_outlined,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
