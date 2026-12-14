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
import 'package:mywatchlist/utils/streamutils.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/custombutton.dart';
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

/// Static scrim behind the image viewer. A BackdropFilter blur here re-blurred the whole screen
/// on every frame of a pinch or a swipe; a flat dark layer costs nothing (docs/PERFORMANCE.md).
Color _viewerScrim(BuildContext context) =>
    Theme.of(context).colorScheme.scrim.withValues(alpha: 0.7);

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

void zoomInImage(
  BuildContext context,
  String url, [
  bool showButtons = true,
  Object? heroTag,
]) {
  unawaited(
    Navigator.of(context, rootNavigator: true).push<void>(
      _imagePreviewRoute(
        hasHero: heroTag != null,
        builder: (context) => Material(
          type: MaterialType.transparency,
          child: SizedBox(
            height: MediaQuery.of(context).size.height,
            width: MediaQuery.of(context).size.width,
            child: ColoredBox(
              color: _viewerScrim(context),
              child: Stack(
                children: [
                  PhotoView(
                    imageProvider: _viewerImage(context, url),
                    heroAttributes: heroTag == null
                        ? null
                        : PhotoViewHeroAttributes(tag: heroTag),
                    backgroundDecoration: const BoxDecoration(),
                    loadingBuilder: (context, event) => _imageLoader(event),
                  ),
                  Positioned(
                    bottom: 30.0,
                    left: 0.0,
                    right: 0.0,
                    child: imageButtons(url, context, showButtons),
                  ),
                ],
              ),
            ),
          ),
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

void zoomInImageList(
  BuildContext context,
  List<String> urlList, [
  int index = 0,
  List<Object?>? heroTags,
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
        builder: (_) => Material(
          type: MaterialType.transparency,
          child: _ImageGalleryDialog(
            urlList: urlList,
            initialIndex: initialIndex,
            heroTags: heroTags,
          ),
        ),
      ),
    ),
  );
}

class _ImageGalleryDialog extends StatefulWidget {
  final List<String> urlList;
  final int initialIndex;
  final List<Object?>? heroTags;

  const _ImageGalleryDialog({
    required this.urlList,
    required this.initialIndex,
    this.heroTags,
  });

  @override
  State<_ImageGalleryDialog> createState() => _ImageGalleryDialogState();
}

class _ImageGalleryDialogState extends State<_ImageGalleryDialog> {
  late final PageController _pageController;
  late final StreamListener<int> _listener;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: widget.initialIndex);
    _listener = StreamListener<int>(widget.initialIndex);
    _pageController.addListener(_onPageChanged);
  }

  void _onPageChanged() {
    final page = _pageController.page?.round();
    if (page != null) {
      _listener.update(page.clamp(0, widget.urlList.length - 1));
    }
  }

  @override
  void dispose() {
    _pageController.removeListener(_onPageChanged);
    _pageController.dispose();
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final urlList = widget.urlList;
    return SizedBox(
      height: MediaQuery.of(context).size.height,
      width: MediaQuery.of(context).size.width,
      child: ColoredBox(
        color: _viewerScrim(context),
        child: Stack(
          children: [
            PhotoViewGallery.builder(
              pageController: _pageController,
              scrollPhysics: const BouncingScrollPhysics(),
              builder: (BuildContext context, int i) {
                final url = urlList[i];
                final tag = widget.heroTags != null && i < widget.heroTags!.length
                    ? widget.heroTags![i]
                    : null;
                return PhotoViewGalleryPageOptions(
                  imageProvider: _viewerImage(context, url),
                  heroAttributes:
                      tag == null ? null : PhotoViewHeroAttributes(tag: tag),
                  initialScale: PhotoViewComputedScale.contained * 0.8,
                );
              },
              backgroundDecoration: const BoxDecoration(),
              itemCount: urlList.length,
              loadingBuilder: (context, event) => _imageLoader(event),
            ),
            StreamBuilder<int>(
              initialData: widget.initialIndex,
              stream: _listener.stream,
              builder: (context, snapshot) {
                final imageIndex = (snapshot.data ?? widget.initialIndex)
                    .clamp(0, urlList.length - 1);
                return Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _pageIndicator(imageIndex, urlList),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 40.0),
                      child: imageButtons(urlList[imageIndex], context),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

Widget _pageIndicator(int imageIndex, List<String> urlList) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 25.0),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ShadowButton(
          onPressed: () {},
          child: Text('${imageIndex + 1} / ${urlList.length}'),
        ),
      ],
    ),
  );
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
