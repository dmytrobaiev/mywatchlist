import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

// The controls of the Simkl edit sheet. They draw like MyAnimeList's Quick Edit fields (same
// sizes, fills, rings and motion) but work on Simkl's statuses and stay in the Simkl app.

/// Small spinner drawn in place of a button's label while it saves.
class SimklSmallSpinner extends StatelessWidget {
  final Color? color;
  const SimklSmallSpinner({super.key, this.color});

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(strokeWidth: 2, color: color),
      );
}

/// Fill of the sheet's pill and circle controls, readable on the sheet in light and dark.
Color simklEditFill(ColorScheme scheme) => Color.alphaBlend(
      scheme.onSurface.withValues(alpha: 0.08),
      scheme.surfaceContainerHighest,
    );

/// Thin border between the sheet's controls and the sheet.
BorderSide simklEditBorder(ColorScheme scheme) =>
    BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35));

/// Colour of a list status (the theme's status tokens); none = `outline`.
Color simklStatusColor(BuildContext context, ListEntryStatus? status) =>
    AppColors.of(context).statusOf(status?.name)?.color ?? Theme.of(context).colorScheme.outline;

IconData simklStatusEditIcon(ListEntryStatus? status) => switch (status) {
      ListEntryStatus.current => Icons.play_arrow_outlined,
      ListEntryStatus.completed => Icons.check_rounded,
      ListEntryStatus.planned => Icons.bookmark_border_rounded,
      ListEntryStatus.onHold => Icons.pause_rounded,
      ListEntryStatus.dropped => Icons.close_rounded,
      null => Icons.add_rounded,
    };

/// Caption above a field, with an optional trailing widget.
class SimklFieldCaption extends StatelessWidget {
  final String label;
  final Widget? action;

  const SimklFieldCaption(this.label, {super.key, this.action});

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
              style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

/// Stadium pill with the status name in its colour; colour, size and label animate.
class SimklStatusBadge extends StatelessWidget {
  final ListEntryStatus status;
  const SimklStatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final color = simklStatusColor(context, status);
    final label = status.label(isAnime: true);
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

/// The status circles in MyAnimeList's order (Watching, Completed, On hold, Dropped, Plan to
/// watch), limited to [statuses] (a movie has three). [status] null picks none; with
/// [onCleared], a tap on the picked one takes it off (the bulk sheet's "unchanged").
class SimklStatusRow extends StatelessWidget {
  static const List<ListEntryStatus> order = [
    ListEntryStatus.current,
    ListEntryStatus.completed,
    ListEntryStatus.onHold,
    ListEntryStatus.dropped,
    ListEntryStatus.planned,
  ];

  final ListEntryStatus? status;
  final Set<ListEntryStatus> statuses;
  final bool enabled;
  final ValueChanged<ListEntryStatus> onChanged;
  final VoidCallback? onCleared;

  const SimklStatusRow({
    super.key,
    required this.status,
    required this.statuses,
    required this.onChanged,
    this.onCleared,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = [for (final s in order) if (statuses.contains(s)) s];
    final circles = [
      for (final value in shown)
        _StatusCircle(
          key: ValueKey('simkl-edit-status-${value.name}'),
          value: value,
          selected: value == status,
          disabled: !enabled,
          inactiveBg: simklEditFill(scheme),
          inactiveBorder: simklEditBorder(scheme),
          onTap: () {
            if (value != status) {
              onChanged(value);
            } else {
              onCleared?.call();
            }
          },
        ),
    ];
    // Three circles (a movie) sit as far apart as five would at the edges, not stretched out.
    return Row(
      mainAxisAlignment: shown.length < order.length ? MainAxisAlignment.spaceEvenly : MainAxisAlignment.spaceBetween,
      children: circles,
    );
  }
}

class _StatusCircle extends StatelessWidget {
  final ListEntryStatus value;
  final bool selected;
  final bool disabled;
  final Color inactiveBg;
  final BorderSide inactiveBorder;
  final VoidCallback onTap;

  const _StatusCircle({
    super.key,
    required this.value,
    required this.selected,
    required this.disabled,
    required this.inactiveBg,
    required this.inactiveBorder,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = simklStatusColor(context, value);
    final label = value.label(isAnime: true);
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
              dimension: 52,
              child: Center(
                child: Icon(
                  simklStatusEditIcon(value),
                  size: 24,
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

/// A labelled switch row (the bulk sheet's "Change the score").
class SimklSwitchRow extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const SimklSwitchRow({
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

/// `[ value      /total ]  (v)  (^)`: a number typed in the pill or stepped with the circles.
/// [onLiveChanged] follows the typing; [onChanged] gets a step or a submitted value.
class SimklStepperField extends StatelessWidget {
  final TextEditingController controller;
  final String suffix;
  final int? max;
  final bool enabled;
  final String? semanticLabel;
  final ValueChanged<int> onChanged;
  final ValueChanged<int>? onLiveChanged;

  const SimklStepperField({
    super.key,
    required this.controller,
    required this.suffix,
    required this.onChanged,
    this.onLiveChanged,
    this.max,
    this.enabled = true,
    this.semanticLabel,
  });

  int get _current => int.tryParse(controller.text) ?? 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final current = _current;
    final canDecrease = enabled && current > 0;
    final canIncrease = enabled && (max == null || current < max!);
    final fill = simklEditFill(scheme);
    final border = simklEditBorder(scheme);

    Widget circleStep({required Key key, required IconData icon, required String tooltip, VoidCallback? onTap}) =>
        Tooltip(
          message: tooltip,
          child: Material(
            color: fill,
            shape: CircleBorder(side: border),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: key,
              onTap: onTap,
              child: SizedBox.square(
                dimension: 46,
                child: Icon(
                  icon,
                  size: 22,
                  color: onTap == null ? scheme.onSurfaceVariant.withValues(alpha: 0.38) : scheme.onSurface,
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
            decoration: ShapeDecoration(color: fill, shape: StadiumBorder(side: border)),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    label: semanticLabel,
                    child: TextField(
                      controller: controller,
                      enabled: enabled,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textInputAction: TextInputAction.done,
                      style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                      decoration: const InputDecoration(isCollapsed: true, border: InputBorder.none),
                      onChanged: onLiveChanged == null
                          ? null
                          : (v) {
                              final parsed = int.tryParse(v);
                              if (parsed == null) return;
                              onLiveChanged!(max != null ? parsed.clamp(0, max!) : parsed);
                            },
                      onSubmitted: (v) => onChanged(int.tryParse(v) ?? 0),
                    ),
                  ),
                ),
                if (suffix.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(suffix, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        circleStep(
          key: const ValueKey('simkl-edit-minus'),
          icon: Icons.keyboard_arrow_down_rounded,
          tooltip: S.current.Edit_Decrease,
          onTap: canDecrease ? () => onChanged(current - 1) : null,
        ),
        const SizedBox(width: 8),
        circleStep(
          key: const ValueKey('simkl-edit-plus'),
          icon: Icons.keyboard_arrow_up_rounded,
          tooltip: S.current.Edit_Increase,
          onTap: canIncrease ? () => onChanged(current + 1) : null,
        ),
      ],
    );
  }
}

/// The 1-10 score blocks: tap or drag along them; "Clear" takes the score off.
class SimklScoreBar extends StatefulWidget {
  final int score;
  final bool enabled;
  final ValueChanged<int> onChanged;

  const SimklScoreBar({super.key, required this.score, required this.onChanged, this.enabled = true});

  @override
  State<SimklScoreBar> createState() => _SimklScoreBarState();
}

class _SimklScoreBarState extends State<SimklScoreBar> {
  int? _lastDragScore;
  double? _tapDownDx;

  int _scoreAt(double dx, double width) {
    if (width <= 0) return 1;
    return ((dx / width).clamp(0.0, 0.9999) * 10).floor() + 1;
  }

  void _apply(double dx, double width, {required bool isDrag}) {
    if (!widget.enabled) return;
    final next = _scoreAt(dx, width);
    if (isDrag && next == _lastDragScore) return;
    _lastDragScore = next;
    if (next != widget.score) {
      HapticFeedback.selectionClick();
      widget.onChanged(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final scored = widget.score > 0;
    final activeBg = isDark ? scheme.onSurface : scheme.primary;
    final activeFg = isDark ? scheme.surface : scheme.onPrimary;
    final inactiveBg = simklEditFill(scheme);
    final inactiveFg = scheme.onSurfaceVariant;
    final enabled = widget.enabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 32,
          child: Row(
            children: [
              Text(S.current.Score, style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
              if (scored) ...[
                const SizedBox(width: 10),
                InkWell(
                  key: const ValueKey('simkl-edit-score-clear'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: enabled
                      ? () {
                          HapticFeedback.selectionClick();
                          widget.onChanged(0);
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
              if (scored)
                Text(
                  '${widget.score}',
                  key: const ValueKey('simkl-edit-score-value'),
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, height: 1.0),
                )
              else
                Text(S.current.Qer_Tap_Or_Drag,
                    style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: enabled ? (d) => _tapDownDx = d.localPosition.dx : null,
              onTapCancel: () => _tapDownDx = null,
              onTapUp: enabled
                  ? (d) {
                      final dx = _tapDownDx ?? d.localPosition.dx;
                      _tapDownDx = null;
                      _apply(dx, width, isDrag: false);
                    }
                  : null,
              onHorizontalDragStart: enabled
                  ? (d) {
                      _tapDownDx = null;
                      _lastDragScore = null;
                      _apply(d.localPosition.dx, width, isDrag: true);
                    }
                  : null,
              onHorizontalDragUpdate: enabled ? (d) => _apply(d.localPosition.dx, width, isDrag: true) : null,
              onHorizontalDragEnd: (_) => _lastDragScore = null,
              onHorizontalDragCancel: () => _lastDragScore = null,
              child: Row(
                children: [
                  for (var i = 1; i <= 10; i++) ...[
                    if (i > 1) const SizedBox(width: 4),
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == widget.score,
                        label: '$i',
                        child: AnimatedContainer(
                          key: ValueKey('simkl-edit-score-cell-$i'),
                          duration: const Duration(milliseconds: 120),
                          curve: Curves.easeOutCubic,
                          height: 44,
                          decoration: BoxDecoration(
                            color: scored && i <= widget.score ? activeBg : inactiveBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '$i',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: scored && i <= widget.score ? activeFg : inactiveFg,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Reports its child's laid-out size after layout, so the sheet can fit its content.
class SimklMeasureSize extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onChange;

  const SimklMeasureSize({super.key, required this.onChange, required super.child});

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
