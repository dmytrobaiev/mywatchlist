import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/screens/settings/mal_session_settings.dart';
import 'package:mywatchlist/services/auth/mal_auth_v2.dart';
import 'package:mywatchlist/services/auth/mal_web_session.dart';
import 'package:mywatchlist/user/accounts/account_status.dart';
import 'package:mywatchlist/user/accounts/widgets/account_tile.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/user/trackers/models/tracker_model.dart';
import 'package:mywatchlist/user/trackers/provider/tracker_actions.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';

/// The account list every account screen shares: the signed-in accounts (tap one to make
/// it active, menu to sign out, "Sign in again" when its session died), then the trackers
/// that can still be connected.
///
/// It listens to [UserManager] (sign in / out / dead session) and rebuilds only itself.
class AccountsPanel extends StatelessWidget {
  /// Shown above the list (title, intro text…).
  final Widget? header;

  /// Called right after a connected account was made active (the switcher closes itself).
  final ValueChanged<AccountType>? onSwitched;

  /// Padding of the list (a screen with its own bottom controls enlarges the bottom).
  final EdgeInsetsGeometry padding;

  /// Show a snackbar naming the account that became active.
  final bool confirmSwitch;

  /// Adds "MyAnimeList session" (the session settings page) to the MyAnimeList tile's menu.
  /// Settings > Accounts, onboarding, and the switcher turn it on.
  final bool malSessionEntry;

  /// Shows an inline MAL session card directly beneath the connected MyAnimeList
  /// tile (used on onboarding right after the user signs in to MAL).
  final bool showMalSessionCard;

  /// Optional scroll physics for the inner list (e.g. sheet drag-to-dismiss physics).
  final ScrollPhysics? physics;

  const AccountsPanel({
    super.key,
    this.header,
    this.onSwitched,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 24),
    this.confirmSwitch = true,
    this.malSessionEntry = false,
    this.showMalSessionCard = false,
    this.physics,
  });

  void _switch(BuildContext context, AccountType tracker) {
    TrackerActions.switchTo(context, tracker);
    if (confirmSwitch) {
      final name = TrackerInfo.of(tracker)?.name ?? '';
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          content: Text(S.current.Acc_Switched_To(name)),
        ));
    }
    onSwitched?.call(tracker);
  }

  @override
  Widget build(BuildContext context) {
    final selected = context.select<AccountBloc, AccountType>((bloc) {
      final state = bloc.state;
      return state is AccountLoaded ? state.selectedAccountType : AccountType.none;
    });
    return ListenableBuilder(
      listenable: UserManager.instance,
      builder: (context, _) {
        final users = UserManager.instance;
        final statuses = {for (final t in kTrackers) t: trackerStatus(t, users)};
        final withAccount = [
          for (final t in kTrackers)
            if (statuses[t] == TrackerStatus.connected ||
                statuses[t] == TrackerStatus.needsSignIn)
              t,
        ];
        final others = [
          for (final t in kTrackers)
            if (!withAccount.contains(t)) t,
        ];

        Widget tile(AccountType tracker) {
          final info = TrackerInfo.of(tracker)!;
          final status = statuses[tracker]!;
          final user = users.getUserByTracker(tracker);
          final hasAccount = status == TrackerStatus.connected ||
              status == TrackerStatus.needsSignIn;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AccountTile(
              key: ValueKey(tracker),
              info: info,
              status: status,
              username: user?.username,
              imageUrl: user?.profileImage,
              isActive: tracker == selected,
              onSelect: () => _switch(context, tracker),
              onConnect: () => TrackerActions.connect(context, tracker),
              onCancel: () => TrackerActions.cancelConnecting(tracker),
              onSignOut: hasAccount
                  ? () => TrackerActions.signOut(context, tracker)
                  : null,
              menuEntries: [
                if (malSessionEntry && hasAccount && tracker == AccountType.myanimelist)
                  AccountMenuEntry(
                    icon: Icons.key_outlined,
                    label: S.current.Ms_Settings_Title,
                    onTap: () =>
                        AppRoutes.push<void>(context, const MalSessionSettingsPage()),
                  ),
              ],
            ),
          );
        }

        final theme = Theme.of(context);
        Widget label(String text) => Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
              child: Semantics(
                header: true,
                child: Text(
                  text,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            );

        return ListView(
          padding: padding,
          physics: physics,
          children: [
            if (header != null) header!,
            if (withAccount.isNotEmpty) ...[
              label(S.current.Acc_Your_Accounts),
              for (final t in withAccount) ...[
                tile(t),
                if (showMalSessionCard && t == AccountType.myanimelist)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: _OnboardingMalSessionCard(),
                  ),
              ],
            ],
            if (others.isNotEmpty) ...[
              label(withAccount.isEmpty
                  ? S.current.Acc_Connect_Tracker
                  : S.current.Acc_Add_Account),
              for (final t in others) tile(t),
            ],
          ],
        );
      },
    );
  }
}

/// Inline MAL web-session setup card shown on the onboarding page once the user
/// has logged into MyAnimeList.
class _OnboardingMalSessionCard extends StatefulWidget {
  const _OnboardingMalSessionCard();

  @override
  State<_OnboardingMalSessionCard> createState() => _OnboardingMalSessionCardState();
}

class _OnboardingMalSessionCardState extends State<_OnboardingMalSessionCard> {
  @override
  void initState() {
    super.initState();
    MalWebSession.instance.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    final session = MalWebSession.instance;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final s = S.of(context);

    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final state = session.state;
        if (state == MalWebSessionState.unsupported) {
          return const SizedBox.shrink();
        }
        final connected = state == MalWebSessionState.connected;
        final expired = state == MalWebSessionState.expired;
        final icon = connected
            ? Icons.verified_user_outlined
            : expired
                ? Icons.lock_clock_outlined
                : Icons.key_outlined;
        final iconColor = connected
            ? colors.success.color
            : expired
                ? colors.danger.color
                : scheme.primary;
        final subtitle = connected
            ? (session.username == null
                ? s.Ms_State_Connected
                : s.Ms_State_Connected_As(session.username!))
            : expired
                ? s.Ms_Session_Expired
                : 'Connect your session to unlock comments, reactions, and actions that require an active login.';

        return Material(
          color: scheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => AppRoutes.push<void>(context, const MalSessionSettingsPage()),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: iconColor.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 20, color: iconColor),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          s.Ms_Settings_Title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (!connected)
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      ),
                      onPressed: () => MalAuthV2().handleSignIn(
                        context: context,
                        webSession: true,
                      ),
                      child: Text(s.Acc_Connect),
                    )
                  else
                    Icon(Icons.chevron_right_rounded, size: 20, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
