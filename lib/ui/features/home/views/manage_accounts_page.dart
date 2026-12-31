import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/auth/simkl_auth_v2.dart';
import 'package:mywatchlist/data/services/tracker_sync_service.dart';
import 'package:mywatchlist/ui/features/auth/widgets/accounts_panel.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/data/services/user/user_preference.dart';
import 'package:mywatchlist/data/services/user/user_simkl_v2.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_labels.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_queue_drawer.dart';

/// Settings > Accounts, opened by `AppRoutes.openManageAccounts`: every tracker in one list,
/// like DailyAL's account screen, plus the cross-tracker sync toggle. Tap a connected account
/// to make it active; the row menu signs out, and the MyAnimeList row also opens the session
/// settings page.
class ManageAccountsPage extends StatefulWidget {
  const ManageAccountsPage({super.key});

  @override
  State<ManageAccountsPage> createState() => _ManageAccountsPageState();
}

class _ManageAccountsPageState extends State<ManageAccountsPage> {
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(S.current.Settings_Accounts)),
      body: SafeArea(
        child: AccountsPanel(
          malSessionEntry: true,
          header: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
                _buildMirrorCard(context, theme, scheme),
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
  ) {
    final manager = UserManager.instance;
    final active = manager.currentTracker;
    final others = manager.authenticatedTrackers
        .where((t) => t != active && t != AccountType.none)
        .toList();
    if (active == AccountType.none || others.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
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
