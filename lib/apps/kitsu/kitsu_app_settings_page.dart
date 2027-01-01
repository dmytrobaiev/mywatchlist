import 'package:flutter/material.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_home_settings_page.dart' show openKitsuHomeSettings;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_account_settings_page.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_preferences_page.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_settings_search_screen.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart' show SettingsSliverHeader;
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show launchWebView;
import 'package:mywatchlist/widgets/Kitsu/settings/kitsu_settings_tiles.dart';
import 'package:mywatchlist/widgets/common/avatar_widget.dart';

/// The settings of the Kitsu app, laid out like MyAnimeList's settings hub: groups of tiles,
/// each opening one page, and a search in the header.
///
/// Account (switch account), On Kitsu (the account settings saved on Kitsu: titles, ratings
/// and adult content, notifications, and the rest on kitsu.app), Kitsu (the app's own
/// preferences), then the pages of MyWatchList as a whole (theme, language, notifications,
/// list, backup, storage, about). MyAnimeList's own pages are not here.
class KitsuAppSettingsPage extends StatelessWidget {
  const KitsuAppSettingsPage({super.key});

  static const String kitsuSettingsUrl = 'https://kitsu.app/settings';

  /// Shows the Kitsu home settings tile (the Kitsu home has its own layout).
  static const bool showHomeSettings = true;

  /// The MyWatchList pages that apply whatever the tracker, grouped as on MyAnimeList's hub.
  static const List<(String Function(), List<SettingsSection>)> appGroups = [
    (_appearanceTitle, [SettingsSection.theme, SettingsSection.language]),
    (
      _contentTitle,
      [SettingsSection.notifications, SettingsSection.listPreferences],
    ),
    (_dataTitle, [SettingsSection.backup, SettingsSection.storage]),
    (_infoTitle, [SettingsSection.about]),
  ];

  /// Every MyWatchList page of [appGroups], in display order.
  static final List<SettingsSection> appSections = [
    for (final (_, sections) in appGroups) ...sections,
  ];

  /// The account settings pages saved on Kitsu, in hub order.
  static const List<KitsuSettingsPart> kitsuParts = KitsuSettingsPart.values;

  static String _appearanceTitle() => S.current.Settings_Section_Appearance;
  static String _contentTitle() => S.current.Settings_Section_Content;
  static String _dataTitle() => S.current.Settings_Section_Data;
  static String _infoTitle() => S.current.Settings_Section_Info;

  static String partDescription(KitsuSettingsPart part) => switch (part) {
        KitsuSettingsPart.account => S.current.Ksh_Account_Settings_Desc,
        KitsuSettingsPart.notifications => S.current.Ksh_Notif_Settings_Desc,
      };

  static IconData partIcon(KitsuSettingsPart part) => switch (part) {
        KitsuSettingsPart.account => Icons.manage_accounts_outlined,
        KitsuSettingsPart.notifications => Icons.notifications_outlined,
      };

  static Future<void> openPart(BuildContext context, KitsuSettingsPart part) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => KitsuAccountSettingsPage(part: part)),
      );

  static Future<void> openPreferences(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const KitsuPreferencesPage()),
      );

  static Future<void> openHomeSettings(BuildContext context) => openKitsuHomeSettings(context);

  static Future<void> openOnKitsu(BuildContext context) => launchWebView(kitsuSettingsUrl, context: context);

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
            title: s.Kta_Settings_Title,
            actions: [
              IconButton(
                key: const ValueKey('kitsu-settings-search'),
                icon: const Icon(Icons.search_rounded),
                tooltip: s.Search,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const KitsuSettingsSearchScreen()),
                ),
              ),
            ],
          ),
          SliverToBoxAdapter(child: KitsuSettingsHeader(s.Settings_Section_Account)),
          SliverToBoxAdapter(
            // The name follows a new sign-in from "Manage accounts".
            child: ListenableBuilder(
              listenable: UserKitsuV2.instance,
              builder: (context, _) => KitsuSettingsTile(
                key: const ValueKey('kitsu-account'),
                leading: AvatarWidget(url: image, isNetworkImage: image != null, height: 40, width: 40),
                title: UserKitsuV2.instance.username ?? 'Kitsu',
                subtitle: s.Kta_Settings_Account,
                onTap: () => AppRoutes.openManageAccounts(context),
              ),
            ),
          ),
          SliverToBoxAdapter(child: KitsuSettingsHeader(s.Ksh_Sec_On_Kitsu)),
          SliverToBoxAdapter(
            child: Column(
              children: [
                for (final part in kitsuParts)
                  KitsuSettingsTile(
                    key: ValueKey('kitsu-settings-${part.name}'),
                    icon: partIcon(part),
                    title: KitsuAccountSettingsPage.titleOf(part),
                    subtitle: partDescription(part),
                    onTap: () => openPart(context, part),
                  ),
                // Profile, privacy, blocks, linked accounts: the API has no call for them.
                KitsuSettingsTile(
                  key: const ValueKey('kitsu-settings-web'),
                  icon: Icons.open_in_new_rounded,
                  title: s.Kta_Settings_On_Kitsu,
                  subtitle: s.Kta_Settings_On_Kitsu_Desc,
                  onTap: () => openOnKitsu(context),
                ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: KitsuSettingsHeader('Kitsu')),
          SliverToBoxAdapter(
            child: Column(
              children: [
                if (showHomeSettings)
                  KitsuSettingsTile(
                    key: const ValueKey('kitsu-home-settings'),
                    icon: Icons.dashboard_customize_outlined,
                    title: s.Hw_Set_Title,
                    subtitle: s.Skh_Settings_Desc,
                    onTap: () => openHomeSettings(context),
                  ),
                KitsuSettingsTile(
                  key: const ValueKey('kitsu-preferences'),
                  icon: Icons.tune,
                  title: s.Ksh_Prefs_Title,
                  subtitle: s.Ksh_Prefs_Desc,
                  onTap: () => openPreferences(context),
                ),
              ],
            ),
          ),
          for (final (title, sections) in appGroups) ...[
            SliverToBoxAdapter(child: KitsuSettingsHeader(title())),
            SliverToBoxAdapter(
              child: Column(
                children: [
                  for (final section in sections)
                    KitsuSettingsTile(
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
