import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/common/select/select.dart';

/// Settings page "Downloads": where saved pictures go. Android 10+ writes them through
/// MediaStore, which needs no storage permission but only reaches the shared folders, so
/// the choice is the gallery (`Pictures/<folder>`) or the Downloads folder
/// (`Download/<folder>`), with the folder name.
class DownloadSettings extends StatelessWidget {
  const DownloadSettings({super.key});

  /// Letters (any script), digits, spaces, `-` and `_`; MediaStore drops anything else.
  static final RegExp _validFolder = RegExp(r'^[\p{L}\p{N} _-]+$', unicode: true);

  static bool isValidFolder(String value) => _validFolder.hasMatch(value.trim());

  static String pathOf(DownloadLocation location, String folder) {
    final name = folder.trim().isEmpty ? defaultDownloadFolder : folder.trim();
    return switch (location) {
      DownloadLocation.pictures => 'Pictures/$name',
      DownloadLocation.downloads => 'Download/$name',
    };
  }

  static void _reset(PreferencesBloc bloc) {
    const d = GeneralPreferences();
    bloc.add(GeneralPreferencesChanged((p) => p.copyWith(
          downloadLocation: d.downloadLocation,
          downloadFolder: d.downloadFolder,
        )));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final location = context.select((PreferencesBloc b) => b.state.general.downloadLocation);
    final folder = context.select((PreferencesBloc b) => b.state.general.downloadFolder);
    return PrefsPage(
      title: s.Dls_Title,
      onReset: _reset,
      children: [
        PrefGroup(
          title: s.Dls_Section_Location,
          description: s.Dls_Folder_Path(pathOf(location, folder)),
          children: [
            PrefSelectTile<DownloadLocation>(
              icon: Icons.folder_outlined,
              title: s.Dls_Save_To,
              subtitle: s.Dls_Save_To_Desc,
              options: [
                SelectOption(DownloadLocation.pictures, s.Dls_Location_Pictures),
                SelectOption(DownloadLocation.downloads, s.Dls_Location_Downloads),
              ],
              read: (p) => p.general.downloadLocation,
              toEvent: (v) => GeneralPreferencesChanged((p) => p.copyWith(downloadLocation: v)),
            ),
            _FolderTile(folder: folder),
          ],
        ),
      ],
    );
  }
}

class _FolderTile extends StatelessWidget {
  final String folder;
  const _FolderTile({required this.folder});

  Future<void> _edit(BuildContext context) async {
    final bloc = context.read<PreferencesBloc>();
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => _FolderDialog(initial: folder),
    );
    if (picked == null) return;
    final value = picked.trim().isEmpty ? defaultDownloadFolder : picked.trim();
    if (value != folder) {
      bloc.add(GeneralPreferencesChanged((p) => p.copyWith(downloadFolder: value)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
      leading: const PrefIcon(Icons.drive_file_rename_outline),
      title: Text(S.current.Dls_Folder),
      trailing: Text(
        folder,
        style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
      ),
      onTap: () => _edit(context),
    );
  }
}

class _FolderDialog extends StatefulWidget {
  final String initial;
  const _FolderDialog({required this.initial});

  @override
  State<_FolderDialog> createState() => _FolderDialogState();
}

class _FolderDialogState extends State<_FolderDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);
  bool _valid = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text;
    if (text.trim().isNotEmpty && !DownloadSettings.isValidFolder(text)) {
      setState(() => _valid = false);
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    return AlertDialog(
      title: Text(s.Dls_Folder),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 40,
        decoration: InputDecoration(
          hintText: defaultDownloadFolder,
          errorText: _valid ? null : s.Dls_Folder_Invalid,
        ),
        onChanged: (_) {
          if (!_valid) setState(() => _valid = true);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(MaterialLocalizations.of(context).okButtonLabel),
        ),
      ],
    );
  }
}
