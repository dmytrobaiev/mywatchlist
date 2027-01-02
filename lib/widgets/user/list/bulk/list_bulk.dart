import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/common/sheet_top_bounce.dart';
import 'package:mywatchlist/widgets/user/edit/edit_fields.dart';
import 'package:mywatchlist/widgets/user/edit/edit_rules.dart';
import 'package:mywatchlist/widgets/user/edit/edit_sections.dart' show DateField;
import 'package:mywatchlist/widgets/user/edit/list_entry.dart' show formatApiDate;
import 'package:mywatchlist/widgets/user/edit/list_entry_service.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The titles picked on a list in selection mode. The list shows a check on each card while
/// [active]; a tap on a card toggles it instead of opening it.
class ListSelection extends ChangeNotifier {
  bool _active = false;
  final Set<int> _ids = {};

  bool get active => _active;
  Set<int> get ids => Set.unmodifiable(_ids);
  int get count => _ids.length;
  bool contains(int id) => _ids.contains(id);

  /// Enters selection mode, with [first] already picked (a long press on a card).
  void start([int? first]) {
    _active = true;
    if (first != null) _ids.add(first);
    notifyListeners();
  }

  /// Leaves selection mode and forgets the picks.
  void stop() {
    if (!_active && _ids.isEmpty) return;
    _active = false;
    _ids.clear();
    notifyListeners();
  }

  void toggle(int id) {
    if (!_ids.remove(id)) _ids.add(id);
    notifyListeners();
  }

  /// Picks every id of [shown], or none when they are all picked already.
  void toggleAll(Iterable<int> shown) {
    final all = shown.toSet();
    if (all.isNotEmpty && _ids.containsAll(all)) {
      _ids.removeAll(all);
    } else {
      _ids.addAll(all);
    }
    notifyListeners();
  }

  /// Keeps only the picks still listed (after a refresh or a filter).
  void retain(Iterable<int> listed) {
    final before = _ids.length;
    _ids.retainAll(listed.toSet());
    if (_ids.length != before) notifyListeners();
  }
}

/// A list card in selection mode: taps toggle the pick instead of opening the
/// title. Overlays a circular radio indicator on the start edge of the card
/// (vertically centered on list rows, below the airing band on grid cards)
/// without shifting the card's horizontal layout.
class SelectableEntry extends StatelessWidget {
  const SelectableEntry({
    super.key,
    required this.selection,
    required this.id,
    required this.child,
    this.isList = false,
  });

  final ListSelection selection;
  final int id;
  final Widget child;
  final bool isList;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: selection,
      child: child,
      builder: (context, card) {
        if (!selection.active) return card!;
        final picked = selection.contains(id);
        final scheme = Theme.of(context).colorScheme;
        return Semantics(
          checked: picked,
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => selection.toggle(id),
            child: Stack(
              children: [
                IgnorePointer(child: card!),
                Positioned.fill(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(isList ? 0 : 12),
                      color: picked
                          ? scheme.primary.withValues(alpha: isList ? 0.08 : 0.14)
                          : Colors.transparent,
                    ),
                  ),
                ),
                PositionedDirectional(
                  top: isList ? 0 : 28,
                  bottom: isList ? 0 : null,
                  start: 6,
                  child: isList
                      ? Center(child: _SelectionRadioCircle(picked: picked, onImage: true))
                      : _SelectionRadioCircle(picked: picked, onImage: true),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SelectionRadioCircle extends StatelessWidget {
  final bool picked;
  final bool onImage;

  const _SelectionRadioCircle({
    required this.picked,
    this.onImage = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: picked
            ? scheme.primary
            : (onImage ? scheme.surface.withValues(alpha: 0.88) : Colors.transparent),
        border: Border.all(
          color: picked ? scheme.primary : scheme.outline,
          width: 1.8,
        ),
      ),
      child: picked
          ? Icon(Icons.check_rounded, size: 15, color: scheme.onPrimary)
          : null,
    );
  }
}

/// One action of the selection bar.
class BulkAction {
  const BulkAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.destructive = false,
  });

  final IconData icon;
  final String label;

  /// Null greys the action out (nothing picked it applies to).
  final VoidCallback? onPressed;
  final bool destructive;
}

/// The bar of selection mode, anchored at the bottom of the list: keeps all
/// controls at the bottom in the reference's soft pill & circular button style
/// (close, count / "Select titles", pill "Select all" on row 1; pill "Edit" on
/// the left and circular red-tinted trash button on the right on row 2).
class BulkActionBar extends StatelessWidget {
  const BulkActionBar({
    super.key,
    required this.selection,
    required this.shown,
    required this.actions,
  });

  final ListSelection selection;

  /// The ids the list shows (for "select all").
  final List<int> shown;
  final List<BulkAction> actions;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final all = shown.isNotEmpty && selection.ids.containsAll(shown);
    final primaryActions = [
      for (final a in actions)
        if (!a.destructive) a,
    ];
    final destructiveActions = [
      for (final a in actions)
        if (a.destructive) a,
    ];
    final pillFill = scheme.surfaceContainerHighest;

    return Material(
      color: scheme.surfaceContainerLow,
      elevation: 4,
      shadowColor: Colors.black26,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.25),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Material(
                    color: pillFill,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: selection.stop,
                      child: Tooltip(
                        message: s.Bulk_Close,
                        child: SizedBox(
                          width: 38,
                          height: 38,
                          child: Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      selection.count == 0
                          ? s.Bulk_Select
                          : s.Bulk_Count(selection.count),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: pillFill,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: shown.isEmpty ? null : () => selection.toggleAll(shown),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 9,
                        ),
                        child: Text(
                          all ? s.Bulk_Deselect_All : s.Bulk_Select_All,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: shown.isEmpty
                                ? scheme.onSurface.withValues(alpha: 0.38)
                                : scheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (var i = 0; i < primaryActions.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    _PillActionButton(action: primaryActions[i]),
                  ],
                  const Spacer(),
                  for (var i = 0; i < destructiveActions.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    _DestructiveCircleButton(action: destructiveActions[i]),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PillActionButton extends StatelessWidget {
  const _PillActionButton({required this.action});

  final BulkAction action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = action.onPressed != null;
    return Material(
      color: enabled
          ? scheme.surfaceContainerHighest
          : scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: action.onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
          child: Text(
            action.label,
            maxLines: 1,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w500,
              color: enabled
                  ? scheme.onSurface
                  : scheme.onSurface.withValues(alpha: 0.38),
            ),
          ),
        ),
      ),
    );
  }
}

class _DestructiveCircleButton extends StatelessWidget {
  const _DestructiveCircleButton({required this.action});

  final BulkAction action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = action.onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: action.label,
      child: Tooltip(
        message: action.label,
        child: Material(
          color: enabled
              ? scheme.errorContainer.withValues(alpha: 0.45)
              : scheme.surfaceContainerHighest.withValues(alpha: 0.55),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: action.onPressed,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(
                action.icon,
                size: 21,
                color: enabled
                    ? scheme.error
                    : scheme.error.withValues(alpha: 0.38),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What to do with a date field across selected entries in bulk edit.
enum BulkDateAction { noChange, setDate, clear }

/// Chosen action for one bulk date field (`Started` or `Finished`).
@immutable
class BulkDateChange {
  final BulkDateAction action;

  /// `yyyy-MM-dd` when [action] is [BulkDateAction.setDate].
  final String? date;

  const BulkDateChange.noChange()
      : action = BulkDateAction.noChange,
        date = null;

  const BulkDateChange.setDate(String this.date)
      : action = BulkDateAction.setDate;

  const BulkDateChange.clear()
      : action = BulkDateAction.clear,
        date = null;

  bool get isChanged => action != BulkDateAction.noChange;
  bool get isSet => action == BulkDateAction.setDate && date != null;
  bool get isClear => action == BulkDateAction.clear;

  @override
  bool operator ==(Object other) =>
      other is BulkDateChange && other.action == action && other.date == date;

  @override
  int get hashCode => Object.hash(action, date);
}

/// Fields chosen in [showBulkEditSheet] to apply across every selected entry.
@immutable
class BulkEditPatch {
  final ListEntryStatus? status;
  final BulkDateChange startDate;
  final BulkDateChange finishDate;

  const BulkEditPatch({
    this.status,
    this.startDate = const BulkDateChange.noChange(),
    this.finishDate = const BulkDateChange.noChange(),
  });

  bool get isEmpty =>
      status == null && !startDate.isChanged && !finishDate.isChanged;
}

/// Formats the selected titles line:
/// - 1 item: `1 title - Title1`
/// - 2 items: `2 titles - Title1, Title2`
/// - 3+ items: `X titles - Title1, Title2, and N more`
String formatBulkSelectionSummary(List<ListEntryView> entries) {
  final s = S.current;
  final countLabel = s.Bulk_Titles_Count(entries.length);
  if (entries.isEmpty) return countLabel;
  if (entries.length == 1) return '$countLabel - ${entries[0].title}';
  if (entries.length == 2) {
    return '$countLabel - ${entries[0].title}, ${entries[1].title}';
  }
  final remaining = entries.length - 2;
  return '$countLabel - ${entries[0].title}, ${entries[1].title}, ${s.Bulk_And_More(remaining)}';
}

/// Opens a Quick-Edit-styled modal sheet for bulk editing [entries]:
/// - Plain multi-line title list (`X titles - Title1, Title2, and N more`)
/// - Status icon row (optional; tap active status again to deselect)
/// - Started / Finished dropdown rows (`No change`, `Pick a date…`, `Clear date`)
///   with a warning below whenever existing dates will be overwritten or cleared.
Future<BulkEditPatch?> showBulkEditSheet(
  BuildContext context, {
  required List<ListEntryView> entries,
  required bool isAnime,
}) {
  return showModalBottomSheet<BulkEditPatch>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (sheetContext) => _BulkEditSheet(
      entries: entries,
      isAnime: isAnime,
    ),
  );
}

class _BulkEditSheet extends StatefulWidget {
  final List<ListEntryView> entries;
  final bool isAnime;

  const _BulkEditSheet({
    required this.entries,
    required this.isAnime,
  });

  @override
  State<_BulkEditSheet> createState() => _BulkEditSheetState();
}

class _BulkEditSheetState extends State<_BulkEditSheet> {
  String? _status;
  BulkDateChange _startDate = const BulkDateChange.noChange();
  BulkDateChange _finishDate = const BulkDateChange.noChange();

  bool get _canSave =>
      _status != null || _startDate.isChanged || _finishDate.isChanged;

  void _toggleStatus(String next) {
    setState(() {
      _status = _status == next ? null : next;
    });
  }

  Future<void> _onDateMenuSelected(
    BulkDateAction selected, {
    required bool isStart,
  }) async {
    switch (selected) {
      case BulkDateAction.noChange:
        setState(() {
          if (isStart) {
            _startDate = const BulkDateChange.noChange();
          } else {
            _finishDate = const BulkDateChange.noChange();
          }
        });
      case BulkDateAction.clear:
        setState(() {
          if (isStart) {
            _startDate = const BulkDateChange.clear();
          } else {
            _finishDate = const BulkDateChange.clear();
          }
        });
      case BulkDateAction.setDate:
        final current = isStart ? _startDate.date : _finishDate.date;
        final now = DateTime.now();
        final initial = parseApiDate(current) ?? now;
        final picked = await showDatePicker(
          context: context,
          initialDate: initial,
          firstDate: DateTime(1970),
          lastDate: DateTime(now.year + 2, 12, 31),
        );
        if (picked == null || !mounted) return;
        final formatted = formatApiDate(picked);
        setState(() {
          if (isStart) {
            _startDate = BulkDateChange.setDate(formatted);
          } else {
            _finishDate = BulkDateChange.setDate(formatted);
          }
        });
    }
  }

  int _existingCountFor(bool Function(BulkDateChange change) matcher) {
    var count = 0;
    for (final e in widget.entries) {
      final hasStart =
          e.listStartDate != null && e.listStartDate!.trim().isNotEmpty;
      final hasFinish =
          e.listFinishDate != null && e.listFinishDate!.trim().isNotEmpty;
      if ((matcher(_startDate) && hasStart) ||
          (matcher(_finishDate) && hasFinish)) {
        count++;
      }
    }
    return count;
  }

  void _save() {
    if (!_canSave) return;
    Navigator.of(context).pop(
      BulkEditPatch(
        status: ListEntryStatus.fromMal(_status),
        startDate: _startDate,
        finishDate: _finishDate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final saveBg = isDark ? Colors.white : scheme.primary;
    final saveFg = isDark ? Colors.black : scheme.onPrimary;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final dividerColor = scheme.outlineVariant.withValues(alpha: 0.35);
    final overwriteCount = _existingCountFor((c) => c.isSet);
    final clearCount = _existingCountFor((c) => c.isClear);

    return SheetTopBounce(
      child: Material(
        color: scheme.surfaceContainerHigh,
        elevation: 6,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle (matches Quick Edit)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.outlineVariant.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ),
            // Header bar (Cancel / Save — matches Quick Edit)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 16, 8),
              child: Row(
                children: [
                  TextButton(
                    key: const ValueKey('bulk-edit-cancel'),
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.onSurface,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                    child: Text(
                      s.Cancel,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const Spacer(),
                  FilledButton(
                    key: const ValueKey('bulk-edit-save'),
                    onPressed: _canSave ? _save : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: saveBg,
                      foregroundColor: saveFg,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 10,
                      ),
                      minimumSize: const Size(76, 40),
                    ),
                    child: Text(
                      s.Edit_Save,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: dividerColor),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 20 + bottomInset),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      formatBulkSelectionSummary(widget.entries),
                      key: const ValueKey('bulk-edit-selection-summary'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FieldCaption(
                      s.Status,
                      action: _status != null
                          ? StatusBadge(
                              status: _status,
                              isAnime: widget.isAnime,
                            )
                          : Text(
                              s.Bulk_Unchanged,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                    ),
                    const SizedBox(height: 6),
                    StatusIconRow(
                      key: const ValueKey('bulk-edit-status-row'),
                      status: _status,
                      isAnime: widget.isAnime,
                      allowReselect: true,
                      onChanged: _toggleStatus,
                    ),
                    const SizedBox(height: 18),
                    Material(
                      color: editControlFill(scheme),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildDateDropdownRow(
                            context,
                            key: const ValueKey('bulk-edit-start-date'),
                            label: s.Qer_Started,
                            change: _startDate,
                            isStart: true,
                          ),
                          Divider(
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                            color: scheme.outlineVariant.withValues(alpha: 0.3),
                          ),
                          _buildDateDropdownRow(
                            context,
                            key: const ValueKey('bulk-edit-finish-date'),
                            label: s.Qer_Finished,
                            change: _finishDate,
                            isStart: false,
                          ),
                        ],
                      ),
                    ),
                    if (overwriteCount > 0) ...[
                      const SizedBox(height: 12),
                      Text(
                        s.Bulk_Date_Overwrite_Warning(overwriteCount),
                        key: const ValueKey('bulk-edit-overwrite-warning'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    if (clearCount > 0) ...[
                      const SizedBox(height: 8),
                      Text(
                        s.Bulk_Date_Clear_Warning(clearCount),
                        key: const ValueKey('bulk-edit-clear-warning'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _dateDisplayLabel(BuildContext context, BulkDateChange change) {
    final s = S.of(context);
    return switch (change.action) {
      BulkDateAction.noChange => s.Bulk_Date_No_Change,
      BulkDateAction.setDate =>
        change.date == null ? s.Bulk_Date_No_Change : DateField.display(context, change.date!),
      BulkDateAction.clear => s.Bulk_Date_Clear,
    };
  }

  Widget _buildDateDropdownRow(
    BuildContext context, {
    required Key key,
    required String label,
    required BulkDateChange change,
    required bool isStart,
  }) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final valueText = _dateDisplayLabel(context, change);

    return PopupMenuButton<BulkDateAction>(
      key: key,
      onSelected: (action) => unawaited(
        _onDateMenuSelected(action, isStart: isStart),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      elevation: 4,
      color: scheme.surfaceContainerLowest,
      itemBuilder: (menuContext) => [
        PopupMenuItem<BulkDateAction>(
          value: BulkDateAction.noChange,
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: change.action == BulkDateAction.noChange
                    ? Icon(Icons.check_rounded, size: 18, color: scheme.onSurface)
                    : null,
              ),
              const SizedBox(width: 8),
              Text(s.Bulk_Date_No_Change),
            ],
          ),
        ),
        PopupMenuItem<BulkDateAction>(
          value: BulkDateAction.setDate,
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: Icon(
                  Icons.calendar_today_outlined,
                  size: 18,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(width: 8),
              Text(s.Bulk_Date_Pick),
            ],
          ),
        ),
        PopupMenuItem<BulkDateAction>(
          value: BulkDateAction.clear,
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: change.action == BulkDateAction.clear
                    ? Icon(Icons.check_rounded, size: 18, color: scheme.onSurface)
                    : null,
              ),
              const SizedBox(width: 8),
              Text(s.Bulk_Date_Clear),
            ],
          ),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              valueText,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: change.isChanged
                    ? scheme.onSurface
                    : scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.unfold_more_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks the status to give the [count] picked titles: the five list statuses in their
/// colours. Null when dismissed.
Future<ListEntryStatus?> pickBulkStatus(
  BuildContext context, {
  required bool isAnime,
  required int count,
  String? title,
}) {
  return showModalBottomSheet<ListEntryStatus>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      final s = S.of(context);
      final theme = Theme.of(context);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(title ?? s.Bulk_Status_Title(count), style: theme.textTheme.titleMedium),
            ),
            for (final status in ListEntryStatus.values)
              ListTile(
                leading: CircleAvatar(radius: 8, backgroundColor: status.colors(context).color),
                title: Text(status.label(isAnime: isAnime)),
                onTap: () => Navigator.pop(context, status),
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

/// Asks before removing [count] titles from the user's list. [description] names the
/// tracker the data is deleted on (MyAnimeList's text by default).
Future<bool> confirmBulkRemove(BuildContext context, int count, {String? description}) async {
  final s = S.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(s.Bulk_Remove_Confirm(count)),
      content: Text(description ?? s.Bulk_Remove_Desc),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.Cancel)),
        FilledButton.tonal(onPressed: () => Navigator.pop(context, true), child: Text(s.Bulk_Remove)),
      ],
    ),
  );
  return ok ?? false;
}

/// What a batch of list writes did.
class BulkResult {
  const BulkResult(this.done, this.failed);
  final int done;
  final int failed;
}

/// Writes to the user's MAL list for many titles, one after the other (MAL's own pace), and
/// keeps [ListStatusCache] in step so every card shows the new status at once.
class MalBulkWriter {
  MalBulkWriter({ListEntryService? service, ListStatusCache? cache})
      : _service = service ?? const MalListEntryService(),
        _cache = cache;

  final ListEntryService _service;
  final ListStatusCache? _cache;

  ListStatusCache get cache => _cache ?? ListStatusCache.instance;

  /// Applies [edit] (optional status, start date action, finish date action) to
  /// every entry in [entries]. Picking a date fills all selected entries
  /// (including those with an existing date); choosing clear removes existing
  /// dates.
  Future<BulkResult> applyEdit(
    List<ListEntryView> entries,
    BulkEditPatch edit, {
    void Function(int done)? onProgress,
    void Function(ListEntryView old, ListEntryView saved)? onSaved,
  }) async {
    var done = 0;
    var failed = 0;
    for (final e in entries) {
      final isAnime = e.isAnime;
      final statusValue = edit.status?.malValue(isAnime: isAnime);
      final progress =
          edit.status == ListEntryStatus.completed && e.total > 0 ? e.total : null;
      final volumes = edit.status == ListEntryStatus.completed &&
              !isAnime &&
              e.totalVolumes > 0
          ? e.totalVolumes
          : null;
      final hasStart =
          e.listStartDate != null && e.listStartDate!.trim().isNotEmpty;
      final hasFinish =
          e.listFinishDate != null && e.listFinishDate!.trim().isNotEmpty;
      final startDate = edit.startDate.isSet ? edit.startDate.date : null;
      final clearStartDate = edit.startDate.isClear && hasStart;
      final finishDate = edit.finishDate.isSet ? edit.finishDate.date : null;
      final clearFinishDate = edit.finishDate.isClear && hasFinish;
      final patch = EntryPatch(
        status: statusValue,
        progress: progress,
        volumes: volumes,
        startDate: startDate,
        finishDate: finishDate,
        clearStartDate: clearStartDate,
        clearFinishDate: clearFinishDate,
      );
      if (patch.isEmpty) {
        done++;
        onProgress?.call(done + failed);
        continue;
      }
      try {
        final update = await _service.update(
          e.id,
          isAnime: isAnime,
          patch: patch,
        );
        final resolvedStatus = edit.status ??
            ListEntryStatus.fromMal(update.entry.status) ??
            e.status;
        final cachedStatusValue = update.entry.status.isNotEmpty
            ? update.entry.status
            : resolvedStatus?.malValue(isAnime: isAnime);
        if (cachedStatusValue != null && cachedStatusValue.isNotEmpty) {
          cache.put(
            e.id,
            CachedListStatus(
              status: cachedStatusValue,
              score: update.entry.score,
              progress: update.entry.progress,
            ),
            category: e.category,
          );
        }
        onSaved?.call(
          e,
          e.copyWith(
            status: resolvedStatus,
            score: update.entry.score,
            progress: update.entry.progress,
            progressVolumes:
                !isAnime && update.entry.volumes > 0 ? update.entry.volumes : null,
            listStartDate: clearStartDate ? null : (update.entry.startDate ?? startDate),
            clearListStartDate: clearStartDate,
            listFinishDate: clearFinishDate ? null : (update.entry.finishDate ?? finishDate),
            clearListFinishDate: clearFinishDate,
          ),
        );
        done++;
      } catch (err) {
        if (kDebugMode) debugPrint('Bulk edit ${e.id}: $err');
        failed++;
      }
      onProgress?.call(done + failed);
    }
    return BulkResult(done, failed);
  }

  /// Gives [status] to every entry of [entries]; a completed title also gets all its
  /// episodes (chapters) when their number is known. [onProgress] follows each write.
  ///
  /// [onSaved] gets each entry as MAL saved it (the list moves it to its new tab).
  Future<BulkResult> setStatus(
    List<ListEntryView> entries,
    ListEntryStatus status, {
    void Function(int done)? onProgress,
    void Function(ListEntryView old, ListEntryView saved)? onSaved,
  }) =>
      applyEdit(
        entries,
        BulkEditPatch(status: status),
        onProgress: onProgress,
        onSaved: onSaved,
      );

  /// Removes every entry of [entries] from the user's list.
  Future<BulkResult> remove(
    List<ListEntryView> entries, {
    void Function(int done)? onProgress,
    void Function(ListEntryView removed)? onRemoved,
  }) async {
    var done = 0;
    var failed = 0;
    for (final e in entries) {
      try {
        await _service.delete(e.id, isAnime: e.isAnime);
        cache.remove(e.id, category: e.category);
        onRemoved?.call(e);
        done++;
      } catch (err) {
        if (kDebugMode) debugPrint('Bulk remove ${e.id}: $err');
        failed++;
      }
      onProgress?.call(done + failed);
    }
    return BulkResult(done, failed);
  }
}

/// Runs [work] behind a dialog that shows how many of [total] titles are done, then a
/// message with the result. Answers the result.
Future<BulkResult> runBulkWithProgress(
  BuildContext context, {
  required int total,
  required Future<BulkResult> Function(void Function(int done) onProgress) work,
  /// The progress line for `done` of `total` (MyAnimeList's text by default).
  String Function(int done, int total)? progressLabel,
}) async {
  final progress = ValueNotifier<int>(0);
  final navigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.maybeOf(context);
  var dialogOpen = true;
  var disposed = false;
  final dialogFuture = showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: ValueListenableBuilder<int>(
          valueListenable: progress,
          builder: (context, done, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(progressLabel?.call(done, total) ?? S.of(context).Bulk_Progress(done, total)),
              const SizedBox(height: 16),
              LinearProgressIndicator(value: total == 0 ? null : done / total),
            ],
          ),
        ),
      ),
    ),
  );
  unawaited(dialogFuture.whenComplete(() {
    dialogOpen = false;
    disposed = true;
    progress.dispose();
  }));
  final BulkResult result;
  try {
    result = await work((done) {
      if (!disposed) progress.value = done;
    });
  } finally {
    if (dialogOpen && navigator.mounted) {
      navigator.pop();
    }
  }
  final s = S.current;
  if (messenger != null && messenger.mounted) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(result.failed == 0
            ? s.Bulk_Done(result.done)
            : s.Bulk_Partial(result.done, result.failed)),
      ));
  }
  return result;
}
