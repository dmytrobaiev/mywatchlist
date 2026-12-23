import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/common/app_popup_menu.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/utils/gallery_saver.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:photo_view/photo_view.dart';
import 'package:share_plus/share_plus.dart';

/// True when [url] is a valid `http` or `https` URL with a non-empty host.
bool _isHttpUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

/// Provider for the viewer: cached on disk, decoded no larger than twice the screen (enough
/// detail to zoom, never a 4000 px banner decoded at full size).
ImageProvider _viewerImage(BuildContext context, String url) {
  // Avatars with a bundled picture open the viewer too.
  if (!_isHttpUrl(url)) return AssetImage(url);
  final media = MediaQuery.of(context);
  return AppImage.provider(
    url,
    logicalWidth: media.size.width * 2,
    logicalHeight: media.size.height * 2,
    devicePixelRatio: media.devicePixelRatio,
    fit: BoxFit.contain,
  );
}

/// Wraps any previewable image with a state-owned [UniqueKey] [Hero] tag so
/// opening [zoomInImage] always plays a smooth Hero transition (using the
/// already-warm cached image as placeholder) without colliding across
/// duplicate cards or losing its tag across rebuilds.
class PreviewableImageHero extends StatefulWidget {
  final String? url;
  final String? placeholderUrl;
  final bool showButtons;
  final BoxFit placeholderFit;
  final Size? placeholderSize;
  final ImageProvider? placeholderProvider;
  final bool enableHero;
  final Widget Function(
    BuildContext context,
    Object heroTag,
    VoidCallback? openPreview,
  )? builder;
  final Widget? child;
  final bool openOnLongPress;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final HitTestBehavior? behavior;

  const PreviewableImageHero({
    super.key,
    required this.url,
    this.placeholderUrl,
    this.showButtons = true,
    this.placeholderFit = BoxFit.cover,
    this.placeholderSize,
    this.placeholderProvider,
    this.enableHero = true,
    this.builder,
    this.child,
    this.openOnLongPress = false,
    this.onTap,
    this.onLongPress,
    this.behavior,
  }) : assert(builder != null || child != null);

  @override
  State<PreviewableImageHero> createState() => _PreviewableImageHeroState();
}

class _PreviewableImageHeroState extends State<PreviewableImageHero> {
  late final Object _heroTag = UniqueKey();

  void _openPreview(BuildContext context) {
    final url = widget.url;
    if (url == null || url.trim().isEmpty) return;
    ImageProvider? placeholder = widget.placeholderProvider;
    if (placeholder == null) {
      final pUrl = (widget.placeholderUrl ?? url).trim();
      if (_isHttpUrl(pUrl)) {
        final size = widget.placeholderSize ?? context.size;
        final w = (size != null && size.width > 0) ? size.width : null;
        final h = (size != null && size.height > 0) ? size.height : null;
        placeholder = AppImage.provider(
          pUrl,
          logicalWidth: w,
          logicalHeight: h,
          devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
          fit: widget.placeholderFit,
        );
      } else if (pUrl.isNotEmpty) {
        placeholder = AssetImage(pUrl);
      }
    }
    zoomInImage(
      context,
      url,
      widget.showButtons,
      widget.enableHero ? _heroTag : null,
      placeholder,
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasUrl = widget.url != null && widget.url!.trim().isNotEmpty;
    final open = hasUrl ? () => _openPreview(context) : null;
    if (widget.builder != null) {
      return widget.builder!(context, _heroTag, open);
    }
    Widget content = widget.child!;
    if (hasUrl && widget.enableHero) {
      content = Hero(tag: _heroTag, child: content);
    }
    return GestureDetector(
      behavior: widget.behavior,
      onTap: widget.openOnLongPress ? widget.onTap : (open ?? widget.onTap),
      onLongPress: widget.openOnLongPress
          ? (widget.onLongPress ?? open)
          : widget.onLongPress,
      child: content,
    );
  }
}

void zoomInImage(
  BuildContext context,
  String url, [
  bool showButtons = true,
  Object? heroTag,
  ImageProvider? placeholderProvider,
]) {
  if (url.trim().isEmpty) return;
  unawaited(
    Navigator.of(context, rootNavigator: true).push<void>(
      _imagePreviewRoute(
        hasHero: heroTag != null,
        builder: (_) => _ImagePreviewViewer(
          urlList: [url],
          initialIndex: 0,
          heroTags: heroTag == null ? null : [heroTag],
          placeholderProviders:
              placeholderProvider == null ? null : [placeholderProvider],
          showButtons: showButtons,
        ),
      ),
    ),
  );
}

/// Computes the damped vertical offset for picture drag-to-dismiss:
/// sensitivity starts ~1:1 near zero and smoothly decreases the further you drag.
@visibleForTesting
double previewDampedDragOffset(double rawY, double viewportHeight) {
  if (rawY == 0.0 || viewportHeight <= 0.0) return 0.0;
  final maxVisual = viewportHeight * 0.36;
  final k = viewportHeight * 0.38;
  return rawY.sign * maxVisual * (1.0 - exp(-rawY.abs() / k));
}

/// Computes the picture's scale during drag-to-dismiss: shrinks smoothly as
/// drag distance grows, with a hard 70% (`0.70`) minimum size limit.
@visibleForTesting
double previewDragScale(double rawAbs, double viewportHeight) {
  if (rawAbs <= 0.0 || viewportHeight <= 0.0) return 1.0;
  final k = viewportHeight * 0.32;
  final shrink = 0.30 * (1.0 - exp(-rawAbs / k));
  return (1.0 - shrink).clamp(0.70, 1.0);
}

void zoomInImageList(
  BuildContext context,
  List<String> urlList, [
  int index = 0,
  List<Object?>? heroTags,
  List<ImageProvider?>? placeholderProviders,
  ValueChanged<int>? onPageChanged,
  VoidCallback? onClosed,
]) {
  if (urlList.isEmpty) return;
  final initialIndex = index.clamp(0, urlList.length - 1);
  final hasHero = heroTags != null &&
      initialIndex < heroTags.length &&
      heroTags[initialIndex] != null;
  final route = _imagePreviewRoute(
    hasHero: hasHero,
    builder: (_) => _ImagePreviewViewer(
      urlList: urlList,
      initialIndex: initialIndex,
      heroTags: heroTags,
      placeholderProviders: placeholderProviders,
      showButtons: true,
      onPageChanged: onPageChanged,
    ),
  );
  if (onClosed != null) {
    unawaited(route.completed.whenComplete(onClosed));
  }
  unawaited(Navigator.of(context, rootNavigator: true).push<void>(route));
}

PageRouteBuilder<void> _imagePreviewRoute({
  required bool hasHero,
  required WidgetBuilder builder,
}) {
  return PageRouteBuilder<void>(
    opaque: false,
    barrierDismissible: true,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 260),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (context, _, __) => builder(context),
    transitionsBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      if (hasHero) {
        return FadeTransition(opacity: curved, child: child);
      }
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

enum _PreviewAction { share, save, openInBrowser }

class _ImagePreviewViewer extends StatefulWidget {
  final List<String> urlList;
  final int initialIndex;
  final List<Object?>? heroTags;
  final List<ImageProvider?>? placeholderProviders;
  final bool showButtons;
  final ValueChanged<int>? onPageChanged;

  const _ImagePreviewViewer({
    required this.urlList,
    required this.initialIndex,
    this.heroTags,
    this.placeholderProviders,
    this.showButtons = true,
    this.onPageChanged,
  });

  @override
  State<_ImagePreviewViewer> createState() => _ImagePreviewViewerState();
}

enum _DragAxis { none, horizontal, vertical }

class _ImagePreviewViewerState extends State<_ImagePreviewViewer>
    with SingleTickerProviderStateMixin {
  late final PageController _pageController;
  late int _index;
  bool _showChrome = true;
  final Set<int> _activePointers = <int>{};
  bool _currentPageZoomed = false;

  int? _dragPointer;
  Offset? _dragStartPos;
  VelocityTracker? _velocityTracker;
  _DragAxis _dragAxis = _DragAxis.none;
  double _rawDragY = 0.0;
  double _dragOffsetY = 0.0;
  double _dragScale = 1.0;
  bool _draggingVertically = false;
  bool _dismissingByDrag = false;

  late final AnimationController _dragAnimController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..addListener(_onDragAnimTick);
  double _animStartY = 0.0;
  double _animStartScale = 1.0;

  bool get _multiTouch => _activePointers.length >= 2;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _dragAnimController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _onDragAnimTick() {
    final t = Curves.easeOutCubic.transform(_dragAnimController.value);
    setState(() {
      _dragOffsetY = _animStartY * (1.0 - t);
      _dragScale = _animStartScale + (1.0 - _animStartScale) * t;
    });
  }

  void _snapBackVerticalDrag() {
    _rawDragY = 0.0;
    if (_dragOffsetY.abs() < 0.5 && (1.0 - _dragScale).abs() < 0.002) {
      setState(() {
        _dragOffsetY = 0.0;
        _dragScale = 1.0;
        _draggingVertically = false;
      });
      return;
    }
    _animStartY = _dragOffsetY;
    _animStartScale = _dragScale;
    _dragAnimController.forward(from: 0.0).whenComplete(() {
      if (mounted) {
        setState(() {
          _dragOffsetY = 0.0;
          _dragScale = 1.0;
          _draggingVertically = false;
        });
      }
    });
  }

  void _dismissWithDrag() {
    // Freeze the image at its exact release offset & scale and pop immediately
    // so Flutter's Hero/route transition animates straight from the release point.
    setState(() {
      _dismissingByDrag = true;
      _draggingVertically = false;
    });
    Navigator.of(context).pop();
  }

  void _updateVerticalDrag(double rawY) {
    final screenH = MediaQuery.sizeOf(context).height;
    _rawDragY = rawY;
    setState(() {
      _draggingVertically = true;
      _dragOffsetY = previewDampedDragOffset(rawY, screenH);
      _dragScale = previewDragScale(rawY.abs(), screenH);
    });
  }

  void _onPointerDown(PointerDownEvent e) {
    final beforeMulti = _multiTouch;
    _activePointers.add(e.pointer);
    if (_activePointers.length == 1 && !_dismissingByDrag) {
      if (_dragAnimController.isAnimating) {
        _dragAnimController.stop();
      }
      _dragPointer = e.pointer;
      _dragStartPos = e.position;
      _dragAxis = _DragAxis.none;
      _velocityTracker = VelocityTracker.withKind(e.kind)
        ..addPosition(e.timeStamp, e.position);
    } else if (_multiTouch) {
      _dragPointer = null;
      _dragStartPos = null;
      _velocityTracker = null;
      _dragAxis = _DragAxis.none;
      if (_draggingVertically || _dragOffsetY != 0.0) {
        _snapBackVerticalDrag();
      }
    }
    if (_multiTouch != beforeMulti) setState(() {});
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (_dismissingByDrag ||
        _currentPageZoomed ||
        _multiTouch ||
        e.pointer != _dragPointer ||
        _dragStartPos == null) {
      return;
    }
    _velocityTracker?.addPosition(e.timeStamp, e.position);
    if (_dragAxis == _DragAxis.none) {
      final dx = (e.position.dx - _dragStartPos!.dx).abs();
      final dy = (e.position.dy - _dragStartPos!.dy).abs();
      if (dx > 10 && dx >= dy) {
        _dragAxis = _DragAxis.horizontal;
      } else if (dy > 10 && dy > dx * 1.15) {
        _dragAxis = _DragAxis.vertical;
        _updateVerticalDrag(e.position.dy - _dragStartPos!.dy);
      }
    } else if (_dragAxis == _DragAxis.vertical) {
      _updateVerticalDrag(_rawDragY + e.delta.dy);
    }
  }

  void _onPointerEnd(PointerEvent e, {bool cancelled = false}) {
    final beforeMulti = _multiTouch;
    _activePointers.remove(e.pointer);
    if (e.pointer == _dragPointer) {
      final vy = cancelled
          ? 0.0
          : (_velocityTracker?.getVelocity().pixelsPerSecond.dy ?? 0.0);
      _dragPointer = null;
      _dragStartPos = null;
      _velocityTracker = null;
      if (_dragAxis == _DragAxis.vertical && !_dismissingByDrag) {
        _dragAxis = _DragAxis.none;
        final alignedFling =
            vy.abs() >= 650.0 && (_rawDragY == 0.0 || vy.sign == _rawDragY.sign);
        final shouldDismiss = !cancelled &&
            (_rawDragY.abs() >= 115.0 || alignedFling || vy.abs() >= 1000.0);
        if (shouldDismiss) {
          _dismissWithDrag();
        } else {
          _snapBackVerticalDrag();
        }
      } else {
        _dragAxis = _DragAxis.none;
      }
    }
    if (_multiTouch != beforeMulti) setState(() {});
  }

  void _onPageChanged(int next) {
    final route = ModalRoute.of(context);
    if (_dismissingByDrag || (route != null && !route.isCurrent)) return;
    if (next != _index) {
      setState(() {
        _index = next;
      });
      widget.onPageChanged?.call(next);
    }
  }

  void _onZoomChanged(int pageIndex, bool zoomed) {
    if (pageIndex != _index) return;
    if (_currentPageZoomed != zoomed) {
      _currentPageZoomed = zoomed;
      if (zoomed && (_draggingVertically || _dragOffsetY != 0.0)) {
        _snapBackVerticalDrag();
      }
    }
  }

  void _toggleChrome() => setState(() => _showChrome = !_showChrome);

  void _handleAction(_PreviewAction action, String url) {
    switch (action) {
      case _PreviewAction.share:
        unawaited(shareImage(url));
      case _PreviewAction.save:
        unawaited(saveImage(url));
      case _PreviewAction.openInBrowser:
        unawaited(openInBrowser(context, url));
    }
  }

  Widget _circleControl({
    required Widget child,
    String? tooltip,
    VoidCallback? onTap,
    Key? key,
  }) {
    final button = Material(
      color: Colors.white.withValues(alpha: 0.14),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: key,
        onTap: onTap,
        child: SizedBox.square(
          dimension: 44,
          child: Center(child: child),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }

  @override
  Widget build(BuildContext context) {
    final urls = widget.urlList;
    final currentUrl = urls[_index.clamp(0, urls.length - 1)];
    final canAct = widget.showButtons && _isHttpUrl(currentUrl);
    final screenH = MediaQuery.sizeOf(context).height;
    final dragProgress =
        screenH > 0 ? (_dragOffsetY.abs() / (screenH * 0.34)).clamp(0.0, 1.0) : 0.0;
    final bgAlpha = (1.0 - dragProgress * 0.82).clamp(0.18, 1.0);
    final chromeVisible = _showChrome && !_draggingVertically && !_dismissingByDrag;

    return Material(
      color: Colors.black.withValues(alpha: bgAlpha),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Listener(
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerEnd,
            onPointerCancel: (e) => _onPointerEnd(e, cancelled: true),
            child: Transform.translate(
              offset: Offset(0, _dragOffsetY),
              child: Transform.scale(
                scale: _dragScale,
                alignment: Alignment.center,
                child: PhotoViewGestureDetectorScope(
                  axis: Axis.horizontal,
                  child: PageView.builder(
                    controller: _pageController,
                    physics: urls.length > 1 && !_multiTouch && !_draggingVertically
                        ? const BouncingScrollPhysics()
                        : const NeverScrollableScrollPhysics(),
                    onPageChanged: _onPageChanged,
                    itemCount: urls.length,
                    itemBuilder: (context, i) {
                      final url = urls[i];
                      final isCurrent = i == _index;
                      // Only attach a Hero tag to the active page so a fast swipe
                      // followed by an immediate close never animates the previous
                      // image alongside the current one.
                      final tag = isCurrent &&
                              widget.heroTags != null &&
                              i < widget.heroTags!.length
                          ? widget.heroTags![i]
                          : null;
                      final placeholder = widget.placeholderProviders != null &&
                              i < widget.placeholderProviders!.length
                          ? widget.placeholderProviders![i]
                          : null;
                      return _ZoomablePreviewPage(
                        url: url,
                        pageIndex: i,
                        pageController: _pageController,
                        heroTag: tag,
                        placeholderProvider: placeholder,
                        isCurrent: isCurrent,
                        onTap: _toggleChrome,
                        onZoomChanged: (zoomed) => _onZoomChanged(i, zoomed),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !chromeVisible,
              child: AnimatedOpacity(
                opacity: chromeVisible ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.6),
                        Colors.transparent,
                      ],
                    ),
                  ),
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          _circleControl(
                            key: const ValueKey('preview-close'),
                            tooltip: S.current.Close,
                            onTap: () => Navigator.of(context).maybePop(),
                            child: const Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                          Expanded(
                            child: urls.length > 1
                                ? Text(
                                    '${_index + 1} of ${urls.length}',
                                    key: const ValueKey('preview-counter'),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                          if (canAct)
                            Material(
                              color: Colors.white.withValues(alpha: 0.14),
                              shape: const CircleBorder(),
                              clipBehavior: Clip.antiAlias,
                              child: AppPopupMenu<_PreviewAction>(
                                key: const ValueKey('preview-options'),
                                tooltip: MaterialLocalizations.of(context)
                                    .showMenuTooltip,
                                onSelected: (action) =>
                                    _handleAction(action, currentUrl),
                                itemBuilder: (_) => [
                                  AppMenuItem(
                                    value: _PreviewAction.share,
                                    icon: Icons.share_outlined,
                                    label: S.current.Share,
                                  ),
                                  AppMenuItem(
                                    value: _PreviewAction.save,
                                    icon: Icons.save_alt_rounded,
                                    label: S.current.Save,
                                  ),
                                  AppMenuItem(
                                    value: _PreviewAction.openInBrowser,
                                    icon: Icons.open_in_new_rounded,
                                    label: S.current.Open_In_Browser,
                                  ),
                                ],
                                child: const SizedBox.square(
                                  dimension: 44,
                                  child: Center(
                                    child: Icon(
                                      Icons.more_vert_rounded,
                                      color: Colors.white,
                                      size: 22,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          else
                            const SizedBox.square(dimension: 44),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> saveImageBytes(Uint8List bytes, {String? fileName}) async {
  try {
    final name = fileName ?? '${Random().nextInt(10000000)}.jpg';
    final ok = await GallerySaver.saveImageBytes(bytes, name);
    unawaited(
        showToast(ok ? S.current.Image_Saved : S.current.Image_Save_Failed));
  } catch (e) {
    unawaited(showToast(S.current.Image_Save_Failed));
  }
}

Future<void> saveImage(String url) async {
  try {
    if (!_isHttpUrl(url)) {
      unawaited(showToast(S.current.Image_Save_Failed));
      return;
    }
    final path = await downloadImage(url);
    final bytes = await File(path).readAsBytes();
    final fileName = _getFileName(url);
    final ok = await GallerySaver.saveImageBytes(bytes, fileName);
    unawaited(
        showToast(ok ? S.current.Image_Saved : S.current.Image_Save_Failed));
  } catch (e) {
    unawaited(showToast(S.current.Image_Save_Failed));
  }
}

/// download image from url and share it
Future<void> shareImage(String url) async {
  try {
    if (!_isHttpUrl(url)) {
      unawaited(showToast(S.current.Image_Share_Failed));
      return;
    }
    final path = await downloadImage(url);
    final file = XFile(path);
    await Share.shareXFiles([file], text: S.current.Image_Share_Text);
  } catch (e) {
    unawaited(showToast(S.current.Image_Share_Failed));
  }
}

Future<String> downloadImage(String url) async {
  var savePath = await getLocalImagePath(url);
  final dir = Directory(p.dirname(savePath));
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  var response = await Dio().download(url, savePath);
  if (response.statusCode != 200) {
    throw Exception('Error downloading file');
  }
  return savePath;
}

Future<String> getLocalImagePath(String url) async {
  var path = await _getPathToDownload();
  return '$path/${_getFileName(url)}';
}

String _getFileName(String url) {
  var cleanUrl = url.split('?').first;
  var fileName = cleanUrl.split('/').last;
  String? extension;
  if (fileName.contains('.')) {
    extension = fileName.split('.').last;
  }
  if (extension == null || extension.length > 5) {
    return '${Random().nextInt(10000000)}.jpg';
  } else {
    return fileName;
  }
}

/// Returns the default download path (for display in settings).
Future<String> getDefaultDownloadPath() async {
  if (Platform.isAndroid) {
    final dir = await getExternalStorageDirectory();
    if (dir != null) {
      return p.join(dir.path, "Downloads");
    }
  } else {
    final dir = await getDownloadsDirectory();
    if (dir != null) return dir.path;
  }
  final tempDir = await getTemporaryDirectory();
  return tempDir.path;
}

Future<String> _getPathToDownload() async {
  Directory? dir;
  if (Platform.isAndroid) {
    dir = await getExternalStorageDirectory();
    if (dir != null) {
      final downloadDir = Directory(p.join(dir.path, "Downloads"));
      if (!await downloadDir.exists()) {
        await downloadDir.create(recursive: true);
      }
      return downloadDir.path;
    }
  } else {
    dir = await getDownloadsDirectory();
    if (dir != null) {
      return dir.path;
    }
  }
  final tempDir = await getTemporaryDirectory();
  return tempDir.path;
}

Center _imageLoader(ImageChunkEvent? event) {
  return Center(
    child: Builder(
      builder: (context) => ShimmerColor(
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.of(context).shimmerBase,
            shape: BoxShape.circle,
          ),
        ),
      ),
    ),
  );
}

/// One page of [_ImagePreviewViewer]:
/// - Portrait images (`height > width`) open at `0.82` contained scale so they
///   leave clean breathing room on the left & right edges, while horizontal
///   images (`width >= height`, e.g. 16:9, 4:3) span edge-to-edge (`1.0`).
/// - Mounts a frame-1 `Hero` using the already-warm [placeholderProvider] when
///   the full-res decode isn't in `ImageCache` yet, avoiding first-tap Hero
///   failures, then swaps to `PhotoView` after the route transition settles.
class _ZoomablePreviewPage extends StatefulWidget {
  final String url;
  final int pageIndex;
  final PageController pageController;
  final Object? heroTag;
  final ImageProvider? placeholderProvider;
  final bool isCurrent;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoomChanged;

  const _ZoomablePreviewPage({
    required this.url,
    required this.pageIndex,
    required this.pageController,
    required this.heroTag,
    required this.placeholderProvider,
    required this.isCurrent,
    required this.onTap,
    required this.onZoomChanged,
  });

  @override
  State<_ZoomablePreviewPage> createState() => _ZoomablePreviewPageState();
}

class _ZoomablePreviewPageState extends State<_ZoomablePreviewPage> {
  static const double _portraitScale = 0.82;

  final PhotoViewController _photoController = PhotoViewController();
  final PhotoViewScaleStateController _scaleStateController =
      PhotoViewScaleStateController();
  StreamSubscription<PhotoViewControllerValue>? _controllerSub;

  ImageProvider? _fullProvider;
  ImageStream? _fullStream;
  ImageStreamListener? _fullListener;
  ImageStream? _placeholderStream;
  ImageStreamListener? _placeholderListener;

  bool _fullReady = false;
  bool _routeSettled = false;
  bool _resolvedFullSync = false;
  Size? _imageSize;
  Animation<double>? _routeAnimation;

  bool get _isZoomedNow => (_photoController.scale ?? 1.0) > 1.02;

  @override
  void initState() {
    super.initState();
    widget.pageController.addListener(_onPageScroll);
    _controllerSub = _photoController.outputStateStream.listen((value) {
      if (widget.isCurrent) {
        widget.onZoomChanged((value.scale ?? 1.0) > 1.02);
      }
    });
  }

  void _onPageScroll() {
    if (!widget.pageController.hasClients) return;
    final page = widget.pageController.page;
    if (page == null) return;
    // Keep pinch-zoom intact while the page is still partially visible; only
    // reset once it has scrolled completely out of sight.
    if ((page - widget.pageIndex).abs() >= 0.999) {
      if (_isZoomedNow ||
          _scaleStateController.scaleState != PhotoViewScaleState.initial) {
        _photoController.reset();
        _scaleStateController.reset();
      }
    }
  }

  @override
  void didUpdateWidget(_ZoomablePreviewPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageController != widget.pageController) {
      oldWidget.pageController.removeListener(_onPageScroll);
      widget.pageController.addListener(_onPageScroll);
    }
    if (!oldWidget.isCurrent && widget.isCurrent) {
      widget.onZoomChanged(_isZoomedNow);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _attachRouteAnimation();
    _resolveImages();
  }

  void _attachRouteAnimation() {
    final anim = ModalRoute.of(context)?.animation;
    if (anim == _routeAnimation) return;
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _routeAnimation = anim;
    if (anim == null || anim.status == AnimationStatus.completed) {
      _routeSettled = true;
    } else {
      anim.addStatusListener(_onRouteStatus);
    }
  }

  void _onRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_routeSettled && mounted) {
      setState(() => _routeSettled = true);
    }
  }

  void _resolveImages() {
    final config = createLocalImageConfiguration(context);

    // Resolve the warm thumbnail first so image dimensions are known on frame 1.
    // Never call setState mid-flight (!routeSettled), which would disturb layout
    // while the Hero shuttle is animating.
    final placeholder = widget.placeholderProvider;
    if (placeholder != null && _placeholderStream == null) {
      final stream = placeholder.resolve(config);
      _placeholderStream = stream;
      _placeholderListener = ImageStreamListener(
        (info, sync) {
          final w = info.image.width.toDouble();
          final h = info.image.height.toDouble();
          if (w > 0 && h > 0) {
            final size = Size(w, h);
            if (sync || !_routeSettled) {
              _imageSize ??= size;
            } else if (mounted && _imageSize == null) {
              setState(() => _imageSize = size);
            }
          }
        },
        onError: (_, __) {},
      );
      stream.addListener(_placeholderListener!);
    }

    final nextFull = _viewerImage(context, widget.url);
    if (nextFull == _fullProvider) return;
    _detachFullStream();
    _fullProvider = nextFull;
    final stream = nextFull.resolve(config);
    _fullStream = stream;
    _fullListener = ImageStreamListener(
      (info, sync) {
        final w = info.image.width.toDouble();
        final h = info.image.height.toDouble();
        final size = (w > 0 && h > 0) ? Size(w, h) : null;
        if (sync) {
          _fullReady = true;
          _resolvedFullSync = true;
          if (size != null) _imageSize = size;
        } else {
          _fullReady = true;
          if (size != null) _imageSize = size;
          if (mounted && _routeSettled) {
            setState(() {});
          }
        }
      },
      onError: (_, __) {},
    );
    stream.addListener(_fullListener!);
  }

  void _detachFullStream() {
    if (_fullStream != null && _fullListener != null) {
      _fullStream!.removeListener(_fullListener!);
    }
    _fullStream = null;
    _fullListener = null;
  }

  @override
  void dispose() {
    widget.pageController.removeListener(_onPageScroll);
    _controllerSub?.cancel();
    _photoController.dispose();
    _scaleStateController.dispose();
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _detachFullStream();
    if (_placeholderStream != null && _placeholderListener != null) {
      _placeholderStream!.removeListener(_placeholderListener!);
    }
    super.dispose();
  }

  Size _displaySizeFor(Size outer) {
    final size = _imageSize;
    final portrait = size != null && (size.width / size.height) < 0.99;
    final factor = portrait ? _portraitScale : 1.0;
    if (size != null &&
        size.width > 0 &&
        size.height > 0 &&
        outer.width > 0 &&
        outer.height > 0) {
      final maxW = outer.width * factor;
      final maxH = outer.height * factor;
      final fit = min(maxW / size.width, maxH / size.height);
      return Size(size.width * fit, size.height * fit);
    }
    return Size(outer.width * factor, outer.height * factor);
  }

  @override
  Widget build(BuildContext context) {
    final useFull = _resolvedFullSync ||
        (_fullReady && _routeSettled) ||
        widget.placeholderProvider == null;
    final activeProvider = useFull ? _fullProvider : widget.placeholderProvider;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: widget.onTap,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final childSize = _displaySizeFor(constraints.biggest);
          final Widget content = activeProvider == null
              ? _imageLoader(null)
              : Image(
                  image: activeProvider,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                    if (wasSynchronouslyLoaded || frame != null) return child;
                    return _imageLoader(null);
                  },
                );

          return PhotoView.customChild(
            key: ValueKey('pv-${widget.url}'),
            controller: _photoController,
            scaleStateController: _scaleStateController,
            childSize: childSize,
            heroAttributes: widget.heroTag == null
                ? null
                : PhotoViewHeroAttributes(
                    tag: widget.heroTag!,
                    flightShuttleBuilder: (
                      flightContext,
                      animation,
                      flightDirection,
                      fromHeroContext,
                      toHeroContext,
                    ) {
                      if (activeProvider == null) {
                        return (toHeroContext.widget as Hero).child;
                      }
                      return Image(
                        image: activeProvider,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      );
                    },
                  ),
            backgroundDecoration: const BoxDecoration(color: Colors.transparent),
            initialScale: 1.0,
            minScale: 1.0,
            maxScale: 3.5,
            child: SizedBox.fromSize(
              size: childSize,
              child: content,
            ),
          );
        },
      ),
    );
  }
}
