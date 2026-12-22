import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/common/select/select_option.dart';
import 'package:mywatchlist/widgets/common/select/select_sheet.dart';
import 'package:mywatchlist/widgets/common/select/top_sheet.dart';

/// Where [SelectButton] shows its options.
enum SelectMode {
  /// Bottom sheet ([showSelectSheet]; searchable above 15 options).
  sheet,

  /// Chips sliding from the top ([showTopSheet] + [TopSelectSheet]).
  top,

  /// Popup menu anchored on the button.
  menu,
}

/// A compact button showing the current choice; tapping it opens the [options]
/// ([mode]) and reports the pick through [onChanged]. It is controlled: the
/// caller keeps [selected] and rebuilds with the new value.
///
/// By default it is a tonal pill "label ▾" ("Select" when nothing is picked).
/// Give [icon] for an icon-only button (its tooltip is [title]), or [child] for
/// any custom face.
///
/// ```dart
/// SelectButton<String>(
///   title: S.current.Sort,
///   options: sorts,
///   selected: state.sort,
///   onChanged: (sort) => bloc.add(SortChanged(sort)),
/// )
/// ```
class SelectButton<T> extends StatelessWidget {
  final List<SelectOption<T>> options;
  final T? selected;
  final ValueChanged<T> onChanged;
  final String? title;
  final SelectMode mode;
  final IconData? icon;
  final Widget? child;

  const SelectButton({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.title,
    this.mode = SelectMode.sheet,
    this.icon,
    this.child,
  });

  Future<void> _open(BuildContext context) async {
    final T? picked = switch (mode) {
      SelectMode.sheet => await showSelectSheet<T>(context, options: options, selected: selected, title: title),
      SelectMode.top => await showTopSheet<T>(
          context: context,
          child: TopSelectSheet<T>(options: options, selected: selected, title: title),
        ),
      SelectMode.menu => null,
    };
    if (picked != null && picked != selected) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    if (mode == SelectMode.menu) return _menu(context);
    if (icon != null) {
      return IconButton(tooltip: title, icon: Icon(icon), onPressed: () => _open(context));
    }
    if (child != null) {
      return InkWell(borderRadius: BorderRadius.circular(12), onTap: () => _open(context), child: child);
    }
    return _Pill(label: labelOf(options, selected) ?? S.current.Select, onTap: () => _open(context));
  }

  Widget _menu(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return PopupMenuButton<T>(
      tooltip: title ?? S.current.Show_Menu,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      clipBehavior: Clip.antiAlias,
      onSelected: (value) {
        if (value != selected) onChanged(value);
      },
      itemBuilder: (_) => [
        for (final option in options)
          PopupMenuItem<T>(
            value: option.value,
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                if (option.icon != null) ...[
                  Icon(
                    option.icon,
                    size: 18,
                    color: option.value == selected ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: option.value == selected ? FontWeight.w600 : FontWeight.w400,
                      color: option.value == selected ? scheme.primary : scheme.onSurface,
                    ),
                  ),
                ),
                if (option.value == selected) ...[
                  const SizedBox(width: 10),
                  Icon(Icons.check_rounded, size: 18, color: scheme.primary),
                ],
              ],
            ),
          ),
      ],
      icon: icon == null ? null : Icon(icon),
      child: icon != null
          ? null
          : child ?? _Pill(label: labelOf(options, selected) ?? S.current.Select),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const _Pill({required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final face = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 10, 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: 4),
          Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: scheme.onSurfaceVariant),
        ],
      ),
    );
    return Material(
      color: scheme.surfaceContainerHigh,
      shape: StadiumBorder(
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      // In menu mode the PopupMenuButton handles the tap.
      child: onTap == null ? face : InkWell(onTap: onTap, child: face),
    );
  }
}
