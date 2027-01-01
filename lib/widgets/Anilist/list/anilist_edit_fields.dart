import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_list_look.dart' show anilistFaceIcon;
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/user/edit/edit_fields.dart';

// The controls of the AniList edit sheet. They draw like MyAnimeList's Quick Edit fields (same
// sizes, fills, rings and motion) but work on AniList's six statuses and its five score
// formats, and stay in the AniList app.

/// AniList's statuses in the order of the sheet's circles (MyAnimeList's order, Rewatching
/// next to Watching).
const List<String> anilistEditStatuses = [
  'CURRENT',
  'REPEATING',
  'COMPLETED',
  'PAUSED',
  'DROPPED',
  'PLANNING',
];

/// Colour of an AniList status (the theme's status tokens, Rewatching its own).
Color anilistEditStatusColor(BuildContext context, String? status) {
  final colors = AppColors.of(context);
  if (status == 'REPEATING') return colors.rewatching.color;
  final mal = switch (status) {
    'CURRENT' => 'watching',
    'COMPLETED' => 'completed',
    'PAUSED' => 'on_hold',
    'DROPPED' => 'dropped',
    'PLANNING' => 'plan_to_watch',
    _ => null,
  };
  return colors.statusOf(mal)?.color ?? Theme.of(context).colorScheme.outline;
}

IconData anilistEditStatusIcon(String? status) => switch (status) {
      'CURRENT' => Icons.play_arrow_outlined,
      'REPEATING' => Icons.replay_rounded,
      'COMPLETED' => Icons.check_rounded,
      'PAUSED' => Icons.pause_rounded,
      'DROPPED' => Icons.close_rounded,
      'PLANNING' => Icons.bookmark_border_rounded,
      _ => Icons.add_rounded,
    };

/// Stadium pill with the status name in its colour; colour, size and label animate.
class AnilistStatusBadge extends StatelessWidget {
  final String status;
  final bool isAnime;
  const AnilistStatusBadge({super.key, required this.status, required this.isAnime});

  @override
  Widget build(BuildContext context) {
    final color = anilistEditStatusColor(context, status);
    final label = AnilistLabels.listStatus(status, anime: isAnime);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: ShapeDecoration(color: color.withValues(alpha: 0.16), shape: const StadiumBorder()),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 0.18), end: Offset.zero).animate(animation),
              child: child,
            ),
          ),
          child: Text(
            label,
            key: ValueKey(label),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

/// The six status circles of [anilistEditStatuses]; [status] null = none picked (the bulk
/// edit's "unchanged"). A tap on the picked circle calls [onCleared] when given.
class AnilistStatusRow extends StatelessWidget {
  final String? status;
  final bool isAnime;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final VoidCallback? onCleared;

  const AnilistStatusRow({
    super.key,
    required this.status,
    required this.isAnime,
    required this.onChanged,
    this.onCleared,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, constraints) {
      // Six circles fit a 320 dp sheet: they shrink rather than overflow.
      const gap = 6.0;
      final n = anilistEditStatuses.length;
      final fit = (constraints.maxWidth - gap * (n - 1)) / n;
      final size = fit.isFinite ? fit.clamp(36.0, 52.0) : 52.0;
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final value in anilistEditStatuses)
            _StatusCircle(
              key: ValueKey('al-edit-status-$value'),
              color: anilistEditStatusColor(context, value),
              icon: anilistEditStatusIcon(value),
              label: AnilistLabels.listStatus(value, anime: isAnime),
              size: size,
              selected: value == status,
              disabled: !enabled,
              inactiveBg: editControlFill(scheme),
              inactiveBorder: editControlBorder(scheme),
              onTap: () {
                if (value != status) {
                  onChanged(value);
                } else {
                  onCleared?.call();
                }
              },
            ),
        ],
      );
    });
  }
}

class _StatusCircle extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String label;
  final double size;
  final bool selected;
  final bool disabled;
  final Color inactiveBg;
  final BorderSide inactiveBorder;
  final VoidCallback onTap;

  const _StatusCircle({
    super.key,
    required this.color,
    required this.icon,
    required this.label,
    required this.size,
    required this.selected,
    required this.disabled,
    required this.inactiveBg,
    required this.inactiveBorder,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Material(
          color: selected ? color.withValues(alpha: 0.16) : inactiveBg,
          shape: CircleBorder(side: selected ? BorderSide(color: color, width: 2) : inactiveBorder),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: disabled ? null : onTap,
            child: SizedBox.square(
              dimension: size,
              child: Center(
                child: Icon(
                  icon,
                  size: size * 0.46,
                  color: disabled && !selected ? color.withValues(alpha: 0.5) : color,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The score in the account's format, on AniList's raw 0-100 value: MyAnimeList's 1-10 blocks
/// for POINT_10, a slider for POINT_100 and POINT_10_DECIMAL, five stars or three faces.
/// "Clear" takes the score off; [onChanged] gets the new raw value (0 = not scored).
class AnilistScoreField extends StatelessWidget {
  final AnilistScoreFormat format;
  final int raw;
  final bool enabled;
  final ValueChanged<int> onChanged;

  /// The caption; null = "Score".
  final String? label;

  const AnilistScoreField({
    super.key,
    required this.format,
    required this.raw,
    required this.onChanged,
    this.enabled = true,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    if (format == AnilistScoreFormat.point10 && label == null) {
      return ScoreBlockBar(
        key: const ValueKey('al-edit-score-blocks'),
        score: format.fromRaw(raw).round(),
        enabled: enabled,
        onChanged: (v) => onChanged(format.toRaw(v.toDouble())),
      );
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scored = raw > 0;
    final value = switch (format) {
      AnilistScoreFormat.point5 => '${format.fromRaw(raw).round()}/5',
      AnilistScoreFormat.point3 => '',
      _ => format.format(raw),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 32,
          child: Row(
            children: [
              Flexible(
                child: Text(
                  label ?? S.current.Score,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              if (scored) ...[
                const SizedBox(width: 10),
                InkWell(
                  key: const ValueKey('al-edit-score-clear'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: enabled
                      ? () {
                          HapticFeedback.selectionClick();
                          onChanged(0);
                        }
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Text(S.current.Clear,
                        style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
                  ),
                ),
              ],
              const Spacer(),
              if (scored && value.isNotEmpty)
                Text(
                  value,
                  key: const ValueKey('al-edit-score-value'),
                  semanticsLabel: format == AnilistScoreFormat.point5
                      ? S.current.Ald_Score_Stars(format.fromRaw(raw).round())
                      : null,
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, height: 1.0),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        switch (format) {
          AnilistScoreFormat.point5 => _Symbols(
              count: 5,
              selected: format.fromRaw(raw).round(),
              enabled: enabled,
              icon: (i, on) => on ? Icons.star_rounded : Icons.star_outline_rounded,
              color: (context, i) => AppColors.of(context).score.color,
              label: (i) => S.current.Ald_Score_Stars(i),
              onSelected: (v) => onChanged(format.toRaw(v.toDouble())),
            ),
          AnilistScoreFormat.point3 => _Symbols(
              count: 3,
              selected: format.fromRaw(raw).round(),
              enabled: enabled,
              // Faces are distinct shapes: only the picked one is coloured.
              exclusive: true,
              icon: (i, on) => anilistFaceIcon(i),
              color: (context, i) => Theme.of(context).colorScheme.primary,
              label: (i) => switch (i) {
                1 => S.current.Ald_Score_Face_Sad,
                2 => S.current.Ald_Score_Face_Neutral,
                _ => S.current.Ald_Score_Face_Happy,
              },
              onSelected: (v) => onChanged(format.toRaw(v.toDouble())),
            ),
          _ => _ScoreSlider(format: format, raw: raw, enabled: enabled, onChanged: onChanged),
        },
      ],
    );
  }
}

class _ScoreSlider extends StatelessWidget {
  final AnilistScoreFormat format;
  final int raw;
  final bool enabled;
  final ValueChanged<int> onChanged;

  const _ScoreSlider({required this.format, required this.raw, required this.enabled, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final max = format.max;
    final value = format.fromRaw(raw).clamp(0, max).toDouble();
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(trackHeight: 6),
      child: Slider(
        key: const ValueKey('al-edit-score-slider'),
        value: value,
        max: max,
        divisions: (max / format.step).round(),
        label: raw > 0 ? format.format(raw) : null,
        onChanged: enabled ? (v) => onChanged(format.toRaw(v)) : null,
      ),
    );
  }
}

/// A row of tappable symbols (stars, faces) in the sheet's pill fills. Tapping the picked one
/// again clears the score.
class _Symbols extends StatelessWidget {
  final int count;
  final int selected;
  final bool enabled;
  final bool exclusive;
  final IconData Function(int index, bool on) icon;
  final Color Function(BuildContext context, int index) color;
  final String Function(int index) label;
  final ValueChanged<int> onSelected;

  const _Symbols({
    required this.count,
    required this.selected,
    required this.enabled,
    required this.icon,
    required this.color,
    required this.label,
    required this.onSelected,
    this.exclusive = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = editControlFill(scheme);
    return Row(
      children: [
        for (var i = 1; i <= count; i++) ...[
          if (i > 1) const SizedBox(width: 6),
          Expanded(
            child: Builder(builder: (context) {
              final on = exclusive ? selected == i : selected >= i;
              return Tooltip(
                message: label(i),
                child: Semantics(
                  button: true,
                  selected: on,
                  label: label(i),
                  child: Material(
                    color: on ? color(context, i).withValues(alpha: 0.16) : fill,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey('al-edit-score-symbol-$i'),
                      onTap: enabled
                          ? () {
                              HapticFeedback.selectionClick();
                              onSelected(selected == i ? 0 : i);
                            }
                          : null,
                      child: SizedBox(
                        height: 44,
                        child: Icon(icon(i, on), size: 26, color: on ? color(context, i) : scheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }
}

/// Label on the left, switch on the right, in the sheet's pill fill.
class AnilistSwitchRow extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const AnilistSwitchRow({
    super.key,
    required this.label,
    required this.icon,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: enabled ? () => onChanged(!value) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
              Switch(value: value, onChanged: enabled ? onChanged : null),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reports its child's laid-out size after layout, so the sheet can fit its content.
class AnilistMeasureSize extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onChange;

  const AnilistMeasureSize({super.key, required this.onChange, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _MeasureSizeBox(onChange);

  @override
  void updateRenderObject(BuildContext context, _MeasureSizeBox renderObject) {
    renderObject.onChange = onChange;
  }
}

class _MeasureSizeBox extends RenderProxyBox {
  ValueChanged<Size> onChange;
  Size? _last;

  _MeasureSizeBox(this.onChange);

  @override
  void performLayout() {
    super.performLayout();
    final size = child?.size;
    if (size != null && size != _last) {
      _last = size;
      WidgetsBinding.instance.addPostFrameCallback((_) => onChange(size));
    }
  }
}
