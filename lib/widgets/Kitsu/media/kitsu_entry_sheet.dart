import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuRatingSystem;
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind;
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart' show kitsuStatusOf;
import 'package:mywatchlist/widgets/Kitsu/list/kitsu_edit_fields.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_rating.dart';
import 'package:mywatchlist/widgets/common/tracker_add_status.dart';
import 'package:mywatchlist/widgets/user/edit/edit_fields.dart';
import 'package:mywatchlist/widgets/user/edit/edit_sections.dart';
import 'package:mywatchlist/widgets/user/edit/list_entry.dart' show formatApiDate;
import 'package:mywatchlist/widgets/user/edit/quick_edit_sheet.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus;

/// What the Kitsu edit sheet saved.
sealed class KitsuEntryResult {
  const KitsuEntryResult();
}

class KitsuEntrySaved extends KitsuEntryResult {
  final KitsuMyEntry entry;
  const KitsuEntrySaved(this.entry);
}

class KitsuEntryRemoved extends KitsuEntryResult {
  const KitsuEntryRemoved();
}

/// The message of a failed Kitsu write.
String kitsuWriteError(Object error) => switch (error) {
      KitsuSessionExpired() => S.current.Kitsu_Session_Expired,
      _ => S.current.Kr_Save_Failed,
    };

/// A date of the sheet (`yyyy-MM-dd`) of [d] as Kitsu wrote it (its UTC day).
String? kitsuDay(DateTime? d) => d?.toUtc().toIso8601String().substring(0, 10);

/// A `yyyy-MM-dd` date as the timestamp Kitsu keeps: noon UTC, so the day reads the same in
/// every time zone.
String? kitsuTimestamp(String? day) => day == null || day.isEmpty ? null : '${day}T12:00:00.000Z';

/// Every library attribute of [e] as JSON:API writes them ([includeVolumes]: manga volumes
/// owned, when known).
Map<String, Object?> kitsuAttributesOf(KitsuMyEntry e) => {
      'status': kitsuStatusOf(e.status),
      'progress': e.progress,
      'ratingTwenty': e.isRated ? e.rating : null,
      'reconsuming': e.reconsuming,
      'reconsumeCount': e.reconsumeCount,
      'private': e.private,
      'notes': e.notes ?? '',
      'startedAt': kitsuTimestamp(kitsuDay(e.startedAt)),
      'finishedAt': kitsuTimestamp(kitsuDay(e.finishedAt)),
      if (e.volumesOwned != null) 'volumesOwned': e.volumesOwned,
    };

/// Kitsu's own edit sheet, drawn as MyAnimeList's Quick Edit (draggable, Cancel / Save header,
/// status circles in Kitsu's words, progress pills, the rating in the account's system, Started
/// / Finished / Rewatches; pulled up: volumes owned, notes, rewatching, private, delete). The
/// edits stay on the device until Save sends them in one request (only the fields that
/// changed); a failure is shown and never sent again on its own. With no [initial] entry it
/// reads the user's entry first (unless [load] is false); a title that is not in the library
/// is added on Save.
Future<KitsuEntryResult?> showKitsuEntrySheet(
  BuildContext context, {
  required KitsuMediaKind kind,
  required String mediaId,
  required String title,
  int total = 0,
  KitsuMyEntry? initial,
  bool load = true,
  KitsuMyLibrary? service,
  int totalVolumes = 0,
  KitsuRatingSystem? ratingSystem,
  DateTime Function()? clock,
}) {
  return showQuickEditModalSheet<KitsuEntryResult>(
    context: context,
    builder: (_, scrollController, controls) => KitsuEntrySheet(
      kind: kind,
      mediaId: mediaId,
      title: title,
      total: total,
      totalVolumes: totalVolumes,
      initial: initial,
      load: load && initial == null,
      service: service ?? KitsuMyLibrary.instance,
      ratingSystem: ratingSystem ?? KitsuRating.current,
      clock: clock ?? DateTime.now,
      scrollController: scrollController,
      controls: controls,
    ),
  );
}

class KitsuEntrySheet extends StatefulWidget {
  final KitsuMediaKind kind;
  final String mediaId;
  final String title;
  final int total;
  final int totalVolumes;
  final KitsuMyEntry? initial;
  final bool load;
  final KitsuMyLibrary service;
  final KitsuRatingSystem ratingSystem;
  final DateTime Function() clock;
  final ScrollController? scrollController;
  final QuickEditSheetControls? controls;

  const KitsuEntrySheet({
    super.key,
    required this.kind,
    required this.mediaId,
    required this.title,
    required this.total,
    this.totalVolumes = 0,
    required this.initial,
    required this.load,
    required this.service,
    this.ratingSystem = KitsuRatingSystem.advanced,
    this.clock = DateTime.now,
    this.scrollController,
    this.controls,
  });

  @override
  State<KitsuEntrySheet> createState() => KitsuEntrySheetState();
}

@visibleForTesting
class KitsuEntrySheetState extends State<KitsuEntrySheet> {
  late final TextEditingController _progress = TextEditingController();
  late final TextEditingController _volumes = TextEditingController();

  /// The entry as Kitsu holds it (null: not in the library yet).
  KitsuMyEntry? _entry;
  bool _loading = false;
  bool _loadFailed = false;
  bool _saving = false;
  bool _deleting = false;
  bool _confirmingDelete = false;
  Timer? _deleteConfirmTimer;
  String? _error;

  /// Added on a Save whose other fields then failed: Cancel still reports the new entry.
  bool _added = false;

  late ListEntryStatus _status;
  int _rating = 0;
  bool _reconsuming = false;
  int _reconsumeCount = 0;
  bool _private = false;
  String _notes = '';
  String? _start;
  String? _finish;

  /// Volumes owned, null while unknown (a manga read through GraphQL: read on open).
  int? _volumesOwned;

  /// What Save would send when the sheet opened (or after the last save).
  String _initial = '';

  double _headerH = 0;
  double _coreH = 0;
  double _restH = 0;

  bool get _anime => widget.kind == KitsuMediaKind.anime;
  bool get _exists => _entry != null;
  bool get _busy => _saving || _deleting || _loading;
  bool get _changed => !_exists || _signature() != _initial;

  @override
  void initState() {
    super.initState();
    // A title off the library starts on the status picked in the Kitsu settings.
    _status = TrackerAddStatus.of(AccountType.kitsu, anime: _anime);
    _apply(widget.initial);
    if (widget.load) {
      _read();
    } else {
      _readVolumes();
    }
  }

  @override
  void dispose() {
    _deleteConfirmTimer?.cancel();
    _progress.dispose();
    _volumes.dispose();
    super.dispose();
  }

  void _apply(KitsuMyEntry? e) {
    _entry = e;
    _status = e?.status ?? _status;
    _progress.text = '${e?.progress ?? 0}';
    _rating = e?.rating ?? 0;
    _reconsuming = e?.reconsuming ?? false;
    _reconsumeCount = e?.reconsumeCount ?? 0;
    _private = e?.private ?? false;
    _notes = e?.notes ?? '';
    _start = kitsuDay(e?.startedAt);
    _finish = kitsuDay(e?.finishedAt);
    _volumesOwned = e == null ? (_anime ? null : 0) : e.volumesOwned;
    _volumes.text = '${_volumesOwned ?? 0}';
    _initial = _signature();
  }

  Future<void> _read() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final e = await widget.service.entryOf(widget.kind, widget.mediaId);
      if (!mounted) return;
      setState(() {
        _apply(e);
        _loading = false;
      });
      _readVolumes();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
        });
      }
    }
  }

  /// GraphQL leaves out the volumes owned: one small read for a manga entry, else the field
  /// stays hidden and is never sent.
  Future<void> _readVolumes() async {
    final e = _entry;
    if (_anime || e == null || e.volumesOwned != null) return;
    try {
      final owned = await widget.service.volumesOwnedOf(e.id);
      if (!mounted || _entry?.id != e.id) return;
      setState(() {
        final unchanged = _signature() == _initial;
        _entry = e.copyWith(volumesOwned: owned);
        _volumesOwned = owned;
        _volumes.text = '$owned';
        if (unchanged) _initial = _signature();
      });
    } catch (_) {
      // Unknown: not shown, not sent.
    }
  }

  int _int(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  String _today() => formatApiDate(widget.clock());

  /// The library attributes of the sheet as JSON:API writes them.
  @visibleForTesting
  Map<String, Object?> attributes() => {
        'status': kitsuStatusOf(_status),
        'progress': _int(_progress),
        'ratingTwenty': _rating > 0 ? _rating : null,
        'reconsuming': _reconsuming,
        'reconsumeCount': _reconsumeCount,
        'private': _private,
        'notes': _notes,
        'startedAt': kitsuTimestamp(_start),
        'finishedAt': kitsuTimestamp(_finish),
        if (!_anime && _volumesOwned != null) 'volumesOwned': _int(_volumes),
      };

  String _signature() => jsonEncode(attributes());

  /// The fields that differ from what Kitsu holds: all Save sends.
  @visibleForTesting
  Map<String, Object?> changes() {
    final e = _entry;
    final now = attributes();
    if (e == null) return now;
    final before = kitsuAttributesOf(e);
    return {
      for (final a in now.entries)
        if (!before.containsKey(a.key) || before[a.key] != a.value) a.key: a.value,
    };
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

  void _setStatus(ListEntryStatus status) => _edit(() => _applyStatus(status));

  /// As Kitsu's own editor: completing fills the progress and the finish date (and ends a
  /// rewatch, counting it), starting fills the start date.
  void _applyStatus(ListEntryStatus status) {
    final wasReconsuming = _reconsuming && _status == ListEntryStatus.current;
    _status = status;
    if (status == ListEntryStatus.completed) {
      if (widget.total > 0) _progress.text = '${widget.total}';
      if (_finish == null || _finish!.isEmpty) _finish = _today();
      if (wasReconsuming) {
        _reconsuming = false;
        _reconsumeCount++;
      }
    } else if (status == ListEntryStatus.current && (_start == null || _start!.isEmpty)) {
      _start = _today();
    }
    if (status != ListEntryStatus.current) _reconsuming = false;
  }

  /// A typed or stepped progress: the last episode completes, the first one starts.
  void _setProgress(TextEditingController c, int value, int total, {bool live = false}) {
    _edit(() {
      var v = value < 0 ? 0 : value;
      if (total > 0 && v > total) v = total;
      if (!live) c.text = '$v';
      if (!identical(c, _progress)) return;
      if (total > 0 && v == total && _status != ListEntryStatus.completed) {
        _applyStatus(ListEntryStatus.completed);
      } else if (v > 0 && _status == ListEntryStatus.planned) {
        _applyStatus(ListEntryStatus.current);
      }
    });
  }

  Future<void> _save() async {
    if (_busy || !_changed) return;
    FocusScope.of(context).unfocus();
    _resetDeleteConfirm();
    setState(() {
      _saving = true;
      _error = null;
    });
    final service = widget.service;
    var entry = _entry;
    try {
      if (entry == null) {
        // Added with its status and progress; the other fields follow in one PATCH.
        entry = await service.add(widget.kind, widget.mediaId, _status, progress: _int(_progress));
        _added = true;
        if (!_anime) entry = entry.copyWith(volumesOwned: entry.volumesOwned ?? 0);
        _entry = entry;
      }
      final saved = await service.patch(entry, changes());
      if (!mounted) return;
      Navigator.of(context).pop(KitsuEntrySaved(saved.copyWith(total: widget.total)));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        // Added but the rest failed: what was saved stays, Save sends only the rest.
        _error = _added && _entry != null ? S.current.Kli_Half_Saved : kitsuWriteError(e);
      });
    }
  }

  Future<void> _delete() async {
    final entry = _entry;
    if (_busy || entry == null) return;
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
      await widget.service.remove(entry.id);
      if (!mounted) return;
      Navigator.of(context).pop(const KitsuEntryRemoved());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _error = e is KitsuSessionExpired ? kitsuWriteError(e) : S.current.Kli_Remove_Failed;
      });
    }
  }

  void _cancel() {
    final entry = _entry;
    Navigator.of(context).pop(_added && entry != null ? KitsuEntrySaved(entry) : null);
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

  Future<void> _pickReconsumeCount() async {
    var value = _reconsumeCount;
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(_anime ? S.current.Edit_Times_Rewatched : S.current.Edit_Times_Reread),
          content: Center(
            heightFactor: 1,
            child: CountStepper(
              key: const ValueKey('kitsu-edit-repeat-stepper'),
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
    if (picked != null && mounted) _edit(() => _reconsumeCount = picked);
  }

  Future<void> _editNotes() async {
    final text = await showTextEditor(context, title: S.current.Kr_Notes, initial: _notes);
    if (text != null && mounted) _edit(() => _notes = text);
  }

  void _reportHeights() {
    final controls = widget.controls;
    if (controls == null || _headerH <= 0 || _coreH <= 0) return;
    final bottom = MediaQuery.paddingOf(context).bottom;
    controls.reportHeights(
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
    final header = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _handle(),
        _headerBar(),
        Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.35)),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KitsuMeasureSize(
          onChange: (size) {
            _headerH = size.height;
            _reportHeights();
          },
          child: controls == null
              ? header
              : GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragStart: (_) => controls.onHeaderDragStart(),
                  onVerticalDragUpdate: controls.onHeaderDragUpdate,
                  onVerticalDragEnd: controls.onHeaderDragEnd,
                  child: header,
                ),
        ),
        Expanded(
          child: ClipRect(
            child: SingleChildScrollView(
              controller: widget.scrollController,
              child: KitsuMeasureSize(
                onChange: (size) {
                  if (!_loading && !_loadFailed) return;
                  _coreH = size.height;
                  _restH = 0;
                  _reportHeights();
                },
                child: _loading || _loadFailed ? _loadState() : _form(bottomInset),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _loadState() {
    final s = S.current;
    return SizedBox(
      height: 200,
      child: Center(
        child: _loading
            ? const CircularProgressIndicator()
            : Column(mainAxisSize: MainAxisSize.min, children: [
                Text(s.Kr_Load_Failed, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                FilledButton.tonal(
                    key: const ValueKey('kitsu-edit-retry'), onPressed: _read, child: Text(s.Kr_Retry)),
              ]),
      ),
    );
  }

  Widget _form(double bottomInset) => Column(
        key: const ValueKey('kitsu-edit-form'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KitsuMeasureSize(
            onChange: (size) {
              _coreH = size.height;
              _reportHeights();
            },
            child: _coreFields(),
          ),
          KitsuMeasureSize(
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
      );

  Widget _handle() {
    final scheme = Theme.of(context).colorScheme;
    final controls = widget.controls;
    if (controls == null) return const SizedBox(height: 12);
    return ValueListenableBuilder<bool>(
      valueListenable: controls.isExpanded,
      builder: (_, expanded, __) => Semantics(
        button: true,
        label: expanded ? S.current.Edit_Fewer_Options : S.current.Edit_More_Options,
        child: GestureDetector(
          key: const ValueKey('kitsu-edit-handle'),
          behavior: HitTestBehavior.opaque,
          onTap: controls.toggleSnap,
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
            key: const ValueKey('kitsu-edit-cancel'),
            onPressed: _saving || _deleting ? null : _cancel,
            style: TextButton.styleFrom(
              foregroundColor: scheme.onSurface,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            child: Text(S.current.Cancel, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            key: const ValueKey('kitsu-edit-save'),
            onPressed: !_busy && !_loadFailed && _changed ? _save : null,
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
    final total = widget.total;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldCaption(S.current.Status, action: KitsuStatusBadge(status: _status, isAnime: _anime)),
          const SizedBox(height: 6),
          KitsuStatusRow(
            key: const ValueKey('kitsu-edit-status-row'),
            status: _status,
            isAnime: _anime,
            enabled: !_busy,
            onChanged: _setStatus,
          ),
          const SizedBox(height: 14),
          if (_anime || _volumesOwned == null)
            ..._progressField(
              key: const ValueKey('kitsu-edit-progress'),
              label: _anime ? S.current.Edit_Episodes_Seen : S.current.Edit_Chapters_Read,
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
                      key: const ValueKey('kitsu-edit-progress'),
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
                      key: const ValueKey('kitsu-edit-volumes'),
                      label: S.current.Kli_Volumes_Owned,
                      controller: _volumes,
                      total: widget.totalVolumes,
                      compact: true,
                    ),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 16),
          KitsuRatingField(
            key: const ValueKey('kitsu-edit-rating'),
            system: widget.ratingSystem,
            twenty: _rating,
            enabled: !_busy,
            onChanged: (v) => _edit(() => _rating = v),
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
    String? date(String? d) => d == null || d.isEmpty ? null : DateField.display(context, d);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: QuickMetaActionButton(
            key: const ValueKey('kitsu-edit-start-date'),
            label: S.current.Qer_Started,
            value: date(_start),
            enabled: !_busy,
            onTap: () => _pickDate(isStart: true),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: QuickMetaActionButton(
            key: const ValueKey('kitsu-edit-finish-date'),
            label: S.current.Qer_Finished,
            value: date(_finish),
            enabled: !_busy,
            onTap: () => _pickDate(isStart: false),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: QuickMetaActionButton(
            key: const ValueKey('kitsu-edit-repeat'),
            label: _anime ? S.current.Qer_Rewatches : S.current.Qer_Rereads,
            value: _reconsumeCount > 0 ? S.current.Qer_Rewatch_Times(_reconsumeCount) : null,
            enabled: !_busy,
            onTap: _pickReconsumeCount,
          ),
        ),
      ],
    );
  }

  /// Under the fold (the sheet pulled up): notes, rewatching, private.
  Widget _moreFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EditNoteCard(
                key: const ValueKey('kitsu-edit-notes'),
                emptyTitle: S.current.Qer_Add_Note,
                emptySubtitle: S.current.Qer_Add_Note_Subtitle,
                populatedCaption: S.current.Kr_Notes,
                text: _notes,
                enabled: !_busy,
                onTap: _editNotes,
              ),
              const SizedBox(height: 8),
              KitsuSwitchRow(
                key: const ValueKey('kitsu-edit-reconsuming'),
                label: _anime ? S.current.Kli_Rewatching : S.current.Kli_Rereading,
                icon: Icons.replay_rounded,
                value: _reconsuming,
                enabled: !_busy,
                onChanged: (v) => _edit(() {
                  _reconsuming = v;
                  // Kitsu keeps a rewatch in Currently watching.
                  if (v && _status != ListEntryStatus.current) _status = ListEntryStatus.current;
                }),
              ),
              KitsuSwitchRow(
                key: const ValueKey('kitsu-edit-private'),
                label: S.current.Kr_Private,
                icon: Icons.lock_outline_rounded,
                value: _private,
                enabled: !_busy,
                onChanged: (v) => _edit(() => _private = v),
              ),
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
              key: const ValueKey('kitsu-edit-error'),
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
          key: const ValueKey('kitsu-edit-delete'),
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
