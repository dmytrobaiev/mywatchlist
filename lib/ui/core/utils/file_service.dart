import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

/// Saves user-visible files (backups, `.ics` calendars, etc.) to Downloads on Android
/// via MediaStore (`com.teen.mywatchlist/gallery` `saveFile`) on API 29+ and legacy
/// Downloads on API <= 28, or the application documents directory on other platforms.
class FileStorage {
  static const MethodChannel channel =
      MethodChannel('com.teen.mywatchlist/gallery');

  @visibleForTesting
  static bool Function() isAndroid = () => !kIsWeb && Platform.isAndroid;

  @visibleForTesting
  static Future<int?> Function() androidSdkInt = _defaultAndroidSdkInt;

  @visibleForTesting
  static Future<Directory> Function() documentsDir =
      getApplicationDocumentsDirectory;

  static Future<int?> _defaultAndroidSdkInt() async {
    try {
      return (await DeviceInfoPlugin().androidInfo).version.sdkInt;
    } catch (_) {
      return null;
    }
  }

  /// Infers a MIME type from [fileName] when the caller does not pass one.
  static String inferMimeType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.json')) return 'application/json';
    if (lower.endsWith('.ics')) return 'text/calendar';
    if (lower.endsWith('.xml')) return 'application/xml';
    if (lower.endsWith('.txt')) return 'text/plain';
    if (lower.endsWith('.csv')) return 'text/csv';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'application/octet-stream';
  }

  /// Legacy path helper kept for callers not yet migrated to MediaStore.
  static Future<String> getExternalDocumentPath() async {
    Directory directory;
    if (isAndroid()) {
      final sdkInt = await androidSdkInt();
      if (sdkInt != null && sdkInt <= 28) {
        final status = await Permission.storage.status;
        if (!status.isGranted) {
          await Permission.storage.request();
        }
      }
      directory = Directory('/storage/emulated/0/Download');
    } else {
      directory = await documentsDir();
    }

    final exPath = directory.path;
    await Directory(exPath).create(recursive: true);
    return exPath;
  }

  /// Writes raw [bytes] to Downloads (Android MediaStore on API 29+, legacy Downloads
  /// on API <= 28) or the application documents directory on other platforms.
  ///
  /// Returns the saved content URI (Android 10+) or file path.
  static Future<String> writeBytes(
    Uint8List bytes,
    String name, {
    String? mimeType,
    String? subfolder,
  }) async {
    final resolvedMime = mimeType ?? inferMimeType(name);
    if (isAndroid()) {
      final sdkInt = await androidSdkInt();
      if (sdkInt != null && sdkInt <= 28) {
        final status = await Permission.storage.status;
        if (!status.isGranted) {
          await Permission.storage.request();
        }
      }
      final saved = await channel.invokeMethod<String>('saveFile', {
        'bytes': bytes,
        'name': name,
        'mimeType': resolvedMime,
        if (subfolder != null && subfolder.isNotEmpty) 'subfolder': subfolder,
      });
      if (saved == null || saved.isEmpty) {
        throw StateError('Failed to save file: $name');
      }
      return saved;
    }

    final baseDir = await documentsDir();
    final dir = (subfolder != null && subfolder.isNotEmpty)
        ? Directory('${baseDir.path}/$subfolder')
        : baseDir;
    await dir.create(recursive: true);
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  /// Writes UTF-8 text [content] to Downloads on Android (via MediaStore on API 29+)
  /// or the application documents directory on other platforms.
  static Future<String> writeFile(
    String content,
    String name, {
    String? mimeType,
    String? subfolder,
  }) =>
      writeBytes(
        Uint8List.fromList(utf8.encode(content)),
        name,
        mimeType: mimeType,
        subfolder: subfolder,
      );
}
