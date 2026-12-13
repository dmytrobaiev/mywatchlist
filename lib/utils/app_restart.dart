import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';

/// Restarts the application after preferences or storage have been replaced/erased.
///
/// On Android, triggers the separate-process `RestartActivity` (`android:process=":restart"`)
/// via `com.teen.mywatchlist/app` (`restart`) so the old main process is killed and a fresh
/// process starts with clean singletons and BLoCs.
///
/// On non-Android platforms (desktop / deferred iOS), displays a non-dismissible modal dialog
/// instructing the user to close and reopen the app so stale in-memory state cannot continue
/// running.
class AppRestart {
  const AppRestart._();

  static const MethodChannel channel = MethodChannel('com.teen.mywatchlist/app');

  @visibleForTesting
  static bool Function() isAndroid = () => !kIsWeb && Platform.isAndroid;

  /// Optional test hook to intercept restart calls in widget tests.
  @visibleForTesting
  static Future<void> Function(BuildContext context)? debugRestartOverride;

  /// Triggers a full process restart on Android, or shows a non-dismissible restart-required
  /// dialog on other platforms (or if the Android platform call fails).
  static Future<void> restart(BuildContext context) async {
    final override = debugRestartOverride;
    if (override != null) {
      return override(context);
    }

    if (isAndroid()) {
      try {
        final restarted = await channel.invokeMethod<bool>('restart');
        if (restarted == true) return;
      } catch (e) {
        debugPrint('App restart failed: $e');
      }
    }

    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          icon: const Icon(Icons.restart_alt_rounded),
          title: Text(S.current.App_Restart_Required_Title),
          content: Text(S.current.App_Restart_Required_Body),
        ),
      ),
    );
  }
}
