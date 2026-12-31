import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/data/services/api/SimKl/simkl_title_language.dart';
import 'package:mywatchlist/data/services/auth/simkl_auth_v2.dart';
import 'package:mywatchlist/data/services/tracker_sync_service.dart';
import 'package:mywatchlist/data/services/user/accounts/account_bloc.dart';
import 'package:mywatchlist/data/services/user/trackers/models/tracker_model.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/data/services/user/user_preference.dart';
import 'package:mywatchlist/data/services/user/user_simkl_v2.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:mywatchlist/ui/core/utils/web_launcher.dart' show launchWebView;
import 'package:mywatchlist/ui/core/widgets/common/tracker_add_status.dart';
import 'package:mywatchlist/ui/core/widgets/common/tracker_youtube_player.dart';
import 'package:mywatchlist/ui/features/auth/widgets/accounts_panel.dart';
import 'package:mywatchlist/ui/features/detail/widgets/simkl/simkl_catalogue.dart';
import 'package:mywatchlist/ui/features/library/views/anilist/anilist_settings_page.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_labels.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_queue_drawer.dart';
import 'package:mywatchlist/ui/features/settings/views/mal_session_settings.dart';

/// Catalogue.moe-style **Sources & Connections** hub (opened from Settings →
/// Sources & Connections / `AppRoutes.openManageAccounts`).
///
/// Trackers are connected side-by-side as data & sync sources rather than
/// separate apps:
/// - **Main List**: the connected tracker shown in Library and saved to first.
/// - **Secondary Sources**: receive automatic mirrored copies of each edit when
///   auto-sync is enabled.
/// - **Per-source settings**: native preferences for each connected tracker
///   (MAL session, AniList score format / custom lists, Kitsu web settings,
///   Simkl catalogue / title language) live right inside this hub.
class ManageAccountsPage extends StatefulWidget {
  const ManageAccountsPage({super.key});

  @override
  State<ManageAccountsPage> createState() => _ManageAccountsPageState();
}

class _ManageAccountsPageState extends State<ManageAccountsPage> {
  static const String _kitsuSettingsUrl = 'https://kitsu.app/settings';
  static const String _simklSettingsUrl = 'https://simkl.com/settings/';

  bool _crossTrackerEnabled = true;
  Map<AccountType, bool> _mirrorTargets = const <AccountType, bool>{};

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final enabled = await UserPreference().getCrossTrackerEnabled();
    final repo = EntryWriteQueueRepository.instanceOrNull;
    final active = UserManager.instance.currentTracker;
    final mirrors = repo != null && active != AccountType.none
        ? await repo.mirrorMapFor(active)
        : const <AccountType, bool>{};
    if (mounted) {
      setState(() {
        _crossTrackerEnabled = enabled;
        _mirrorTargets = mirrors;
      });
    }
  }

  Future<void> _setCrossTracker(bool value) async {
    setState(() => _crossTrackerEnabled = value);
    await UserPreference().setCrossTrackerEnabled(value);
  }

  Future<void> _setMirror(AccountType target, bool value) async {
    final active = UserManager.instance.currentTracker;
    final repo = EntryWriteQueueRepository.instanceOrNull;
    if (repo == null || active == AccountType.none) return;
    setState(() => _mirrorTargets = {..._mirrorTargets, target: value});
    await repo.setMirrorEnabled(active, target, value);
  }

  void _openSourceSettings(BuildContext context, AccountType tracker) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _SourcePreferencesPage(
          tracker: tracker,
          kitsuUrl: _kitsuSettingsUrl,
          simklUrl: _simklSettingsUrl,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    AccountType active = UserManager.instance.currentTracker;
    try {
      final state = context.watch<AccountBloc>().state;
      if (state is AccountLoaded) active = state.selectedAccountType;
    } catch (_) {}
    final activeName = TrackerInfo.of(active)?.name ?? AppRoutes.trackerLabel(active);
    final connected = UserManager.instance.authenticatedTrackers
        .where((t) => t != AccountType.none)
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(S.current.Settings_Accounts)),
      body: SafeArea(
        child: AccountsPanel(
          malSessionEntry: true,
          onSwitched: (_) => _loadPrefs(),
          header: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Catalogue-style Main List summary banner.
              if (active != AccountType.none)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: scheme.primaryContainer.withValues(alpha: 0.42),
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Icon(Icons.playlist_add_check_rounded, color: scheme.primary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Main list · $activeName',
                                  style: theme.textTheme.titleSmall,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Your Library shows this list and saves to it first. Connected secondary trackers get a copy of each edit.',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              // A V1 Simkl session can be replaced by a V2 one in a single tap.
              ListenableBuilder(
                listenable: UserSimklV2.instance,
                builder: (context, _) => UserSimklV2.instance.canUpgradeToV2
                    ? ListTile(
                        leading: const Icon(Icons.sync),
                        title: Text(S.current.Sf_Reconnect_Simkl),
                        onTap: () => SimklAuthV2().handleSignIn(context: context),
                      )
                    : const SizedBox.shrink(),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: SwitchListTile(
                    secondary: const Icon(Icons.sync),
                    title: Text(
                      S.current.Settings_Cross_Sync,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      S.current.Settings_Cross_Sync_Desc,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    value: _crossTrackerEnabled,
                    onChanged: _setCrossTracker,
                  ),
                ),
              ),
              if (_crossTrackerEnabled &&
                  EntryWriteQueueRepository.instanceOrNull != null)
                _buildMirrorCard(context, theme, scheme, active),
              if (connected.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(16),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: Text(
                            'Source preferences',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: scheme.primary,
                            ),
                          ),
                        ),
                        for (final source in connected)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.tune_rounded, size: 20),
                            title: Text(
                              TrackerInfo.of(source)?.name ?? AppRoutes.trackerLabel(source),
                              style: theme.textTheme.bodyMedium,
                            ),
                            trailing: Icon(
                              Icons.chevron_right,
                              color: scheme.onSurfaceVariant,
                            ),
                            onTap: () => _openSourceSettings(context, source),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMirrorCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    AccountType active,
  ) {
    final manager = UserManager.instance;
    final others = manager.authenticatedTrackers
        .where((t) => t != active && t != AccountType.none)
        .toList();
    if (active == AccountType.none || others.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(S.current.Asq_Mirror_Title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    S.current.Asq_Mirror_Desc(TrackerSyncService.trackerName(active)),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            for (final target in others)
              SwitchListTile(
                secondary: TrackerLogo(target, size: 24),
                title: Text(
                  S.current.Asq_Mirror_Target(TrackerSyncService.trackerName(target)),
                  style: theme.textTheme.bodyMedium,
                ),
                value: _mirrorTargets[target] ?? false,
                onChanged: (v) => _setMirror(target, v),
              ),
            ListTile(
              leading: const Icon(Icons.sync_alt_rounded),
              title: Text(S.current.Asq_Open_Queue, style: theme.textTheme.bodyMedium),
              trailing: Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
              onTap: () => showSyncQueueDrawer(context),
            ),
          ],
        ),
      ),
    );
  }
}

/// Focused per-source settings sub-page (Catalogue.moe `/sources/<tracker>`).
class _SourcePreferencesPage extends StatelessWidget {
  const _SourcePreferencesPage({
    required this.tracker,
    required this.kitsuUrl,
    required this.simklUrl,
  });

  final AccountType tracker;
  final String kitsuUrl;
  final String simklUrl;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final label = TrackerInfo.of(tracker)?.name ?? AppRoutes.trackerLabel(tracker);
    return Scaffold(
      appBar: AppBar(title: Text(label)),
      body: ListView(
        children: switch (tracker) {
          AccountType.myanimelist => [
              ListTile(
                leading: const Icon(Icons.key_outlined),
                title: Text(s.Ms_Settings_Title),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const MalSessionSettingsPage()),
                ),
              ),
              const TrackerAddStatusTile(tracker: AccountType.myanimelist, anime: true),
              const TrackerAddStatusTile(tracker: AccountType.myanimelist, anime: false),
            ],
          AccountType.anilist => [
              ListTile(
                leading: const Icon(Icons.tune_rounded),
                title: Text(s.Ala_Settings_Anilist),
                subtitle: Text(s.Ala_Settings_Anilist_Desc),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const AnilistSettingsPage()),
                ),
              ),
              const TrackerAddStatusTile(tracker: AccountType.anilist, anime: true),
              const TrackerAddStatusTile(tracker: AccountType.anilist, anime: false),
              const TrackerYoutubeSwitch(tracker: AccountType.anilist),
            ],
          AccountType.kitsu => [
              ListTile(
                leading: const Icon(Icons.manage_accounts_outlined),
                title: Text(s.Kta_Settings_On_Kitsu),
                subtitle: Text(s.Kta_Settings_On_Kitsu_Desc),
                trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                onTap: () => launchWebView(kitsuUrl, context: context),
              ),
              const TrackerAddStatusTile(tracker: AccountType.kitsu, anime: true),
              const TrackerAddStatusTile(tracker: AccountType.kitsu, anime: false),
              const TrackerYoutubeSwitch(tracker: AccountType.kitsu),
            ],
          AccountType.simkl => [
              ValueListenableBuilder<SimklKind>(
                valueListenable: SimklCatalogue.instance,
                builder: (context, kind, _) => ListTile(
                  leading: Icon(simklKindIcon(kind)),
                  title: Text(s.Skm_Settings_Start_Catalogue),
                  subtitle: Text(simklKindLabel(kind)),
                  onTap: () async {
                    final picked = await showDialog<SimklKind>(
                      context: context,
                      builder: (context) => SimpleDialog(
                        title: Text(s.Skm_Settings_Start_Catalogue),
                        children: [
                          for (final k in SimklKind.values)
                            ListTile(
                              leading: Icon(simklKindIcon(k)),
                              title: Text(simklKindLabel(k)),
                              trailing: k == kind ? const Icon(Icons.check_rounded) : null,
                              onTap: () => Navigator.of(context).pop(k),
                            ),
                        ],
                      ),
                    );
                    if (picked != null) SimklCatalogue.instance.pick(picked);
                  },
                ),
              ),
              ListTile(
                leading: const Icon(Icons.translate_rounded),
                title: Text(s.Skm_Settings_Title_Language),
                subtitle: Text(switch (SimklTitlePreference.language) {
                  SimklTitleLanguage.english => s.Skm_Title_English,
                  SimklTitleLanguage.romaji => s.Skm_Title_Romaji,
                  SimklTitleLanguage.original => s.Skm_Title_Original,
                }),
                trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                onTap: () => launchWebView(simklUrl, context: context),
              ),
              ListTile(
                leading: const Icon(Icons.manage_accounts_outlined),
                title: Text(s.Skm_Settings_On_Simkl),
                subtitle: Text(s.Skm_Settings_On_Simkl_Desc),
                trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                onTap: () => launchWebView(simklUrl, context: context),
              ),
              TrackerAddStatusTile(
                tracker: AccountType.simkl,
                anime: true,
                title: s.Tas_Add_Titles,
              ),
              const TrackerYoutubeSwitch(tracker: AccountType.simkl),
            ],
          AccountType.none => const [],
        },
      ),
    );
  }
}
