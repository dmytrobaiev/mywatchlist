import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/widgets/Simkl/edit/simkl_edit_fields.dart';
import 'package:mywatchlist/widgets/common/tracker_add_status.dart';
import 'package:mywatchlist/widgets/user/edit/quick_edit_sheet.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart';

/// Whether [entry] is a Simkl movie (no episodes; planned, completed or dropped only).
bool simklIsMovie(ListEntryView entry) => entry.category == 'movie';

/// The statuses Simkl offers for [entry].
Set<ListEntryStatus> simklStatusesFor(ListEntryView entry) =>
    simklIsMovie(entry) ? simklMovieStatuses : ListEntryStatus.values.toSet();

/// The status a title gets when it is added: the one picked in the Simkl settings, "Plan to
/// watch" for a movie when that status does not exist for movies.
ListEntryStatus simklAddStatusFor(ListEntryView entry) {
  final picked = TrackerAddStatus.of(AccountType.simkl, anime: true);
  return simklStatusesFor(entry).contains(picked) ? picked : ListEntryStatus.planned;
}

/// The Simkl list editor drawn in MyAnimeList's Quick Edit sheet: pinned drag handle and header
/// (Cancel, Save / Add), the status circles with the status pill, the episodes watched (not for
/// movies), the 1-10 score blocks and "Delete from list". Only what Simkl's API writes is here.
///
/// Edits stay local until Save: the episodes go to the watch history first, then the status and
/// the score, and the sheet closes with the entry Simkl now has. A failed write keeps the sheet
/// open with the reason; what was already written counts as saved (a retry does not send it
/// again, and closing the sheet reports it through [onConfirmed] and Cancel).
class SimklEditor extends StatefulWidget {
  final ListEntryView entry;
  final SimklListService service;
  final ScrollController scrollController;
  final QuickEditSheetControls controls;

  /// The entry as Simkl has it after each successful write (a save that failed halfway).
  final ValueChanged<ListEntryView>? onConfirmed;

  const SimklEditor({
    super.key,
    required this.entry,
    required this.service,
    required this.scrollController,
    required this.controls,
    this.onConfirmed,
  });

  @override
  State<SimklEditor> createState() => _SimklEditorState();
}

class _SimklEditorState extends State<SimklEditor> {
  late final bool _movie = simklIsMovie(_entry);
  late ListEntryStatus _status = _entry.status ?? simklAddStatusFor(_entry);
  late int _progress = _entry.progress;
  late int _score = _entry.score.clamp(0, 10);
  late final TextEditingController _progressController = TextEditingController(text: '$_progress');

  bool _saving = false;
  bool _deleting = false;
  bool _confirmingDelete = false;
  Timer? _deleteConfirmTimer;
  String? _error;

  double _headerH = 0;
  double _bodyH = 0;

  /// The entry as Simkl last confirmed it: the sheet's entry, then each write's answer.
  late ListEntryView _base = widget.entry;

  ListEntryView get _entry => _base;
  bool get _isNew => _entry.status == null;
  bool get _busy => _saving || _deleting;
  int? get _max => _entry.total > 0 ? _entry.total : null;

  bool get _changed =>
      _isNew || _status != _entry.status || (!_movie && _progress != _entry.progress) || _score != _entry.score;

  @override
  void dispose() {
    _deleteConfirmTimer?.cancel();
    _progressController.dispose();
    super.dispose();
  }

  void _reportHeights() {
    if (_headerH <= 0 || _bodyH <= 0) return;
    final total = _headerH + _bodyH;
    widget.controls.reportHeights(collapsedHeight: total, expandedHeight: total);
  }

  void _edit(VoidCallback change) {
    setState(() {
      _resetDeleteConfirm();
      _error = null;
      change();
    });
  }

  void _resetDeleteConfirm() {
    _deleteConfirmTimer?.cancel();
    _deleteConfirmTimer = null;
    _confirmingDelete = false;
  }

  /// Completed on a finished title with a known total watches the episodes left, as
  /// MyAnimeList's sheet does, so Simkl's history and the entry agree.
  void _changeStatus(ListEntryStatus status) => _edit(() {
        _status = status;
        final max = _max;
        if (status == ListEntryStatus.completed &&
            !_movie &&
            max != null &&
            _progress < max &&
            _entry.releaseState != ReleaseState.releasing) {
          _progress = max;
          _progressController.text = '$_progress';
        }
      });

  /// Episodes move the status as Simkl does: a planned title starts watching, the last known
  /// episode of a finished title completes it.
  void _applyProgress(int value) {
    final max = _max;
    final next = max != null ? value.clamp(0, max) : (value < 0 ? 0 : value);
    _progress = next;
    if (next > _entry.progress && _status == ListEntryStatus.planned) _status = ListEntryStatus.current;
    if (max != null && next >= max && next > _entry.progress && _entry.releaseState != ReleaseState.releasing) {
      _status = ListEntryStatus.completed;
    }
  }

  void _changeProgress(int value) => _edit(() {
        _applyProgress(value);
        _progressController.text = '$_progress';
      });

  void _liveProgress(int value) => _edit(() => _applyProgress(value));

  void _changeScore(int value) => _edit(() => _score = value.clamp(0, 10));

  String _errorOf(Object e) => e is SimklSessionExpired ? S.current.Sk_Session_Expired : S.current.Sk_Edit_Failed;

  Future<void> _save() async {
    if (_busy || !_changed) return;
    FocusScope.of(context).unfocus();
    final typed = int.tryParse(_progressController.text.trim());
    if (!_movie && typed != null && typed != _progress) _applyProgress(typed);
    _resetDeleteConfirm();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      var updated = _entry;
      if (!_movie && _progress != _entry.progress) {
        updated = await widget.service.setProgress(updated, _progress);
        _confirm(updated);
      }
      final scoreChanged = _score != _entry.score;
      if (_isNew || _status != updated.status || scoreChanged) {
        updated = await widget.service.save(
          updated,
          status: _status,
          score: scoreChanged || _isNew ? _score : null,
        );
      }
      _confirm(updated);
      if (mounted) Navigator.of(context).pop(ListEditUpdated(updated));
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _errorOf(e);
        });
      }
    }
  }

  void _confirm(ListEntryView saved) {
    if (identical(saved, _base)) return;
    _base = saved;
    widget.onConfirmed?.call(saved);
  }

  /// Cancel: nothing saved, or what a save that failed halfway already wrote.
  ListEditResult get _cancelResult =>
      identical(_base, widget.entry) ? const ListEditUnchanged() : ListEditUpdated(_base);

  Future<void> _delete() async {
    if (_busy || _isNew) return;
    if (!_confirmingDelete) {
      _deleteConfirmTimer?.cancel();
      setState(() => _confirmingDelete = true);
      _deleteConfirmTimer = Timer(const Duration(milliseconds: 3500), () {
        if (mounted && _confirmingDelete) setState(() => _confirmingDelete = false);
      });
      return;
    }
    _resetDeleteConfirm();
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await widget.service.remove(_entry);
      if (mounted) Navigator.of(context).pop(const ListEditRemoved());
    } catch (e) {
      if (mounted) {
        setState(() {
          _deleting = false;
          _error = _errorOf(e);
        });
      }
    }
  }

  // ---- UI ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final controls = widget.controls;
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SimklMeasureSize(
          onChange: (size) {
            _headerH = size.height;
            _reportHeights();
          },
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragStart: (_) => controls.onHeaderDragStart(),
            onVerticalDragUpdate: controls.onHeaderDragUpdate,
            onVerticalDragEnd: controls.onHeaderDragEnd,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _handle(),
                _headerBar(),
                Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.35)),
              ],
            ),
          ),
        ),
        Expanded(
          child: ClipRect(
            child: SingleChildScrollView(
              controller: widget.scrollController,
              child: SimklMeasureSize(
                onChange: (size) {
                  _bodyH = size.height;
                  _reportHeights();
                },
                child: Column(
                  key: const ValueKey('simkl-edit-form'),
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _fields(),
                    _footer(),
                    if (bottomInset > 0) SizedBox(height: bottomInset),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _handle() {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<bool>(
      valueListenable: widget.controls.isExpanded,
      builder: (_, expanded, __) => GestureDetector(
        key: const ValueKey('simkl-edit-handle'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.controls.toggleSnap,
        child: SizedBox(
          height: 22,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              width: expanded ? 48 : 36,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.onSurfaceVariant.withValues(alpha: expanded ? 0.5 : 0.38),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _headerBar() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final saveBg = isDark ? Colors.white : scheme.primary;
    final saveFg = isDark ? Colors.black : scheme.onPrimary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const ValueKey('simkl-edit-cancel'),
                onPressed: _busy ? null : () => Navigator.of(context).pop(_cancelResult),
                style: TextButton.styleFrom(
                  foregroundColor: scheme.onSurface,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                child: Text(S.current.Cancel,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            key: const ValueKey('simkl-edit-save'),
            onPressed: !_busy && _changed ? _save : null,
            style: FilledButton.styleFrom(
              backgroundColor: saveBg,
              foregroundColor: saveFg,
              disabledBackgroundColor: _saving ? saveBg : null,
              disabledForegroundColor: _saving ? saveFg : null,
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
              minimumSize: const Size(76, 40),
            ),
            child: _saving
                ? SimklSmallSpinner(color: saveFg)
                : Text(_isNew ? S.current.Add : S.current.Edit_Save,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _fields() {
    final max = _max;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SimklFieldCaption(S.current.Status, action: SimklStatusBadge(status: _status)),
          const SizedBox(height: 6),
          SimklStatusRow(
            key: const ValueKey('simkl-edit-status-row'),
            status: _status,
            statuses: simklStatusesFor(_entry),
            enabled: !_busy,
            onChanged: _changeStatus,
          ),
          if (!_movie) ...[
            const SizedBox(height: 14),
            SimklFieldCaption(S.current.Edit_Episodes_Seen),
            const SizedBox(height: 4),
            SimklStepperField(
              key: const ValueKey('simkl-edit-progress'),
              controller: _progressController,
              suffix: max != null ? '/$max' : '/?',
              max: max,
              semanticLabel: S.current.Edit_Episodes_Seen,
              enabled: !_busy,
              onLiveChanged: _liveProgress,
              onChanged: _changeProgress,
            ),
          ],
          const SizedBox(height: 16),
          SimklScoreBar(
            key: const ValueKey('simkl-edit-score'),
            score: _score,
            enabled: !_busy,
            onChanged: _changeScore,
          ),
        ],
      ),
    );
  }

  Widget _footer() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final error = _error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              error,
              key: const ValueKey('simkl-edit-error'),
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
            ),
          ),
        if (_isNew) const SizedBox(height: 12) else _deleteButton(),
      ],
    );
  }

  Widget _deleteButton() {
    final scheme = Theme.of(context).colorScheme;
    final armed = _confirmingDelete;
    final bg = armed ? scheme.error : scheme.error.withValues(alpha: 0.14);
    final fg = armed ? scheme.onError : scheme.error;
    final label = armed ? S.current.Qer_Tap_Again_To_Remove : S.current.Delete_from_List;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: SizedBox(
        height: 42,
        width: double.infinity,
        child: FilledButton.tonalIcon(
          key: const ValueKey('simkl-edit-delete'),
          style: FilledButton.styleFrom(
            backgroundColor: bg,
            disabledBackgroundColor: bg,
            foregroundColor: fg,
            shape: const StadiumBorder(),
          ),
          onPressed: _busy ? null : _delete,
          icon: _deleting
              ? SimklSmallSpinner(color: fg)
              : Icon(armed ? Icons.delete_forever_rounded : Icons.delete_outline_rounded, size: 20),
          label: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
        ),
      ),
    );
  }
}
