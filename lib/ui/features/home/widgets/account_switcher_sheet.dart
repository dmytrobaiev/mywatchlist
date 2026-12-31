import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/auth/widgets/accounts_panel.dart';
import 'package:mywatchlist/ui/core/widgets/common/draggable_reading_sheet.dart';

/// Opens the account switcher as a single-snap bottom sheet (the avatar of the home app bar,
/// long press) with the same 1:1 drag-to-dismiss interaction as the Quick Edit sheet.
/// Switching is one tap: the tapped account becomes active, the sheet closes and [onSwitched]
/// lets the caller refresh its own UI. Adding, signing in again and signing out are in the same
/// list.
Future<void> showAccountSwitcherSheet(BuildContext context, {VoidCallback? onSwitched}) {
  return showDraggableReadingSheet<void>(
    context: context,
    heightFraction: 0.72,
    fitContent: true,
    builder: (sheetContext, controls) {
      final scheme = Theme.of(sheetContext).colorScheme;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ReadingSheetDragHeader(
            controls: controls,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 12),
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Semantics(
                      header: true,
                      child: Text(
                        S.current.Hw_Switch_Account,
                        style: Theme.of(sheetContext).textTheme.titleLarge,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: AccountsPanel(
              malSessionEntry: true,
              physics: controls.bodyScrollPhysics,
              onSwitched: (_) {
                onSwitched?.call();
                controls.dismiss();
              },
            ),
          ),
        ],
      );
    },
  );
}
