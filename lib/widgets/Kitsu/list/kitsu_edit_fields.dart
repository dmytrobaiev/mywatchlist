import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuRatingSystem;
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_rating.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_rows.dart' show kitsuStatusLabel;
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/user/edit/edit_fields.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

// The controls of the Kitsu edit sheet and bulk sheet. They draw like MyAnimeList's Quick Edit
// fields (same sizes, fills, rings and motion) but work on Kitsu's five statuses in Kitsu's
// words and on the rating system of the account, and stay in the Kitsu app.

/// Kitsu's statuses in the order of the sheet's circles (MyAnimeList's order).
const List<ListEntryStatus> kitsuEditStatuses = [
  ListEntryStatus.current,
  ListEntryStatus.completed,
  ListEntryStatus.onHold,
  ListEntryStatus.dropped,
  ListEntryStatus.planned,
];

/// Colour of a status (the theme's status tokens), Rewatching its own.
Color kitsuEditStatusColor(BuildContext context, ListEntryStatus? status, {bool reconsuming = false}) {
  if (reconsuming && status == ListEntryStatus.current) return AppColors.of(context).rewatching.color;
  return status?.colors(context).color ?? Theme.of(context).colorScheme.outline;
}

IconData kitsuEditStatusIcon(ListEntryStatus? status) => switch (status) {
      ListEntryStatus.current => Icons.play_arrow_outlined,
      ListEntryStatus.completed => Icons.check_rounded,
      ListEntryStatus.onHold => Icons.pause_rounded,
      ListEntryStatus.dropped => Icons.close_rounded,
      ListEntryStatus.planned => Icons.bookmark_border_rounded,
      null => Icons.add_rounded,
    };

/// Stadium pill with the status name in its colour; colour, size and label animate.
class KitsuStatusBadge extends StatelessWidget {
  final ListEntryStatus status;
  final bool isAnime;
  const KitsuStatusBadge({super.key, required this.status, required this.isAnime});

  @override
  Widget build(BuildContext context) {
    final color = kitsuEditStatusColor(context, status);
    final label = kitsuStatusLabel(status, isAnime: isAnime);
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

/// The five status circles of [kitsuEditStatuses]; [status] null = none picked (the bulk
/// edit's "unchanged"). A tap on the picked circle calls [onCleared] when given.
class KitsuStatusRow extends StatelessWidget {
  final ListEntryStatus? status;
  final bool isAnime;
  final bool enabled;
  final ValueChanged<ListEntryStatus> onChanged;
  final VoidCallback? onCleared;

  const KitsuStatusRow({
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
      const gap = 6.0;
      final n = kitsuEditStatuses.length;
      final fit = (constraints.maxWidth - gap * (n - 1)) / n;
      final size = fit.isFinite ? fit.clamp(36.0, 52.0) : 52.0;
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final value in kitsuEditStatuses)
            _StatusCircle(
              key: ValueKey('kitsu-edit-status-${value.name}'),
              color: kitsuEditStatusColor(context, value),
              icon: kitsuEditStatusIcon(value),
              label: kitsuStatusLabel(value, isAnime: isAnime),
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

/// The rating in the account's system, on Kitsu's `ratingTwenty` (2-20, 0 = not rated): four
/// faces (Simple), a slider of half stars out of 5 (Regular) or of half points out of 10
/// (Advanced). "Clear" takes the rating off; [onChanged] gets the new value.
class KitsuRatingField extends StatelessWidget {
  final KitsuRatingSystem system;
  final int twenty;
  final bool enabled;
  final ValueChanged<int> onChanged;

  const KitsuRatingField({
    super.key,
    required this.system,
    required this.twenty,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rated = twenty > 0;
    final steps = KitsuRating.steps(system);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 32,
          child: Row(
            children: [
              Flexible(
                child: Text(
                  S.current.Kr_My_Rating,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              if (rated) ...[
                const SizedBox(width: 10),
                InkWell(
                  key: const ValueKey('kitsu-edit-rating-clear'),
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
              if (rated && system != KitsuRatingSystem.simple)
                KitsuRatingBadge(key: const ValueKey('kitsu-edit-rating-value'), twenty: twenty, system: system, size: 20),
            ],
          ),
        ),
        const SizedBox(height: 4),
        if (system == KitsuRatingSystem.simple)
          _Faces(twenty: twenty, enabled: enabled, onChanged: onChanged)
        else
          SliderTheme(
            data: SliderTheme.of(context).copyWith(trackHeight: 6),
            child: Slider(
              key: const ValueKey('kitsu-edit-rating-slider'),
              // 0 = not rated, then each step of the system.
              value: rated ? (steps.indexOf(KitsuRating.snap(twenty, system)) + 1).toDouble() : 0,
              max: steps.length.toDouble(),
              divisions: steps.length,
              label: rated ? KitsuRating.text(twenty, system) : null,
              onChanged: enabled
                  ? (v) {
                      final i = v.round();
                      onChanged(i == 0 ? 0 : steps[i - 1]);
                    }
                  : null,
            ),
          ),
      ],
    );
  }
}

/// The four faces of the Simple system; tapping the picked one again clears the rating.
class _Faces extends StatelessWidget {
  final int twenty;
  final bool enabled;
  final ValueChanged<int> onChanged;

  const _Faces({required this.twenty, required this.enabled, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = editControlFill(scheme);
    final picked = twenty > 0 ? KitsuRating.simpleIndex(twenty) : -1;
    return Row(
      children: [
        for (var i = 0; i < KitsuRating.simpleSteps.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Tooltip(
              message: KitsuRating.simpleLabel(i),
              child: Semantics(
                button: true,
                selected: picked == i,
                label: KitsuRating.simpleLabel(i),
                child: Material(
                  color: picked == i ? scheme.primary.withValues(alpha: 0.16) : fill,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: ValueKey('kitsu-edit-rating-face-$i'),
                    onTap: enabled
                        ? () {
                            HapticFeedback.selectionClick();
                            onChanged(picked == i ? 0 : KitsuRating.simpleSteps[i]);
                          }
                        : null,
                    child: SizedBox(
                      height: 44,
                      child: Icon(KitsuRating.simpleIcon(i),
                          size: 26, color: picked == i ? scheme.primary : scheme.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Label on the left, switch on the right, in the sheet's pill fill.
class KitsuSwitchRow extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const KitsuSwitchRow({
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
class KitsuMeasureSize extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onChange;

  const KitsuMeasureSize({super.key, required this.onChange, required super.child});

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
