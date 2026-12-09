import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/theme/theme_bloc.dart';
import 'package:mywatchlist/utils/file_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pictures picked from the gallery for the home background.
class SidebarBackgroundManager {
  static final SidebarBackgroundManager _instance = SidebarBackgroundManager._internal();

  factory SidebarBackgroundManager() => _instance;

  SidebarBackgroundManager._internal();

  static SidebarBackgroundManager get instance => _instance;

  final FileHelper _fileHelper = FileHelper.instance;

  /// Pick and save a new home background image. Returns the new file path, or null.
  Future<String?> pickHomeBackgroundImage({
    String? previousPath,
    BuildContext? context,
  }) async {
    final path = await _pickAndSave(prefix: 'home_bg', compress: true, context: context);
    if (path == null) return null;
    final prefs = await SharedPreferences.getInstance();
    await _deleteIfUnused(prefs, previousPath, except: path);
    if (context != null && context.mounted) {
      _snack(context, S.current.Theme_Bg_Updated);
    }
    return path;
  }

  /// Deletes a home background file the user removed.
  Future<void> deleteHomeBackgroundImage(String? path) async {
    final prefs = await SharedPreferences.getInstance();
    await _deleteIfUnused(prefs, path);
  }

  Future<String?> _pickAndSave({
    required String prefix,
    required bool compress,
    BuildContext? context,
  }) async {
    try {
      final File? picked = await _fileHelper.pickImageFromGallery(
        compress: compress,
        maxWidth: 1920,
        maxHeight: 1080,
        quality: 85,
      );
      if (picked == null) return null;
      final File? saved = await _fileHelper.saveImageToAppDirectory(picked, prefix: prefix);
      if (saved == null) throw Exception('Failed to save background image');
      return saved.path;
    } catch (e) {
      debugPrint('Error setting new background image: $e');
      if (context != null && context.mounted) {
        _snack(context, S.current.Theme_Bg_Failed, error: true);
      }
      return null;
    }
  }

  Future<void> _deleteIfUnused(
    SharedPreferences prefs,
    String? path, {
    String? except,
  }) async {
    if (path == null || path.isEmpty || path == except || path.startsWith('assets/')) return;
    final inUse = <String?>{
      prefs.getString(ThemeBloc.keyBgImagePath),
      prefs.getString(ThemeBloc.keyCustomBgImagePath),
    };
    if (inUse.contains(path)) return;
    await _fileHelper.deleteFile(path);
  }

  void _snack(BuildContext context, String message, {bool error = false}) {
    final cs = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: error ? TextStyle(color: cs.onErrorContainer) : null,
        ),
        backgroundColor: error ? cs.errorContainer : null,
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
