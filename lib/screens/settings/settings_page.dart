import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart' show TrackerScopeChip;
import 'package:mywatchlist/services/api/jikan_source.dart';
import 'package:mywatchlist/user/trackers/models/tracker_model.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/user/user_preference.dart';
import 'package:mywatchlist/utils/app_routes.dart';

/// Settings hub: one tile per [SettingsSection], distinguishing tracker-scoped pages for
/// the active tracker from app-wide settings (DAL `SettingsPage`).
///
/// Every tile opens its page through [AppRoutes.settingsPageFor]; pages not built yet are
/// "coming soon" stubs owned by their feature unit.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

const List<SettingsSection> _trackerScopedSections = [
  SettingsSection.homePage,
  SettingsSection.sidebar,
  SettingsSection.userPreferences,
  SettingsSection.listPreferences,
  SettingsSection.animeManga,
  SettingsSection.dub,
];

class _SettingsPageState extends State<SettingsPage> {
  bool _crossTrackerEnabled = true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPrefs());
  }

  Future<void> _loadPrefs() async {
    final enabled = await UserPreference().getCrossTrackerEnabled();
    if (mounted) setState(() => _crossTrackerEnabled = enabled);
  }

  Future<void> _setCrossTracker(bool value) async {
    setState(() => _crossTrackerEnabled = value);
    await UserPreference().setCrossTrackerEnabled(value);
  }

  List<_SettingsHubGroup> _buildGroups(TrackerInfo? tracker) {
    final s = S.current;
    final appWideBadge = tracker == null ? null : s.Ppt_App_Wide_Badge;
    return [
      _SettingsHubGroup(
        title: s.Settings_Section_Account,
        badge: appWideBadge,
        sections: const [SettingsSection.accounts],
      ),
      _SettingsHubGroup(
        title: s.Settings_Section_Appearance,
        badge: appWideBadge,
        sections: const [
          SettingsSection.theme,
          SettingsSection.language,
        ],
      ),
      _SettingsHubGroup(
        title: tracker != null
            ? s.Ppt_Settings_For(tracker.name)
            : s.Settings_Section_Content,
        subtitle: tracker != null ? s.Ppt_Hub_Tracker_Desc(tracker.name) : null,
        badge: tracker?.name,
        emphasizedBadge: tracker != null,
        sections: _trackerScopedSections,
      ),
      _SettingsHubGroup(
        title: s.Ppt_Hub_App_Wide_Section,
        badge: appWideBadge,
        sections: const [SettingsSection.notifications],
      ),
      _SettingsHubGroup(
        title: s.Settings_Section_Data,
        badge: appWideBadge,
        includeCrossTrackerSwitch: true,
        sections: const [
          SettingsSection.downloads,
          SettingsSection.backup,
          SettingsSection.storage,
          SettingsSection.dataSources,
        ],
      ),
      _SettingsHubGroup(
        title: s.Settings_Section_Info,
        badge: appWideBadge,
        sections: const [SettingsSection.about],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final theme = Theme.of(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: UserManager.instance,
        builder: (context, _) {
          final tracker = TrackerInfo.of(UserManager.instance.currentTracker);
          final groups = _buildGroups(tracker);
          return CustomScrollView(
            slivers: [
              SliverAppBar.large(title: Text(S.current.Settings)),
              for (final group in groups) ...[
                SliverToBoxAdapter(
                  child: _SectionHeader(
                    group.title,
                    subtitle: group.subtitle,
                    badge: group.badge,
                    emphasizedBadge: group.emphasizedBadge,
                  ),
                ),
                SliverToBoxAdapter(
                  child: _SettingsGroup(
                    children: [
                      if (group.includeCrossTrackerSwitch)
                        _SettingsTile(
                          icon: Icons.sync,
                          title: S.current.Settings_Cross_Sync,
                          subtitle: S.current.Settings_Cross_Sync_Desc,
                          onTap: () => unawaited(_setCrossTracker(!_crossTrackerEnabled)),
                          trailing: Switch(
                            value: _crossTrackerEnabled,
                            onChanged: (v) => unawaited(_setCrossTracker(v)),
                          ),
                        ),
                      for (final section in group.sections)
                        if (section == SettingsSection.dataSources)
                          // The line shows the live source and the mute date.
                          ListenableBuilder(
                            listenable: JikanSource.instance,
                            builder: (context, _) => _sectionTile(context, section),
                          )
                        else
                          _sectionTile(context, section),
                    ],
                  ),
                ),
              ],
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 40),
                  child: Text(
                    S.current.Dss_Made_With_Flutter,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SettingsHubGroup {
  final String title;
  final String? subtitle;
  final String? badge;
  final bool emphasizedBadge;
  final bool includeCrossTrackerSwitch;
  final List<SettingsSection> sections;

  const _SettingsHubGroup({
    required this.title,
    this.subtitle,
    this.badge,
    this.emphasizedBadge = false,
    this.includeCrossTrackerSwitch = false,
    required this.sections,
  });
}

Widget _sectionTile(BuildContext context, SettingsSection section) => _SettingsTile(
      icon: section.icon,
      title: section.title,
      subtitle: section.description,
      onTap: () => unawaited(AppRoutes.openSettingsPage(context, section)),
    );

class _SectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? badge;
  final bool emphasizedBadge;

  const _SectionHeader(
    this.title, {
    this.subtitle,
    this.badge,
    this.emphasizedBadge = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(28, 20, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (badge != null)
                TrackerScopeChip(label: badge!, emphasized: emphasizedBadge),
            ],
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                subtitle!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Rounded surface holding the tiles of one group, separated by inset dividers.
class _SettingsGroup extends StatelessWidget {
  final List<Widget> children;
  const _SettingsGroup({required this.children});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  indent: 72,
                  color: colors.outlineVariant.withValues(alpha: 0.5),
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, size: 22, color: colors.onPrimaryContainer),
      ),
      title: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
      ),
      trailing: trailing ??
          Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
    );
  }
}
