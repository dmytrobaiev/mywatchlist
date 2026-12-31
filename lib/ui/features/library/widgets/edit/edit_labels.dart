import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';

/// Labels of the edit sheet, read from `S` at build time so a language change
/// applies at once (the global status / score maps are English or frozen).

String statusLabel(String? status) => switch (status) {
      'watching' => S.current.Edit_Watching,
      'reading' => S.current.Edit_Reading,
      'completed' => S.current.Edit_Completed,
      'on_hold' => S.current.Edit_On_Hold,
      'dropped' => S.current.Edit_Dropped,
      'plan_to_watch' => S.current.Edit_Plan_To_Watch,
      'plan_to_read' => S.current.Edit_Plan_To_Read,
      _ => S.current.Select,
    };

/// Status colour of the app (the theme's status tokens, DailyAL's hues), manga
/// statuses and other trackers' statuses included; no status = `outline`.
Color statusColor(BuildContext context, String? status) =>
    AppColors.of(context).statusOf(status)?.color ??
    Theme.of(context).colorScheme.outline;

/// Icon representing a list status inside the Quick Edit status row.
IconData statusEditIcon(String? status) => switch (status) {
      'watching' || 'reading' => Icons.play_arrow_outlined,
      'completed' => Icons.check_rounded,
      'plan_to_watch' || 'plan_to_read' => Icons.bookmark_border_rounded,
      'on_hold' => Icons.pause_rounded,
      'dropped' => Icons.close_rounded,
      _ => Icons.add_rounded,
    };

/// Semantic accent colour for a 0–10 score badge (`Not Scored` through `Masterpiece`).
Color scoreBadgeColor(BuildContext context, int score) => switch (score) {
      1 || 2 => const Color(0xFFE53935),
      3 || 4 => const Color(0xFFFF7043),
      5 => const Color(0xFFFFA726),
      6 => const Color(0xFFFFCA28),
      7 => const Color(0xFF9CCC65),
      8 => const Color(0xFF66BB6A),
      9 => const Color(0xFF26A69A),
      10 => AppColors.of(context).score.color,
      _ => Theme.of(context).colorScheme.onSurfaceVariant,
    };

/// MAL's name of a 1-10 score; [score] 0 means no score.
String scoreLabel(int score) => switch (score) {
      1 => S.current.Appalling,
      2 => S.current.Horrible,
      3 => S.current.Very_Bad,
      4 => S.current.Bad,
      5 => S.current.Average,
      6 => S.current.Esl_Fine,
      7 => S.current.Good,
      8 => S.current.Very_Good,
      9 => S.current.Great,
      10 => S.current.Masterpiece,
      _ => S.current.Edit_No_Score,
    };

/// MAL rewatch / reread value 0-5.
String repeatValueLabel(int value) => switch (value) {
      1 => S.current.Esl_Very_Low,
      2 => S.current.Esl_Low,
      3 => S.current.Esl_Medium,
      4 => S.current.Esl_High,
      5 => S.current.Esl_Very_High,
      _ => S.current.Edit_Not_Set,
    };

/// MAL priority 0-2.
String priorityLabel(int value) => switch (value) {
      1 => S.current.Esl_Medium,
      2 => S.current.Esl_High,
      _ => S.current.Esl_Low,
    };
