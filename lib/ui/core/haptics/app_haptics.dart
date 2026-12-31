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

  /// Subtle tick for tab switches, filter pills, and score steps.
  static void selection() {
    if (!_supported) return;
    unawaited(HapticFeedback.selectionClick());
  }

  /// Light tap for `+1/-1` episode steps and bookmark toggles.
  static void light() {
    if (!_supported) return;
    unawaited(HapticFeedback.lightImpact());
  }

  /// Medium impact for completing a title or picking up a reorder handle.
  static void medium() {
    if (!_supported) return;
    unawaited(HapticFeedback.mediumImpact());
  }

  /// Confirmation cue when a sync drain or save finishes cleanly.
  static void success() {
    if (!_supported) return;
    unawaited(HapticFeedback.lightImpact());
  }

  /// Distinct cue for destructive actions or sync warnings.
  static void warning() {
    if (!_supported) return;
    unawaited(HapticFeedback.heavyImpact());
  }
}
