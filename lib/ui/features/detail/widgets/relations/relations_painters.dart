import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart' show readableOn;

/// Shared geometry for the Watch Order vertical rail so main entries, detour
/// branches, and the Today divider align on the exact same vertical axis.
const double kRelationsRailOuterPad = 12.0;
const double kRelationsSpineWidth = 26.0;

/// Draws the vertical timeline spine and neutral numbered node for a
/// main-story entry.
///
/// Only completed entries receive a solid neutral fill; all other states
/// (watching, planned, on-hold, dropped, unlisted) render as a clean hollow
/// outline, while the optically centered 1-based [orderNumber] marks its
/// chronological position on the main route.
class TimelineMainNodePainter extends CustomPainter {
  final int orderNumber;
  final TextDirection textDirection;
  final Color topLineColor;
  final Color bottomLineColor;
  final Color nodeColor;
  final Color? glyphColor;
  final Color currentRingColor;
  final bool isCurrent;
  final bool isCompleted;
  final bool isWatching;
  final bool isPlanned;
  final bool isOnHold;
  final bool isDropped;
  final bool drawTop;
  final bool drawBottom;
  final bool topDashed;
  final bool bottomDashed;

  const TimelineMainNodePainter({
    required this.orderNumber,
    this.textDirection = TextDirection.ltr,
    required this.topLineColor,
    required this.bottomLineColor,
    required this.nodeColor,
    this.glyphColor,
    required this.currentRingColor,
    required this.isCurrent,
    required this.isCompleted,
    required this.isWatching,
    required this.isPlanned,
    required this.isOnHold,
    required this.isDropped,
    required this.drawTop,
    required this.drawBottom,
    required this.topDashed,
    required this.bottomDashed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    const nodeRadius = 9.5;
    const clearRadius = nodeRadius + 2.5;
    final isFilled = isCompleted;
    final resolvedGlyph = isFilled
        ? (glyphColor ?? readableOn(nodeColor))
        : (glyphColor ?? nodeColor);

    final topPaint = Paint()
      ..color = topLineColor
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final bottomPaint = Paint()
      ..color = bottomLineColor
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    if (drawTop && cy - clearRadius > 0) {
      drawTimelineVerticalLine(
        canvas,
        cx,
        0,
        cy - clearRadius,
        topPaint,
        topDashed,
      );
    }
    if (drawBottom && cy + clearRadius < size.height) {
      drawTimelineVerticalLine(
        canvas,
        cx,
        cy + clearRadius,
        size.height,
        bottomPaint,
        bottomDashed,
      );
    }

    if (isFilled) {
      canvas.drawCircle(
        Offset(cx, cy),
        nodeRadius,
        Paint()..color = nodeColor,
      );
    } else {
      // Non-completed entry (watching, planned, on-hold, dropped, unlisted):
      // clean hollow neutral circle.
      canvas.drawCircle(
        Offset(cx, cy),
        nodeRadius,
        Paint()
          ..color = nodeColor
          ..strokeWidth = 1.5
          ..style = PaintingStyle.stroke,
      );
    }

    // Optically centered 1-based main-story index inside the bullet node:
    // align numeral cap-height midpoint against the alphabetic baseline so
    // font descent padding never shifts digits above center.
    final fontSize = orderNumber >= 100
        ? 8.0
        : (orderNumber >= 10 ? 9.5 : 10.5);
    final tp = TextPainter(
      text: TextSpan(
        text: '$orderNumber',
        style: TextStyle(
          color: resolvedGlyph,
          fontSize: fontSize,
          fontWeight: FontWeight.w500,
          height: 1.0,
        ),
      ),
      textDirection: textDirection,
      textHeightBehavior: const TextHeightBehavior(
        applyHeightToFirstAscent: false,
        applyHeightToLastDescent: false,
      ),
      maxLines: 1,
    )..layout();
    final baseline =
        tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    final visualCenterY = baseline - fontSize * 0.36;
    tp.paint(canvas, Offset(cx - tp.width * 0.5, cy - visualCenterY));
  }

  @override
  bool shouldRepaint(covariant TimelineMainNodePainter old) =>
      old.orderNumber != orderNumber ||
      old.textDirection != textDirection ||
      old.topLineColor != topLineColor ||
      old.bottomLineColor != bottomLineColor ||
      old.nodeColor != nodeColor ||
      old.glyphColor != glyphColor ||
      old.currentRingColor != currentRingColor ||
      old.isCurrent != isCurrent ||
      old.isCompleted != isCompleted ||
      old.isWatching != isWatching ||
      old.isPlanned != isPlanned ||
      old.isOnHold != isOnHold ||
      old.isDropped != isDropped ||
      old.drawTop != drawTop ||
      old.drawBottom != drawBottom ||
      old.topDashed != topDashed ||
      old.bottomDashed != bottomDashed;
}

/// Draws the unbroken vertical spine with an optional crisp straight horizontal
/// tick mark pointing toward a detour branch or expanded detour entry, colored
/// by [tickColor] to reflect the item's tracking status. Set [tickOpacity] to
/// `0` for plain spine segments.
class TimelineDetourTickPainter extends CustomPainter {
  static const double _tickLength = 9.0;
  static const double _tickStartOffset = 1.0;

  final Color spineColor;
  final Color? tickColor;
  final double tickOpacity;
  final bool drawTop;
  final bool drawBottom;
  final bool dashed;
  final bool isRtl;

  const TimelineDetourTickPainter({
    required this.spineColor,
    this.tickColor,
    this.tickOpacity = 1.0,
    this.drawTop = true,
    required this.drawBottom,
    required this.dashed,
    this.isRtl = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;

    final spinePaint = Paint()
      ..color = spineColor
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    if (drawTop) {
      drawTimelineVerticalLine(canvas, cx, 0, cy, spinePaint, dashed);
    }
    if (drawBottom) {
      drawTimelineVerticalLine(canvas, cx, cy, size.height, spinePaint, dashed);
    }

    if (tickOpacity > 0) {
      final resolvedTick = tickColor ?? spineColor;
      final tickStartX =
          isRtl ? (cx - _tickStartOffset) : (cx + _tickStartOffset);
      final tickEndX = isRtl ? (cx - _tickLength) : (cx + _tickLength);
      final tickPaint = Paint()
        ..color = resolvedTick.withValues(alpha: resolvedTick.a * tickOpacity)
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(Offset(tickStartX, cy), Offset(tickEndX, cy), tickPaint);
    }
  }

  @override
  bool shouldRepaint(covariant TimelineDetourTickPainter old) =>
      old.spineColor != spineColor ||
      old.tickColor != tickColor ||
      old.tickOpacity != tickOpacity ||
      old.drawTop != drawTop ||
      old.drawBottom != drawBottom ||
      old.dashed != dashed ||
      old.isRtl != isRtl;
}

/// Paints a single unbroken vertical spine together with cascading horizontal
/// status-colored tick marks during detour expand/collapse transitions.
///
/// Tick 0 morphs smoothly from [collapsedCenterY] / [collapsedTickColor] to
/// `targetTickYs[0]` / `targetTickColors[0]` at full length; ticks 1..N-1
/// cascade down from [collapsedCenterY] to each row's center while drawing out
/// horizontally in their own status colors (and converge back into the single
/// collapsed tick on collapse).
class TimelineDetourTransitionSpinePainter extends CustomPainter {
  static const double _tickLength = 9.0;
  static const double _tickStartOffset = 1.0;

  final Color spineColor;
  final Color? collapsedTickColor;
  final List<Color> targetTickColors;
  final double progress;
  final double collapsedCenterY;
  final List<double> targetTickYs;
  final bool drawTop;
  final bool drawBottom;
  final bool dashed;
  final bool isRtl;

  const TimelineDetourTransitionSpinePainter({
    required this.spineColor,
    this.collapsedTickColor,
    this.targetTickColors = const [],
    required this.progress,
    required this.collapsedCenterY,
    required this.targetTickYs,
    required this.drawTop,
    required this.drawBottom,
    required this.dashed,
    this.isRtl = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final count = targetTickYs.length;
    final maxStagger = count > 1 ? ((count - 1).clamp(0, 4) * 0.045) : 0.0;
    const maxSpan = _tickLength - _tickStartOffset;
    final collapsedColor = collapsedTickColor ?? spineColor;

    final tickYs = List<double>.filled(count, collapsedCenterY);
    final tickSpans = List<double>.filled(count, 0.0);
    final tickAlphas = List<double>.filled(count, 0.0);
    final tickColors = List<Color>.filled(count, collapsedColor);

    for (var i = 0; i < count; i++) {
      final stagger = i.clamp(0, 4) * 0.045;
      final rawP = maxStagger > 0
          ? ((progress - stagger) / (1.0 - maxStagger)).clamp(0.0, 1.0)
          : progress;
      final p = Curves.easeInOutCubic.transform(rawP);
      final targetColor =
          i < targetTickColors.length ? targetTickColors[i] : spineColor;
      tickYs[i] = lerpDouble(collapsedCenterY, targetTickYs[i], p)!;
      if (i == 0) {
        tickSpans[i] = maxSpan;
        tickAlphas[i] = 1.0;
        tickColors[i] =
            Color.lerp(collapsedColor, targetColor, p) ?? targetColor;
      } else {
        final growP = Curves.easeOutCubic.transform(
          ((rawP - 0.12) / 0.88).clamp(0.0, 1.0),
        );
        tickSpans[i] = maxSpan * growP;
        tickAlphas[i] = (growP * 1.25).clamp(0.0, 1.0);
        tickColors[i] = targetColor;
      }
    }

    final spineStartY =
        drawTop ? 0.0 : (count > 0 ? tickYs.first : collapsedCenterY);
    final spineEndY =
        drawBottom ? size.height : (count > 0 ? tickYs.last : collapsedCenterY);

    final spinePaint = Paint()
      ..color = spineColor
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    if (spineEndY > spineStartY) {
      drawTimelineVerticalLine(
        canvas,
        cx,
        spineStartY,
        spineEndY,
        spinePaint,
        dashed,
      );
    }

    final tickStartX =
        isRtl ? (cx - _tickStartOffset) : (cx + _tickStartOffset);
    for (var i = 0; i < count; i++) {
      final span = tickSpans[i];
      final alpha = tickAlphas[i];
      if (span <= 0.25 || alpha <= 0.01) continue;
      final y = tickYs[i];
      final tickEndX = isRtl ? (tickStartX - span) : (tickStartX + span);
      final color = tickColors[i];
      final tickPaint = Paint()
        ..color = color.withValues(alpha: color.a * alpha)
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(Offset(tickStartX, y), Offset(tickEndX, y), tickPaint);
    }
  }

  @override
  bool shouldRepaint(covariant TimelineDetourTransitionSpinePainter old) {
    if (old.spineColor != spineColor ||
        old.collapsedTickColor != collapsedTickColor ||
        old.progress != progress ||
        old.collapsedCenterY != collapsedCenterY ||
        old.drawTop != drawTop ||
        old.drawBottom != drawBottom ||
        old.dashed != dashed ||
        old.isRtl != isRtl ||
        old.targetTickYs.length != targetTickYs.length ||
        old.targetTickColors.length != targetTickColors.length) {
      return true;
    }
    for (var i = 0; i < targetTickYs.length; i++) {
      if (old.targetTickYs[i] != targetTickYs[i]) return true;
    }
    for (var i = 0; i < targetTickColors.length; i++) {
      if (old.targetTickColors[i] != targetTickColors[i]) return true;
    }
    return false;
  }
}

/// Draws the solid-to-dashed spine transition at the `Coming up` divider with
/// a clean hollow neutral ring centered on the spine (with clear gaps above
/// and below) so it never collides with or darkens the timeline.
class TimelineTodaySpinePainter extends CustomPainter {
  static const double _ringRadius = 4.0;
  static const double _clearRadius = 6.5;

  final Color topLineColor;
  final Color bottomLineColor;
  final Color tickColor;
  final bool drawTop;
  final bool drawBottom;
  final bool isRtl;

  const TimelineTodaySpinePainter({
    required this.topLineColor,
    required this.bottomLineColor,
    required this.tickColor,
    required this.drawTop,
    required this.drawBottom,
    this.isRtl = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;

    if (drawTop && cy - _clearRadius > 0) {
      final topPaint = Paint()
        ..color = topLineColor
        ..strokeWidth = 1.75
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      drawTimelineVerticalLine(canvas, cx, 0, cy - _clearRadius, topPaint, false);
    }
    if (drawBottom && cy + _clearRadius < size.height) {
      final bottomPaint = Paint()
        ..color = bottomLineColor
        ..strokeWidth = 1.75
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      drawTimelineVerticalLine(
        canvas,
        cx,
        cy + _clearRadius,
        size.height,
        bottomPaint,
        true,
      );
    }

    canvas.drawCircle(
      Offset(cx, cy),
      _ringRadius,
      Paint()
        ..color = tickColor
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant TimelineTodaySpinePainter old) =>
      old.topLineColor != topLineColor ||
      old.bottomLineColor != bottomLineColor ||
      old.tickColor != tickColor ||
      old.drawTop != drawTop ||
      old.drawBottom != drawBottom ||
      old.isRtl != isRtl;
}

/// Draws a solid or rounded-dashed vertical segment on [canvas].
void drawTimelineVerticalLine(
  Canvas canvas,
  double x,
  double y1,
  double y2,
  Paint paint,
  bool dashed,
) {
  if (y2 <= y1) return;
  if (!dashed) {
    canvas.drawLine(Offset(x, y1), Offset(x, y2), paint);
    return;
  }
  var y = y1;
  while (y < y2) {
    final end = (y + 4.0).clamp(y, y2);
    canvas.drawLine(Offset(x, y), Offset(x, end), paint);
    y += 8.0;
  }
}
