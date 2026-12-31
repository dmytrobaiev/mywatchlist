import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Centralized tactile feedback helper (adapted from Niro's pervasive haptics).
///
/// Centralizing haptics avoids ad-hoc `HapticFeedback` calls across screens,
/// respects a global [enabled] toggle, and safely no-ops on platforms without
/// haptic motors.
abstract final class AppHaptics {
  static bool enabled = true;

  static bool get _supported =>
      enabled &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static void _fire(Future<void> Function() action) {
    if (!_supported) return;
    try {
      unawaited(action().catchError((Object _) {}));
    } catch (_) {
      // Pure Dart unit tests or background isolates without ServicesBinding.
    }
  }

  /// Subtle tick for tab switches, filter pills, and score steps.
  static void selection() => _fire(HapticFeedback.selectionClick);

  /// Light tap for `+1/-1` episode steps and bookmark toggles.
  static void light() => _fire(HapticFeedback.lightImpact);

  /// Medium impact for completing a title or picking up a reorder handle.
  static void medium() => _fire(HapticFeedback.mediumImpact);

  /// Confirmation cue when a sync drain or save finishes cleanly.
  static void success() => _fire(HapticFeedback.lightImpact);

  /// Distinct cue for destructive actions or sync warnings.
  static void warning() => _fire(HapticFeedback.heavyImpact);
}
