import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/apps/simkl/simkl_preferences_page.dart';
import 'package:mywatchlist/apps/simkl/simkl_settings_search_screen.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/simkl_home_settings_page.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart' show SettingsSliverHeader;
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/avatar_widget.dart';

/// The settings of the Simkl app, laid out like MyAnimeList's settings hub: groups of tiles,
/// each opening one page, and a search in the header.
///
/// Account (switch account), Simkl (its home page, its own preferences), then the pages of
/// MyWatchList as a whole (theme, language, notifications, list, backup, storage, about).
/// MyAnimeList's own pages (its home layout, anime and manga pages, dubs, data sources) are
/// not here.
class SimklSettingsPage extends StatelessWidget {
  const SimklSettingsPage({super.key});

  /// The MyWatchList pages that apply whatever the tracker, grouped as on MyAnimeList's hub.
  static const List<(String Function(), List<SettingsSection>)> appGroups = [
    (_appearanceTitle, [SettingsSection.theme, SettingsSection.language]),
    (_contentTitle, [SettingsSection.notifications, SettingsSection.listPreferences]),
    (_dataTitle, [SettingsSection.backup, SettingsSection.storage]),
    (_infoTitle, [SettingsSection.about]),
  ];

  /// Every MyWatchList page of [appGroups], in display order.
  static final List<SettingsSection> appSections = [
    for (final (_, sections) in appGroups) ...sections,
  ];

  static String _appearanceTitle() => S.current.Settings_Section_Appearance;
  static String _contentTitle() => S.current.Settings_Section_Content;
  static String _dataTitle() => S.current.Settings_Section_Data;
  static String _infoTitle() => S.current.Settings_Section_Info;

  static Future<void> openHomeSettings(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const SimklHomeSettingsPage()),
      );

  static Future<void> openPreferences(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const SimklPreferencesPage()),
      );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final image = context.select<AccountBloc, String?>(
      (bloc) => bloc.state is AccountLoaded ? (bloc.state as AccountLoaded).profileImageUrl : null,
    );
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SettingsSliverHeader(
            title: s.Skm_Settings_Title,
            actions: [
              IconButton(
                key: const ValueKey('simkl-settings-search'),
                icon: const Icon(Icons.search_rounded),
                tooltip: s.Search,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const SimklSettingsSearchScreen()),
                ),
              ),
            ],
          ),
          SliverToBoxAdapter(child: SimklSettingsHeader(s.Settings_Section_Account)),
          SliverToBoxAdapter(
            // The name follows a new sign-in from "Manage accounts".
            child: ListenableBuilder(
              listenable: UserSimklV2.instance,
              builder: (context, _) => SimklSettingsTile(
                key: const ValueKey('simkl-account'),
                leading: AvatarWidget(url: image, isNetworkImage: image != null, height: 40, width: 40),
                title: UserSimklV2.instance.username ?? 'Simkl',
                subtitle: s.Skm_Settings_Account,
                onTap: () => AppRoutes.openManageAccounts(context),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SimklSettingsHeader('Simkl')),
          SliverToBoxAdapter(
            child: Column(
              children: [
                SimklSettingsTile(
                  key: const ValueKey('simkl-home-settings'),
                  icon: Icons.dashboard_customize_outlined,
                  title: s.Hw_Set_Title,
                  subtitle: s.Skh_Settings_Desc,
                  onTap: () => openHomeSettings(context),
                ),
                SimklSettingsTile(
                  key: const ValueKey('simkl-preferences'),
                  icon: Icons.tune,
                  title: s.Ssh_Prefs_Title,
                  subtitle: s.Ssh_Prefs_Desc,
                  onTap: () => openPreferences(context),
                ),
              ],
            ),
          ),
          for (final (title, sections) in appGroups) ...[
            SliverToBoxAdapter(child: SimklSettingsHeader(title())),
            SliverToBoxAdapter(
              child: Column(
                children: [
                  for (final section in sections)
                    SimklSettingsTile(
                      icon: section.icon,
                      title: section.title,
                      subtitle: section.description,
                      onTap: () => AppRoutes.openSettingsPage(context, section),
                    ),
                ],
              ),
            ),
          ],
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 24, 16, 40 + MediaQuery.paddingOf(context).bottom),
              child: Text(
                s.Dss_Made_With_Flutter,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The title of one group of the hub (MyAnimeList's hub header).
class SimklSettingsHeader extends StatelessWidget {
  final String title;
  const SimklSettingsHeader(this.title, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 16, 4),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// One tile of the hub: icon (or [leading]), bold title, two-line description, chevron
/// (MyAnimeList's hub tile).
class SimklSettingsTile extends StatelessWidget {
  final IconData? icon;
  final Widget? leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const SimklSettingsTile({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
  }) : assert(icon != null || leading != null);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
      leading: leading ?? Icon(icon),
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
