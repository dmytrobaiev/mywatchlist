import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/widgets/common/smooth_collapse.dart';
import 'package:mywatchlist/ui/core/widgets/loading/shimmercolor.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_fields.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_rules.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/number_bar.dart';

/// Collapsible section of the advanced editor.
class EditSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final bool open;
  final VoidCallback onToggle;
  final Widget child;

  const EditSection({
    super.key,
    required this.title,
    required this.icon,
    required this.open,
    required this.onToggle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onToggle,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Icon(icon, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(title, style: theme.textTheme.titleSmall),
                ),
                AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  curve: editEaseOut,
                  child: const Icon(Icons.expand_more, size: 20),
                ),
              ],
            ),
          ),
        ),
        SmoothCollapse(
          expanded: open,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeInOutCubic,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: child,
          ),
        ),
      ],
    );
  }
}

/// One labelled row of the advanced editor: label on the left, control on the right.
class EditRow extends StatelessWidget {
  final String label;
  final Widget control;
  const EditRow({super.key, required this.label, required this.control});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 8),
          control,
        ],
      ),
    );
  }
}

/// Start or finish date: shows MAL's date exactly (partial dates as is) and
/// opens a date picker.
class DateField extends StatelessWidget {
  final String label;
  final String? date;
  final bool busy;
  final bool enabled;
  final ValueChanged<DateTime> onPicked;
  final VoidCallback? onCleared;

  const DateField({
    super.key,
    required this.label,
    required this.date,
    required this.onPicked,
    this.onCleared,
    this.busy = false,
    this.enabled = true,
  });

  /// Full dates in `d-MMM-yyyy` (e.g. `4-Oct-2026`); partial ones (`2024-03`) untouched.
  static String display(BuildContext context, String? date) {
    if (date == null) return S.current.Edit_Not_Set;
    final full = DateTime.tryParse(date);
    if (full == null) return date;
    try {
      return DateFormat('d-MMM-yyyy', Localizations.localeOf(context).toString())
          .format(full);
    } catch (_) {
      return date;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final empty = date == null;
    final interactive = enabled && !busy;
    final canClearInline = !empty && onCleared != null && interactive;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldCaption(label),
        Material(
          color: editControlFill(scheme),
          shape: StadiumBorder(side: editControlBorder(scheme)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: interactive ? () => _pick(context) : null,
            child: SizedBox(
              height: 48,
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: 16,
                  end: canClearInline ? 6 : 16,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (busy)
                      const SmallSpinner()
                    else
                      Expanded(
                        child: Text(
                          display(context, date),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: canClearInline
                              ? TextAlign.start
                              : TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: empty
                                ? scheme.onSurfaceVariant
                                : scheme.onSurface,
                            fontWeight:
                                empty ? FontWeight.w400 : FontWeight.w500,
                          ),
                        ),
                      ),
                    if (canClearInline)
                      Tooltip(
                        message: S.current.Clear,
                        child: InkResponse(
                          key: const ValueKey('edit-date-inline-clear'),
                          onTap: onCleared,
                          radius: 18,
                          child: SizedBox.square(
                            dimension: 34,
                            child: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _pick(BuildContext context) async {
    final result = await pickEditDate(
      context,
      label: label,
      date: date,
      canClear: date != null && onCleared != null,
    );
    if (result == null) return;
    if (result.cleared) {
      onCleared?.call();
    } else if (result.picked != null) {
      onPicked(result.picked!);
    }
  }
}

/// Opens the Quick Edit calendar date picker dialog with optional Clear button.
/// Returns `null` when dismissed, `(cleared: true, picked: null)` when cleared,
/// or `(cleared: false, picked: DateTime)` when a date is confirmed.
Future<({bool cleared, DateTime? picked})?> pickEditDate(
  BuildContext context, {
  required String label,
  required String? date,
  required bool canClear,
}) async {
  final now = DateTime.now();
  final firstDate = DateTime(1900);
  final lastDate = DateTime(now.year + 1, 12, 31);
  var initial = parseApiDate(date) ?? now;
  if (initial.isAfter(lastDate)) initial = lastDate;
  if (initial.isBefore(firstDate)) initial = firstDate;
  final result = await showDialog<_DatePickResult>(
    context: context,
    builder: (_) => _EditDatePickerDialog(
      helpText: label,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      canClear: canClear,
    ),
  );
  return switch (result) {
    _DatePickPicked(:final picked) => (cleared: false, picked: picked),
    _DatePickCleared() => (cleared: true, picked: null),
    null => null,
  };
}

sealed class _DatePickResult {
  const _DatePickResult();
}

final class _DatePickPicked extends _DatePickResult {
  final DateTime picked;
  const _DatePickPicked(this.picked);
}

final class _DatePickCleared extends _DatePickResult {
  const _DatePickCleared();
}

class _EditDatePickerDialog extends StatefulWidget {
  final String helpText;
  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final bool canClear;

  const _EditDatePickerDialog({
    required this.helpText,
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    required this.canClear,
  });

  @override
  State<_EditDatePickerDialog> createState() => _EditDatePickerDialogState();
}

class _EditDatePickerDialogState extends State<_EditDatePickerDialog> {
  late DateTime _selected = widget.initialDate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final loc = MaterialLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();
    final headline = DateFormat.yMMMEd(locale).format(_selected);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.helpText,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      headline,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              CalendarDatePicker(
                initialDate: _selected,
                firstDate: widget.firstDate,
                lastDate: widget.lastDate,
                onDateChanged: (d) => setState(() => _selected = d),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Row(
                  children: [
                    if (widget.canClear)
                      TextButton(
                        key: const ValueKey('edit-date-clear'),
                        onPressed: () =>
                            Navigator.pop(context, const _DatePickCleared()),
                        child: Text(S.current.Clear),
                      ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(loc.cancelButtonLabel),
                    ),
                    TextButton(
                      onPressed: () =>
                          Navigator.pop(context, _DatePickPicked(_selected)),
                      child: Text(loc.okButtonLabel),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Read-only preview of a text field (comments, tags); a tap opens the popup
/// editor (DAL ee084b6).
class TextPreviewTile extends StatelessWidget {
  final String label;
  final String text;
  final String emptyText;
  final IconData icon;
  final bool busy;
  final bool enabled;
  final VoidCallback onTap;

  const TextPreviewTile({
    super.key,
    required this.label,
    required this.text,
    required this.emptyText,
    required this.icon,
    required this.onTap,
    this.busy = false,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final empty = text.trim().isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldCaption(label),
        Material(
          color: editControlFill(scheme),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: editControlBorder(scheme),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: (enabled && !busy) ? onTap : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 18, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      empty ? emptyText : text,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: empty
                          ? TextStyle(color: scheme.onSurfaceVariant)
                          : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  busy
                      ? const SmallSpinner()
                      : Icon(Icons.edit_outlined,
                          size: 18, color: scheme.primary),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Popup text editor; returns the new text, or null when cancelled.
Future<String?> showTextEditor(
  BuildContext context, {
  required String title,
  required String initial,
  bool multiline = true,
  String? hint,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextEditorDialog(
      title: title,
      initial: initial,
      multiline: multiline,
      hint: hint,
    ),
  );
}

class _TextEditorDialog extends StatefulWidget {
  final String title;
  final String initial;
  final bool multiline;
  final String? hint;

  const _TextEditorDialog({
    required this.title,
    required this.initial,
    required this.multiline,
    this.hint,
  });

  @override
  State<_TextEditorDialog> createState() => _TextEditorDialogState();
}

class _TextEditorDialogState extends State<_TextEditorDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, _controller.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 480,
        child: TextField(
          controller: _controller,
          autofocus: true,
          minLines: widget.multiline ? 5 : 1,
          maxLines: widget.multiline ? 12 : 1,
          keyboardType:
              widget.multiline ? TextInputType.multiline : TextInputType.text,
          textInputAction:
              widget.multiline ? TextInputAction.newline : TextInputAction.done,
          onSubmitted: widget.multiline ? null : (_) => _save(),
          decoration: InputDecoration(
            hintText: widget.hint,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(S.current.Cancel),
        ),
        FilledButton(onPressed: _save, child: Text(S.current.Edit_Save)),
      ],
    );
  }
}

/// Shape of the editor while the entry loads (matches Quick Edit layout).
class EditSkeleton extends StatelessWidget {
  final VoidCallback? onCancel;
  final bool isAnime;

  const EditSkeleton({
    super.key,
    this.onCancel,
    this.isAnime = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = editControlFill(scheme);
    final dividerColor = scheme.outlineVariant.withValues(alpha: 0.35);

    Widget box(double height, {double? width, double radius = 24}) => Container(
          height: height,
          width: width,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(radius),
          ),
        );
    Widget stepperRow() => Row(
          children: [
            Expanded(child: box(48)),
            const SizedBox(width: 8),
            box(46, width: 46, radius: 23),
            const SizedBox(width: 8),
            box(46, width: 46, radius: 23),
          ],
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 16, 8),
          child: Row(
            children: [
              TextButton(
                onPressed: onCancel,
                style: TextButton.styleFrom(
                  foregroundColor: scheme.onSurface,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                child: Text(
                  S.current.Cancel,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const Spacer(),
              FilledButton(
                onPressed: null,
                style: FilledButton.styleFrom(
                  shape: const StadiumBorder(),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                  minimumSize: const Size(76, 40),
                ),
                child: Text(
                  S.current.Edit_Save,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: dividerColor),
        ShimmerColor(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 32,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      box(14, width: 48, radius: 7),
                      const Spacer(),
                      box(24, width: 82, radius: 12),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = 0; i < 5; i++) box(52, width: 52, radius: 26),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 32,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: box(14, width: 68, radius: 7),
                  ),
                ),
                const SizedBox(height: 4),
                stepperRow(),
                if (!isAnime) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 32,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: box(14, width: 64, radius: 7),
                    ),
                  ),
                  const SizedBox(height: 4),
                  stepperRow(),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  height: 32,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      box(14, width: 44, radius: 7),
                      const Spacer(),
                      box(13, width: 72, radius: 6.5),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (var i = 0; i < 10; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      Expanded(child: box(44, radius: 10)),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < 2; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 4,
                            horizontal: 2,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              box(13, width: 52, radius: 6),
                              const SizedBox(height: 6),
                              box(19, width: 38, radius: 6),
                              const SizedBox(height: 5),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 12),
                    const Expanded(child: SizedBox.shrink()),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Centred message with an optional main action and retry (load error,
/// expired session…).
class EditMessageView extends StatelessWidget {
  final IconData icon;
  final String message;
  final VoidCallback? onRetry;
  final String? actionLabel;
  final VoidCallback? onAction;

  const EditMessageView({
    super.key,
    required this.icon,
    required this.message,
    this.onRetry,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 32, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(message,
              textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
          if (onRetry != null || onAction != null) const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onAction != null && actionLabel != null)
                FilledButton(onPressed: onAction, child: Text(actionLabel!)),
              if (onRetry != null)
                FilledButton.tonalIcon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: Text(S.current.Edit_Retry),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
