import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart' show loadingCenter;
import 'package:mywatchlist/domain/models/enums.dart' show combinedStatusMap;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';

IconData _statusFabIcon(String? status) => switch (status) {
      'watching' || 'reading' => Icons.play_arrow_rounded,
      'completed' => Icons.check_rounded,
      'plan_to_watch' || 'plan_to_read' => Icons.bookmark_rounded,
      'on_hold' => Icons.pause_rounded,
      'dropped' => Icons.close_rounded,
      _ => Icons.add_rounded,
    };

/// Edit button: spinner while loading, extended status button when [extended]
/// is true (displaying status icon, status label, and optional star + score in
/// master's style), transitioning smoothly into a circular compact status-icon
/// button when scrolled ([extended] == false). Null when the details failed to
/// load.
Widget? buildDetailFab({
  required DetailData data,
  bool editOpen = false,
  required VoidCallback onPressed,
  bool extended = true,
  String? liveStatus,
  int? liveScore,
  bool deletedOptimistically = false,
}) {
  final content = data.content;
  if (content == null) {
    if (data.state == DetailLoadState.failed) return null;
    return FloatingActionButton(onPressed: () {}, child: loadingCenter());
  }
  final status = deletedOptimistically
      ? null
      : (liveStatus ?? content.myListStatus?.status);
  final statusLabel = status == null ? null : combinedStatusMap[status];
  final score = deletedOptimistically
      ? 0
      : (liveScore ?? content.myListStatus?.score ?? 0);
  final showScore = score > 0 && status != 'completed';
  final isExtended = status != null && extended;
  final statusIcon = Icon(_statusFabIcon(status));
  return Builder(builder: (context) {
    final role = AppColors.of(context).statusOf(status);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(
        begin: isExtended ? 1.0 : 0.0,
        end: isExtended ? 1.0 : 0.0,
      ),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) {
        final progress = t.clamp(0.0, 1.0);
        final radius = lerpDouble(28.0, 16.0, progress)!;
        final endPadding = lerpDouble(16.0, 20.0, progress)!;
        return FloatingActionButton.extended(
          heroTag: 'extended-floating',
          onPressed: onPressed,
          isExtended: true,
          extendedIconLabelSpacing: 0,
          extendedPadding: EdgeInsetsDirectional.only(
            start: 16.0,
            end: endPadding,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
          icon: statusIcon,
          label: ClipRect(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: progress,
              child: Opacity(
                opacity: progress,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        statusLabel ?? S.current.Add_to_List,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (showScore) ...[
                        const SizedBox(width: 6),
                        const Icon(Icons.star_rounded, size: 18),
                        const SizedBox(width: 2),
                        Text(
                          '$score',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          backgroundColor: role?.container,
          foregroundColor: role?.onContainer,
        );
      },
    );
  });
}

/// FAB animator without the scale/rotation of the default one, so switching
/// between the extended and compact buttons only slides.
class NoScalingAnimation extends FloatingActionButtonAnimator {
  @override
  Offset getOffset(
      {required Offset begin, required Offset end, required double progress}) {
    return Offset(
      begin.dx + (end.dx - begin.dx) * progress,
      begin.dy + (end.dy - begin.dy) * progress,
    );
  }

  @override
  Animation<double> getRotationAnimation({required Animation<double> parent}) =>
      const AlwaysStoppedAnimation(1.0);

  @override
  Animation<double> getScaleAnimation({required Animation<double> parent}) =>
      const AlwaysStoppedAnimation(1.0);
}
