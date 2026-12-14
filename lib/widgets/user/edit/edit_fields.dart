import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/user/edit/edit_labels.dart';
import 'package:mywatchlist/widgets/user/edit/edit_rules.dart';

/// Small spinner used in place of a field while it saves.
class SmallSpinner extends StatelessWidget {
  final Color? color;
  const SmallSpinner({super.key, this.color});

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(strokeWidth: 2, color: color),
      );
}

/// Caption above a field, with an optional trailing action. [hint] is accepted for the
/// callers that still pass it but is never drawn (DailyAL has no such caption).
class FieldCaption extends StatelessWidget {
  final String label;
  final String? hint;
  final Widget? action;
  const FieldCaption(this.label, {super.key, this.hint, this.action});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 32,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

/// Elevated control surface with crisp contrast against modal bottom sheets
/// in both Light and Dark/OLED themes.
Color editControlFill(ColorScheme scheme) => Color.alphaBlend(
      scheme.onSurface.withValues(alpha: 0.08),
      scheme.surfaceContainerHighest,
    );

/// Subtle border separating Quick Edit pill/circle controls from the sheet.
BorderSide editControlBorder(ColorScheme scheme) =>
    BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35));

/// Coloured stadium pill showing the current status name in its status system colour.
class StatusBadge extends StatelessWidget {
  final String? status;
  const StatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final color = statusColor(context, status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: ShapeDecoration(
        color: color.withValues(alpha: 0.16),
        shape: const StadiumBorder(),
      ),
      child: Text(
        statusLabel(status),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

/// Coloured stadium pill showing the score word (`Not Scored` .. `Masterpiece`),
/// tinted according to [score].
class ScoreBadge extends StatelessWidget {
  final int score;
  const ScoreBadge({super.key, required this.score});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scored = score > 0;
    final color = scoreBadgeColor(context, score);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: ShapeDecoration(
        color: scored
            ? color.withValues(alpha: 0.18)
            : editControlFill(scheme),
        shape: StadiumBorder(
          side: scored ? BorderSide.none : editControlBorder(scheme),
        ),
      ),
      child: Text(
        scoreLabel(score),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: scored ? color : scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

/// Five circular status icon buttons in reference order:
/// Watching/Reading, Completed, Plan to Watch/Read, On Hold, Dropped.
class StatusIconRow extends StatelessWidget {
  final String? status;
  final bool isAnime;
  final bool busy;
  final ValueChanged<String> onChanged;

  const StatusIconRow({
    super.key,
    required this.status,
    required this.isAnime,
    required this.onChanged,
    this.busy = false,
  });

  List<String> get _orderedStatuses => isAnime
      ? const [
          'watching',
          'completed',
          'on_hold',
          'dropped',
          'plan_to_watch',
        ]
      : const [
          'reading',
          'completed',
          'on_hold',
          'dropped',
          'plan_to_read',
        ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final statuses = _orderedStatuses;
    final inactiveBg = editControlFill(scheme);
    final inactiveBorder = editControlBorder(scheme);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (final value in statuses)
          _StatusCircleButton(
            value: value,
            selected: value == status,
            busy: busy && value == status,
            disabled: busy,
            inactiveBg: inactiveBg,
            inactiveBorder: inactiveBorder,
            inactiveFg: scheme.onSurfaceVariant,
            onTap: () {
              if (value != status) onChanged(value);
            },
          ),
      ],
    );
  }
}

class _StatusCircleButton extends StatelessWidget {
  final String value;
  final bool selected;
  final bool busy;
  final bool disabled;
  final Color inactiveBg;
  final BorderSide inactiveBorder;
  final Color inactiveFg;
  final VoidCallback onTap;

  const _StatusCircleButton({
    required this.value,
    required this.selected,
    required this.busy,
    required this.disabled,
    required this.inactiveBg,
    required this.inactiveBorder,
    required this.inactiveFg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = statusColor(context, value);
    final label = statusLabel(value);
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Material(
          color: selected ? color.withValues(alpha: 0.16) : inactiveBg,
          shape: CircleBorder(
            side: selected
                ? BorderSide(color: color, width: 2)
                : inactiveBorder,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: disabled ? null : onTap,
            child: SizedBox.square(
              dimension: 52,
              child: Center(
                child: busy
                    ? SmallSpinner(color: color)
                    : Icon(
                        statusEditIcon(value),
                        size: 24,
                        color: selected ? color : inactiveFg,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reference-style `[ value      /total ]  (v)  (^)` pill stepper.
///
/// Supports either a live [TextEditingController] (for directly typing episode /
/// chapter / volume counts) or a discrete integer [value] (for Score and
/// Rewatched counts).
class PillStepperField extends StatelessWidget {
  final TextEditingController? controller;
  final int? value;
  final String suffix;
  final int min;
  final int? max;
  final bool busy;
  final ValueChanged<int> onChanged;
  final String? semanticLabel;

  const PillStepperField({
    super.key,
    required this.controller,
    required this.suffix,
    required this.onChanged,
    this.min = 0,
    this.max,
    this.busy = false,
    this.semanticLabel,
  }) : value = null;

  const PillStepperField.value({
    super.key,
    required int this.value,
    required this.suffix,
    required this.onChanged,
    this.min = 0,
    this.max,
    this.busy = false,
    this.semanticLabel,
  }) : controller = null;

  int get _current => value ?? (int.tryParse(controller?.text ?? '') ?? 0);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final current = _current;
    final canDecrease = !busy && current > min;
    final canIncrease = !busy && (max == null || current < max!);

    final fill = editControlFill(scheme);
    final border = editControlBorder(scheme);

    Widget circleStep({
      required IconData icon,
      required String tooltip,
      required VoidCallback? onTap,
    }) =>
        Tooltip(
          message: tooltip,
          child: Material(
            color: fill,
            shape: CircleBorder(side: border),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox.square(
                dimension: 46,
                child: Icon(
                  icon,
                  size: 22,
                  color: onTap == null
                      ? scheme.onSurfaceVariant.withValues(alpha: 0.38)
                      : scheme.onSurface,
                ),
              ),
            ),
          ),
        );

    return Row(
      children: [
        Expanded(
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: ShapeDecoration(
              color: fill,
              shape: StadiumBorder(side: border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: busy
                      ? const Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: SmallSpinner(),
                        )
                      : controller != null
                          ? Semantics(
                              label: semanticLabel,
                              child: TextField(
                                controller: controller,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                textInputAction: TextInputAction.done,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                                decoration: const InputDecoration(
                                  isCollapsed: true,
                                  border: InputBorder.none,
                                ),
                                onSubmitted: (v) =>
                                    onChanged(int.tryParse(v) ?? min),
                              ),
                            )
                          : Semantics(
                              label: semanticLabel,
                              value: '$current',
                              child: Text(
                                '$current',
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                ),
                if (suffix.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    suffix,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        circleStep(
          icon: Icons.keyboard_arrow_down_rounded,
          tooltip: S.current.Edit_Decrease,
          onTap: canDecrease ? () => onChanged(current - 1) : null,
        ),
        const SizedBox(width: 8),
        circleStep(
          icon: Icons.keyboard_arrow_up_rounded,
          tooltip: S.current.Edit_Increase,
          onTap: canIncrease ? () => onChanged(current + 1) : null,
        ),
      ],
    );
  }
}

/// Button showing the list status; opens the status picker.
class StatusButton extends StatelessWidget {
  final String? status;
  final bool busy;
  final bool isAnime;
  final ValueChanged<String> onChanged;

  const StatusButton({
    super.key,
    required this.status,
    required this.isAnime,
    required this.onChanged,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = statusColor(context, status);
    return SizedBox(
      height: 48,
      width: double.infinity,
      // Tonal, regular weight, like DailyAL's status button.
      child: FilledButton.tonal(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          backgroundColor: scheme.surfaceContainerHighest,
          foregroundColor: scheme.onSurface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onPressed: busy ? null : () => _pick(context),
        child: busy
            ? const SmallSpinner()
            : Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration:
                        BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      statusLabel(status),
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ),
                  const Icon(Icons.expand_more, size: 20),
                ],
              ),
      ),
    );
  }

  Future<void> _pick(BuildContext context) async {
    final statuses = isAnime ? animeStatuses : mangaStatuses;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(S.current.Status,
                    style: Theme.of(ctx).textTheme.titleMedium),
              ),
              for (final value in statuses)
                ListTile(
                  leading: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                        color: statusColor(ctx, value), shape: BoxShape.circle),
                  ),
                  title: Text(statusLabel(value)),
                  selected: value == status,
                  trailing: value == status ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(ctx, value),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (picked != null && picked != status) onChanged(picked);
  }
}

/// `−  [ 12 ]  +` stepper: the field submits on done, the buttons step by one.
class ProgressStepper extends StatelessWidget {
  final TextEditingController controller;
  final bool busy;
  final ValueChanged<int> onSubmitted;
  final String? semanticLabel;

  const ProgressStepper({
    super.key,
    required this.controller,
    required this.onSubmitted,
    this.busy = false,
    this.semanticLabel,
  });

  int get _value => int.tryParse(controller.text) ?? 0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: S.current.Edit_Decrease,
            onPressed: busy ? null : () => onSubmitted(_value - 1),
            icon: const Icon(Icons.remove),
          ),
          Expanded(
            child: busy
                ? const Center(child: SmallSpinner())
                : Semantics(
                    label: semanticLabel,
                    child: TextField(
                      controller: controller,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textAlign: TextAlign.center,
                      textInputAction: TextInputAction.done,
                      style: Theme.of(context).textTheme.bodyLarge,
                      decoration: const InputDecoration(
                        isCollapsed: true,
                        border: InputBorder.none,
                      ),
                      onSubmitted: (v) => onSubmitted(int.tryParse(v) ?? 0),
                    ),
                  ),
          ),
          IconButton(
            tooltip: S.current.Edit_Increase,
            onPressed: busy ? null : () => onSubmitted(_value + 1),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }
}

/// Small `−  3  +` counter for the rewatch / reread count.
class CountStepper extends StatelessWidget {
  final int value;
  final bool busy;
  final ValueChanged<int> onChanged;

  const CountStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: S.current.Edit_Decrease,
          visualDensity: VisualDensity.compact,
          onPressed: busy || value <= 0 ? null : () => onChanged(value - 1),
          icon: const Icon(Icons.remove, size: 20),
        ),
        SizedBox(
          width: 32,
          child: Center(
            child: busy
                ? const SmallSpinner()
                : Text('$value',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ),
        IconButton(
          tooltip: S.current.Edit_Increase,
          visualDensity: VisualDensity.compact,
          onPressed: busy ? null : () => onChanged(value + 1),
          icon: const Icon(Icons.add, size: 20),
        ),
      ],
    );
  }
}
