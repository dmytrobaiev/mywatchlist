import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/user/accounts/account_bloc.dart';
import 'package:mywatchlist/data/services/user/accounts/models/account.dart';
import 'package:mywatchlist/data/services/user/trackers/models/tracker_model.dart';
import 'package:mywatchlist/data/services/user/trackers/provider/tracker_actions.dart';
import 'package:mywatchlist/ui/core/widgets/common/avatar_widget.dart';
import 'package:mywatchlist/ui/features/home/widgets/account_switcher_sheet.dart';

/// Compact YouTube-style context menu anchored directly above the right-most
/// Profile bottom-bar button: lists connected accounts for one-tap switching
/// and a "+ Connect account" row that opens the full account drawer
/// ([showAccountSwitcherSheet]).
Future<void> showProfileAccountMenu(
  BuildContext context, {
  required Rect anchorRect,
  VoidCallback? onSwitched,
}) async {
  AccountBloc? bloc;
  try {
    bloc = context.read<AccountBloc>();
  } catch (_) {
    bloc = null;
  }
  final state = bloc?.state;
  final activeType = state is AccountLoaded ? state.selectedAccountType : AccountType.none;
  final accounts = state is AccountLoaded ? state.availableAccounts : const <Account>[];

  final media = MediaQuery.sizeOf(context);
  const double menuWidth = 264;
  final double rightMargin = (media.width - anchorRect.right).clamp(12.0, media.width - menuWidth - 12.0);
  final double bottomOffset = (media.height - anchorRect.top + 8).clamp(72.0, media.height - 160.0);

  final selected = await showGeneralDialog<_MenuChoice>(
    context: context,
    barrierDismissible: true,
    barrierLabel: S.current.Hw_Switch_Account,
    barrierColor: Colors.black38,
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (dialogCtx, _, __) {
      final theme = Theme.of(dialogCtx);
      final cs = theme.colorScheme;
      return Stack(
        children: [
          Positioned(
            right: rightMargin,
            bottom: bottomOffset,
            width: menuWidth,
            child: Material(
              color: cs.surfaceContainerHigh,
              elevation: 8,
              shadowColor: Colors.black54,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.35)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                    child: Text(
                      S.current.Hw_Switch_Account,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  for (final account in accounts)
                    _AccountMenuRow(
                      account: account,
                      active: account.typeAcc == activeType,
                      onTap: () => Navigator.of(dialogCtx).pop(_MenuChoice.account(account.typeAcc)),
                    ),
                  if (accounts.isNotEmpty)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: cs.outlineVariant.withValues(alpha: 0.25),
                    ),
                  InkWell(
                    onTap: () => Navigator.of(dialogCtx).pop(const _MenuChoice.connect()),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 30,
                            height: 30,
                            child: Icon(Icons.add_rounded, size: 22, color: cs.onSurface),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              S.current.Acc_Add_Account,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: cs.onSurface,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (_, anim, __, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          alignment: Alignment.bottomRight,
          child: child,
        ),
      );
    },
  );

  if (selected == null || !context.mounted) return;
  if (selected.connect) {
    unawaited(showAccountSwitcherSheet(context, onSwitched: onSwitched));
    return;
  }
  final target = selected.tracker;
  if (target != null && target != activeType && target != AccountType.none) {
    TrackerActions.switchTo(context, target);
    onSwitched?.call();
  }
}

class _MenuChoice {
  final AccountType? tracker;
  final bool connect;
  const _MenuChoice.account(this.tracker) : connect = false;
  const _MenuChoice.connect()
      : tracker = null,
        connect = true;
}

class _AccountMenuRow extends StatelessWidget {
  final Account account;
  final bool active;
  final VoidCallback onTap;

  const _AccountMenuRow({
    required this.account,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final info = TrackerInfo.of(account.typeAcc);
    final hasImage = account.imageUrl.isNotEmpty;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            AvatarWidget(
              url: hasImage ? account.imageUrl : null,
              isNetworkImage: hasImage,
              height: 30,
              width: 30,
              borderColor: info?.color ?? cs.outline,
              borderWidth: 1.5,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    account.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: cs.onSurface,
                    ),
                  ),
                  if (info != null)
                    Text(
                      info.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (active)
              Icon(Icons.check_rounded, size: 20, color: cs.primary),
          ],
        ),
      ),
    );
  }
}
