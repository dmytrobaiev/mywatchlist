import 'package:flutter/material.dart';
import 'package:mywatchlist/screens/settings/settings_search_screen.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType, showToast;
import 'package:mywatchlist/services/frames/avatar_frames.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show launchWebView;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/jikan_source.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart';
import 'package:mywatchlist/utils/app_routes.dart';

/// Settings hub: one tile per [SettingsSection], grouped by theme (DAL `SettingsPage`).
///
/// Every tile opens its page through [AppRoutes.settingsPageFor]; pages not built yet are
/// "coming soon" stubs owned by their feature unit.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  /// Groups of the hub, in display order.
  static const List<(String Function(), List<SettingsSection>)> _groups = [
    (_accountTitle, [SettingsSection.accounts]),
    (
      _appearanceTitle,
      [SettingsSection.theme, SettingsSection.language, SettingsSection.homePage],
    ),
    (
      _contentTitle,
      [
        SettingsSection.userPreferences,
        SettingsSection.listPreferences,
        SettingsSection.animeManga,
        SettingsSection.dub,
        SettingsSection.notifications,
      ],
    ),
    (
      _dataTitle,
      [
        SettingsSection.downloads,
        SettingsSection.backup,
        SettingsSection.storage,
        SettingsSection.dataSources,
      ],
    ),
    (_infoTitle, [SettingsSection.about]),
  ];

  static String _accountTitle() => S.current.Settings_Section_Account;
  static String _appearanceTitle() => S.current.Settings_Section_Appearance;
  static String _contentTitle() => S.current.Settings_Section_Content;
  static String _dataTitle() => S.current.Settings_Section_Data;
  static String _infoTitle() => S.current.Settings_Section_Info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SettingsSliverHeader(
            title: S.current.Settings,
            actions: [
              IconButton(
                icon: const Icon(Icons.search_rounded),
                tooltip: S.current.Search,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const SettingsSearchScreen()),
                ),
              ),
            ],
          ),
          for (final (title, sections) in _groups) ...[
            SliverToBoxAdapter(child: _SectionHeader(title())),
            SliverToBoxAdapter(
              child: _SettingsGroup(
                children: [
                  // The frame store opens in the browser, before About (frames are worn by MAL
                  // accounts).
                  if (sections.first == SettingsSection.about)
                    _SettingsTile(
                      icon: Icons.storefront_rounded,
                      title: S.current.Afr_Get_Frame,
                      subtitle: S.current.Afr_Get_Frame_Desc,
                      onTap: () => openFrameStore(),
                    ),
                  for (final section in sections)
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
      ),
    );
  }
}

/// Opens the frame store in the system browser (not an in-app tab), signed in for the MAL account.
Future<void> openFrameStore({AvatarFrames? frames}) async {
  if (!UserManager.instance.isAuthenticated(AccountType.myanimelist)) {
    showToast(S.current.Afr_Store_Sign_In);
    return;
  }
  final link = await (frames ?? AvatarFrames.instance).storeLink();
  final opened = link != null && await launchWebView(link.toString(), external: true);
  if (!opened) showToast(S.current.Afr_Store_Error);
}

Widget _sectionTile(BuildContext context, SettingsSection section) => _SettingsTile(
      icon: section.icon,
      title: section.title,
      subtitle: section.description,
      onTap: () => AppRoutes.openSettingsPage(context, section),
    );

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 16, 4),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// The tiles of one group, as plain rows (DailyAL's settings).
class _SettingsGroup extends StatelessWidget {
  final List<Widget> children;
  const _SettingsGroup({required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(children: children);
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
      leading: Icon(icon),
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
      trailing: Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
    );
  }
}
