import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_phoenix/flutter_phoenix.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/generated/l10n.dart';

/// Global Flutter error boundary & diagnostics redactor.
abstract final class CrashRecovery {
  static Object? _lastError;
  static StackTrace? _lastStack;

  static Object? get lastError => _lastError;
  static StackTrace? get lastStack => _lastStack;

  /// Strips OAuth tokens, cookies, and secrets from diagnostic text before copy/share.
  static String redactSensitive(String raw) {
    var out = raw;
    out = out.replaceAll(
      RegExp(r'Bearer\s+[A-Za-z0-9._\-~+/]+=*', caseSensitive: false),
      'Bearer [REDACTED]',
    );
    out = out.replaceAllMapped(
      RegExp(
        r'((?:access_token|refresh_token|client_secret|csrf_token|cookie|authorization|code)\s*[:=]\s*["\x27]?)([^&\s"\x27,;]+)',
        caseSensitive: false,
      ),
      (m) => '${m.group(1)}[REDACTED]',
    );
    return out;
  }

  /// Installs global Flutter build/framework/platform error handlers.
  static void install() {
    ErrorWidget.builder = (FlutterErrorDetails details) {
      _lastError = details.exception;
      _lastStack = details.stack;
      return Builder(
        builder: (context) {
          final page = CrashRecoveryWidget(details: details);
          // An error above MaterialApp has no text direction to lay the page out with.
          if (Directionality.maybeOf(context) != null) return page;
          return Directionality(textDirection: TextDirection.ltr, child: page);
        },
      );
    };

    final previousFlutterError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      _lastError = details.exception;
      _lastStack = details.stack;
      if (previousFlutterError != null) {
        previousFlutterError(details);
      } else {
        FlutterError.presentError(details);
      }
    };

    // Uncaught async errors are kept for the diagnostics report and marked as
    // handled. The app has no error reporting, so a release build drops them silently.
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      _lastError = error;
      _lastStack = stack;
      if (kDebugMode) {
        debugPrint('Uncaught platform error: ${redactSensitive('$error')}');
      }
      return true;
    };
  }

  /// Formats a redacted plain-text diagnostic summary for clipboard export.
  static String formatReport(Object? error, StackTrace? stack) {
    final buf = StringBuffer()
      ..writeln('MyWatchList Error Report')
      ..writeln('Error: ${redactSensitive('${error ?? 'Unknown error'}')}');
    if (stack != null) {
      final lines = stack.toString().split('\n').take(12).join('\n');
      buf.writeln('Stack:\n${redactSensitive(lines)}');
    }
    return buf.toString();
  }
}

/// Themed recovery surface shown instead of Flutter's default grey/red error box.
class CrashRecoveryWidget extends StatelessWidget {
  const CrashRecoveryWidget({
    super.key,
    this.details,
    this.onRetry,
    this.onClearCacheAndRestart,
  });

  final FlutterErrorDetails? details;
  final VoidCallback? onRetry;
  final Future<void> Function()? onClearCacheAndRestart;

  Future<void> _copyReport(BuildContext context) async {
    final text = CrashRecovery.formatReport(
      details?.exception ?? CrashRecovery.lastError,
      details?.stack ?? CrashRecovery.lastStack,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(content: Text(_tr((s) => s.Are_Crash_Copied, 'Error report copied'))),
    );
  }

  Future<void> _clearAndRestart(BuildContext context) async {
    if (onClearCacheAndRestart != null) {
      await onClearCacheAndRestart!();
      return;
    }
    await QueryCache.instance.clearDisk();
    if (context.mounted) {
      Phoenix.rebirth(context);
    }
  }

  void _retry(BuildContext context) {
    if (onRetry != null) {
      onRetry!();
      return;
    }
    final nav = Navigator.maybeOf(context);
    if (nav != null && nav.canPop()) {
      nav.pop();
    } else {
      Phoenix.rebirth(context);
    }
  }

  static String _tr(String Function(S s) pick, String fallback) {
    try {
      return pick(S.current);
    } catch (_) {
      return fallback;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final summary = CrashRecovery.redactSensitive(
      '${details?.exceptionAsString() ?? CrashRecovery.lastError ?? ''}',
    );

    return Material(
      color: scheme.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline_rounded, size: 48, color: scheme.error),
                  const SizedBox(height: 16),
                  Text(
                    _tr((s) => s.Are_Crash_Title, 'Something went wrong'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _tr(
                      (s) => s.Are_Crash_Body,
                      'This screen ran into an unexpected error. You can retry, copy the diagnostic summary, or clear cached data and restart.',
                    ),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (summary.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Material(
                      color: scheme.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: scheme.outlineVariant),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          summary,
                          maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.tonal(
                        onPressed: () => _retry(context),
                        child: Text(_tr((s) => s.Are_Crash_Retry, 'Retry')),
                      ),
                      OutlinedButton(
                        onPressed: () => unawaited(_copyReport(context)),
                        child: Text(_tr((s) => s.Are_Crash_Copy, 'Copy diagnostics')),
                      ),
                      TextButton(
                        onPressed: () => unawaited(_clearAndRestart(context)),
                        child: Text(_tr(
                          (s) => s.Are_Crash_Clear_Restart,
                          'Clear cache & restart',
                        )),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
