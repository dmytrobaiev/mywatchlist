import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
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
  static const double _separatorWidth = 10;

  late final Object _heroPrefix = UniqueKey();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _listKey = GlobalKey();
  late List<GlobalKey> _tileKeys = [
    for (var i = 0; i < widget.pictures.length; i++) GlobalKey(),
  ];
  final Map<int, double> _tileWidths = {};
  int _centerSeq = 0;
  int? _previewPicIndex;

  @override
  void didUpdateWidget(AnimePictures oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pictures.length != widget.pictures.length) {
      _tileKeys = [
        for (var i = 0; i < widget.pictures.length; i++) GlobalKey(),
      ];
      _tileWidths.clear();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _centerPicture(int picIndex, double height) {
    if (!mounted || !_scrollController.hasClients) return;
    if (picIndex < 0 || picIndex >= _tileKeys.length) return;
    final seq = ++_centerSeq;
    final listObj = _listKey.currentContext?.findRenderObject();
    if (listObj is! RenderBox || !listObj.hasSize) return;
    final viewportW = listObj.size.width;
    final maxExtent = _scrollController.position.maxScrollExtent;

    bool jumpToMountedTile() {
      final ctx = _tileKeys[picIndex].currentContext;
      if (ctx == null || !ctx.mounted) return false;
      final tileObj = ctx.findRenderObject();
      if (tileObj is! RenderBox || !tileObj.hasSize) return false;
      final topLeft = tileObj.localToGlobal(Offset.zero, ancestor: listObj);
      final centerInScroll =
          _scrollController.offset + topLeft.dx + tileObj.size.width / 2;
      final target = (centerInScroll - viewportW / 2).clamp(0.0, maxExtent);
      _scrollController.jumpTo(target);
      return true;
    }

    if (jumpToMountedTile()) return;

    // Tile is currently off-screen: estimate its scroll center to mount it, then
    // refine with its exact RenderBox center on the next frame so the tile (and
    // its Hero) sits dead-center in the carousel before close/drag-dismiss.
    final fallbackW = height * 0.72;
    var left = AnimePictures._horizontalPadding;
    for (var i = 0; i < picIndex; i++) {
      left += (_tileWidths[i] ?? fallbackW) + _separatorWidth;
    }
    final selfW = _tileWidths[picIndex] ?? fallbackW;
    final estimated = (left + selfW / 2 - viewportW / 2).clamp(0.0, maxExtent);
    _scrollController.jumpTo(estimated);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients || _centerSeq != seq) return;
      jumpToMountedTile();
    });
  }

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
    final urlToPicIndex = <int, int>{};
    for (var i = 0; i < pictures.length; i++) {
      final url = pictures[i].large;
      if (url != null && url.isNotEmpty) {
        final idx = urls.length;
        indexMap[i] = idx;
        urlToPicIndex[idx] = i;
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
              onWidthResolved: (w) => _tileWidths[index] = w,
            );

      final tile = ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            content,
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  splashColor: AppColors.imageSplash,
                  highlightColor: AppColors.imageHighlight,
                  onTap: urlIndex == null
                      ? null
                      : () {
                          setState(() => _previewPicIndex = index);
                          zoomInImageList(
                            context,
                            urls,
                            urlIndex,
                            heroTags,
                            placeholderProviders,
                            (nextUrlIdx) {
                              final picIdx = urlToPicIndex[nextUrlIdx];
                              if (picIdx != null) {
                                if (mounted) {
                                  setState(() => _previewPicIndex = picIdx);
                                }
                                _centerPicture(picIdx, height);
                              }
                            },
                            () {
                              if (mounted) {
                                setState(() => _previewPicIndex = null);
                              }
                            },
                          );
                        },
                ),
              ),
            ),
          ],
        ),
      );
      final isPreviewed = _previewPicIndex == index;
      final wrapped = urlIndex == null
          ? tile
          : Opacity(
              opacity: isPreviewed ? 0.0 : 1.0,
              child: Hero(
                tag: heroTags[urlIndex],
                // Keep the opening tile visible once the user swipes away from it,
                // while hiding whichever tile is currently active in the preview.
                placeholderBuilder: (context, heroSize, child) =>
                    _previewPicIndex == index
                        ? SizedBox.fromSize(size: heroSize)
                        : child,
                child: tile,
              ),
            );
      return KeyedSubtree(
        key: _tileKeys[index],
        child: wrapped,
      );
    }

    return SizedBox(
      key: _listKey,
      height: height + 16,
      child: ListView.separated(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        itemCount: pictures.length,
        padding: const EdgeInsets.symmetric(
          horizontal: AnimePictures._horizontalPadding,
          vertical: 8,
        ),
        separatorBuilder: (_, __) => const SizedBox(width: _separatorWidth),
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
  final ValueChanged<double>? onWidthResolved;

  const _CarouselPictureImage({
    required this.provider,
    required this.height,
    required this.maxAspectRatio,
    required this.placeholder,
    required this.errorBox,
    this.onWidthResolved,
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
        final resolvedWidth =
            widget.height * math.min(ratio, widget.maxAspectRatio);
        widget.onWidthResolved?.call(resolvedWidth);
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
