import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_notifications_page.dart' show openKitsuNotifications;
import 'package:mywatchlist/services/api/Kitsu/kitsu_notifications_service.dart';

/// The Kitsu bell with its unseen badge, for the header of the Kitsu app. It asks Kitsu for
/// the count when it appears and when the app comes back to the foreground, at most once a
/// minute and never on a timer ([KitsuUnreadCount]), and opens the inbox.
class KitsuNotificationBell extends StatefulWidget {
  const KitsuNotificationBell({super.key, this.unread, this.onOpen});

  /// The count holder; tests pass their own.
  final KitsuUnreadCount? unread;

  /// Replaces opening the inbox (tests).
  final VoidCallback? onOpen;

  @override
  State<KitsuNotificationBell> createState() => _KitsuNotificationBellState();
}

class _KitsuNotificationBellState extends State<KitsuNotificationBell>
    with WidgetsBindingObserver {
  KitsuUnreadCount get _unread => widget.unread ?? KitsuUnreadCount.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _unread.refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _unread.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _open() async {
    if (widget.onOpen != null) return widget.onOpen!();
    await openKitsuNotifications(context);
    // The inbox already set the count (marked seen): this only asks again after a minute.
    if (mounted) _unread.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return ListenableBuilder(
      listenable: _unread,
      builder: (context, _) {
        final count = _unread.count;
        return IconButton(
          tooltip: count > 0 ? s.Kit_Unread_Badge(count) : s.Kit_Notifications_Title,
          onPressed: _open,
          icon: Badge(
            isLabelVisible: count > 0,
            label: Text(count > 99 ? '99+' : '$count'),
            child: const Icon(Icons.notifications_outlined),
          ),
        );
      },
    );
  }
}
