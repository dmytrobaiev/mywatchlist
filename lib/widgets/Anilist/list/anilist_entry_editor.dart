import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_edit_fields.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_list_look.dart' show anilistStatusValueOfShared;
import 'package:mywatchlist/widgets/common/tracker_add_status.dart';
import 'package:mywatchlist/widgets/user/edit/edit_fields.dart';
import 'package:mywatchlist/widgets/user/edit/edit_sections.dart';
import 'package:mywatchlist/widgets/user/edit/list_entry.dart' show formatApiDate;
import 'package:mywatchlist/widgets/user/edit/quick_edit_sheet.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// What the AniList editor did.
sealed class AnilistEditResult {
  const AnilistEditResult();
}

/// Saved: [detail] is the entry as AniList now holds it.
class AnilistEditSaved extends AnilistEditResult {
  final AnilistListEntry detail;
  const AnilistEditSaved(this.detail);
}

/// Deleted from the list.
class AnilistEditRemoved extends AnilistEditResult {
  const AnilistEditRemoved();
}

/// The message of a failed AniList write.
String anilistWriteError(Object error) => switch (error) {
      AnilistSessionExpired() => S.current.UserList_Session_Expired,
      AnilistRateLimited() => S.current.Alf_Rate_Limited,
      _ => S.current.Sync_Save_Failed,
    };

/// Edits the user's AniList entry of [entry] with every field AniList has: status (Rewatching
/// included), score in the account's format, progress, volumes, dates, repeat count,
/// priority, notes, private, hidden from status lists, custom lists and advanced scores.
/// [detail] null = the media is not on the list yet (the editor creates it). Pops what was
/// done, or null when nothing was saved.
///
/// Drawn in MyAnimeList's Quick Edit sheet (draggable, Cancel / Save header, status circles,
/// progress pills, score, Started / Finished / Rewatches, then the rest when pulled up). The
/// edits stay on the device until Save sends them in one `SaveMediaListEntry`.
Future<AnilistEditResult?> showAnilistEntryEditor(
  BuildContext context, {
  required ListEntryView entry,
  required AnilistListEntry? detail,
  required AnilistListOptions options,
  AnilistListWrite? write,
  DateTime Function()? clock,
}) {
  return showQuickEditModalSheet<AnilistEditResult>(
    context: context,
    builder: (_, scrollController, controls) => AnilistEntryEditor(
      entry: entry,
      detail: detail,
      options: options,
      write: write ?? AnilistListWrite.instance,
      clock: clock ?? DateTime.now,
      scrollController: scrollController,
      controls: controls,
    ),
  );
}

class AnilistEntryEditor extends StatefulWidget {
  final ListEntryView entry;
  final AnilistListEntry? detail;
  final AnilistListOptions options;
  final AnilistListWrite write;
  final DateTime Function() clock;
  final ScrollController scrollController;
  final QuickEditSheetControls controls;

  const AnilistEntryEditor({
    super.key,
    required this.entry,
    required this.detail,
    required this.options,
    required this.write,
    required this.clock,
    required this.scrollController,
    required this.controls,
  });

  @override
  State<AnilistEntryEditor> createState() => AnilistEntryEditorState();
}

@visibleForTesting
class AnilistEntryEditorState extends State<AnilistEntryEditor> {
  late String _status;
  late int _scoreRaw;
  late final TextEditingController _progress;
  late final TextEditingController _volumes;
  late int _repeat;
  late int _priority;
  late bool _private;
  late bool _hidden;
  late String _notes;
  late Set<String> _customLists;

  /// Advanced score per category, raw 0-100 like the main score.
  late Map<String, int> _advanced;
  String? _start;
  String? _finish;
  bool _saving = false;
  bool _deleting = false;
  bool _confirmingDelete = false;
  Timer? _deleteConfirmTimer;
  String? _error;

  /// What Save would send when the sheet opened: Save stays off until something differs.
  late final String _initial;

  double _headerH = 0;
  double _coreH = 0;
  double _restH = 0;

  ListEntryView get _entry => widget.entry;
  bool get _isAnime => _entry.isAnime;
  AnilistScoreFormat get _format => widget.options.scoreFormat;
  bool get _exists => widget.detail != null && widget.detail!.entryId > 0;
  bool get _busy => _saving || _deleting;
  bool get _changed => !_exists || _signature() != _initial;

  @override
  void initState() {
    super.initState();
    final d = widget.detail;
    // A title off the list starts on the status picked in the AniList settings.
    _status = d?.status ??
        anilistStatusValueOfShared(TrackerAddStatus.of(AccountType.anilist, anime: _isAnime));
    _scoreRaw = d?.scoreRaw ?? 0;
    _progress = TextEditingController(text: '${d?.progress ?? _entry.progress}');
    _volumes = TextEditingController(text: '${d?.progressVolumes ?? _entry.progressVolumes}');
    _repeat = d?.repeat ?? 0;
    _priority = d?.priority ?? 0;
    _private = d?.private ?? false;
    _hidden = d?.hiddenFromStatusLists ?? false;
    _notes = d?.notes ?? '';
    _customLists = {...?d?.customLists};
    _advanced = {
      for (final name in widget.options.advancedScoring)
        name: _format.toRaw(d?.advancedScores[name] ?? 0),
    };
    _start = d?.startedAt ?? _entry.listStartDate;
    _finish = d?.completedAt ?? _entry.listFinishDate;
    _initial = _signature();
  }

  @override
  void dispose() {
    _deleteConfirmTimer?.cancel();
    _progress.dispose();
    _volumes.dispose();
    super.dispose();
  }

  String _signature() => jsonEncode(input().toVariables());

  int _int(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  String _today() => formatApiDate(widget.clock());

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

  void _setStatus(String status) => _edit(() => _applyStatus(status));

  /// As AniList's own editor: completing fills the progress and the finish date, starting
  /// fills the start date.
  void _applyStatus(String status) {
    _status = status;
    if (status == 'COMPLETED') {
      if (_entry.total > 0) _progress.text = '${_entry.total}';
      if (!_isAnime && _entry.totalVolumes > 0) _volumes.text = '${_entry.totalVolumes}';
      if (_finish == null || _finish!.isEmpty) _finish = _today();
    } else if ((status == 'CURRENT' || status == 'REPEATING') && (_start == null || _start!.isEmpty)) {
      _start = _today();
    }
  }

  /// A typed or stepped progress: the last episode completes, the first one starts.
  void _setProgress(TextEditingController c, int value, int total, {bool live = false}) {
    _edit(() {
      var v = value < 0 ? 0 : value;
      if (total > 0 && v > total) v = total;
      if (!live) c.text = '$v';
      if (!identical(c, _progress)) return;
      if (total > 0 && v == total && _status != 'COMPLETED') {
        _applyStatus('COMPLETED');
      } else if (v > 0 && _status == 'PLANNING') {
        _applyStatus('CURRENT');
      }
    });
  }

  /// Every field of the editor as one `SaveMediaListEntry`.
  @visibleForTesting
  AnilistEntryInput input() => AnilistEntryInput(
        mediaId: _entry.id,
        status: _status,
        scoreRaw: _scoreRaw,
        progress: _int(_progress),
        progressVolumes: _isAnime ? null : _int(_volumes),
        repeat: _repeat,
        priority: _priority,
        private: _private,
        notes: _notes,
        hiddenFromStatusLists: _hidden,
        customLists: widget.options.customLists.isEmpty && _customLists.isEmpty
            ? null
            : [for (final n in widget.options.customLists) if (_customLists.contains(n)) n],
        advancedScores: widget.options.showsAdvanced
            ? [
                for (final n in widget.options.advancedScoring) _format.fromRaw(_advanced[n] ?? 0),
              ]
            : null,
        startedAt: _start ?? '',
        completedAt: _finish ?? '',
      );

  Future<void> _save() async {
    if (_busy || !_changed) return;
    FocusScope.of(context).unfocus();
    _resetDeleteConfirm();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      // One request: it is saved whole or not at all, and a failure is never sent again
      // behind the user's back.
      final saved = await widget.write.save(input());
      final base = widget.detail ?? AnilistListEntry(entryId: 0, mediaId: _entry.id, category: _entry.category);
      if (!mounted) return;
      Navigator.of(context).pop(AnilistEditSaved(base.merge(saved)));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = anilistWriteError(e);
      });
    }
  }

  Future<void> _delete() async {
    if (_busy || !_exists) return;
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
      await widget.write.delete(widget.detail!.entryId);
      if (!mounted) return;
      Navigator.of(context).pop(const AnilistEditRemoved());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _error = e is AnilistSessionExpired || e is AnilistRateLimited
            ? anilistWriteError(e)
            : S.current.Sync_Remove_Failed;
      });
    }
  }

  Future<void> _pickDate({required bool isStart}) async {
    final current = isStart ? _start : _finish;
    final has = current != null && current.isNotEmpty;
    final result = await pickEditDate(
      context,
      label: isStart ? S.current.Start_Date : S.current.Finish_Date,
      date: has ? current : null,
      canClear: has,
    );
    if (!mounted || result == null) return;
    final value = result.cleared ? null : (result.picked == null ? current : formatApiDate(result.picked!));
    _edit(() => isStart ? _start = value : _finish = value);
  }

  Future<void> _pickRepeat() async {
    var value = _repeat;
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(_isAnime ? S.current.Edit_Times_Rewatched : S.current.Edit_Times_Reread),
          content: Center(
            heightFactor: 1,
            child: CountStepper(
              key: const ValueKey('al-edit-repeat-stepper'),
              value: value,
              onChanged: (v) => setDialog(() => value = v < 0 ? 0 : v),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(S.current.Cancel)),
            FilledButton(onPressed: () => Navigator.pop(context, value), child: Text(S.current.Edit_Save)),
          ],
        ),
      ),
    );
    if (picked != null && mounted) _edit(() => _repeat = picked);
  }

  Future<void> _editNotes() async {
    final text = await showTextEditor(context, title: S.current.Alf_Notes, initial: _notes);
    if (text != null && mounted) _edit(() => _notes = text);
  }

  void _reportHeights() {
    if (_headerH <= 0 || _coreH <= 0) return;
    final bottom = MediaQuery.paddingOf(context).bottom;
    widget.controls.reportHeights(
      collapsedHeight: _headerH + _coreH + bottom,
      expandedHeight: _headerH + _coreH + _restH,
    );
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
        AnilistMeasureSize(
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
              child: Column(
                key: const ValueKey('al-edit-form'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AnilistMeasureSize(
                    onChange: (size) {
                      _coreH = size.height;
                      _reportHeights();
                    },
                    child: _coreFields(),
                  ),
                  AnilistMeasureSize(
                    onChange: (size) {
                      _restH = size.height;
                      _reportHeights();
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _moreFields(),
                        _footer(),
                        if (bottomInset > 0) SizedBox(height: bottomInset),
                      ],
                    ),
                  ),
                ],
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
      builder: (_, expanded, __) => Semantics(
        button: true,
        label: expanded ? S.current.Edit_Fewer_Options : S.current.Edit_More_Options,
        child: GestureDetector(
          key: const ValueKey('al-edit-handle'),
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
          TextButton(
            key: const ValueKey('al-edit-cancel'),
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(
              foregroundColor: scheme.onSurface,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            child: Text(S.current.Cancel, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _entry.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            key: const ValueKey('al-edit-save'),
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
                ? SmallSpinner(color: saveFg)
                : Text(_exists ? S.current.Edit_Save : S.current.Add,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _coreFields() {
    final total = _entry.total;
    final volumes = _entry.totalVolumes;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldCaption(S.current.Status, action: AnilistStatusBadge(status: _status, isAnime: _isAnime)),
          const SizedBox(height: 6),
          AnilistStatusRow(
            key: const ValueKey('al-edit-status-row'),
            status: _status,
            isAnime: _isAnime,
            enabled: !_busy,
            onChanged: _setStatus,
          ),
          const SizedBox(height: 14),
          if (_isAnime)
            ..._progressField(
              key: const ValueKey('al-edit-progress'),
              label: S.current.Edit_Episodes_Seen,
              controller: _progress,
              total: total,
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _progressField(
                      key: const ValueKey('al-edit-progress'),
                      label: S.current.Edit_Chapters_Read,
                      controller: _progress,
                      total: total,
                      compact: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _progressField(
                      key: const ValueKey('al-edit-volumes'),
                      label: S.current.Edit_Volumes_Read,
                      controller: _volumes,
                      total: volumes,
                      compact: true,
                    ),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 16),
          AnilistScoreField(
            key: const ValueKey('al-edit-score'),
            format: _format,
            raw: _scoreRaw,
            enabled: !_busy,
            onChanged: (v) => _edit(() => _scoreRaw = v),
          ),
          const SizedBox(height: 16),
          _quickMetaRow(),
        ],
      ),
    );
  }

  List<Widget> _progressField({
    required Key key,
    required String label,
    required TextEditingController controller,
    required int total,
    bool compact = false,
  }) =>
      [
        FieldCaption(label),
        const SizedBox(height: 4),
        if (compact)
          // Two fields side by side: the number pill alone, stepped with −/+ below it.
          _CompactStepper(
            key: key,
            controller: controller,
            total: total,
            enabled: !_busy,
            semanticLabel: label,
            onTyped: () => setState(() => _error = null),
            onChanged: (v) => _setProgress(controller, v, total),
          )
        else
          PillStepperField(
            key: key,
            controller: controller,
            suffix: total > 0 ? '/$total' : '/?',
            max: total > 0 ? total : null,
            enabled: !_busy,
            semanticLabel: label,
            onLiveChanged: (v) => _setProgress(controller, v, total, live: true),
            onChanged: (v) => _setProgress(controller, v, total),
          ),
      ];

  Widget _quickMetaRow() {
    final repeatLabel = _isAnime ? S.current.Qer_Rewatches : S.current.Qer_Rereads;
    String? date(String? d) => d == null || d.isEmpty ? null : DateField.display(context, d);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: QuickMetaActionButton(
            key: const ValueKey('al-edit-start-date'),
            label: S.current.Qer_Started,
            value: date(_start),
            enabled: !_busy,
            onTap: () => _pickDate(isStart: true),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: QuickMetaActionButton(
            key: const ValueKey('al-edit-finish-date'),
            label: S.current.Qer_Finished,
            value: date(_finish),
            enabled: !_busy,
            onTap: () => _pickDate(isStart: false),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: QuickMetaActionButton(
            key: const ValueKey('al-edit-repeat'),
            label: repeatLabel,
            value: _repeat > 0 ? S.current.Qer_Rewatch_Times(_repeat) : null,
            enabled: !_busy,
            onTap: _pickRepeat,
          ),
        ),
      ],
    );
  }

  /// Under the fold (the sheet pulled up): priority, notes, private, hidden, custom lists and
  /// advanced scores.
  Widget _moreFields() {
    final options = widget.options;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FieldCaption(S.current.Edit_Priority, height: 24),
              const SizedBox(height: 4),
              ExpressiveSegmentedRow<int>(
                key: const ValueKey('al-edit-priority'),
                height: 40,
                enabled: !_busy,
                options: [for (var i = 0; i <= 5; i++) (value: i, label: i == 0 ? '–' : '$i')],
                selected: _priority.clamp(0, 5),
                onSelected: (v) {
                  if (v != _priority) _edit(() => _priority = v);
                },
              ),
              const SizedBox(height: 15),
              EditNoteCard(
                key: const ValueKey('al-edit-notes'),
                emptyTitle: S.current.Qer_Add_Note,
                emptySubtitle: S.current.Qer_Add_Note_Subtitle,
                populatedCaption: S.current.Alf_Notes,
                text: _notes,
                enabled: !_busy,
                onTap: _editNotes,
              ),
              const SizedBox(height: 8),
              AnilistSwitchRow(
                key: const ValueKey('al-edit-private'),
                label: S.current.Alf_Private,
                icon: Icons.lock_outline_rounded,
                value: _private,
                enabled: !_busy,
                onChanged: (v) => _edit(() => _private = v),
              ),
              if (options.customLists.isNotEmpty) ...[
                AnilistSwitchRow(
                  key: const ValueKey('al-edit-hidden'),
                  label: S.current.Alf_Hidden,
                  icon: Icons.visibility_off_outlined,
                  value: _hidden,
                  enabled: !_busy,
                  onChanged: (v) => _edit(() => _hidden = v),
                ),
                const SizedBox(height: 6),
                FieldCaption(S.current.Alf_Custom_Lists, height: 24),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final name in options.customLists)
                      FilterChip(
                        key: ValueKey('al-edit-list-$name'),
                        label: Text(name),
                        selected: _customLists.contains(name),
                        onSelected: _busy
                            ? null
                            : (on) => _edit(() => on ? _customLists.add(name) : _customLists.remove(name)),
                      ),
                  ],
                ),
              ],
              if (options.showsAdvanced) ...[
                const SizedBox(height: 12),
                Text(S.current.Alf_Advanced_Scores,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                for (final name in options.advancedScoring)
                  AnilistScoreField(
                    key: ValueKey('al-edit-advanced-$name'),
                    label: name,
                    format: _format,
                    raw: _advanced[name] ?? 0,
                    enabled: !_busy,
                    onChanged: (v) => _edit(() => _advanced[name] = v),
                  ),
              ],
              const SizedBox(height: 4),
            ],
          ),
        ),
      ],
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
              key: const ValueKey('al-edit-error'),
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
            ),
          ),
        if (_exists) _deleteButton() else const SizedBox(height: 12),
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
          key: const ValueKey('al-edit-delete'),
          style: FilledButton.styleFrom(
            backgroundColor: bg,
            disabledBackgroundColor: bg,
            foregroundColor: fg,
            shape: const StadiumBorder(),
          ),
          onPressed: _busy ? null : _delete,
          icon: _deleting
              ? SmallSpinner(color: fg)
              : Icon(armed ? Icons.delete_forever_rounded : Icons.delete_outline_rounded, size: 20),
          label: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
        ),
      ),
    );
  }
}

/// A number pill over its −/+ circles, for two fields side by side (chapters and volumes).
class _CompactStepper extends StatelessWidget {
  final TextEditingController controller;
  final int total;
  final bool enabled;
  final String semanticLabel;
  final ValueChanged<int> onChanged;
  final VoidCallback onTyped;

  const _CompactStepper({
    super.key,
    required this.controller,
    required this.total,
    required this.enabled,
    required this.semanticLabel,
    required this.onChanged,
    required this.onTyped,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fill = editControlFill(scheme);
    final border = editControlBorder(scheme);
    final current = int.tryParse(controller.text) ?? 0;
    final max = total > 0 ? total : null;
    Widget step(IconData icon, String tooltip, VoidCallback? onTap) => Expanded(
          child: Tooltip(
            message: tooltip,
            child: Material(
              color: fill,
              shape: StadiumBorder(side: border),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: SizedBox(
                  height: 40,
                  child: Icon(icon,
                      size: 22,
                      color: onTap == null ? scheme.onSurfaceVariant.withValues(alpha: 0.38) : scheme.onSurface),
                ),
              ),
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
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
                    onChanged: (_) => onTyped(),
                    onSubmitted: (v) => onChanged(int.tryParse(v) ?? 0),
                  ),
                ),
              ),
              Text(max != null ? '/$max' : '/?',
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            step(Icons.remove_rounded, S.current.Edit_Decrease,
                enabled && current > 0 ? () => onChanged(current - 1) : null),
            const SizedBox(width: 8),
            step(Icons.add_rounded, S.current.Edit_Increase,
                enabled && (max == null || current < max) ? () => onChanged(current + 1) : null),
          ],
        ),
      ],
    );
  }
}
