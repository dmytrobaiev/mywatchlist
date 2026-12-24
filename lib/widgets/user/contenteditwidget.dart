import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/common/app_popup_menu.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart'
    show AccountType, showToast;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/MAL/mal_connect.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/private_notes/private_notes_store.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/smooth_collapse.dart';
import 'package:mywatchlist/widgets/user/edit/edit_extras.dart';
import 'package:mywatchlist/widgets/user/edit/edit_fields.dart';
import 'package:mywatchlist/widgets/user/edit/edit_labels.dart';
import 'package:mywatchlist/widgets/user/edit/edit_rules.dart';
import 'package:mywatchlist/widgets/user/edit/edit_sections.dart';
import 'package:mywatchlist/widgets/user/edit/edit_swipe.dart';
import 'package:mywatchlist/widgets/user/edit/list_entry.dart';
import 'package:mywatchlist/widgets/user/edit/list_entry_service.dart';
import 'package:mywatchlist/widgets/user/edit/number_bar.dart' show editEaseOut;
import 'package:mywatchlist/widgets/user/edit/private_note_field.dart';
import 'package:mywatchlist/widgets/user/edit/quick_edit_sheet.dart';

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
  int _generation = 0;

  // Remembers completed vs. rewatching progress when toggling the Rewatching
  // switch back and forth within a single edit session.
  int? _savedCompletedProgress;
  int? _savedCompletedVolumes;
  int? _savedRepeatProgress;
  int? _savedRepeatVolumes;

  final TextEditingController _progressController = TextEditingController();
  final TextEditingController _volumesController = TextEditingController();
  final TextEditingController _scoreController = TextEditingController();
  final TextEditingController _repeatController = TextEditingController();
  final TextEditingController _commentsController = TextEditingController();
  final FocusNode _commentsFocus = FocusNode();
  final GlobalKey _commentsFieldKey = GlobalKey();
  final ScrollController _bodyScrollController = ScrollController();

  /// Last change of the MyAnimeList entry (`my_list_status.updated_at`, then
  /// the time of this sheet's last write); null when unknown.
  DateTime? _updatedAt;

  bool _advanced = false;
  bool _repeatOpen = false;
  bool _datesOpen = true;
  bool _othersOpen = false;
  bool _noteOpen = true;
  bool _trackersOpen = false;

  /// Whether this sheet shows the "Other trackers" section itself.
  bool _claimed = false;
  late String _extrasKey;

  double _measuredHeaderH = 0;
  double _measuredCoreH = 0;
  double _measuredRestH = 0;
  double _extraCollapsedPad = 18.0;

  void _notifySheetHeights() {
    final controls = widget.sheetControls;
    if (controls == null || _measuredHeaderH <= 0 || _measuredCoreH <= 0) {
      return;
    }
    final collapsedBody = _measuredCoreH + _extraCollapsedPad;
    final expandedBody = _measuredCoreH + _measuredRestH;
    controls.reportHeights(
      collapsedHeight: _measuredHeaderH + collapsedBody,
      expandedHeight: _measuredHeaderH +
          (expandedBody > collapsedBody ? expandedBody : collapsedBody),
    );
  }

  bool get _isAnime => widget.category.toLowerCase() == 'anime';
  bool get _isDraggableSheet => widget.scrollController != null;
  ListEntryService get _service =>
      widget.service ?? const MalListEntryService();
  DateTime get _now => (widget.clock ?? DateTime.now)();

  EditExtras get _extras => EditExtras.instance;

  bool get _isNew => _entry == null;

  bool get _canSave {
    if (_saving || _deleting || _draft == null || _content == null) return false;
    if (_isNew) return true;
    return !diffEntries(_entry, _draft!, isAnime: _isAnime).isEmpty;
  }

  @override
  void initState() {
    super.initState();
    _extrasKey = EditExtras.keyOf(widget.id, widget.category);
    _extras.addListener(_onExtras);
    _commentsFocus.addListener(_onCommentsFocus);
    _load();
  }

  void _onCommentsFocus() {
    if (!mounted) return;
    if (_commentsFocus.hasFocus) {
      _ensureCommentsVisible();
    }
  }

  void _ensureCommentsVisible() {
    void scroll() {
      if (!mounted || !_commentsFocus.hasFocus) return;
      final ctx = _commentsFieldKey.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.85,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => scroll());
    Future<void>.delayed(const Duration(milliseconds: 280), scroll);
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
      _extrasKey = EditExtras.keyOf(widget.id, widget.category);
      _load();
    }
  }

  @override
  void dispose() {
    _extras.removeListener(_onExtras);
    if (_claimed) _extras.release(_extrasKey);
    _commentsFocus.removeListener(_onCommentsFocus);
    _commentsFocus.dispose();
    _commentsController.dispose();
    _progressController.dispose();
    _volumesController.dispose();
    _scoreController.dispose();
    _repeatController.dispose();
    _bodyScrollController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Data
  // ---------------------------------------------------------------------------

  bool get _readsMal =>
      widget.service == null || widget.service is MalListEntryService;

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
        ? DateTime.tryParse(widget.contentDetailed?.myListStatus?.updatedAt ?? '')
        : null;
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

  void _syncControllers({bool skipScore = false, bool skipRepeat = false}) {
    final d = _draft;
    _progressController.text = '${d?.progress ?? 0}';
    _volumesController.text = '${d?.volumes ?? 0}';
    if (!skipScore) _scoreController.text = '${d?.score ?? 0}';
    if (!skipRepeat) _repeatController.text = '${d?.timesRepeated ?? 0}';
    if (!_commentsFocus.hasFocus) {
      _commentsController.text = decodeMalText(d?.comments ?? '');
    }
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
    FocusScope.of(context).unfocus();
    _closeSheet();
  }

  // ---------------------------------------------------------------------------
  // Local draft mutations
  // ---------------------------------------------------------------------------

  void _updateDraft(
    ListEntry next, {
    bool syncControllers = true,
    bool skipScore = false,
    bool skipRepeat = false,
  }) {
    setState(() {
      _draft = next;
      _userEdited = true;
      if (syncControllers) {
        _syncControllers(skipScore: skipScore, skipRepeat: skipRepeat);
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

  void _changeScore(int value, {bool fromTyping = false}) {
    final draft = _draft;
    if (draft == null) return;
    final clamped = value.clamp(0, 10);
    _updateDraft(
      draft.copyWith(score: clamped),
      syncControllers: !fromTyping,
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

  Future<void> _editTags() async {
    final draft = _draft;
    if (draft == null) return;
    final initial = tagsToText(draft.tags);
    final text = await showTextEditor(
      context,
      title: S.current.Edit_Tags,
      initial: initial,
      multiline: false,
      hint: S.current.Edit_Tags_Hint,
    );
    if (!mounted || text == null) return;
    final nextTags = textToTags(text);
    final prevTags = textToTags(initial);
    final nextList =
        nextTags.isEmpty ? const <String>[] : nextTags.split(',');
    final prevList =
        prevTags.isEmpty ? const <String>[] : prevTags.split(',');
    if (listEquals(nextList, prevList)) return;
    _updateDraft(
      draft.copyWith(tags: List.unmodifiable(nextList)),
      syncControllers: false,
    );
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
    final parsedScore = int.tryParse(_scoreController.text.trim());
    if (parsedScore != null) {
      next = next.copyWith(score: parsedScore.clamp(0, 10));
    }
    final parsedRepeat = int.tryParse(_repeatController.text.trim());
    if (parsedRepeat != null) {
      next = next.copyWith(timesRepeated: parsedRepeat < 0 ? 0 : parsedRepeat);
    }
    if (_commentsController.text != decodeMalText(next.comments)) {
      next = next.copyWith(comments: _commentsController.text);
    }
    return next;
  }

  Future<void> _save() async {
    final content = _content;
    final currentDraft = _draft;
    if (content == null || currentDraft == null || _saving || _deleting) return;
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.current.Item_delete_confi),
        content: Text(S.current.Item_delete_desc),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.current.Cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.current.Delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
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
    if (_isDraggableSheet) {
      return _body();
    }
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

  Widget _wrapNonReadyDraggable(Widget child) {
    if (!_isDraggableSheet) return child;
    final controls = widget.sheetControls;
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
            child: child,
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
          ),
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
      scrollController: _bodyScrollController,
      onSwipe: _onSwipe,
      child: _editorColumn(content, draft),
    );
  }

  void _onSwipe(EditSwipe swipe) {
    switch (swipe) {
      case EditSwipe.expand:
        _toggleAdvanced(true);
      case EditSwipe.collapse:
        _toggleAdvanced(false);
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

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 16, 8),
      child: Row(
        children: [
          TextButton(
            key: const ValueKey('edit-cancel'),
            onPressed: _saving || _deleting ? null : _cancel,
            style: TextButton.styleFrom(
              foregroundColor: scheme.onSurface,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
            key: const ValueKey('edit-save'),
            onPressed: _canSave ? _save : null,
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
                : Text(
                    _isNew ? S.current.Add : S.current.Edit_Save,
                    style: const TextStyle(fontWeight: FontWeight.w600),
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
    const double expandedCoreBottomPad = 18.0;
    final collapsedCoreBottomPad =
        (bottomInset + 18.0) > 36.0 ? (bottomInset + 18.0) : 36.0;
    final extraCollapsedPad = _isDraggableSheet
        ? collapsedCoreBottomPad - expandedCoreBottomPad
        : 0.0;
    if (_isDraggableSheet &&
        (_extraCollapsedPad - extraCollapsedPad).abs() > 0.25) {
      _extraCollapsedPad = extraCollapsedPad;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _notifySheetHeights();
      });
    }
    final coreFields = Padding(
      padding: EdgeInsets.fromLTRB(
          16, 10, 16, _isDraggableSheet ? expandedCoreBottomPad : 0),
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
          const SizedBox(height: 14),
          _scoreField(draft, busy),
        ],
      ),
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
            },
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragStart:
                  controls == null ? null : (_) => controls.onHeaderDragStart(),
              onVerticalDragUpdate: controls?.onHeaderDragUpdate,
              onVerticalDragEnd: controls?.onHeaderDragEnd,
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
            child: SingleChildScrollView(
              controller: widget.scrollController,
              child: Column(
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
                  if (controls != null)
                    ValueListenableBuilder<bool>(
                      valueListenable: controls.isExpanded,
                      builder: (_, expanded, __) => AnimatedContainer(
                        key: const ValueKey('edit-collapsed-bottom-spacer'),
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        height: expanded ? 0.0 : extraCollapsedPad,
                      ),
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
                        if (bottomInset > 0) SizedBox(height: bottomInset),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final bodyContent = Column(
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

    Widget pill(bool expanded) => Semantics(
          button: true,
          label: expanded
              ? S.current.Edit_Fewer_Options
              : S.current.Edit_More_Options,
          child: GestureDetector(
            key: const ValueKey('edit-handle'),
            behavior: HitTestBehavior.opaque,
            onTap: controls != null ? controls.toggleSnap : _toggleAdvanced,
            child: SizedBox(
              height: 22,
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  width: expanded ? 48 : 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.onSurfaceVariant
                        .withValues(alpha: expanded ? 0.5 : 0.38),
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
    if (_isNew) return const SizedBox(height: 16);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: SizedBox(
        height: 46,
        width: double.infinity,
        child: Tooltip(
          message: S.current.Delete_from_List,
          child: FilledButton.tonalIcon(
            key: const ValueKey('edit-delete'),
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error.withValues(alpha: 0.14),
              disabledBackgroundColor: scheme.error.withValues(alpha: 0.14),
              foregroundColor: scheme.error,
              shape: const StadiumBorder(),
            ),
            onPressed: (_deleting || _saving) ? null : _delete,
            icon: _deleting
                ? SmallSpinner(color: scheme.error)
                : const Icon(Icons.delete_outline_rounded, size: 20),
            label: Text(
              S.current.Delete_from_List,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ),
    );
  }

  Widget _animeProgress(EditableContent content, ListEntry draft, bool busy) {
    final total = content.numEpisodes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldCaption(S.current.Edit_Episodes_Seen),
        const SizedBox(height: 4),
        PillStepperField(
          key: const ValueKey('edit-progress'),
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

  Widget _mangaProgress(EditableContent content, ListEntry draft, bool busy) {
    final chaptersTotal = content.numChapters;
    final volumesTotal = content.numVolumes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldCaption(S.current.Edit_Chapters_Read),
        const SizedBox(height: 4),
        PillStepperField(
          key: const ValueKey('edit-progress'),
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
          key: const ValueKey('edit-volumes'),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldCaption(
          S.current.Score,
          action: ScoreBadge(score: draft.score),
        ),
        const SizedBox(height: 4),
        PillStepperField(
          key: const ValueKey('edit-score'),
          controller: _scoreController,
          min: 0,
          max: 10,
          suffix: '/10',
          semanticLabel: S.current.Score,
          enabled: !busy,
          onLiveChanged: (v) => _changeScore(v, fromTyping: true),
          onChanged: (v) => _changeScore(v),
        ),
      ],
    );
  }

  Widget _advancedEditor(ListEntry draft, bool busy) {
    return Padding(
      padding: EdgeInsets.only(top: _isDraggableSheet ? 0 : 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 1),
          SmoothCollapse(
            expanded: draft.status == 'completed',
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeInOutCubic,
            child: EditSection(
              key: const ValueKey('edit-rewatch-section'),
              title: _isAnime
                  ? S.current.Edit_Rewatch_Section
                  : S.current.Edit_Reread_Section,
              icon: Icons.replay,
              open: _repeatOpen,
              onToggle: () => setState(() => _repeatOpen = !_repeatOpen),
              child: _repeatEditor(draft, busy),
            ),
          ),
          EditSection(
            title: S.current.Dates_Priority,
            icon: Icons.event_note_outlined,
            open: _datesOpen,
            onToggle: () => setState(() => _datesOpen = !_datesOpen),
            child: _datesEditor(draft, busy),
          ),
          EditSection(
            title: S.current.Others,
            icon: Icons.notes,
            open: _othersOpen,
            onToggle: () => setState(() => _othersOpen = !_othersOpen),
            child: _othersEditor(draft, busy),
          ),
          _PrivateNoteSection(
            id: widget.id,
            category: _isAnime ? 'anime' : 'manga',
            store: widget.notesStore,
            open: _noteOpen,
            onToggle: () => setState(() => _noteOpen = !_noteOpen),
          ),
          if (_extras.sectionFor(_extrasKey) case final section?)
            EditSection(
              key: const ValueKey('edit-other-trackers'),
              title: S.current.Sync_Section_Title,
              icon: Icons.sync,
              open: _trackersOpen,
              onToggle: () => setState(() => _trackersOpen = !_trackersOpen),
              child: section(context),
            ),
        ],
      ),
    );
  }

  Widget _repeatEditor(ListEntry draft, bool busy) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fill = editControlFill(scheme);
    final border = editControlBorder(scheme);
    final currentValue = draft.repeatValue.clamp(0, 5);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: busy ? null : () => _toggleRepeating(!draft.isRepeating),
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
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Switch(
                  value: draft.isRepeating,
                  activeThumbColor: Colors.white,
                  activeTrackColor: scheme.primary,
                  inactiveThumbColor: Colors.white,
                  inactiveTrackColor:
                      scheme.onSurfaceVariant.withValues(alpha: 0.28),
                  trackOutlineColor:
                      const WidgetStatePropertyAll(Colors.transparent),
                  onChanged: busy ? null : _toggleRepeating,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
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
        const SizedBox(height: 12),
        SizedBox(
          height: 48,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _isAnime
                      ? S.current.Edit_Rewatch_Value
                      : S.current.Edit_Reread_Value,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _RepeatValuePill(
                key: const ValueKey('edit-repeat-value'),
                value: currentValue,
                enabled: !busy,
                fill: fill,
                border: border,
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
        ),
      ],
    );
  }

  Widget _datesEditor(ListEntry draft, bool busy) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: DateField(
                key: const ValueKey('edit-start-date'),
                label: S.current.Start_Date,
                date: draft.startDate,
                enabled: !busy,
                onPicked: (d) => _updateDraft(
                  draft.copyWith(startDate: formatApiDate(d)),
                  syncControllers: false,
                ),
                onCleared: () => _updateDraft(
                  draft.copyWith(clearStartDate: true),
                  syncControllers: false,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DateField(
                key: const ValueKey('edit-finish-date'),
                label: S.current.Finish_Date,
                date: draft.finishDate,
                enabled: !busy,
                onPicked: (d) => _updateDraft(
                  draft.copyWith(finishDate: formatApiDate(d)),
                  syncControllers: false,
                ),
                onCleared: () => _updateDraft(
                  draft.copyWith(clearFinishDate: true),
                  syncControllers: false,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FieldCaption(S.current.Edit_Priority),
        const SizedBox(height: 6),
        ExpressiveSegmentedRow<int>(
          key: const ValueKey('edit-priority'),
          enabled: !busy,
          options: [
            for (var i = 0; i <= 2; i++) (value: i, label: priorityLabel(i)),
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
      ],
    );
  }

  Widget _othersEditor(ListEntry draft, bool busy) {
    final scheme = Theme.of(context).colorScheme;
    final fill = editControlFill(scheme);
    final borderSide = editControlBorder(scheme);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldCaption(S.current.Edit_Comments),
        const SizedBox(height: 4),
        KeyedSubtree(
          key: _commentsFieldKey,
          child: TextField(
            key: const ValueKey('edit-comments'),
            controller: _commentsController,
            focusNode: _commentsFocus,
            enabled: !busy,
            minLines: 2,
            maxLines: 6,
            keyboardType: TextInputType.multiline,
            onChanged: (text) {
              _updateDraft(
                draft.copyWith(comments: text),
                syncControllers: false,
              );
            },
            decoration: InputDecoration(
              hintText: S.current.Edit_Comments_Empty,
              filled: true,
              fillColor: fill,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: borderSide,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: scheme.primary, width: 1.5),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: borderSide,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextPreviewTile(
          key: const ValueKey('edit-tags'),
          label: S.current.Edit_Tags,
          text: tagsToText(draft.tags),
          emptyText: S.current.Edit_Tags_Empty,
          icon: Icons.sell_outlined,
          enabled: !busy,
          onTap: _editTags,
        ),
        if (_updatedAt case final updated?)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, top: 10),
            child: Text(
              S.current.Dsb_Last_Updated(_updatedFormat(updated)),
              key: const ValueKey('edit-updated-at'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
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

/// The private note section, built only when `showPrivateNotes` is on; it
/// watches that one preference so nothing else rebuilds when it changes.
class _PrivateNoteSection extends StatelessWidget {
  final int id;
  final String category;
  final PrivateNotesStore? store;
  final bool open;
  final VoidCallback onToggle;

  const _PrivateNoteSection({
    required this.id,
    required this.category,
    required this.store,
    required this.open,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    if (!watchShowPrivateNotes(context)) return const SizedBox.shrink();
    return EditSection(
      title: S.current.Private_Note,
      icon: Icons.lock_outline,
      open: open,
      onToggle: onToggle,
      child: PrivateNoteField(id: id, category: category, store: store),
    );
  }
}

class _RepeatValuePill extends StatelessWidget {
  final int value;
  final bool enabled;
  final Color fill;
  final BorderSide border;
  final ValueChanged<int> onSelected;

  const _RepeatValuePill({
    super.key,
    required this.value,
    required this.enabled,
    required this.fill,
    required this.border,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: fill,
      shape: StadiumBorder(side: border),
      clipBehavior: Clip.antiAlias,
      child: AppPopupMenu<int>(
        enabled: enabled,
        itemHeight: 42,
        constraints: const BoxConstraints(minWidth: 168, maxWidth: 220),
        onSelected: onSelected,
        itemBuilder: (_) => [
          for (var i = 0; i <= 5; i++)
            AppMenuItem<int>(
              value: i,
              label: repeatValueLabel(i),
              selected: i == value,
            ),
        ],
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 9, 10, 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                repeatValueLabel(value),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: value == 0 ? scheme.onSurfaceVariant : scheme.onSurface,
                  fontWeight: value == 0 ? FontWeight.w400 : FontWeight.w500,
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
      ),
    );
  }
}

/// Reports laid-out size changes after layout so the M3 Quick Edit sheet can
/// snap snugly to its collapsed (core + delete) and expanded content heights.
class _MeasureSize extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onChange;

  const _MeasureSize({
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
