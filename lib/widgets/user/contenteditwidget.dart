import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart'
    show AccountType, showToast;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/MAL/mal_connect.dart';
import 'package:mywatchlist/services/api/MAL/web/mal_web_client.dart';
import 'package:mywatchlist/services/auth/mal_auth_v2.dart';
import 'package:mywatchlist/services/auth/mal_web_session.dart';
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
import 'package:mywatchlist/widgets/user/edit/number_bar.dart';
import 'package:mywatchlist/widgets/user/edit/private_note_field.dart';

/// The field a list write is about; it shows its own spinner meanwhile.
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
/// dates, priority, comments, tags, private note) for one anime or manga:
/// one compact card like DailyAL's (status, episodes, score, delete), the
/// rest behind the swipe/tap handle, including the "Other trackers" section when
/// a `CrossTrackerWidget` of the same entry is mounted next to it.
///
/// The entry is loaded with every list field when the sheet opens, so each
/// field is pre-filled exactly as on the tracker; [contentDetailed] is not
/// needed for that and may be null.
class ContentEditWidget extends StatefulWidget {
  final int id;
  final MalAnime? contentDetailed;
  final String category;
  final ValueChanged<bool>? onUpdate;

  /// Called after each successful write with the tracker's answer
  /// (`MyAnimeListStatus` or `MyMangaListStatus` for MAL).
  final ValueChanged<dynamic>? onListStatusChange;
  final VoidCallback? onDelete;

  /// Closes the sheet or panel holding the editor.
  final VoidCallback? onDismiss;

  /// Defaults to MyAnimeList; tests inject a fake.
  final ListEntryService? service;
  final PrivateNotesStore? notesStore;
  final DateTime Function()? clock;

  const ContentEditWidget({
    super.key,
    required this.id,
    this.contentDetailed,
    required this.category,
    this.onUpdate,
    this.onListStatusChange,
    this.onDelete,
    this.onDismiss,
    this.service,
    this.notesStore,
    this.clock,
  });

  @override
  State<ContentEditWidget> createState() => _ContentEditWidgetState();
}

class _ContentEditWidgetState extends State<ContentEditWidget> {
  /// Episode picker mode, kept for the session (bar = DAL's default).
  static bool _episodeBar = true;

  _Phase _phase = _Phase.loading;
  EditableContent? _content;
  ListEntry? _entry;
  final Set<EditField> _busy = {};

  final TextEditingController _progressController = TextEditingController();
  final TextEditingController _volumesController = TextEditingController();
  final TextEditingController _commentsController = TextEditingController();
  final FocusNode _commentsFocus = FocusNode();
  final GlobalKey _commentsFieldKey = GlobalKey();
  bool _commentsDirty = false;
  Future<void>? _pendingCommentsSave;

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

  bool get _isAnime => widget.category.toLowerCase() == 'anime';
  ListEntryService get _service =>
      widget.service ?? const MalListEntryService();
  DateTime get _now => (widget.clock ?? DateTime.now)();

  EditExtras get _extras => EditExtras.instance;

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
    } else if (_commentsDirty) {
      unawaited(_saveInlineComments());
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
  /// otherwise (add button, errors) the section draws its own card.
  void _syncClaim() {
    final want = _phase == _Phase.loading ||
        (_phase == _Phase.ready && _entry != null);
    if (want == _claimed) return;
    _claimed = want;
    want ? _extras.claim(_extrasKey) : _extras.release(_extrasKey);
  }

  @override
  void didUpdateWidget(covariant ContentEditWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The detail page refreshes [contentDetailed] after each write; the sheet
    // already holds the tracker's answer, so only another entry reloads.
    if (oldWidget.id != widget.id || oldWidget.category != widget.category) {
      if (_claimed) _extras.release(_extrasKey);
      _claimed = false;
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
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Data
  // ---------------------------------------------------------------------------

  /// The detail page's MAL entry only describes the MAL list.
  bool get _readsMal => widget.service == null || widget.service is MalListEntryService;

  Future<void> _load() async {
    _updatedAt = _readsMal
        ? DateTime.tryParse(widget.contentDetailed?.myListStatus?.updatedAt ?? '')
        : null;
    if (!_service.canEdit) {
      setState(() => _phase = _Phase.notEditable);
      return;
    }
    setState(() => _phase = _Phase.loading);
    try {
      final content = await _service.load(widget.id, isAnime: _isAnime);
      if (!mounted) return;
      setState(() {
        _content = content;
        _entry = content.entry;
        _phase = _Phase.ready;
        _syncControllers();
      });
    } on MalSessionExpired {
      if (mounted) setState(() => _phase = _Phase.sessionExpired);
    } catch (e) {
      debugPrint('ContentEditWidget: $e');
      if (mounted) setState(() => _phase = _Phase.failed);
    }
  }

  void _syncControllers() {
    _progressController.text = '${_entry?.progress ?? 0}';
    _volumesController.text = '${_entry?.volumes ?? 0}';
    if (!_commentsFocus.hasFocus) {
      _commentsController.text = decodeMalText(_entry?.comments ?? '');
      _commentsDirty = false;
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

  Future<bool> _promptConnectMalWeb({required bool expired}) async {
    if (!mounted) return false;
    final s = S.current;
    final connect = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(expired ? s.Ms_Session_Expired : s.Ms_Connect),
        content: Text(s.Edit_Clear_Dates_Web_Desc),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.Cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.Ms_Connect),
          ),
        ],
      ),
    );
    if (connect != true || !mounted) return false;
    await MalAuthV2().handleSignIn(context: context, webSession: true);
    await MalWebSession.instance.ensureLoaded();
    return MalWebSession.instance.isConnected;
  }

  /// Sends [patch]; the sheet then shows the tracker's answer.
  Future<bool> _send(
    EditField field,
    EntryPatch patch, {
    bool allowWebConnectPrompt = true,
  }) async {
    final content = _content;
    if (content == null || _busy.contains(field)) return false;
    if (field != EditField.comments) {
      if (_commentsDirty) {
        await _saveInlineComments();
      } else if (_pendingCommentsSave != null) {
        await _pendingCommentsSave;
      }
      if (!mounted || _content == null || _busy.contains(field)) return false;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy.add(field));
    var ok = false;
    var retryAfterConnect = false;
    try {
      final result = await _service.update(widget.id,
          isAnime: _isAnime, patch: patch, previous: _entry);
      ok = true;
      if (mounted) {
        setState(() {
          _entry = result.entry;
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
    } on MalWebNoSession {
      if (mounted) {
        setState(_syncControllers);
        if (allowWebConnectPrompt) {
          retryAfterConnect = await _promptConnectMalWeb(expired: false);
        } else {
          _notify(S.current.Couldnt_Update);
        }
      }
    } on MalWebSessionExpired {
      if (mounted) {
        setState(_syncControllers);
        if (allowWebConnectPrompt) {
          retryAfterConnect = await _promptConnectMalWeb(expired: true);
        } else {
          _notify(S.current.Ms_Session_Expired);
        }
      }
    } catch (e) {
      debugPrint('ContentEditWidget update: $e');
      if (mounted) {
        _notify(S.current.Couldnt_Update);
        setState(_syncControllers);
      }
    } finally {
      if (mounted) setState(() => _busy.remove(field));
    }
    if (retryAfterConnect && mounted) {
      return _send(field, patch, allowWebConnectPrompt: false);
    }
    widget.onUpdate?.call(ok);
    return ok;
  }

  void _addToList() {
    final content = _content;
    if (content == null) return;
    final prefs = _prefs;
    _send(
      EditField.add,
      planAdd(
        content: content,
        preferredStatus: _isAnime
            ? prefs.content.defaultAnimeAddStatus
            : prefs.content.defaultMangaAddStatus,
        autoDates: prefs.general.autoAddStartEndDate,
        now: _now,
      ),
    );
  }

  void _changeStatus(String status) {
    final content = _content;
    if (content == null || status == _entry?.status) return;
    _send(
      EditField.status,
      planStatusChange(
        content: content,
        entry: _entry,
        status: status,
        autoDates: _prefs.general.autoAddStartEndDate,
        now: _now,
      ),
    );
  }

  void _changeProgress(int value) {
    final content = _content;
    final entry = _entry;
    if (content == null || entry == null) return;
    final plan = planProgressChange(
      content: content,
      entry: entry,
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
    if (value == entry.progress && patch.status == null) return;
    _send(EditField.progress, patch);
  }

  void _changeVolumes(int value) {
    final content = _content;
    final entry = _entry;
    if (content == null || entry == null) return;
    final plan = planVolumesChange(content: content, volumes: value);
    final patch = plan.patch;
    if (patch == null) {
      _notify(_progressError(plan.error!, volumes: true));
      setState(_syncControllers);
      return;
    }
    if (value == entry.volumes) return;
    _send(EditField.volumes, patch);
  }

  String _progressError(ProgressError error, {required bool volumes}) {
    if (error == ProgressError.overMaximum) return S.current.Maximum_reached;
    if (volumes) return S.current.Negative_volumes_not_allowed;
    return _isAnime
        ? S.current.Negative_episode_not_allowed
        : S.current.Negative_chapters_not_allowed;
  }

  Future<void> _saveInlineComments() {
    final existing = _pendingCommentsSave;
    if (existing != null) return existing;
    final initial = decodeMalText(_entry?.comments ?? '');
    final text = _commentsController.text;
    _commentsDirty = false;
    if (text == initial) return Future<void>.value();
    final future = _send(EditField.comments, EntryPatch(comments: text))
        .then((_) {})
        .whenComplete(() => _pendingCommentsSave = null);
    _pendingCommentsSave = future;
    return future;
  }

  Future<void> _editTags() async {
    final initial = tagsToText(_entry?.tags ?? const []);
    final text = await showTextEditor(context,
        title: S.current.Edit_Tags,
        initial: initial,
        multiline: false,
        hint: S.current.Edit_Tags_Hint);
    if (!mounted || text == null) return;
    final nextTags = textToTags(text);
    final prevTags = textToTags(initial);
    final nextList = nextTags.isEmpty ? const <String>[] : nextTags.split(',');
    final prevList = prevTags.isEmpty ? const <String>[] : prevTags.split(',');
    if (listEquals(nextList, prevList)) return;
    await _send(EditField.tags, EntryPatch(tags: nextTags));
  }

  Future<void> _delete() async {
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
    setState(() => _busy.add(EditField.delete));
    var ok = false;
    try {
      await _service.delete(widget.id, isAnime: _isAnime);
      ok = true;
      if (mounted) {
        setState(() {
          _entry = null;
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
      if (mounted) setState(() => _busy.remove(EditField.delete));
    }
    widget.onUpdate?.call(ok);
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    _syncClaim();
    final scheme = Theme.of(context).colorScheme;
    // A section drawing its own card below is then the last card: it keeps
    // the room for the FAB instead.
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: editEaseOut,
          alignment: Alignment.bottomCenter,
          child: _body(),
        ),
      ),
    );
  }

  Widget _body() {
    switch (_phase) {
      case _Phase.loading:
        return const EditSkeleton(key: ValueKey('edit-loading'));
      case _Phase.notEditable:
        return EditMessageView(
          key: const ValueKey('edit-not-editable'),
          icon: Icons.switch_account_outlined,
          message: S.current.Edit_Mal_Only,
          actionLabel: S.current.Settings_Accounts_Manage,
          onAction: () async {
            await AppRoutes.openManageAccounts(context);
            if (mounted) unawaited(_load().catchError((Object _) {}));
          },
        );
      case _Phase.sessionExpired:
        return EditMessageView(
          key: const ValueKey('edit-session-expired'),
          icon: Icons.lock_clock_outlined,
          message: S.current.Edit_Session_Expired,
          actionLabel: S.current.Shell_Sign_In_Again,
          onAction: () async {
            await AppRoutes.signInAgain(context, AccountType.myanimelist);
            if (mounted) unawaited(_load().catchError((Object _) {}));
          },
          onRetry: _load,
        );
      case _Phase.failed:
        return EditMessageView(
          key: const ValueKey('edit-failed'),
          icon: Icons.cloud_off_outlined,
          message: S.current.Edit_Load_Failed,
          onRetry: _load,
        );
      case _Phase.ready:
        final entry = _entry;
        if (entry == null) return _addButton();
        return _editor(_content!, entry);
    }
  }

  Widget _addButton() {
    final busy = _busy.contains(EditField.add);
    return Padding(
      key: const ValueKey('edit-add'),
      padding: const EdgeInsets.all(12),
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: busy ? null : _addToList,
          icon: busy
              ? SmallSpinner(color: Theme.of(context).colorScheme.primary)
              : const Icon(Icons.playlist_add),
          label:
              Text(S.current.Add_to_List, style: const TextStyle(fontSize: 16)),
        ),
      ),
    );
  }

  Widget _editor(EditableContent content, ListEntry entry) {
    return EditSwipeArea(
      key: const ValueKey('edit-form'),
      expanded: _advanced,
      onSwipe: _onSwipe,
      child: _editorColumn(content, entry),
    );
  }

  /// Up expands "More options"; down collapses them, or closes the panel
  /// once they are collapsed.
  void _onSwipe(EditSwipe swipe) {
    switch (swipe) {
      case EditSwipe.expand:
        _toggleAdvanced(true);
      case EditSwipe.collapse:
        _toggleAdvanced(false);
      case EditSwipe.dismiss:
        widget.onDismiss?.call();
      case EditSwipe.none:
        break;
    }
  }

  Widget _editorColumn(EditableContent content, ListEntry entry) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _handle(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: _isAnime
              ? _animeProgress(content, entry)
              : _mangaProgress(content, entry),
        ),
        const SizedBox(height: 8),
        _scoreBar(entry),
        SmoothCollapse(
          expanded: _advanced,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeInOutCubic,
          child: _advancedEditor(entry),
        ),
        _bottomBar(),
      ],
    );
  }

  void _toggleAdvanced([bool? open]) {
    setState(() => _advanced = open ?? !_advanced);
  }

  Widget _handle() {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: _advanced
          ? S.current.Edit_Fewer_Options
          : S.current.Edit_More_Options,
      child: GestureDetector(
        key: const ValueKey('edit-handle'),
        behavior: HitTestBehavior.opaque,
        onTap: _toggleAdvanced,
        // Clean drag pill (no chevron); swipes are caught by [EditSwipeArea].
        child: SizedBox(
          height: 24,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              width: _advanced ? 48 : 40,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.onSurfaceVariant
                    .withValues(alpha: _advanced ? 0.5 : 0.38),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusButton(ListEntry entry) => StatusButton(
        status: entry.status,
        isAnime: _isAnime,
        busy: _busy.contains(EditField.status),
        onChanged: _changeStatus,
      );

  Widget _deleteButton() {
    final scheme = Theme.of(context).colorScheme;
    final deleting = _busy.contains(EditField.delete);
    return SizedBox(
      width: 48,
      height: 48,
      child: IconButton(
        key: const ValueKey('edit-delete'),
        tooltip: S.current.Delete_from_List,
        style: IconButton.styleFrom(
          backgroundColor: scheme.error.withValues(alpha: 0.14),
          disabledBackgroundColor: scheme.error.withValues(alpha: 0.14),
          foregroundColor: scheme.error,
          fixedSize: const Size(48, 48),
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        onPressed: deleting ? null : _delete,
        icon: deleting
            ? SmallSpinner(color: scheme.error)
            : const Icon(Icons.delete_outline, size: 22),
      ),
    );
  }

  Widget _animeProgress(EditableContent content, ListEntry entry) {
    final pickerCount = episodePickerCount(content, entry.progress, _now);
    final canUseBar = pickerCount != null;
    final useBar = canUseBar && _episodeBar;
    final toggle = canUseBar
        ? IconButton(
            key: const ValueKey('edit-episode-layout-toggle'),
            visualDensity: VisualDensity.compact,
            tooltip: useBar
                ? S.current.Edit_Type_Number
                : S.current.Edit_Pick_From_List,
            onPressed: () => setState(() => _episodeBar = !_episodeBar),
            icon: Icon(useBar ? Icons.dialpad : Icons.view_week_outlined,
                size: 20),
          )
        : null;
    if (useBar) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldCaption(S.current.Status, action: toggle),
          Row(
            children: [
              Expanded(child: _statusButton(entry)),
              const SizedBox(width: 8),
              _deleteButton(),
            ],
          ),
          const SizedBox(height: 8),
          FieldCaption(S.current.Edit_Episodes_Seen),
          NumberBar(
            key: const ValueKey('edit-episode-bar'),
            first: 0,
            count: pickerCount + 1,
            selected: entry.progress,
            busy: _busy.contains(EditField.progress),
            semanticLabel: (v) => v == 0 ? '0' : '$v',
            labelBuilder: (context, v) =>
                v == 0 ? const Icon(Icons.block) : Text('$v'),
            onSelected: _changeProgress,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: FieldCaption(S.current.Status)),
            const SizedBox(width: 8),
            Expanded(child: FieldCaption(S.current.Edit_Episodes_Seen)),
            const SizedBox(width: 8),
            SizedBox(
              width: 48,
              height: 32,
              child: toggle == null
                  ? null
                  : Align(alignment: Alignment.centerRight, child: toggle),
            ),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: _statusButton(entry)),
            const SizedBox(width: 8),
            Expanded(
              child: ProgressStepper(
                key: const ValueKey('edit-progress'),
                controller: _progressController,
                semanticLabel: S.current.Edit_Episodes_Seen,
                busy: _busy.contains(EditField.progress),
                onSubmitted: _changeProgress,
              ),
            ),
            const SizedBox(width: 8),
            _deleteButton(),
          ],
        ),
      ],
    );
  }

  Widget _mangaProgress(EditableContent content, ListEntry entry) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldCaption(S.current.Status),
        Row(
          children: [
            Expanded(child: _statusButton(entry)),
            const SizedBox(width: 8),
            _deleteButton(),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FieldCaption(S.current.Edit_Chapters_Read),
                  ProgressStepper(
                    key: const ValueKey('edit-progress'),
                    controller: _progressController,
                    semanticLabel: S.current.Edit_Chapters_Read,
                    busy: _busy.contains(EditField.progress),
                    onSubmitted: _changeProgress,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FieldCaption(S.current.Edit_Volumes_Read),
                  ProgressStepper(
                    key: const ValueKey('edit-volumes'),
                    controller: _volumesController,
                    semanticLabel: S.current.Edit_Volumes_Read,
                    busy: _busy.contains(EditField.volumes),
                    onSubmitted: _changeVolumes,
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _scoreBar(ListEntry entry) {
    final score = entry.score;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: FieldCaption(S.current.Score),
        ),
        NumberBar(
          key: const ValueKey('edit-score-bar'),
          first: 0,
          count: 11,
          selected: score,
          busy: _busy.contains(EditField.score),
          semanticLabel: (v) => v == 0 ? scoreLabel(0) : '$v, ${scoreLabel(v)}',
          labelBuilder: (context, v) =>
              v == 0 ? const Icon(Icons.block) : Text('$v'),
          onSelected: (v) {
            if (v != entry.score) _send(EditField.score, EntryPatch(score: v));
          },
        ),
      ],
    );
  }

  Widget _advancedEditor(ListEntry entry) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 1),
          EditSection(
            title: _isAnime
                ? S.current.Edit_Rewatch_Section
                : S.current.Edit_Reread_Section,
            icon: Icons.replay,
            open: _repeatOpen,
            onToggle: () => setState(() => _repeatOpen = !_repeatOpen),
            child: _repeatEditor(entry),
          ),
          EditSection(
            title: S.current.Dates_Priority,
            icon: Icons.event_note_outlined,
            open: _datesOpen,
            onToggle: () => setState(() => _datesOpen = !_datesOpen),
            child: _datesEditor(entry),
          ),
          EditSection(
            title: S.current.Others,
            icon: Icons.notes,
            open: _othersOpen,
            onToggle: () => setState(() => _othersOpen = !_othersOpen),
            child: _othersEditor(entry),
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

  Widget _repeatEditor(ListEntry entry) {
    final busyFlag = _busy.contains(EditField.repeating);
    final busyTimes = _busy.contains(EditField.timesRepeated);
    final busyValue = _busy.contains(EditField.repeatValue);
    return Column(
      children: [
        EditRow(
          label:
              _isAnime ? S.current.Edit_Rewatching : S.current.Edit_Rereading,
          control: busyFlag
              ? const Padding(
                  padding: EdgeInsets.all(12), child: SmallSpinner())
              : Switch(
                  value: entry.isRepeating,
                  onChanged: (v) =>
                      _send(EditField.repeating, EntryPatch(isRepeating: v)),
                ),
        ),
        EditRow(
          label: _isAnime
              ? S.current.Edit_Times_Rewatched
              : S.current.Edit_Times_Reread,
          control: CountStepper(
            value: entry.timesRepeated,
            busy: busyTimes,
            onChanged: (v) =>
                _send(EditField.timesRepeated, EntryPatch(timesRepeated: v)),
          ),
        ),
        EditRow(
          label: _isAnime
              ? S.current.Edit_Rewatch_Value
              : S.current.Edit_Reread_Value,
          control: busyValue
              ? const Padding(
                  padding: EdgeInsets.all(12), child: SmallSpinner())
              : DropdownButton<int>(
                  value: entry.repeatValue.clamp(0, 5),
                  underline: const SizedBox.shrink(),
                  borderRadius: BorderRadius.circular(14),
                  items: [
                    for (var i = 0; i <= 5; i++)
                      DropdownMenuItem(
                          value: i, child: Text(repeatValueLabel(i))),
                  ],
                  onChanged: (v) {
                    if (v != null && v != entry.repeatValue) {
                      _send(EditField.repeatValue, EntryPatch(repeatValue: v));
                    }
                  },
                ),
        ),
      ],
    );
  }

  Widget _datesEditor(ListEntry entry) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: DateField(
                key: const ValueKey('edit-start-date'),
                label: S.current.Start_Date,
                date: entry.startDate,
                busy: _busy.contains(EditField.startDate),
                onPicked: (d) => _send(EditField.startDate,
                    EntryPatch(startDate: formatApiDate(d))),
                onCleared: () => _send(EditField.startDate,
                    const EntryPatch(clearStartDate: true)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DateField(
                key: const ValueKey('edit-finish-date'),
                label: S.current.Finish_Date,
                date: entry.finishDate,
                busy: _busy.contains(EditField.finishDate),
                onPicked: (d) => _send(EditField.finishDate,
                    EntryPatch(finishDate: formatApiDate(d))),
                onCleared: () => _send(EditField.finishDate,
                    const EntryPatch(clearFinishDate: true)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FieldCaption(S.current.Edit_Priority),
        _busy.contains(EditField.priority)
            ? const SizedBox(height: 40, child: Center(child: SmallSpinner()))
            : SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  for (var i = 0; i <= 2; i++)
                    ButtonSegment(value: i, label: Text(priorityLabel(i))),
                ],
                selected: {entry.priority.clamp(0, 2)},
                onSelectionChanged: (s) {
                  final v = s.first;
                  if (v != entry.priority) {
                    _send(EditField.priority, EntryPatch(priority: v));
                  }
                },
              ),
      ],
    );
  }

  Widget _othersEditor(ListEntry entry) {
    final savingComments = _busy.contains(EditField.comments);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldCaption(
          S.current.Edit_Comments,
          action: savingComments
              ? const SmallSpinner()
              : _commentsDirty
                  ? TextButton(
                      onPressed: _saveInlineComments,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: Text(S.current.Edit_Save),
                    )
                  : null,
        ),
        KeyedSubtree(
          key: _commentsFieldKey,
          child: TextField(
            key: const ValueKey('edit-comments'),
            controller: _commentsController,
            focusNode: _commentsFocus,
            enabled: !savingComments,
            minLines: 2,
            maxLines: 6,
            keyboardType: TextInputType.multiline,
            onChanged: (_) {
              final dirty = _commentsController.text != decodeMalText(_entry?.comments ?? '');
              if (dirty != _commentsDirty) setState(() => _commentsDirty = dirty);
            },
            decoration: InputDecoration(
              hintText: S.current.Edit_Comments_Empty,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextPreviewTile(
          key: const ValueKey('edit-tags'),
          label: S.current.Edit_Tags,
          text: tagsToText(entry.tags),
          emptyText: S.current.Edit_Tags_Empty,
          icon: Icons.sell_outlined,
          busy: _busy.contains(EditField.tags),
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
    return '${DateFormat.yMMMd(locale).format(local)} ${DateFormat.Hm(locale).format(local)}';
  }

  Widget _bottomBar() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Text(
        _advanced
            ? S.current.Edit_Swipe_Hint_Collapse
            : S.current.Edit_Swipe_Hint_Expand,
        key: const ValueKey('edit-swipe-hint'),
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(
          fontSize: 11.5,
          color: scheme.onSurfaceVariant.withValues(alpha: 0.65),
        ),
      ),
    );
  }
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
