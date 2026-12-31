import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/data/services/api/jikan_source.dart';
import 'package:mywatchlist/data/services/frames/avatar_frames.dart';
import 'package:mywatchlist/data/services/user/accounts/account_bloc.dart';
import 'package:mywatchlist/data/services/user/accounts/active_tracker_session.dart';
import 'package:mywatchlist/data/services/user/trackers/models/tracker_model.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType, showToast;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:mywatchlist/ui/core/utils/web_launcher.dart' show launchWebView;
import 'package:mywatchlist/ui/features/settings/views/prefs/pref_widgets.dart';

/// Unified Settings hub (Catalogue.moe model): **one identical Settings screen**
/// regardless of which connected tracker is chosen as Main List.
///
/// Tracker connections, Main List selection, auto-sync mirroring, and
/// per-tracker source preferences live inside **Sources & Connections**
/// (`SettingsSection.accounts` → `ManageAccountsPage`).
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, this.trackerOverride});

  /// Optional override for tests that pump [SettingsPage] without an [AccountBloc].
  final AccountType? trackerOverride;

  /// Canonical settings sections shared across the unified app.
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
        SettingsSection.backup,
        SettingsSection.storage,
        SettingsSection.dataSources,
      ],
    ),
    (_infoTitle, [SettingsSection.about]),
  ];

  /// All [SettingsSection] tiles displayed in the unified hub.
  @visibleForTesting
  static List<SettingsSection> sectionsFor(AccountType tracker) => [
        for (final (_, sections) in _groups) ...sections,
      ];

  static AccountType _resolveTracker(BuildContext context, AccountType? override) {
    if (override != null) return override;
    try {
      final state = context.watch<AccountBloc>().state;
      if (state is AccountLoaded) return state.selectedAccountType;
    } catch (_) {}
    return ActiveTrackerSession.current.active;
  }

  static String _sourcesSubtitle(AccountType mainTracker) {
    final connected = UserManager.instance.authenticatedTrackers
        .where((t) => t != AccountType.none)
        .toList();
    if (mainTracker == AccountType.none && connected.isEmpty) {
      return SettingsSection.accounts.description;
    }
    final mainName = TrackerInfo.of(mainTracker)?.name ?? mainTracker.name;
    final others = connected
        .where((t) => t != mainTracker)
        .map((t) => TrackerInfo.of(t)?.name ?? t.name)
        .toList();
    if (others.isEmpty) return 'Main list: $mainName';
    return 'Main list: $mainName · Connected: ${others.join(', ')}';
  }

  static String _accountTitle() => S.current.Settings_Section_Account;
  static String _appearanceTitle() => S.current.Settings_Section_Appearance;
  static String _contentTitle() => S.current.Settings_Section_Content;
  static String _dataTitle() => S.current.Settings_Section_Data;
  static String _infoTitle() => S.current.Settings_Section_Info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mainTracker = _resolveTracker(context, trackerOverride);
    final showFrameStore =
        UserManager.instance.isAuthenticated(AccountType.myanimelist) ||
            mainTracker == AccountType.myanimelist ||
            mainTracker == AccountType.none;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SettingsSliverHeader(title: S.current.Settings),
          for (final (title, sections) in _groups) ...[
            SliverToBoxAdapter(child: _SectionHeader(title())),
            SliverToBoxAdapter(
              child: _SettingsGroup(
                children: [
                  if (showFrameStore && sections.first == SettingsSection.about)
                    _SettingsTile(
                      icon: Icons.storefront_rounded,
                      title: S.current.Afr_Get_Frame,
                      subtitle: S.current.Afr_Get_Frame_Desc,
                      onTap: () => openFrameStore(),
                    ),
                  for (final section in sections)
                    if (section == SettingsSection.accounts)
                      ListenableBuilder(
                        listenable: UserManager.instance,
                        builder: (context, _) => _SettingsTile(
                          icon: section.icon,
                          title: section.title,
                          subtitle: _sourcesSubtitle(mainTracker),
                          onTap: () => AppRoutes.openSettingsPage(context, section),
                        ),
                      )
                    else if (section == SettingsSection.dataSources)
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
