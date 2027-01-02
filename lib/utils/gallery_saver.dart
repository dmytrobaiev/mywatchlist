import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/utils/file_storage.dart';
import 'package:permission_handler/permission_handler.dart';

/// Saves images where the phone's gallery shows them: Pictures/[album] on Android (through
/// MediaStore on API 29+, legacy Pictures + MediaScanner on API <= 28; see MainActivity),
/// the documents folder elsewhere.
class GallerySaver {
  GallerySaver._();

  static const MethodChannel channel =
      MethodChannel('com.teen.mywatchlist/gallery');

  @visibleForTesting
  static bool Function() isAndroid = () => !kIsWeb && Platform.isAndroid;

  @visibleForTesting
  static Future<int?> Function() androidSdkInt = _defaultAndroidSdkInt;

  static Future<int?> _defaultAndroidSdkInt() async {
    try {
      return (await DeviceInfoPlugin().androidInfo).version.sdkInt;
    } catch (_) {
      return null;
    }
  }

  /// Infers an image MIME type from [fileName], defaulting to `image/png`.
  static String inferImageMimeType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return 'image/png';
  }

  static String _ensureImageExtension(String fileName, String mimeType) {
    final base = fileName.replaceAll('\\', '/').split('/').last.trim();
    final safe = base.isEmpty ? 'image' : base;
    final lower = safe.toLowerCase();
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif')) {
      return safe;
    }
    switch (mimeType.toLowerCase()) {
      case 'image/jpeg':
      case 'image/jpg':
        return '$safe.jpg';
      case 'image/webp':
        return '$safe.webp';
      case 'image/gif':
        return '$safe.gif';
      default:
        return '$safe.png';
    }
  }

  /// Saves raw image [bytes] (PNG, JPEG, WebP, GIF) as [fileName] and returns true when it
  /// was written. Without an [album], Settings > Downloads decides: Pictures/<folder> (the
  /// gallery) or Download/<folder>.
  static Future<bool> saveImageBytes(
    Uint8List bytes,
    String fileName, {
    String? mimeType,
    String? album,
  }) async {
    try {
      final resolvedMime = mimeType ?? inferImageMimeType(fileName);
      final prefs = Preferences.general;
      final chosen = prefs.downloadFolder.trim().isEmpty ? defaultDownloadFolder : prefs.downloadFolder.trim();
      if (album == null && prefs.downloadLocation == DownloadLocation.downloads) {
        await FileStorage.writeBytes(
          bytes,
          _ensureImageExtension(fileName, resolvedMime),
          mimeType: resolvedMime,
          subfolder: chosen,
        );
        return true;
      }
      album ??= chosen;
      if (isAndroid()) {
        // Android 9 and older write to shared storage and need WRITE_EXTERNAL_STORAGE;
        // Android 10+ writes through MediaStore without requesting any storage permission.
        final sdkInt = await androidSdkInt();
        if (sdkInt != null && sdkInt <= 28) {
          final status = await Permission.storage.status;
          if (!status.isGranted) await Permission.storage.request();
        }
        final ok = await channel.invokeMethod<bool>('saveImage', {
          'bytes': bytes,
          'name': fileName,
          'album': album,
          'mimeType': resolvedMime,
        });
        return ok ?? false;
      }
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/$album');
      await folder.create(recursive: true);
      final normalized = _ensureImageExtension(fileName, resolvedMime);
      await File('${folder.path}/$normalized').writeAsBytes(bytes, flush: true);
      return true;
    } catch (e) {
      debugPrint('Gallery save failed: $e');
      return false;
    }
  }

  /// Saves the PNG [bytes] as [name] (without extension) and returns true when it was written.
  static Future<bool> savePng(
    Uint8List bytes,
    String name, {
    String? album,
  }) =>
      saveImageBytes(
        bytes,
        name.toLowerCase().endsWith('.png') ? name : '$name.png',
        mimeType: 'image/png',
        album: album,
      );
}
