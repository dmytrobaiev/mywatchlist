import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/auth/simkl_auth_v2.dart';
import 'package:mywatchlist/user/accounts/widgets/accounts_panel.dart';
import 'package:mywatchlist/user/user_preference.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';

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
            ],
          ),
        ),
      ),
    );
  }
}
