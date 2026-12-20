import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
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

void zoomInImageList(
  BuildContext context,
  List<String> urlList, [
  int index = 0,
  List<Object?>? heroTags,
  List<ImageProvider?>? placeholderProviders,
]) {
  if (urlList.isEmpty) return;
  final initialIndex = index.clamp(0, urlList.length - 1);
  final hasHero = heroTags != null &&
      initialIndex < heroTags.length &&
      heroTags[initialIndex] != null;
  unawaited(
    Navigator.of(context, rootNavigator: true).push<void>(
      _imagePreviewRoute(
        hasHero: hasHero,
        builder: (_) => _ImagePreviewViewer(
          urlList: urlList,
          initialIndex: initialIndex,
          heroTags: heroTags,
          placeholderProviders: placeholderProviders,
          showButtons: true,
        ),
      ),
    ),
  );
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

  const _ImagePreviewViewer({
    required this.urlList,
    required this.initialIndex,
    this.heroTags,
    this.placeholderProviders,
    this.showButtons = true,
  });

  @override
  State<_ImagePreviewViewer> createState() => _ImagePreviewViewerState();
}

class _ImagePreviewViewerState extends State<_ImagePreviewViewer> {
  late final PageController _pageController;
  late int _index;
  bool _showChrome = true;
  final Set<int> _activePointers = <int>{};

  bool get _multiTouch => _activePointers.length >= 2;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _onPageChanged(int next) {
    if (next != _index) {
      setState(() {
        _index = next;
      });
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

    return Material(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Listener(
            onPointerDown: (e) {
              final before = _multiTouch;
              _activePointers.add(e.pointer);
              if (_multiTouch != before) setState(() {});
            },
            onPointerUp: (e) {
              final before = _multiTouch;
              _activePointers.remove(e.pointer);
              if (_multiTouch != before) setState(() {});
            },
            onPointerCancel: (e) {
              final before = _multiTouch;
              _activePointers.remove(e.pointer);
              if (_multiTouch != before) setState(() {});
            },
            child: PhotoViewGestureDetectorScope(
              axis: Axis.horizontal,
              child: PageView.builder(
                controller: _pageController,
                physics: urls.length > 1 && !_multiTouch
                    ? const BouncingScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                onPageChanged: _onPageChanged,
                itemCount: urls.length,
                itemBuilder: (context, i) {
                  final url = urls[i];
                  final tag = widget.heroTags != null && i < widget.heroTags!.length
                      ? widget.heroTags![i]
                      : null;
                  final placeholder = widget.placeholderProviders != null &&
                          i < widget.placeholderProviders!.length
                      ? widget.placeholderProviders![i]
                      : null;
                  return _ZoomablePreviewPage(
                    url: url,
                    heroTag: tag,
                    placeholderProvider: placeholder,
                    isCurrent: i == _index,
                    onTap: _toggleChrome,
                  );
                },
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !_showChrome,
              child: AnimatedOpacity(
                opacity: _showChrome ? 1.0 : 0.0,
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
                              child: PopupMenuButton<_PreviewAction>(
                                key: const ValueKey('preview-options'),
                                tooltip: MaterialLocalizations.of(context)
                                    .showMenuTooltip,
                                onSelected: (action) =>
                                    _handleAction(action, currentUrl),
                                offset: const Offset(0, 48),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    value: _PreviewAction.share,
                                    child: Row(
                                      children: [
                                        const Icon(Icons.share_outlined,
                                            size: 20),
                                        const SizedBox(width: 12),
                                        Text(S.current.Share),
                                      ],
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: _PreviewAction.save,
                                    child: Row(
                                      children: [
                                        const Icon(Icons.save_alt_rounded,
                                            size: 20),
                                        const SizedBox(width: 12),
                                        Text(S.current.Save),
                                      ],
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: _PreviewAction.openInBrowser,
                                    child: Row(
                                      children: [
                                        const Icon(Icons.open_in_new_rounded,
                                            size: 20),
                                        const SizedBox(width: 12),
                                        Text(S.current.Open_In_Browser),
                                      ],
                                    ),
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
  final Object? heroTag;
  final ImageProvider? placeholderProvider;
  final bool isCurrent;
  final VoidCallback onTap;

  const _ZoomablePreviewPage({
    required this.url,
    required this.heroTag,
    required this.placeholderProvider,
    required this.isCurrent,
    required this.onTap,
  });

  @override
  State<_ZoomablePreviewPage> createState() => _ZoomablePreviewPageState();
}

class _ZoomablePreviewPageState extends State<_ZoomablePreviewPage> {
  static const double _portraitScale = 0.82;

  final PhotoViewController _photoController = PhotoViewController();
  final PhotoViewScaleStateController _scaleStateController =
      PhotoViewScaleStateController();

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

  @override
  void didUpdateWidget(_ZoomablePreviewPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isCurrent && !widget.isCurrent) {
      // Never memorize zoom across swipes.
      _photoController.reset();
      _scaleStateController.reset();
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
