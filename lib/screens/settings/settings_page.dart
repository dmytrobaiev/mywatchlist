import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType, showToast;
import 'package:mywatchlist/services/frames/avatar_frames.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show launchWebView;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/jikan_source.dart';
import 'package:mywatchlist/user/user_preference.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart';
import 'package:mywatchlist/utils/app_routes.dart';

/// Settings hub: one tile per [SettingsSection], grouped by theme (DAL `SettingsPage`).
///
/// Every tile opens its page through [AppRoutes.settingsPageFor]; pages not built yet are
/// "coming soon" stubs owned by their feature unit.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

/// Groups of the hub, in display order.
const List<(String Function(), List<SettingsSection>)> _groups = [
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

String _accountTitle() => S.current.Settings_Section_Account;
String _appearanceTitle() => S.current.Settings_Section_Appearance;
String _contentTitle() => S.current.Settings_Section_Content;
String _dataTitle() => S.current.Settings_Section_Data;
String _infoTitle() => S.current.Settings_Section_Info;

class _SettingsPageState extends State<SettingsPage> {
  bool _crossTrackerEnabled = true;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final enabled = await UserPreference().getCrossTrackerEnabled();
    if (mounted) setState(() => _crossTrackerEnabled = enabled);
  }

  Future<void> _setCrossTracker(bool value) async {
    setState(() => _crossTrackerEnabled = value);
    await UserPreference().setCrossTrackerEnabled(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SettingsSliverHeader(title: S.current.Settings),
          for (final (title, sections) in _groups) ...[
            SliverToBoxAdapter(child: _SectionHeader(title())),
            SliverToBoxAdapter(
              child: _SettingsGroup(
                children: [
                  if (sections.first == SettingsSection.downloads)
                    _SettingsTile(
                      icon: Icons.sync,
                      title: S.current.Settings_Cross_Sync,
                      subtitle: S.current.Settings_Cross_Sync_Desc,
                      onTap: () => _setCrossTracker(!_crossTrackerEnabled),
                      trailing: Switch(
                        value: _crossTrackerEnabled,
                        onChanged: _setCrossTracker,
                      ),
                    ),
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
      trailing: trailing ??
          Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
    );
  }
}
