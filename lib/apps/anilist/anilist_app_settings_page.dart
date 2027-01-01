import 'package:flutter/material.dart';
import 'package:mywatchlist/pages/Anilist/anilist_home_settings_page.dart' show openAnilistHomeSettings;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/apps/anilist/anilist_preferences_page.dart';
import 'package:mywatchlist/apps/anilist/anilist_settings_search_screen.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_settings_page.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart' show SettingsSliverHeader;
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/user_anilist_v2.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/avatar_widget.dart';

/// The settings of the AniList app, laid out like MyAnimeList's settings hub: groups of tiles,
/// each opening one page, and a search in the header.
///
/// Account (switch account), On AniList (the account settings saved on anilist.co: account,
/// lists, notifications), AniList (the app's own preferences), then the pages of MyWatchList as
/// a whole (theme, language, notifications, list, backup, storage, about). MyAnimeList's own
/// pages are not here.
class AnilistAppSettingsPage extends StatelessWidget {
  const AnilistAppSettingsPage({super.key});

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

  /// The account settings pages saved on AniList, in hub order.
  static const List<AnilistSettingsPart> anilistParts = AnilistSettingsPart.values;

  static String _appearanceTitle() => S.current.Settings_Section_Appearance;
  static String _contentTitle() => S.current.Settings_Section_Content;
  static String _dataTitle() => S.current.Settings_Section_Data;
  static String _infoTitle() => S.current.Settings_Section_Info;

  static String partDescription(AnilistSettingsPart part) => switch (part) {
        AnilistSettingsPart.account => S.current.Alsh_Account_Settings_Desc,
        AnilistSettingsPart.lists => S.current.Alsh_List_Settings_Desc,
        AnilistSettingsPart.notifications => S.current.Alsh_Notif_Settings_Desc,
      };

  static IconData partIcon(AnilistSettingsPart part) => switch (part) {
        AnilistSettingsPart.account => Icons.manage_accounts_outlined,
        AnilistSettingsPart.lists => Icons.format_list_bulleted_rounded,
        AnilistSettingsPart.notifications => Icons.notifications_outlined,
      };

  static Future<void> openPart(BuildContext context, AnilistSettingsPart part) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => AnilistSettingsPage(part: part)),
      );

  static Future<void> openPreferences(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const AnilistPreferencesPage()),
      );

  static Future<void> openHomeSettings(BuildContext context) => openAnilistHomeSettings(context);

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
            title: s.Ala_Settings_Title,
            actions: [
              IconButton(
                key: const ValueKey('anilist-settings-search'),
                icon: const Icon(Icons.search_rounded),
                tooltip: s.Search,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const AnilistSettingsSearchScreen()),
                ),
              ),
            ],
          ),
          SliverToBoxAdapter(child: AnilistSettingsHeader(s.Settings_Section_Account)),
          SliverToBoxAdapter(
            // The name follows a new sign-in from "Manage accounts".
            child: ListenableBuilder(
              listenable: UserAnilistV2.instance,
              builder: (context, _) => AnilistSettingsTile(
                key: const ValueKey('anilist-account'),
                leading: AvatarWidget(url: image, isNetworkImage: image != null, height: 40, width: 40),
                title: UserAnilistV2.instance.username ?? 'AniList',
                subtitle: s.Ala_Settings_Account,
                onTap: () => AppRoutes.openManageAccounts(context),
              ),
            ),
          ),
          SliverToBoxAdapter(child: AnilistSettingsHeader(s.Alsh_Sec_On_Anilist)),
          SliverToBoxAdapter(
            child: Column(
              children: [
                for (final part in anilistParts)
                  AnilistSettingsTile(
                    key: ValueKey('anilist-settings-${part.name}'),
                    icon: partIcon(part),
                    title: AnilistSettingsPage.titleOf(part),
                    subtitle: partDescription(part),
                    onTap: () => openPart(context, part),
                  ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: AnilistSettingsHeader('AniList')),
          SliverToBoxAdapter(
            child: Column(
              children: [
                AnilistSettingsTile(
                    key: const ValueKey('anilist-home-settings'),
                    icon: Icons.dashboard_customize_outlined,
                    title: s.Hw_Set_Title,
                    subtitle: s.Skh_Settings_Desc,
                    onTap: () => openHomeSettings(context),
                  ),
                AnilistSettingsTile(
                  key: const ValueKey('anilist-preferences'),
                  icon: Icons.tune,
                  title: s.Alsh_Prefs_Title,
                  subtitle: s.Alsh_Prefs_Desc,
                  onTap: () => openPreferences(context),
                ),
              ],
            ),
          ),
          for (final (title, sections) in appGroups) ...[
            SliverToBoxAdapter(child: AnilistSettingsHeader(title())),
            SliverToBoxAdapter(
              child: Column(
                children: [
                  for (final section in sections)
                    AnilistSettingsTile(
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
class AnilistSettingsHeader extends StatelessWidget {
  final String title;
  const AnilistSettingsHeader(this.title, {super.key});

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
class AnilistSettingsTile extends StatelessWidget {
  final IconData? icon;
  final Widget? leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const AnilistSettingsTile({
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
