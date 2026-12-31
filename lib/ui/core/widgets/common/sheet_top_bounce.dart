import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Wraps a modal bottom sheet's visual container so that when an inner vertical
/// scrollable hits its top edge (`pixels <= minScrollExtent`) with scroll
/// momentum, the sheet bounces downward proportionally to the impact scroll
/// speed (slow scroll = small bounce, high speed = big bounce) and springs
/// smoothly back to rest without dismissing or declining the sheet.
class SheetTopBounce extends StatefulWidget {
  final Widget child;
  final bool enabled;

  const SheetTopBounce({
    super.key,
    required this.child,
    this.enabled = true,
  });

  /// Computes the downward bounce distance in logical pixels for a given
  /// impact speed in pixels/second. Returns `0.0` below the trigger threshold.
  ///
  /// Uses a slightly progressive curve so slow scrolls produce a small subtle
  /// bounce (~3–7 dp) while fast flings build all the way up to the full
  /// 56 dp bounce.
  @visibleForTesting
  static double amplitudeForSpeed(double pixelsPerSecond) {
    final speed = pixelsPerSecond.abs();
    if (speed < _minTriggerSpeed) return 0.0;
    final t = ((speed - _minTriggerSpeed) / (_maxReferenceSpeed - _minTriggerSpeed))
        .clamp(0.0, 1.0);
    final curved = math.pow(t, 1.35).toDouble();
    return _minAmplitude + (_maxAmplitude - _minAmplitude) * curved;
  }

  static const double _minTriggerSpeed = 120.0;
  static const double _maxReferenceSpeed = 4200.0;
  static const double _minAmplitude = 3.0;
  static const double _maxAmplitude = 56.0;

  @override
  State<SheetTopBounce> createState() => _SheetTopBounceState();
}

class _SheetTopBounceState extends State<SheetTopBounce>
    with SingleTickerProviderStateMixin {
  static const Duration _cooldown = Duration(milliseconds: 160);
  static const Duration _speedFreshWindow = Duration(milliseconds: 140);

  late final AnimationController _controller = AnimationController(vsync: this);
  final ValueNotifier<double> _offset = ValueNotifier<double>(0.0);
  Animation<double>? _animation;

  bool _wasScrolledDown = false;
  double _lastPixels = 0.0;
  DateTime? _lastUpdateAt;
  double _recentUpSpeed = 0.0;
  DateTime? _speedAt;
  DateTime? _lastBounceAt;

  @override
  void dispose() {
    _controller.dispose();
    _offset.dispose();
    super.dispose();
  }

  void _cancelBounce() {
    if (_controller.isAnimating) {
      _controller.stop();
    }
    _animation = null;
    if (_offset.value != 0.0) {
      _offset.value = 0.0;
    }
  }

  double _freshUpSpeed(DateTime now) {
    final at = _speedAt;
    if (at == null || now.difference(at) > _speedFreshWindow) return 0.0;
    return _recentUpSpeed;
  }

  void _recordUpSpeed(double speed, DateTime now) {
    if (speed <= 0) return;
    final prev = _freshUpSpeed(now);
    // Track actual impact speed closely (rather than locking onto an earlier
    // peak) so a fling that slowed down before hitting 0 produces a small bounce.
    _recentUpSpeed = prev > 0 ? (prev * 0.35 + speed * 0.65) : speed;
    _speedAt = now;
  }

  void _triggerBounce(double speedPxPerSec) {
    if (!widget.enabled || !mounted) return;
    final amplitude = SheetTopBounce.amplitudeForSpeed(speedPxPerSec);
    if (amplitude <= 0.0) return;

    final now = DateTime.now();
    if (_lastBounceAt != null && now.difference(_lastBounceAt!) < _cooldown) {
      return;
    }
    _lastBounceAt = now;
    _wasScrolledDown = false;
    _recentUpSpeed = 0.0;
    _speedAt = null;

    final t = ((amplitude - SheetTopBounce._minAmplitude) /
            (SheetTopBounce._maxAmplitude - SheetTopBounce._minAmplitude))
        .clamp(0.0, 1.0);
    final totalMs = 220 + (t * 240).round();

    _controller.stop();
    _controller.duration = Duration(milliseconds: totalMs);
    final startOffset = _offset.value;
    final peak = math.max(startOffset, amplitude);
    final anim = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: startOffset, end: peak)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 24,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: peak, end: 0.0)
            .chain(CurveTween(curve: Curves.easeOutQuart)),
        weight: 76,
      ),
    ]).animate(_controller);
    _animation = anim;

    void tick() {
      if (identical(_animation, anim)) {
        _offset.value = anim.value.clamp(0.0, SheetTopBounce._maxAmplitude);
      }
    }

    _controller.addListener(tick);
    unawaited(
      _controller.forward(from: 0.0).whenComplete(() {
        _controller.removeListener(tick);
        if (identical(_animation, anim)) {
          _animation = null;
          _offset.value = 0.0;
        }
      }),
    );
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (!widget.enabled) return false;
    if (notification.metrics.axis != Axis.vertical) return false;

    final metrics = notification.metrics;
    final atTop = metrics.pixels <= metrics.minScrollExtent + 0.5;
    final now = DateTime.now();

    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) {
        _cancelBounce();
        _recentUpSpeed = 0.0;
        _speedAt = null;
      }
      _lastPixels = metrics.pixels;
      _lastUpdateAt = now;
      if (!atTop) _wasScrolledDown = true;
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? (metrics.pixels - _lastPixels);
      final wasAboveTop = _lastPixels > metrics.minScrollExtent + 0.5;

      // Only sample velocity while still above the top edge so the final
      // clamped micro-step into 0 never dilutes the impact speed.
      if (!atTop && delta < 0 && _lastUpdateAt != null) {
        final dtSec = now.difference(_lastUpdateAt!).inMicroseconds / 1e6;
        if (dtSec > 0.0005 && dtSec < 0.25) {
          final instantSpeed = (-delta) / dtSec;
          _recordUpSpeed(instantSpeed, now);
        }
      } else if (delta > 1.0) {
        _recentUpSpeed = 0.0;
        _speedAt = null;
      }

      _lastPixels = metrics.pixels;
      _lastUpdateAt = now;

      if (!atTop) {
        _wasScrolledDown = true;
      } else if (wasAboveTop && _wasScrolledDown) {
        final speed = _freshUpSpeed(now);
        if (speed > 0) {
          _triggerBounce(speed);
        }
      }
      return false;
    }

    if (notification is OverscrollNotification) {
      if (notification.overscroll < 0 && _wasScrolledDown) {
        final overscrollSpeed = notification.velocity.abs();
        final speed = overscrollSpeed > 0 ? overscrollSpeed : _freshUpSpeed(now);
        if (speed > 0) {
          _triggerBounce(speed);
        }
      }
      return false;
    }

    if (notification is ScrollEndNotification) {
      _recentUpSpeed = 0.0;
      _speedAt = null;
      _lastUpdateAt = null;
      if (atTop) {
        _wasScrolledDown = false;
      }
      return false;
    }

    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScrollNotification,
      child: ValueListenableBuilder<double>(
        valueListenable: _offset,
        builder: (_, dy, child) => Transform.translate(
          offset: Offset(0, dy),
          transformHitTests: false,
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}
