import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/data/repositories/private_notes/private_notes_store.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_fields.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/edit_sections.dart';

/// Whether the private note is shown: the `showPrivateNotes` preference,
/// watched on [PreferencesBloc] when one is provided.
bool watchShowPrivateNotes(BuildContext context) =>
    context.select<PreferencesBloc?, bool>((bloc) =>
        (bloc?.state ?? Preferences.current).content.showPrivateNotes);

/// Local-only note of one entry (DAL e773650): loaded from
/// [PrivateNotesStore], displayed as an [EditNoteCard] with a lock icon.
/// When [onOpenEditor] is supplied (e.g. by Quick Edit's in-sheet note editor),
/// tapping delegates to that callback; otherwise falls back to [showTextEditor].
/// Never sent to a tracker.
class PrivateNoteField extends StatefulWidget {
  final int id;
  final String category;
  final PrivateNotesStore? store;

  /// Optional external text override (kept in sync when edited in-sheet).
  final String? textOverride;

  /// Optional callback invoked on tap with the current loaded note text.
  final ValueChanged<String>? onOpenEditor;

  const PrivateNoteField({
    super.key,
    required this.id,
    required this.category,
    this.store,
    this.textOverride,
    this.onOpenEditor,
  });

  @override
  State<PrivateNoteField> createState() => _PrivateNoteFieldState();
}

class _PrivateNoteFieldState extends State<PrivateNoteField> {
  String _text = '';
  bool _loaded = false;

  PrivateNotesStore get _store => widget.store ?? PrivateNotesStore.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PrivateNoteField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.category != widget.category) {
      _loaded = false;
      _text = '';
      _load();
    } else if (widget.textOverride != null && widget.textOverride != _text) {
      _text = widget.textOverride!;
      _loaded = true;
    }
  }

  Future<void> _load() async {
    final note = await _store.read(widget.id, widget.category);
    if (!mounted) return;
    setState(() {
      _text = widget.textOverride ?? note ?? '';
      _loaded = true;
    });
  }

  Future<void> _handleTap() async {
    if (!_loaded) return;
    final openInSheet = widget.onOpenEditor;
    if (openInSheet != null) {
      openInSheet(_text);
      return;
    }
    final edited = await showTextEditor(
      context,
      title: S.current.Private_Note,
      initial: _text,
      multiline: true,
      hint: S.current.Private_Note_Hint,
    );
    if (!mounted || edited == null || edited == _text) return;
    setState(() => _text = edited);
    await _store.write(widget.id, widget.category, edited);
  }

  @override
  Widget build(BuildContext context) {
    return EditNoteCard(
      key: const ValueKey('edit-private-note'),
      icon: Icons.lock_outline,
      emptyTitle: S.current.Qer_Add_Private_Note,
      emptySubtitle: S.current.Private_Note_Local_Only,
      populatedCaption: S.current.Private_Note,
      text: widget.textOverride ?? _text,
      enabled: _loaded,
      onTap: _handleTap,
    );
  }
}
