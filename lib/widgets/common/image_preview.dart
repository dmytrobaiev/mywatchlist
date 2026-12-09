import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/utils/gallery_saver.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';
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

void zoomInImage(BuildContext context, String url, [bool showButtons = true]) {
  unawaited(
    showDialog<void>(
      context: context,
      useSafeArea: false,
      barrierColor: Colors.black,
      builder: (_) => _ImageGalleryDialog(
        urlList: [url],
        initialIndex: 0,
        showActionButtons: showButtons,
      ),
    ),
  );
}

Widget imageButtons(String url, BuildContext context,
    [bool showButtons = true]) {
  final isWebUrl = _isHttpUrl(url);
  return Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Card(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 10),
            IconButton(
              tooltip: S.current.Close,
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
            const SizedBox(width: 10),
            if (showButtons && isWebUrl) ...[
              IconButton(
                tooltip: S.current.Share,
                icon: const Icon(Icons.share),
                onPressed: () => shareImage(url),
              ),
              const SizedBox(width: 10),
              IconButton(
                tooltip: S.current.Save,
                icon: const Icon(Icons.save_alt),
                onPressed: () => saveImage(url),
              ),
              const SizedBox(width: 10),
              IconButton(
                tooltip: S.current.Open_In_Browser,
                icon: const Icon(Icons.open_in_new),
                onPressed: () => openInBrowser(context, url),
              ),
              const SizedBox(width: 10),
            ],
          ],
        ),
      ),
    ],
  );
}

Future<void> saveImageBytes(Uint8List bytes, {String? fileName}) async {
  try {
    final name = fileName ?? '${Random().nextInt(10000000)}.jpg';
    final ok = await GallerySaver.saveImageBytes(bytes, name);
    unawaited(showToast(ok ? S.current.Image_Saved : S.current.Image_Save_Failed));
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
    unawaited(showToast(ok ? S.current.Image_Saved : S.current.Image_Save_Failed));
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
  // Ensure directory exists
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
  // Remove query params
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
  // Fallback to temp directory
  final tempDir = await getTemporaryDirectory();
  return tempDir.path;
}

void zoomInImageList(BuildContext context, List<String> urlList,
    [int index = 0]) {
  if (urlList.isEmpty) return;
  final initialIndex = index.clamp(0, urlList.length - 1);
  unawaited(
    showDialog<void>(
      context: context,
      useSafeArea: false,
      barrierColor: Colors.black,
      builder: (_) => _ImageGalleryDialog(
        urlList: urlList,
        initialIndex: initialIndex,
        showActionButtons: true,
      ),
    ),
  );
}

/// Niro-style (#23) pure-black fullscreen picture viewer with pinch zoom,
/// double-tap zoom (`1.0x` <-> `2.5x`), and single-tap / zoom chrome hiding.
class _ImageGalleryDialog extends StatefulWidget {
  final List<String> urlList;
  final int initialIndex;
  final bool showActionButtons;

  const _ImageGalleryDialog({
    required this.urlList,
    required this.initialIndex,
    this.showActionButtons = true,
  });

  @override
  State<_ImageGalleryDialog> createState() => _ImageGalleryDialogState();
}

class _ImageGalleryDialogState extends State<_ImageGalleryDialog> {
  late final PageController _pageController;
  late final List<PhotoViewController> _controllers;
  late final List<PhotoViewScaleStateController> _scaleControllers;
  late int _currentIndex;
  bool _showChrome = true;
  bool _isZoomed = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
    _controllers = List.generate(
      widget.urlList.length,
      (_) => PhotoViewController(),
    );
    _scaleControllers = List.generate(
      widget.urlList.length,
      (_) => PhotoViewScaleStateController(),
    );
    for (final c in _controllers) {
      c.outputStateStream.listen(_onPhotoState);
    }
  }

  void _onPhotoState(PhotoViewControllerValue value) {
    final scale = value.scale;
    if (scale == null) return;
    final zoomed = scale > 1.05;
    if (zoomed != _isZoomed && mounted) {
      setState(() {
        _isZoomed = zoomed;
        if (zoomed) _showChrome = false;
      });
    }
  }

  void _handleSingleTap() {
    setState(() => _showChrome = !_showChrome);
  }

  void _handleDoubleTap() {
    final sc = _scaleControllers[_currentIndex];
    final controller = _controllers[_currentIndex];
    final zoomedNow = _isZoomed ||
        sc.scaleState != PhotoViewScaleState.initial &&
            sc.scaleState != PhotoViewScaleState.originalSize;
    if (zoomedNow) {
      sc.scaleState = PhotoViewScaleState.initial;
      controller.position = Offset.zero;
      setState(() => _isZoomed = false);
    } else {
      sc.scaleState = PhotoViewScaleState.covering;
      setState(() {
        _isZoomed = true;
        _showChrome = false;
      });
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    for (final c in _controllers) {
      c.dispose();
    }
    for (final sc in _scaleControllers) {
      sc.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final urlList = widget.urlList;
    final currentUrl = urlList[_currentIndex];
    final isWebUrl = _isHttpUrl(currentUrl);
    final multi = urlList.length > 1;
    final visible = _showChrome;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _handleSingleTap,
            onDoubleTap: _handleDoubleTap,
            child: PhotoViewGallery.builder(
              pageController: _pageController,
              scrollPhysics: _isZoomed
                  ? const NeverScrollableScrollPhysics()
                  : const BouncingScrollPhysics(),
              onPageChanged: (i) {
                setState(() {
                  _currentIndex = i.clamp(0, urlList.length - 1);
                  _isZoomed = false;
                });
              },
              builder: (BuildContext context, int i) {
                final url = urlList[i];
                return PhotoViewGalleryPageOptions(
                  imageProvider: _viewerImage(context, url),
                  controller: _controllers[i],
                  scaleStateController: _scaleControllers[i],
                  initialScale: PhotoViewComputedScale.contained,
                  minScale: PhotoViewComputedScale.contained,
                  maxScale: PhotoViewComputedScale.covered * 3.0,
                  disableGestures: false,
                );
              },
              backgroundDecoration: const BoxDecoration(color: Colors.black),
              itemCount: urlList.length,
              loadingBuilder: (context, event) => _imageLoader(event),
            ),
          ),
          // Top bar: close (×), "1 of N" counter, Share (#23)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !visible,
              child: AnimatedOpacity(
                opacity: visible ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Row(
                      children: [
                        _ViewerCircleButton(
                          tooltip: S.current.Close,
                          icon: Icons.close_rounded,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Expanded(
                          child: Center(
                            child: multi
                                ? Text(
                                    '${_currentIndex + 1} of ${urlList.length}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                        if (widget.showActionButtons && isWebUrl)
                          _ViewerCircleButton(
                            tooltip: S.current.Share,
                            icon: Icons.share_outlined,
                            onPressed: () => shareImage(currentUrl),
                          )
                        else
                          const SizedBox(width: 42),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Subtle bottom Save & Open in Browser pills (hidden on tap/zoom)
          if (widget.showActionButtons && isWebUrl)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                ignoring: !visible,
                child: AnimatedOpacity(
                  opacity: visible ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _ViewerCircleButton(
                            tooltip: S.current.Save,
                            icon: Icons.download_rounded,
                            onPressed: () => saveImage(currentUrl),
                          ),
                          const SizedBox(width: 14),
                          _ViewerCircleButton(
                            tooltip: S.current.Open_In_Browser,
                            icon: Icons.open_in_new_rounded,
                            onPressed: () => openInBrowser(context, currentUrl),
                          ),
                        ],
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

class _ViewerCircleButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  const _ViewerCircleButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.14),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(icon, color: Colors.white, size: 21),
          ),
        ),
      ),
    );
  }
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
