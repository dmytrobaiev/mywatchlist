import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/common/app_popup_menu.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/select/select.dart';

// Building blocks of the settings pages: a large-title scaffold with a "restore defaults"
// menu, groups of rows, and tiles that read one field of the preferences contract and write
// it back through its group event (UI only, no storage).

/// The settings header: a tall collapsing bar with the title
/// centred, pinned once collapsed.
class SettingsSliverHeader extends StatelessWidget {
  final String title;
  final List<Widget>? actions;

  const SettingsSliverHeader({super.key, required this.title, this.actions});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SliverAppBar(
      pinned: true,
      expandedHeight: 160,
      actions: actions,
      flexibleSpace: FlexibleSpaceBar(
        centerTitle: true,
        titlePadding: const EdgeInsetsDirectional.only(start: 56, end: 56, bottom: 16),
        title: Text(
          title,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge,
        ),
      ),
    );
  }
}

/// Settings page: large collapsing title, a lazy list of [children] and a menu to restore
/// the defaults of the page ([onReset] receives the bloc to dispatch its events on).
class PrefsPage extends StatelessWidget {
  final String title;
  final List<Widget> children;

  /// Slivers shown after [children] (a reorderable list, for instance).
  final List<Widget> trailingSlivers;
  final void Function(PreferencesBloc bloc) onReset;

  /// The page edits tracker settings: a line under the title names the tracker.
  final bool trackerScoped;

  const PrefsPage({
    super.key,
    required this.title,
    required this.children,
    this.trailingSlivers = const [],
    required this.onReset,
    this.trackerScoped = false,
  });

  Future<void> _confirmReset(BuildContext context) async {
    final bloc = context.read<PreferencesBloc>();
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.restart_alt_rounded),
        title: Text(S.current.Prefs_Reset_Title),
        content: Text(S.current.Prefs_Reset_Body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(S.current.Prefs_Cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(S.current.Prefs_Reset_Confirm),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    onReset(bloc);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(S.current.Prefs_Reset_Done)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SettingsSliverHeader(
            title: title,
            actions: [
              AppPopupMenu<void>(
                tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                itemBuilder: (_) => [
                  AppMenuItem<void>(
                    value: null,
                    icon: Icons.restart_alt_rounded,
                    label: S.current.Prefs_Reset_Menu,
                    onTap: () => _confirmReset(context),
                  ),
                ],
              ),
            ],
          ),
          if (trackerScoped)
            if (context.select((PreferencesBloc b) => b.tracker) case final tracker when tracker != AccountType.none)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Row(
                    children: [
                      Icon(Icons.account_circle_outlined, size: 18, color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          S.current.Ppt_For_Tracker(AppRoutes.trackerLabel(tracker)),
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          SliverList.list(children: children),
          ...trailingSlivers,
          SliverToBoxAdapter(
            child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom),
          ),
        ],
      ),
    );
  }
}

/// A titled run of tiles.
class PrefGroup extends StatelessWidget {
  final String title;
  final String? description;
  final List<Widget> children;

  const PrefGroup({super.key, required this.title, this.description, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 16, 4),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.labelLarge
                  ?.copyWith(color: colors.primary, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        if (description != null)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 16, 4),
            child: Text(
              description!,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
        // Plain rows, no card around them.
        ...children,
      ],
    );
  }
}

/// The icon of a settings tile.
class PrefIcon extends StatelessWidget {
  final IconData icon;
  const PrefIcon(this.icon, {super.key});

  @override
  Widget build(BuildContext context) {
    return Icon(icon);
  }
}

/// The subtitle of a preference tile; when [malOnly] and the active tracker is not
/// MyAnimeList, a visible note says the option has no effect there (the options read MAL
/// data or MAL list fields). Follows the active tracker, no provider needed.
class PrefSubtitle extends StatelessWidget {
  final String? text;
  final bool malOnly;

  const PrefSubtitle({super.key, this.text, this.malOnly = false});

  /// Whether the note applies to [tracker].
  static bool noteApplies(AccountType tracker) =>
      tracker != AccountType.myanimelist && tracker != AccountType.none;

  @override
  Widget build(BuildContext context) {
    final body = text == null ? null : Text(text!);
    if (!malOnly) return body ?? const SizedBox.shrink();
    return ListenableBuilder(
      listenable: UserManager.instance,
      builder: (context, _) {
        final tracker = UserManager.instance.currentTracker;
        if (!noteApplies(tracker)) return body ?? const SizedBox.shrink();
        final theme = Theme.of(context);
        final color = theme.colorScheme.tertiary;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (body != null) body,
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, size: 14, color: color),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      S.current.Tw_Mal_Only_Note(AppRoutes.trackerLabel(tracker)),
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: color, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

const EdgeInsetsGeometry _tilePadding = EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4);

/// Switch bound to one boolean of the contract. Only this tile rebuilds when it changes.
class PrefSwitchTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool Function(AppPreferences prefs) read;
  final PreferencesEvent Function(bool value) toEvent;

  /// The option only applies to MyAnimeList: a note shows on the other trackers.
  final bool malOnly;

  const PrefSwitchTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.read,
    required this.toEvent,
    this.malOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final value = context.select((PreferencesBloc b) => read(b.state));
    return SwitchListTile(
      contentPadding: _tilePadding,
      secondary: PrefIcon(icon),
      title: Text(title),
      subtitle: subtitle == null && !malOnly
          ? null
          : PrefSubtitle(text: subtitle, malOnly: malOnly),
      isThreeLine: malOnly || (subtitle?.length ?? 0) > 70,
      value: value,
      onChanged: (next) => context.read<PreferencesBloc>().add(toEvent(next)),
    );
  }
}

/// Row that opens the shared select sheet for one value of the contract and shows the
/// current choice on its right.
class PrefSelectTile<T> extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final List<SelectOption<T>> options;
  final T Function(AppPreferences prefs) read;
  final PreferencesEvent Function(T value) toEvent;

  /// Label shown when the stored value is not among [options].
  final String? fallbackLabel;

  /// The option only applies to MyAnimeList: a note shows on the other trackers.
  final bool malOnly;

  const PrefSelectTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.options,
    required this.read,
    required this.toEvent,
    this.fallbackLabel,
    this.malOnly = false,
  });

  Future<void> _open(BuildContext context, T selected) async {
    final bloc = context.read<PreferencesBloc>();
    final picked =
        await showSelectSheet<T>(context, options: options, selected: selected, title: title);
    if (picked != null && picked != selected) bloc.add(toEvent(picked));
  }

  @override
  Widget build(BuildContext context) {
    final selected = context.select((PreferencesBloc b) => read(b.state));
    final theme = Theme.of(context);
    final label = labelOf(options, selected) ?? fallbackLabel ?? '';
    return ListTile(
      contentPadding: _tilePadding,
      leading: PrefIcon(icon),
      title: Text(title),
      subtitle: subtitle == null && !malOnly
          ? null
          : PrefSubtitle(text: subtitle, malOnly: malOnly),
      isThreeLine: malOnly || (subtitle?.length ?? 0) > 70,
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 132),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
              ),
            ),
            Icon(Icons.arrow_drop_down, color: theme.colorScheme.primary),
          ],
        ),
      ),
      onTap: () => _open(context, selected),
    );
  }
}

/// MAL list statuses with their translated names, for the pickers of the pages.
abstract final class PrefStatusLabels {
  static String of(String status) {
    final s = S.current;
    return switch (status) {
      'watching' => s.Prefs_Status_Watching,
      'reading' => s.Prefs_Status_Reading,
      'completed' => s.Prefs_Status_Completed,
      'on_hold' => s.Prefs_Status_On_Hold,
      'dropped' => s.Prefs_Status_Dropped,
      'plan_to_watch' => s.Prefs_Status_Plan_Watch,
      'plan_to_read' => s.Prefs_Status_Plan_Read,
      'all' => s.Prefs_Status_All,
      _ => status,
    };
  }

  static List<SelectOption<String>> options(Iterable<String> statuses) =>
      [for (final status in statuses) SelectOption(status, of(status))];

  static const List<String> animeAdd = [
    'watching',
    'completed',
    'on_hold',
    'dropped',
    'plan_to_watch',
  ];
  static const List<String> mangaAdd = [
    'reading',
    'completed',
    'on_hold',
    'dropped',
    'plan_to_read',
  ];
}

/// Page scaffold of About, Backup and Storage: large collapsing title and a lazy list.
class SettingsScaffold extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const SettingsScaffold({super.key, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SettingsSliverHeader(title: title),
          SliverList.list(children: children),
          SliverToBoxAdapter(
            child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom),
          ),
        ],
      ),
    );
  }
}

/// One row of a [PrefGroup]: icon, title, optional subtitle and trailing widget.
/// A null [onTap] shows the row disabled. [danger] tints the icon with the danger role.
class SettingsActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;

  const SettingsActionTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final role = AppColors.of(context).danger;
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
      enabled: onTap != null,
      leading: danger ? Icon(icon, color: role.color) : PrefIcon(icon),
      title: Text(title, style: danger ? TextStyle(color: role.color) : null),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: trailing ??
          (onTap == null
              ? null
              : Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant)),
      onTap: onTap,
    );
  }
}
