import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/accounts/widgets/accounts_panel.dart';

/// Settings > Accounts, opened by `AppRoutes.openManageAccounts`: every tracker in one list,
/// like DailyAL's account screen (no explanatory text above it). Tap a connected account to
/// make it active; the row menu signs out, and the MyAnimeList row also opens the website
/// session page.
class ManageAccountsPage extends StatelessWidget {
  const ManageAccountsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(S.current.Settings_Accounts)),
      body: const SafeArea(
        child: AccountsPanel(
          malSessionEntry: true,
        ),
      ),
    );
  }
}
