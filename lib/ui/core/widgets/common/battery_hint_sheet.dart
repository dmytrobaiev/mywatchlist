import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Checks and opens Android's Battery Optimization settings via `MainActivity`'s
/// `com.teen.mywatchlist/app` MethodChannel (no restricted permission required).
class BatteryOptimizationService {
  BatteryOptimizationService({
    MethodChannel? channel,
    bool? isAndroidOverride,
  })  : _channel = channel ?? const MethodChannel('com.teen.mywatchlist/app'),
        _isAndroidOverride = isAndroidOverride;

  static final BatteryOptimizationService instance = BatteryOptimizationService();

  static const String dismissedPrefKey = 'battery_hint_dismissed_v1';

  final MethodChannel _channel;
  final bool? _isAndroidOverride;

  bool get isAndroid => _isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

  /// True when Android is NOT restricting this app's background work (or on non-Android).
  Future<bool> isIgnoringOptimizations() async {
    if (!isAndroid) return true;
    try {
      final result =
          await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations');
      return result ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Opens `Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS`.
  Future<bool> openSettings() async {
    if (!isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openBatteryOptimizationSettings');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isDismissed([SharedPreferences? prefs]) async {
    final p = prefs ?? await SharedPreferences.getInstance();
    return p.getBool(dismissedPrefKey) ?? false;
  }

  Future<void> markDismissed([SharedPreferences? prefs]) async {
    final p = prefs ?? await SharedPreferences.getInstance();
    await p.setBool(dismissedPrefKey, true);
  }

  /// Shows [BatteryHintSheet] once on Android when battery optimization is still restricting
  /// the app and the user has not previously dismissed the hint.
  Future<void> maybePrompt(BuildContext context) async {
    if (!isAndroid) return;
    if (await isDismissed()) return;
    if (await isIgnoringOptimizations()) return;
    if (!context.mounted) return;
    await showBatteryHintSheet(context, service: this);
  }
}

/// Opens the contextual Android battery optimization hint bottom sheet.
Future<void> showBatteryHintSheet(
  BuildContext context, {
  BatteryOptimizationService? service,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => BatteryHintSheet(
      service: service ?? BatteryOptimizationService.instance,
    ),
  );
}

/// Contextual hint helping users allow unrestricted background execution so
/// WorkManager polling and airing alerts fire reliably on aggressive OEM ROMs.
class BatteryHintSheet extends StatelessWidget {
  const BatteryHintSheet({
    super.key,
    required this.service,
  });

  final BatteryOptimizationService service;

  Future<void> _dismiss(BuildContext context) async {
    await service.markDismissed();
    if (context.mounted) Navigator.of(context).pop();
  }

  Future<void> _openSettings(BuildContext context) async {
    await service.markDismissed();
    await service.openSettings();
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.current;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.battery_saver_outlined, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  s.Are_Battery_Title,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            s.Are_Battery_Body,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => _dismiss(context),
                child: Text(s.Are_Battery_Not_Now),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: () => _openSettings(context),
                child: Text(s.Are_Battery_Open_Settings),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
