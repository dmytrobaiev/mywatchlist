import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:mywatchlist/domain/models/constants.dart'
    show AccountType, showToast;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_connect.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/data/services/user/accounts/active_tracker_session.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/data/repositories/private_notes/private_notes_store.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:mywatchlist/ui/core/widgets/common/smooth_collapse.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_extras.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_fields.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_labels.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_rules.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_sections.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_swipe.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry_service.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/unified_list_entry_service.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/number_bar.dart' show editEaseOut;
import 'package:mywatchlist/ui/features/library/widgets/edit/private_note_field.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/quick_edit_sheet.dart';

/// Kept for backwards compatibility with callers/tests referencing edit fields.
enum EditField {
  add,
  status,
  score,
  progress,
  volumes,
  repeating,
  timesRepeated,
  repeatValue,
  startDate,
  finishDate,
  priority,
  comments,
  tags,
  delete,
}

enum _Phase { loading, ready, failed, sessionExpired, notEditable }

enum _EditSubView { main, rewatch, note, privateNote }

/// Edit sheet of the user's list entry (status, progress, score, rewatch,
/// dates, priority, comments, tags, private note) for one anime or manga.
///
/// All edits are staged locally in [_draft] and committed in a single API call
/// when the user taps Save. Unlisted titles open the main editor directly with
/// the user's preferred default add status pre-selected so Save is ready at once.
class ContentEditWidget extends StatefulWidget {
  final int id;
  final MalAnime? contentDetailed;
  final String category;
  final ValueChanged<bool>? onUpdate;

  /// Called after each successful write with the tracker's answer
  /// (`MyAnimeListStatus` or `MyMangaListStatus` for MAL).
  final ValueChanged<dynamic>? onListStatusChange;

  /// Called immediately on optimistic modal saves with the optimistic status
  /// object and the in-flight remote commit future (so callers such as My List
  /// can reconcile on success or roll back on error).
  final void Function(Object optimisticStatus, Future<EntryUpdate> commit)?
      onOptimisticSave;

  /// Called when an optimistic background save fails so callers can roll back
  /// optimistic UI state.
  final VoidCallback? onSaveRollback;

  /// Called immediately on optimistic modal deletes with the in-flight remote
  /// delete future so callers can reconcile on success or roll back on error.
  final void Function(Future<void> commit)? onOptimisticDelete;

  /// Called when an optimistic background delete fails so callers can restore
  /// optimistic UI state.
  final VoidCallback? onDeleteRollback;

  final VoidCallback? onDelete;

  /// Closes the sheet or panel holding the editor.
  final VoidCallback? onDismiss;

  /// The entry as the caller already knows it, every list field included: shown at
  /// once instead of the loading skeleton.
  final EditableContent? initial;

  /// Defaults to MyAnimeList; tests inject a fake.
  final ListEntryService? service;
  final PrivateNotesStore? notesStore;
  final DateTime Function()? clock;

  /// When provided (by [showQuickEditModalSheet]), the editor renders flush
  /// inside a Material 3 [DraggableScrollableSheet] using this scroll
  /// controller and [sheetControls] for 1:1 header/body drag & snap.
  final ScrollController? scrollController;
  final QuickEditSheetControls? sheetControls;

  const ContentEditWidget({
    super.key,
    required this.id,
    this.contentDetailed,
    required this.category,
    this.onUpdate,
    this.onListStatusChange,
    this.onOptimisticSave,
    this.onSaveRollback,
    this.onOptimisticDelete,
    this.onDeleteRollback,
    this.onDelete,
    this.onDismiss,
    this.initial,
    this.service,
    this.notesStore,
    this.clock,
    this.scrollController,
    this.sheetControls,
  });

  @override
  State<ContentEditWidget> createState() => _ContentEditWidgetState();
}

class _ContentEditWidgetState extends State<ContentEditWidget> {
  _Phase _phase = _Phase.loading;
  EditableContent? _content;

  /// Original entry on the tracker, or null when the title is not yet on the list.
  ListEntry? _entry;

  /// Local working copy edited by the user until Save or Cancel.
  ListEntry? _draft;

  /// True once the user edits any field so a background quiet load won't overwrite it.
  bool _userEdited = false;

  bool _saving = false;
  bool _deleting = false;
  bool _confirmingDelete = false;
  Timer? _deleteConfirmTimer;
  int _generation = 0;

  // Remembers completed vs. rewatching progress when toggling the Rewatching
  // switch back and forth within a single edit session.
  int? _savedCompletedProgress;
  int? _savedCompletedVolumes;
  int? _savedRepeatProgress;
  int? _savedRepeatVolumes;

  final TextEditingController _progressController = TextEditingController();
  final TextEditingController _volumesController = TextEditingController();
  final TextEditingController _repeatController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  final FocusNode _noteFocusNode = FocusNode();
  final ScrollController _bodyScrollController = ScrollController();

  /// Last change of the MyAnimeList entry (`my_list_status.updated_at`, then
  /// the time of this sheet's last write); null when unknown.
  DateTime? _updatedAt;

  bool _advanced = false;
  bool _wasAdvancedBeforeSubView = false;
  bool _trackersOpen = false;
  _EditSubView _subView = _EditSubView.main;
  String? _privateNoteOverride;
  bool _privateNoteDirty = false;
  Timer? _privateNoteDebounce;

  /// Whether this sheet shows the "Other trackers" section itself.
  bool _claimed = false;
  late String _extrasKey;

  double _measuredHeaderH = 0;
  double _measuredCoreH = 0;
  double _measuredRestH = 0;
  double _measuredSubViewBodyH = 0;
  double _bottomInset = 0;

  void _notifySheetHeights() {
    final controls = widget.sheetControls;
    if (controls == null || _measuredHeaderH <= 0 || _measuredCoreH <= 0) {
      return;
    }
    final collapsedBody = _measuredCoreH + _bottomInset;
    final expandedBody = _measuredCoreH + _measuredRestH;
    controls.reportHeights(
      collapsedHeight: _measuredHeaderH + collapsedBody,
      expandedHeight: _measuredHeaderH +
          (expandedBody > collapsedBody ? expandedBody : collapsedBody),
    );
  }

  void _notifySubViewHeight() {
    final controls = widget.sheetControls;
    if (controls == null ||
        _subView == _EditSubView.main ||
        _measuredHeaderH <= 0 ||
        _measuredSubViewBodyH <= 0) {
      return;
    }
    controls.reportSubViewHeight?.call(_measuredHeaderH + _measuredSubViewBodyH);
  }

  void _resetDeleteConfirm() {
    _deleteConfirmTimer?.cancel();
    _deleteConfirmTimer = null;
    if (_confirmingDelete) {
      _confirmingDelete = false;
    }
  }

  bool get _isAnime => widget.category.toLowerCase() == 'anime';
  bool get _isDraggableSheet => widget.scrollController != null;
  ListEntryService get _service =>
      widget.service ?? const UnifiedListEntryService();
  DateTime get _now => (widget.clock ?? DateTime.now)();

  EditExtras get _extras => EditExtras.instance;

  bool get _isNew => _entry == null;

  bool get _canSave {
    if (_saving || _deleting || _draft == null || _content == null) return false;
    if (_isNew) return true;
    return !diffEntries(_entry, _draft!, isAnime: _isAnime).isEmpty;
  }

  bool get _isNoteSubView =>
      _subView == _EditSubView.note || _subView == _EditSubView.privateNote;

  bool get _isNoteInputActive => _isNoteSubView || _noteFocusNode.hasFocus;

  void _syncInputActive() {
    final active = _isNoteInputActive;
    widget.sheetControls?.setInputActive?.call(active);
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _extrasKey = EditExtras.keyOf(widget.id, widget.category);
    _extras.addListener(_onExtras);
    _noteFocusNode.addListener(_syncInputActive);
    _load();
  }

  void _onExtras() {
    if (mounted) setState(() {});
  }

  /// Hosts the "Other trackers" section while loading or editing an entry;
  /// otherwise (errors) the section draws its own card.
  void _syncClaim() {
    final want = _phase == _Phase.loading || _phase == _Phase.ready;
    if (want == _claimed) return;
    _claimed = want;
    want ? _extras.claim(_extrasKey) : _extras.release(_extrasKey);
  }

  @override
  void didUpdateWidget(covariant ContentEditWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.category != widget.category) {
      if (_claimed) _extras.release(_extrasKey);
      _claimed = false;
      _userEdited = false;
      _savedCompletedProgress = null;
      _savedCompletedVolumes = null;
      _savedRepeatProgress = null;
      _savedRepeatVolumes = null;
      _subView = _EditSubView.main;
      _measuredSubViewBodyH = 0;
      _resetDeleteConfirm();
      _privateNoteOverride = null;
      _privateNoteDirty = false;
      _privateNoteDebounce?.cancel();
      _extrasKey = EditExtras.keyOf(widget.id, widget.category);
      _load();
    }
  }

  @override
  void dispose() {
    _deleteConfirmTimer?.cancel();
    _privateNoteDebounce?.cancel();
    if (_privateNoteDirty) {
      unawaited((widget.notesStore ?? PrivateNotesStore.instance)
          .write(widget.id, _isAnime ? 'anime' : 'manga', _noteController.text));
    }
    _extras.removeListener(_onExtras);
    _noteFocusNode.removeListener(_syncInputActive);
    if (_claimed) _extras.release(_extrasKey);
    _progressController.dispose();
    _volumesController.dispose();
    _repeatController.dispose();
    _noteController.dispose();
    _noteFocusNode.dispose();
    _bodyScrollController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Data
  // ---------------------------------------------------------------------------

  bool get _readsMal =>
      widget.service is MalListEntryService ||
      (widget.service == null &&
          ActiveTrackerSession.current.active == AccountType.myanimelist);

  ListEntry _defaultDraftFor(EditableContent content) {
    final prefs = _prefs;
    final addPatch = planAdd(
      content: content,
      preferredStatus: _isAnime
          ? prefs.content.defaultAnimeAddStatus
          : prefs.content.defaultMangaAddStatus,
      autoDates: prefs.general.autoAddStartEndDate,
      now: _now,
    );
    return ListEntry(
      status: addPatch.status ??
          validStatus('', isAnime: _isAnime),
      progress: addPatch.progress ?? 0,
      volumes: addPatch.volumes ?? 0,
      startDate: addPatch.startDate,
      finishDate: addPatch.finishDate,
    );
  }

  Future<void> _load() async {
    _updatedAt = _readsMal
        ? (DateTime.tryParse(widget.contentDetailed?.myListStatus?.updatedAt ?? '') ??
            widget.initial?.entry?.updatedAt)
        : widget.initial?.entry?.updatedAt;
    if (!_service.canEdit) {
      setState(() => _phase = _Phase.notEditable);
      return;
    }
    final generation = ++_generation;
    final initial = widget.initial;
    final quiet =
        initial != null && initial.id == widget.id && _phase != _Phase.ready;
    if (quiet) {
      _content = initial;
      _entry = initial.entry;
      _draft = initial.entry ?? _defaultDraftFor(initial);
      _updatedAt ??= initial.entry?.updatedAt;
      _phase = _Phase.ready;
      _syncControllers();
      if (mounted) setState(() {});
    } else {
      setState(() => _phase = _Phase.loading);
    }
    try {
      final content = await _service.load(widget.id, isAnime: _isAnime);
      if (!mounted || generation != _generation || _saving || _deleting) return;
      setState(() {
        _content = content;
        _entry = content.entry;
        _updatedAt = content.entry?.updatedAt ?? _updatedAt;
        if (!_userEdited || _draft == null) {
          _draft = content.entry ?? _defaultDraftFor(content);
          _syncControllers();
        }
        _phase = _Phase.ready;
      });
    } on MalSessionExpired {
      if (mounted && generation == _generation) {
        setState(() => _phase = _Phase.sessionExpired);
      }
    } catch (e) {
      debugPrint('ContentEditWidget: $e');
      if (mounted && generation == _generation && !quiet) {
        setState(() => _phase = _Phase.failed);
      }
    }
  }

  void _syncControllers({bool skipRepeat = false}) {
    final d = _draft;
    _progressController.text = '${d?.progress ?? 0}';
    _volumesController.text = '${d?.volumes ?? 0}';
    if (!skipRepeat) _repeatController.text = '${d?.timesRepeated ?? 0}';
  }

  AppPreferences get _prefs =>
      context.read<PreferencesBloc?>()?.state ?? Preferences.current;

  void _notify(String message) {
    final route = ModalRoute.of(context);
    final inModalSheet = route is PopupRoute;
    final messenger = inModalSheet ? null : ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    } else {
      showToast(message);
    }
  }

  void _closeSheet() {
    if (widget.onDismiss != null) {
      widget.onDismiss!();
    } else if (mounted && ModalRoute.of(context) is PopupRoute) {
      Navigator.of(context).maybePop();
    }
  }

  void _cancel() {
    _resetDeleteConfirm();
    FocusScope.of(context).unfocus();
    _closeSheet();
  }

  // ---------------------------------------------------------------------------
  // Local draft mutations
  // ---------------------------------------------------------------------------

  void _updateDraft(
    ListEntry next, {
    bool syncControllers = true,
    bool skipRepeat = false,
  }) {
    setState(() {
      _resetDeleteConfirm();
      _draft = next;
      _userEdited = true;
      if (syncControllers) {
        _syncControllers(skipRepeat: skipRepeat);
      }
    });
  }

  void _changeStatus(String status) {
    final content = _content;
    final draft = _draft;
    if (content == null || draft == null || status == draft.status) return;
    final patch = planStatusChange(
      content: content,
      entry: draft,
      status: status,
      autoDates: _prefs.general.autoAddStartEndDate,
      now: _now,
    );
    var next = applyEntryPatch(draft, patch);
    if (status != 'completed' && next.isRepeating) {
      next = next.copyWith(isRepeating: false);
    }
    _updateDraft(next);
  }

  void _toggleRepeating(bool repeating) {
    final content = _content;
    final draft = _draft;
    if (content == null || draft == null || repeating == draft.isRepeating) {
      return;
    }
    if (repeating) {
      _savedCompletedProgress = draft.progress;
      _savedCompletedVolumes = draft.volumes;
    } else {
      _savedRepeatProgress = draft.progress;
      _savedRepeatVolumes = draft.volumes;
    }
    final patch = planRepeatToggle(
      content: content,
      entry: draft,
      repeating: repeating,
      savedRepeatProgress: _savedRepeatProgress,
      savedRepeatVolumes: _savedRepeatVolumes,
      savedCompletedProgress: _savedCompletedProgress,
      savedCompletedVolumes: _savedCompletedVolumes,
    );
    _updateDraft(applyEntryPatch(draft, patch));
  }

  void _finishRepeating() {
    final content = _content;
    final draft = _draft;
    if (content == null || draft == null) return;
    if (!draft.isRepeating || draft.status != 'completed') return;
    _savedRepeatProgress = null;
    _savedRepeatVolumes = null;
    final patch = planFinishRepeat(
      content: content,
      entry: draft,
      savedCompletedProgress: _savedCompletedProgress,
      savedCompletedVolumes: _savedCompletedVolumes,
    );
    _updateDraft(applyEntryPatch(draft, patch));
  }

  void _changeProgress(int value) {
    final content = _content;
    final draft = _draft;
    if (content == null || draft == null) return;
    final plan = planProgressChange(
      content: content,
      entry: draft,
      progress: value,
      autoDates: _prefs.general.autoAddStartEndDate,
      now: _now,
    );
    final patch = plan.patch;
    if (patch == null) {
      _notify(_progressError(plan.error!, volumes: false));
      setState(_syncControllers);
      return;
    }
    _updateDraft(applyEntryPatch(draft, patch));
  }

  void _liveProgress(int value) {
    final content = _content;
    final draft = _draft;
    if (content == null || draft == null) return;
    final plan = planProgressChange(
      content: content,
      entry: draft,
      progress: value,
      autoDates: _prefs.general.autoAddStartEndDate,
      now: _now,
    );
    final patch = plan.patch;
    if (patch == null) return;
    setState(() {
      _draft = applyEntryPatch(draft, patch);
      _userEdited = true;
    });
  }

  void _changeVolumes(int value) {
    final content = _content;
    final draft = _draft;
    if (content == null || draft == null) return;
    final plan = planVolumesChange(content: content, volumes: value);
    final patch = plan.patch;
    if (patch == null) {
      _notify(_progressError(plan.error!, volumes: true));
      setState(_syncControllers);
      return;
    }
    _updateDraft(applyEntryPatch(draft, patch));
  }

  void _liveVolumes(int value) {
    final content = _content;
    final draft = _draft;
    if (content == null || draft == null) return;
    final plan = planVolumesChange(content: content, volumes: value);
    final patch = plan.patch;
    if (patch == null) return;
    setState(() {
      _draft = applyEntryPatch(draft, patch);
      _userEdited = true;
    });
  }

  void _changeScore(int value) {
    final draft = _draft;
    if (draft == null) return;
    final clamped = value.clamp(0, 10);
    if (clamped == draft.score) return;
    _updateDraft(
      draft.copyWith(score: clamped),
      syncControllers: false,
    );
  }

  void _changeTimesRepeated(int value, {bool fromTyping = false}) {
    final draft = _draft;
    if (draft == null) return;
    final clamped = value < 0 ? 0 : value;
    _updateDraft(
      draft.copyWith(timesRepeated: clamped),
      syncControllers: !fromTyping,
    );
  }

  String _progressError(ProgressError error, {required bool volumes}) {
    if (error == ProgressError.overMaximum) return S.current.Maximum_reached;
    if (volumes) return S.current.Negative_volumes_not_allowed;
    return _isAnime
        ? S.current.Negative_episode_not_allowed
        : S.current.Negative_chapters_not_allowed;
  }

  Future<void> _pickDate({required bool isStart}) async {
    final draft = _draft;
    if (draft == null) return;
    final current = isStart ? draft.startDate : draft.finishDate;
    final result = await pickEditDate(
      context,
      label: isStart ? S.current.Start_Date : S.current.Finish_Date,
      date: current,
      canClear: current != null,
    );
    if (!mounted || result == null) return;
    if (result.cleared) {
      _updateDraft(
        isStart
            ? draft.copyWith(clearStartDate: true)
            : draft.copyWith(clearFinishDate: true),
        syncControllers: false,
      );
    } else if (result.picked != null) {
      final formatted = formatApiDate(result.picked!);
      _updateDraft(
        isStart
            ? draft.copyWith(startDate: formatted)
            : draft.copyWith(finishDate: formatted),
        syncControllers: false,
      );
    }
  }

  void _openSubView(_EditSubView view) {
    FocusScope.of(context).unfocus();
    final sc = widget.scrollController ?? _bodyScrollController;
    if (sc.hasClients && sc.offset > 0) {
      sc.jumpTo(0);
    }
    setState(() {
      _resetDeleteConfirm();
      _wasAdvancedBeforeSubView = _advanced;
      _measuredSubViewBodyH = 0;
      _subView = view;
      if (!_isDraggableSheet) _advanced = false;
    });
    widget.sheetControls?.setSheetLocked?.call(true);
    widget.sheetControls?.setInputActive?.call(
      view == _EditSubView.note || view == _EditSubView.privateNote,
    );
  }

  void _openNote() {
    final draft = _draft;
    if (draft == null) return;
    _noteController.text = decodeMalText(draft.comments);
    _openSubView(_EditSubView.note);
  }

  void _openPrivateNote(String initial) {
    _noteController.text = initial;
    _privateNoteDirty = false;
    _openSubView(_EditSubView.privateNote);
  }

  void _openRewatch() {
    if (_draft?.status != 'completed') return;
    _openSubView(_EditSubView.rewatch);
  }

  void _flushPrivateNote() {
    _privateNoteDebounce?.cancel();
    if (!_privateNoteDirty) return;
    _privateNoteDirty = false;
    final text = _noteController.text;
    _privateNoteOverride = text;
    unawaited((widget.notesStore ?? PrivateNotesStore.instance)
        .write(widget.id, _isAnime ? 'anime' : 'manga', text));
  }

  void _closeSubView() {
    FocusScope.of(context).unfocus();
    if (_subView == _EditSubView.privateNote) {
      _flushPrivateNote();
    }
    setState(() {
      _measuredSubViewBodyH = 0;
      _subView = _EditSubView.main;
      if (!_isDraggableSheet) _advanced = _wasAdvancedBeforeSubView;
    });
    widget.sheetControls?.reportSubViewHeight?.call(null);
    widget.sheetControls?.setInputActive?.call(false);
    widget.sheetControls?.setSheetLocked?.call(false);
  }

  String _subViewTitle() => switch (_subView) {
        _EditSubView.rewatch => _isAnime
            ? S.current.Edit_Rewatch_Section
            : S.current.Edit_Reread_Section,
        _EditSubView.note => S.current.Qer_Note,
        _EditSubView.privateNote => S.current.Private_Note,
        _EditSubView.main => '',
      };

  String? _rewatchSummary(ListEntry draft) {
    final repeating = draft.isRepeating && draft.status == 'completed';
    final times = draft.timesRepeated;
    if (repeating) {
      final label =
          _isAnime ? S.current.Edit_Rewatching : S.current.Edit_Rereading;
      return times > 0 ? '$label · ${S.current.Qer_Rewatch_Times(times)}' : label;
    }
    if (times > 0) return S.current.Qer_Rewatch_Times(times);
    return null;
  }

  // ---------------------------------------------------------------------------
  // Commit / Delete
  // ---------------------------------------------------------------------------

  ListEntry _flushTextControllers(EditableContent content, ListEntry draft) {
    var next = draft;
    final parsedProgress = int.tryParse(_progressController.text.trim());
    if (parsedProgress != null && parsedProgress != next.progress) {
      final plan = planProgressChange(
        content: content,
        entry: next,
        progress: parsedProgress,
        autoDates: _prefs.general.autoAddStartEndDate,
        now: _now,
      );
      if (plan.patch != null) {
        next = applyEntryPatch(next, plan.patch!);
      }
    }
    if (!_isAnime) {
      final parsedVolumes = int.tryParse(_volumesController.text.trim());
      if (parsedVolumes != null && parsedVolumes != next.volumes) {
        final plan = planVolumesChange(content: content, volumes: parsedVolumes);
        if (plan.patch != null) {
          next = applyEntryPatch(next, plan.patch!);
        }
      }
    }
    final parsedRepeat = int.tryParse(_repeatController.text.trim());
    if (parsedRepeat != null) {
      next = next.copyWith(timesRepeated: parsedRepeat < 0 ? 0 : parsedRepeat);
    }
    return next;
  }

  Future<void> _save() async {
    final content = _content;
    final currentDraft = _draft;
    if (content == null || currentDraft == null || _saving || _deleting) return;
    _resetDeleteConfirm();
    FocusScope.of(context).unfocus();

    final finalDraft = _flushTextControllers(content, currentDraft);
    final patch = diffEntries(_entry, finalDraft, isAnime: _isAnime);
    if (!_isNew && patch.isEmpty) {
      _closeSheet();
      return;
    }

    // Modal Quick Edit sheets close immediately with an optimistic update and
    // commit in the background, rolling back with a toast on failure.
    final isModal = _isDraggableSheet ||
        widget.onDismiss != null ||
        ModalRoute.of(context) is PopupRoute;
    if (isModal) {
      final previousEntry = _entry;
      final isAnime = _isAnime;
      final category = isAnime ? 'anime' : 'manga';
      final id = widget.id;
      final service = _service;
      final readsMal = _readsMal;
      final onListStatusChange = widget.onListStatusChange;
      final onOptimisticSave = widget.onOptimisticSave;
      final onSaveRollback = widget.onSaveRollback;
      final onUpdate = widget.onUpdate;
      final optimisticStatus =
          finalDraft.toStatusModel(isAnime: isAnime, updatedAt: _now);
      final previousCached = readsMal
          ? ListStatusCache.instance.entryOf(id, category: category)
          : null;

      if (readsMal && finalDraft.status.isNotEmpty) {
        ListStatusCache.instance.put(
          id,
          CachedListStatus(
            status: finalDraft.status,
            score: finalDraft.score,
            progress: finalDraft.progress,
            repeating: finalDraft.isRepeating,
          ),
          category: category,
        );
      }

      final commit = service.update(
        id,
        isAnime: isAnime,
        patch: patch,
        previous: previousEntry,
      );
      onOptimisticSave?.call(optimisticStatus, commit);
      onListStatusChange?.call(optimisticStatus);
      _closeSheet();

      unawaited(commit.then((result) {
        onListStatusChange?.call(result.status);
        onUpdate?.call(true);
      }).catchError((Object e) {
        debugPrint('ContentEditWidget optimistic save: $e');
        if (readsMal) {
          if (previousCached != null) {
            ListStatusCache.instance.put(id, previousCached, category: category);
          } else {
            ListStatusCache.instance.remove(id, category: category);
          }
        }
        onSaveRollback?.call();
        showToast(
          e is MalSessionExpired
              ? S.current.Edit_Session_Expired
              : S.current.Couldnt_Update,
        );
        onUpdate?.call(false);
      }));
      return;
    }

    setState(() {
      _draft = finalDraft;
      _saving = true;
    });
    var ok = false;
    try {
      final result = await _service.update(
        widget.id,
        isAnime: _isAnime,
        patch: patch,
        previous: _entry,
      );
      ok = true;
      if (mounted) {
        setState(() {
          _entry = result.entry;
          _draft = result.entry;
          _userEdited = false;
          _updatedAt = _readsMal ? _now : null;
          _syncControllers();
        });
      }
      widget.onListStatusChange?.call(result.status);
    } on MalSessionExpired {
      if (mounted) {
        _notify(S.current.Edit_Session_Expired);
        setState(() => _phase = _Phase.sessionExpired);
      }
    } catch (e) {
      debugPrint('ContentEditWidget save: $e');
      if (mounted) {
        _notify(S.current.Couldnt_Update);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    widget.onUpdate?.call(ok);
    if (ok && mounted) _closeSheet();
  }

  Future<void> _delete() async {
    if (_saving || _deleting || _entry == null) return;
    if (!_confirmingDelete) {
      _deleteConfirmTimer?.cancel();
      setState(() => _confirmingDelete = true);
      _deleteConfirmTimer = Timer(const Duration(milliseconds: 3500), () {
        if (mounted && _confirmingDelete) {
          setState(() => _confirmingDelete = false);
        }
      });
      return;
    }
    _resetDeleteConfirm();

    // Modal Quick Edit sheets close immediately with an optimistic removal and
    // commit in the background, rolling back with a toast on failure.
    final isModal = _isDraggableSheet ||
        widget.onDismiss != null ||
        ModalRoute.of(context) is PopupRoute;
    if (isModal) {
      final isAnime = _isAnime;
      final category = isAnime ? 'anime' : 'manga';
      final id = widget.id;
      final service = _service;
      final readsMal = _readsMal;
      final onDelete = widget.onDelete;
      final onOptimisticDelete = widget.onOptimisticDelete;
      final onDeleteRollback = widget.onDeleteRollback;
      final onUpdate = widget.onUpdate;
      final previousCached = readsMal
          ? ListStatusCache.instance.entryOf(id, category: category)
          : null;

      if (readsMal) {
        ListStatusCache.instance.remove(id, category: category);
      }

      final commit = service.delete(id, isAnime: isAnime);
      onOptimisticDelete?.call(commit);
      onDelete?.call();
      _closeSheet();

      unawaited(commit.then((_) {
        if (onDelete == null) onUpdate?.call(true);
      }).catchError((Object e) {
        debugPrint('ContentEditWidget optimistic delete: $e');
        if (readsMal && previousCached != null) {
          ListStatusCache.instance.put(id, previousCached, category: category);
        }
        onDeleteRollback?.call();
        showToast(
          e is MalSessionExpired
              ? S.current.Edit_Session_Expired
              : S.current.Couldnt_Delete,
        );
        if (onDelete == null) onUpdate?.call(false);
      }));
      return;
    }

    setState(() => _deleting = true);
    var ok = false;
    try {
      await _service.delete(widget.id, isAnime: _isAnime);
      ok = true;
      if (mounted) {
        setState(() {
          _entry = null;
          _draft = _content != null ? _defaultDraftFor(_content!) : null;
          _userEdited = false;
          _updatedAt = null;
          _advanced = false;
          _subView = _EditSubView.main;
          _syncControllers();
        });
      }
      widget.onDelete?.call();
    } on MalSessionExpired {
      if (mounted) {
        _notify(S.current.Edit_Session_Expired);
        setState(() => _phase = _Phase.sessionExpired);
      }
    } catch (e) {
      debugPrint('ContentEditWidget delete: $e');
      if (mounted) _notify(S.current.Couldnt_Delete);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
    if (widget.onDelete == null) widget.onUpdate?.call(ok);
    if (ok && mounted) _closeSheet();
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    _syncClaim();
    final content = _isDraggableSheet ? _body() : _buildCard(context);
    return PopScope(
      canPop: _subView == _EditSubView.main,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _subView != _EditSubView.main) {
          _closeSubView();
        }
      },
      child: content,
    );
  }

  Widget _buildCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sectionBelow =
        _extras.hasSection(_extrasKey) && !_extras.isHosted(_extrasKey);
    return Padding(
      padding: EdgeInsets.fromLTRB(
          8, 0, 8, sectionBelow ? 0 : fabClearance(context)),
      child: Card(
        elevation: 4,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerHigh,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: editEaseOut,
          alignment: Alignment.bottomCenter,
          child: _body(),
        ),
      ),
    );
  }

  Widget _wrapNonReadyDraggable(Widget child, {bool fitHeight = false}) {
    if (!_isDraggableSheet) return child;
    final controls = widget.sheetControls;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final bodyChild = fitHeight && controls != null
        ? _MeasureSize(
            onChange: (size) {
              final total = 22.0 + size.height + bottomInset;
              controls.reportHeights(
                collapsedHeight: total,
                expandedHeight: total,
              );
            },
            child: child,
          )
        : child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onVerticalDragStart:
              controls == null ? null : (_) => controls.onHeaderDragStart(),
          onVerticalDragUpdate: controls?.onHeaderDragUpdate,
          onVerticalDragEnd: controls?.onHeaderDragEnd,
          child: _handle(),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: widget.scrollController,
            child: bodyChild,
          ),
        ),
      ],
    );
  }

  Widget _body() {
    switch (_phase) {
      case _Phase.loading:
        return _wrapNonReadyDraggable(
          EditSkeleton(
            key: const ValueKey('edit-loading'),
            onCancel: _cancel,
            isAnime: _isAnime,
          ),
          fitHeight: true,
        );
      case _Phase.notEditable:
        return _wrapNonReadyDraggable(
          EditMessageView(
            key: const ValueKey('edit-not-editable'),
            icon: Icons.switch_account_outlined,
            message: S.current.Edit_Mal_Only,
            actionLabel: S.current.Settings_Accounts_Manage,
            onAction: () async {
              await AppRoutes.openManageAccounts(context);
              if (mounted) unawaited(_load().catchError((Object _) {}));
            },
          ),
        );
      case _Phase.sessionExpired:
        return _wrapNonReadyDraggable(
          EditMessageView(
            key: const ValueKey('edit-session-expired'),
            icon: Icons.lock_clock_outlined,
            message: S.current.Edit_Session_Expired,
            actionLabel: S.current.Shell_Sign_In_Again,
            onAction: () async {
              await AppRoutes.signInAgain(context, AccountType.myanimelist);
              if (mounted) unawaited(_load().catchError((Object _) {}));
            },
            onRetry: _load,
          ),
        );
      case _Phase.failed:
        return _wrapNonReadyDraggable(
          EditMessageView(
            key: const ValueKey('edit-failed'),
            icon: Icons.cloud_off_outlined,
            message: S.current.Edit_Load_Failed,
            onRetry: _load,
          ),
        );
      case _Phase.ready:
        final content = _content!;
        final draft = _draft ?? _defaultDraftFor(content);
        return _editor(content, draft);
    }
  }

  Widget _editor(EditableContent content, ListEntry draft) {
    if (_isDraggableSheet) {
      return KeyedSubtree(
        key: const ValueKey('edit-form'),
        child: _editorColumn(content, draft),
      );
    }
    return EditSwipeArea(
      key: const ValueKey('edit-form'),
      expanded: _advanced,
      enabled: !_isNoteInputActive,
      scrollController: _bodyScrollController,
      onSwipe: _onSwipe,
      child: _editorColumn(content, draft),
    );
  }

  void _onSwipe(EditSwipe swipe) {
    if (_isNoteInputActive) return;
    final inSubView = _subView != _EditSubView.main;
    switch (swipe) {
      case EditSwipe.expand:
        if (!inSubView) _toggleAdvanced(true);
      case EditSwipe.collapse:
        if (!inSubView) _toggleAdvanced(false);
      case EditSwipe.dismiss:
        _cancel();
      case EditSwipe.none:
        break;
    }
  }

  Widget _headerBar() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final saveBg = isDark ? Colors.white : scheme.primary;
    final saveFg = isDark ? Colors.black : scheme.onPrimary;
    final inSubView = _subView != _EditSubView.main;
    final isPrivateNoteView = _subView == _EditSubView.privateNote;

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: inSubView
                ? Row(
                    children: [
                      IconButton(
                        key: const ValueKey('edit-subview-back'),
                        onPressed: _saving || _deleting ? null : _closeSubView,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        tooltip: MaterialLocalizations.of(context)
                            .backButtonTooltip,
                        icon: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: editControlFill(scheme),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.arrow_back_rounded,
                            size: 20,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          _subViewTitle(),
                          key: const ValueKey('edit-subview-title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  )
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      key: const ValueKey('edit-cancel'),
                      onPressed: _saving || _deleting ? null : _cancel,
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.onSurface,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      child: Text(
                        S.current.Cancel,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          if (isPrivateNoteView)
            FilledButton(
              key: const ValueKey('edit-private-note-done'),
              onPressed: _closeSubView,
              style: FilledButton.styleFrom(
                backgroundColor: saveBg,
                foregroundColor: saveFg,
                shape: const StadiumBorder(),
                padding:
                    const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                minimumSize: const Size(76, 40),
              ),
              child: Text(
                S.current.Edit_Save,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            )
          else
            FilledButton(
              key: const ValueKey('edit-save'),
              onPressed: _canSave ? _save : null,
              style: FilledButton.styleFrom(
                backgroundColor: saveBg,
                foregroundColor: saveFg,
                disabledBackgroundColor: _saving ? saveBg : null,
                disabledForegroundColor: _saving ? saveFg : null,
                shape: const StadiumBorder(),
                padding:
                    const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                minimumSize: const Size(76, 40),
              ),
              child: _saving
                  ? SmallSpinner(color: saveFg)
                  : Text(
                      _isNew ? S.current.Add : S.current.Edit_Save,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
            ),
        ],
      ),
    );
  }

  void _activateNoteKeyboard() {
    _noteFocusNode.requestFocus();
    unawaited(
      SystemChannels.textInput.invokeMethod<void>('TextInput.show'),
    );
  }

  Widget _noteSubViewBody(
    ListEntry draft,
    bool busy,
    double bottomInset, {
    Key? key,
  }) {
    final isPrivate = _subView == _EditSubView.privateNote;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final double minBoxHeight =
        ((_measuredCoreH > 0 ? _measuredCoreH : 120.0) - 32.0 - keyboardInset)
            .clamp(88.0, 600.0)
            .toDouble();

    return Padding(
      key: key,
      padding: EdgeInsets.fromLTRB(16, 14, 16, 18 + bottomInset),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: busy ? null : _activateNoteKeyboard,
            child: Container(
              key: ValueKey(
                isPrivate
                    ? 'edit-private-note-input-box'
                    : 'edit-note-input-box',
              ),
              alignment: Alignment.topLeft,
              constraints: BoxConstraints(minHeight: minBoxHeight),
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              decoration: BoxDecoration(
                color: editControlFill(scheme),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      isPrivate ? Icons.lock_outline : Icons.notes_rounded,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: ValueKey(
                        isPrivate
                            ? 'edit-private-note-editor'
                            : 'edit-note-editor',
                      ),
                      controller: _noteController,
                      focusNode: _noteFocusNode,
                      autofocus: false,
                      enabled: !busy,
                      minLines: 1,
                      maxLines: null,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      style: theme.textTheme.bodyLarge?.copyWith(height: 1.48),
                      onChanged: (text) {
                        if (isPrivate) {
                          _privateNoteOverride = text;
                          _privateNoteDirty = true;
                          _privateNoteDebounce?.cancel();
                          _privateNoteDebounce = Timer(
                            const Duration(milliseconds: 500),
                            _flushPrivateNote,
                          );
                        } else {
                          _updateDraft(
                            draft.copyWith(comments: text),
                            syncControllers: false,
                          );
                        }
                      },
                      decoration: InputDecoration(
                        isCollapsed: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        hintText: isPrivate
                            ? S.current.Private_Note_Hint
                            : S.current.Qer_Note,
                        hintStyle: theme.textTheme.bodyLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isPrivate)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4, top: 10),
              child: Text(
                S.current.Private_Note_Local_Only,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _editorColumn(EditableContent content, ListEntry draft) {
    final busy = _saving || _deleting;
    final bottomInset =
        _isDraggableSheet ? MediaQuery.paddingOf(context).bottom : 0.0;
    if (_isDraggableSheet && (_bottomInset - bottomInset).abs() > 0.25) {
      _bottomInset = bottomInset;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _notifySheetHeights();
      });
    }
    final inSubView = _subView != _EditSubView.main;

    final coreFields = Padding(
      padding: EdgeInsets.fromLTRB(16, 10, 16, _isDraggableSheet ? 10 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldCaption(
            S.current.Status,
            action: StatusBadge(
              status: draft.status,
              isRepeating: draft.isRepeating && draft.status == 'completed',
              isAnime: _isAnime,
            ),
          ),
          const SizedBox(height: 6),
          StatusIconRow(
            key: const ValueKey('edit-status-row'),
            status: draft.status,
            isAnime: _isAnime,
            enabled: !busy,
            onChanged: _changeStatus,
          ),
          const SizedBox(height: 14),
          if (_isAnime)
            _animeProgress(content, draft, busy)
          else
            _mangaProgress(content, draft, busy),
          const SizedBox(height: 16),
          _scoreField(draft, busy),
          const SizedBox(height: 16),
          _quickMetaRow(draft, busy),
        ],
      ),
    );

    Widget? subViewBody({Key? key}) => switch (_subView) {
          _EditSubView.rewatch => Padding(
              key: key,
              padding: EdgeInsets.fromLTRB(16, 14, 16, 20 + bottomInset),
              child: _repeatEditor(content, draft, busy),
            ),
          _EditSubView.note ||
          _EditSubView.privateNote =>
            _noteSubViewBody(draft, busy, bottomInset, key: key),
          _EditSubView.main => null,
        };

    final activeBodyKey = switch (_subView) {
      _EditSubView.main => const ValueKey('edit-main-view'),
      _EditSubView.rewatch => const ValueKey('edit-rewatch-view'),
      _EditSubView.note => const ValueKey('edit-note-view'),
      _EditSubView.privateNote => const ValueKey('edit-private-note-view'),
    };

    Widget topAlignedSwitcherLayout(
      Widget? currentChild,
      List<Widget> previousChildren,
    ) =>
        Stack(
          alignment: Alignment.topCenter,
          children: [
            ...previousChildren,
            if (currentChild != null) currentChild,
          ],
        );

    if (_isDraggableSheet) {
      final controls = widget.sheetControls;
      final dividerColor = Theme.of(context)
          .colorScheme
          .outlineVariant
          .withValues(alpha: 0.35);

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MeasureSize(
            onChange: (size) {
              _measuredHeaderH = size.height;
              _notifySheetHeights();
              _notifySubViewHeight();
            },
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragStart: (controls == null || _isNoteInputActive)
                  ? null
                  : (_) => controls.onHeaderDragStart(),
              onVerticalDragUpdate:
                  _isNoteInputActive ? null : controls?.onHeaderDragUpdate,
              onVerticalDragEnd:
                  _isNoteInputActive ? null : controls?.onHeaderDragEnd,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _handle(),
                  _headerBar(),
                  Divider(height: 1, color: dividerColor),
                ],
              ),
            ),
          ),
          Expanded(
            child: ClipRect(
              child: SingleChildScrollView(
                controller: widget.scrollController,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  reverseDuration: const Duration(milliseconds: 240),
                  switchInCurve: const Interval(0.45, 1.0, curve: Curves.easeOut),
                  switchOutCurve: const Interval(0.6, 1.0, curve: Curves.easeIn),
                  layoutBuilder: topAlignedSwitcherLayout,
                  child: inSubView
                      ? _MeasureSize(
                          key: activeBodyKey,
                          onChange: (size) {
                            _measuredSubViewBodyH = size.height;
                            _notifySubViewHeight();
                          },
                          child: subViewBody()!,
                        )
                      : Column(
                          key: const ValueKey('edit-main-view'),
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _MeasureSize(
                              onChange: (size) {
                                _measuredCoreH = size.height;
                                _notifySheetHeights();
                              },
                              child: coreFields,
                            ),
                            _MeasureSize(
                              onChange: (size) {
                                _measuredRestH = size.height;
                                _notifySheetHeights();
                              },
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _advancedEditor(draft, busy),
                                  _bottomBar(),
                                  if (bottomInset > 0)
                                    SizedBox(height: bottomInset),
                                ],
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

    final bodyContent = ClipRect(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        reverseDuration: const Duration(milliseconds: 240),
        switchInCurve: const Interval(0.45, 1.0, curve: Curves.easeOut),
        switchOutCurve: const Interval(0.6, 1.0, curve: Curves.easeIn),
        layoutBuilder: topAlignedSwitcherLayout,
        child: inSubView
            ? subViewBody(key: activeBodyKey)!
            : Column(
                key: const ValueKey('edit-main-view'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  coreFields,
                  SmoothCollapse(
                    expanded: _advanced,
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeInOutCubic,
                    child: _advancedEditor(draft, busy),
                  ),
                  _bottomBar(),
                ],
              ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final bounded = constraints.hasBoundedHeight;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _handle(),
            _headerBar(),
            Divider(
              height: 1,
              color: Theme.of(context)
                  .colorScheme
                  .outlineVariant
                  .withValues(alpha: 0.35),
            ),
            if (bounded)
              Flexible(
                child: SingleChildScrollView(
                  controller: _bodyScrollController,
                  child: bodyContent,
                ),
              )
            else
              bodyContent,
          ],
        );
      },
    );
  }

  void _toggleAdvanced([bool? open]) {
    setState(() => _advanced = open ?? !_advanced);
  }

  Widget _handle() {
    final scheme = Theme.of(context).colorScheme;
    final controls = widget.sheetControls;
    final inSubView = _subView != _EditSubView.main;

    Widget pill(bool expanded) => Semantics(
          button: !inSubView,
          label: expanded
              ? S.current.Edit_Fewer_Options
              : S.current.Edit_More_Options,
          child: GestureDetector(
            key: const ValueKey('edit-handle'),
            behavior: HitTestBehavior.opaque,
            onTap: inSubView
                ? null
                : (controls != null ? controls.toggleSnap : _toggleAdvanced),
            child: SizedBox(
              height: 22,
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  width: (!inSubView && expanded) ? 48 : 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.onSurfaceVariant.withValues(
                        alpha: (!inSubView && expanded) ? 0.5 : 0.38),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
        );

    if (controls != null) {
      return ValueListenableBuilder<bool>(
        valueListenable: controls.isExpanded,
        builder: (_, expanded, __) => pill(expanded),
      );
    }
    return pill(_advanced);
  }

  Widget _deleteButton() {
    if (_isNew) return const SizedBox(height: 12);
    final scheme = Theme.of(context).colorScheme;
    final armed = _confirmingDelete;
    final bg = armed ? scheme.error : scheme.error.withValues(alpha: 0.14);
    final fg = armed ? scheme.onError : scheme.error;
    final label =
        armed ? S.current.Qer_Tap_Again_To_Remove : S.current.Delete_from_List;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: SizedBox(
        height: 42,
        width: double.infinity,
        child: Tooltip(
          message: label,
          child: FilledButton.tonalIcon(
            key: const ValueKey('edit-delete'),
            style: FilledButton.styleFrom(
              backgroundColor: bg,
              disabledBackgroundColor: bg,
              foregroundColor: fg,
              shape: const StadiumBorder(),
            ),
            onPressed: (_deleting || _saving) ? null : _delete,
            icon: _deleting
                ? SmallSpinner(color: fg)
                : Icon(
                    armed
                        ? Icons.delete_forever_rounded
                        : Icons.delete_outline_rounded,
                    size: 20,
                  ),
            label: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
        ),
      ),
    );
  }

  Widget _animeProgress(
    EditableContent content,
    ListEntry draft,
    bool busy, {
    Key progressKey = const ValueKey('edit-progress'),
  }) {
    final total = content.numEpisodes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldCaption(S.current.Edit_Episodes_Seen),
        const SizedBox(height: 4),
        PillStepperField(
          key: progressKey,
          controller: _progressController,
          suffix: total > 0 ? '/$total' : '/?',
          max: total > 0 ? total : null,
          semanticLabel: S.current.Edit_Episodes_Seen,
          enabled: !busy,
          onLiveChanged: _liveProgress,
          onChanged: _changeProgress,
        ),
      ],
    );
  }

  Widget _mangaProgress(
    EditableContent content,
    ListEntry draft,
    bool busy, {
    Key progressKey = const ValueKey('edit-progress'),
    Key volumesKey = const ValueKey('edit-volumes'),
  }) {
    final chaptersTotal = content.numChapters;
    final volumesTotal = content.numVolumes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldCaption(S.current.Edit_Chapters_Read),
        const SizedBox(height: 4),
        PillStepperField(
          key: progressKey,
          controller: _progressController,
          suffix: chaptersTotal > 0 ? '/$chaptersTotal' : '/?',
          max: chaptersTotal > 0 ? chaptersTotal : null,
          semanticLabel: S.current.Edit_Chapters_Read,
          enabled: !busy,
          onLiveChanged: _liveProgress,
          onChanged: _changeProgress,
        ),
        const SizedBox(height: 12),
        FieldCaption(S.current.Edit_Volumes_Read),
        const SizedBox(height: 4),
        PillStepperField(
          key: volumesKey,
          controller: _volumesController,
          suffix: volumesTotal > 0 ? '/$volumesTotal' : '/?',
          max: volumesTotal > 0 ? volumesTotal : null,
          semanticLabel: S.current.Edit_Volumes_Read,
          enabled: !busy,
          onLiveChanged: _liveVolumes,
          onChanged: _changeVolumes,
        ),
      ],
    );
  }

  Widget _scoreField(ListEntry draft, bool busy) {
    return ScoreBlockBar(
      key: const ValueKey('edit-score'),
      score: draft.score,
      enabled: !busy,
      onChanged: _changeScore,
    );
  }

  Widget _quickMetaRow(ListEntry draft, bool busy) {
    final showRewatch = draft.status == 'completed';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: QuickMetaActionButton(
            key: const ValueKey('edit-start-date'),
            label: S.current.Qer_Started,
            value: draft.startDate == null
                ? null
                : DateField.display(context, draft.startDate),
            enabled: !busy,
            onTap: () => _pickDate(isStart: true),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: QuickMetaActionButton(
            key: const ValueKey('edit-finish-date'),
            label: S.current.Qer_Finished,
            value: draft.finishDate == null
                ? null
                : DateField.display(context, draft.finishDate),
            enabled: !busy,
            onTap: () => _pickDate(isStart: false),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: showRewatch
              ? QuickMetaActionButton(
                  key: const ValueKey('edit-rewatch-trigger'),
                  label:
                      _isAnime ? S.current.Qer_Rewatches : S.current.Qer_Rereads,
                  value: _rewatchSummary(draft),
                  enabled: !busy,
                  onTap: _openRewatch,
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _advancedEditor(ListEntry draft, bool busy) {
    final decodedTags = draft.tags
        .map(decodeMalText)
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();

    return Padding(
      padding: EdgeInsets.only(top: _isDraggableSheet ? 0 : 8),
      child: Column(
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
                  key: const ValueKey('edit-priority'),
                  height: 40,
                  enabled: !busy,
                  options: [
                    for (var i = 0; i <= 2; i++)
                      (value: i, label: priorityLabel(i)),
                  ],
                  selected: draft.priority.clamp(0, 2),
                  onSelected: (v) {
                    if (v != draft.priority) {
                      _updateDraft(
                        draft.copyWith(priority: v),
                        syncControllers: false,
                      );
                    }
                  },
                ),
                const SizedBox(height: 15),
                EditNoteCard(
                  key: const ValueKey('edit-comments'),
                  emptyTitle: S.current.Qer_Add_Note,
                  emptySubtitle: S.current.Qer_Add_Note_Subtitle,
                  populatedCaption: S.current.Qer_Note,
                  text: decodeMalText(draft.comments),
                  enabled: !busy,
                  onTap: _openNote,
                ),
                _PrivateNoteBlock(
                  id: widget.id,
                  category: _isAnime ? 'anime' : 'manga',
                  store: widget.notesStore,
                  textOverride: _privateNoteOverride,
                  onOpenEditor: _openPrivateNote,
                ),
                const SizedBox(height: 10),
                EditTagsSection(
                  key: const ValueKey('edit-tags'),
                  tags: decodedTags,
                  enabled: !busy,
                  onChanged: (nextTags) {
                    _updateDraft(
                      draft.copyWith(tags: List.unmodifiable(nextTags)),
                      syncControllers: false,
                    );
                  },
                ),
                if (_updatedAt case final updated?)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 2, top: 8),
                    child: Text(
                      S.current.Dsb_Last_Updated(_updatedFormat(updated)),
                      key: const ValueKey('edit-updated-at'),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
          if (_extras.sectionFor(_extrasKey) case final section?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: EditSection(
                key: const ValueKey('edit-other-trackers'),
                title: S.current.Sync_Section_Title,
                icon: Icons.sync,
                open: _trackersOpen,
                onToggle: () => setState(() => _trackersOpen = !_trackersOpen),
                child: section(context),
              ),
            ),
        ],
      ),
    );
  }

  Widget _repeatEditor(EditableContent content, ListEntry draft, bool busy) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final currentValue = draft.repeatValue.clamp(0, 5);
    final canToggleRepeating = !busy && draft.status == 'completed';
    final isRepeating = draft.isRepeating && draft.status == 'completed';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: canToggleRepeating
              ? () => _toggleRepeating(!draft.isRepeating)
              : null,
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _isAnime
                        ? S.current.Edit_Rewatching
                        : S.current.Edit_Rereading,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: canToggleRepeating
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant.withValues(alpha: 0.6),
                    ),
                  ),
                ),
                Switch(
                  value: isRepeating,
                  activeThumbColor: Colors.white,
                  activeTrackColor: scheme.primary,
                  inactiveThumbColor: Colors.white,
                  inactiveTrackColor:
                      scheme.onSurfaceVariant.withValues(alpha: 0.28),
                  trackOutlineColor:
                      const WidgetStatePropertyAll(Colors.transparent),
                  onChanged: canToggleRepeating ? _toggleRepeating : null,
                ),
              ],
            ),
          ),
        ),
        SmoothCollapse(
          expanded: isRepeating,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isAnime)
                  _animeProgress(
                    content,
                    draft,
                    busy,
                    progressKey: const ValueKey('edit-rewatch-progress'),
                  )
                else
                  _mangaProgress(
                    content,
                    draft,
                    busy,
                    progressKey: const ValueKey('edit-rewatch-progress'),
                    volumesKey: const ValueKey('edit-rewatch-volumes'),
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 44,
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('edit-finish-repeat'),
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                    ),
                    onPressed: busy ? null : _finishRepeating,
                    icon: const Icon(Icons.check_circle_outline_rounded, size: 20),
                    label: Text(
                      _isAnime
                          ? S.current.Qer_Finish_Rewatch
                          : S.current.Qer_Finish_Reread,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        FieldCaption(
          _isAnime
              ? S.current.Edit_Times_Rewatched
              : S.current.Edit_Times_Reread,
        ),
        const SizedBox(height: 4),
        PillStepperField(
          key: const ValueKey('edit-times-repeated'),
          controller: _repeatController,
          min: 0,
          suffix: 'Times',
          enabled: !busy,
          onLiveChanged: (v) => _changeTimesRepeated(v, fromTyping: true),
          onChanged: (v) => _changeTimesRepeated(v),
        ),
        const SizedBox(height: 16),
        FieldCaption(
          _isAnime
              ? S.current.Edit_Rewatch_Value
              : S.current.Edit_Reread_Value,
          height: 24,
        ),
        const SizedBox(height: 6),
        Column(
          key: const ValueKey('edit-repeat-value'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExpressiveSegmentedRow<int>(
              height: 40,
              enabled: !busy,
              options: [
                for (var i = 0; i <= 2; i++)
                  (value: i, label: repeatValueLabel(i)),
              ],
              selected: currentValue,
              onSelected: (v) {
                if (v != draft.repeatValue) {
                  _updateDraft(
                    draft.copyWith(repeatValue: v),
                    syncControllers: false,
                  );
                }
              },
            ),
            const SizedBox(height: 6),
            ExpressiveSegmentedRow<int>(
              height: 40,
              enabled: !busy,
              options: [
                for (var i = 3; i <= 5; i++)
                  (value: i, label: repeatValueLabel(i)),
              ],
              selected: currentValue,
              onSelected: (v) {
                if (v != draft.repeatValue) {
                  _updateDraft(
                    draft.copyWith(repeatValue: v),
                    syncControllers: false,
                  );
                }
              },
            ),
          ],
        ),
      ],
    );
  }

  String _updatedFormat(DateTime value) {
    final locale = Localizations.localeOf(context).toString();
    final local = value.toLocal();
    return '${DateFormat('d-MMM-yyyy', locale).format(local)} ${DateFormat.Hm(locale).format(local)}';
  }

  Widget _bottomBar() => _deleteButton();
}

/// The private note block, built only when `showPrivateNotes` is on; it
/// watches that one preference so nothing else rebuilds when it changes.
class _PrivateNoteBlock extends StatelessWidget {
  final int id;
  final String category;
  final PrivateNotesStore? store;
  final String? textOverride;
  final ValueChanged<String> onOpenEditor;

  const _PrivateNoteBlock({
    required this.id,
    required this.category,
    required this.store,
    required this.textOverride,
    required this.onOpenEditor,
  });

  @override
  Widget build(BuildContext context) {
    if (!watchShowPrivateNotes(context)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: PrivateNoteField(
        id: id,
        category: category,
        store: store,
        textOverride: textOverride,
        onOpenEditor: onOpenEditor,
      ),
    );
  }
}

/// Reports laid-out size changes after layout so the M3 Quick Edit sheet can
/// snap snugly to its collapsed (core + delete) and expanded content heights.
class _MeasureSize extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onChange;

  const _MeasureSize({
    super.key,
    required this.onChange,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _MeasureSizeRenderObject(onChange);

  @override
  void updateRenderObject(
      BuildContext context, _MeasureSizeRenderObject renderObject) {
    renderObject.onChange = onChange;
  }
}

class _MeasureSizeRenderObject extends RenderProxyBox {
  ValueChanged<Size> onChange;
  Size? _lastSize;

  _MeasureSizeRenderObject(this.onChange);

  @override
  void performLayout() {
    super.performLayout();
    final current = child?.size;
    if (current != null && _lastSize != current) {
      _lastSize = current;
      WidgetsBinding.instance.addPostFrameCallback((_) => onChange(current));
    }
  }
}
