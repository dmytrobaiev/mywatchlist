import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart' show KitsuSessionExpired;
import 'package:mywatchlist/services/api/Kitsu/kitsu_notifications_service.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/notifications/kitsu_notification_tile.dart';

/// Opens the Kitsu inbox.
Future<void> openKitsuNotifications(BuildContext context) =>
    AppRoutes.push<void>(context, const KitsuNotificationsPage());

/// The Kitsu inbox: group chips (All, Episodes, Activity, Follows),
/// one row per notification (tinted and bold while unread, a divider between rows) and a tap
/// that marks it read and opens what it is about. "Mark all as read" marks every loaded row
/// read on Kitsu. Opening the inbox marks the first page seen (the bell badge goes), as
/// kitsu.app does.
///
/// Kitsu cannot filter the inbox: the chips sort out the loaded rows, and the list reads the
/// next page while the end of a group shows.
class KitsuNotificationsPage extends StatefulWidget {
  const KitsuNotificationsPage({super.key, this.service, this.unread});

  final KitsuNotificationsService? service;
  final KitsuUnreadCount? unread;

  @override
  State<KitsuNotificationsPage> createState() => _KitsuNotificationsPageState();
}

class _KitsuNotificationsPageState extends State<KitsuNotificationsPage> {
  final List<KitsuNotification> _items = [];
  final Set<String> _ids = {};
  final ScrollController _scroll = ScrollController();
  KitsuNotificationGroup _group = KitsuNotificationGroup.all;
  String? _cursor;
  bool _hasNext = true;
  bool _loading = false;
  bool _loaded = false;
  bool _marking = false;
  Object? _error;

  /// Pages read in a row that added no row to the group shown: the list stops reading on its
  /// own after [_maxEmptyPages] and offers a button.
  int _emptyPages = 0;
  static const int _maxEmptyPages = 2;

  KitsuNotificationsService get _service => widget.service ?? KitsuNotificationsService.instance;
  KitsuUnreadCount get _unread => widget.unread ?? KitsuUnreadCount.instance;

  List<KitsuNotification> get _shown => [for (final n in _items) if (_group.contains(n.kind)) n];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    if (_service.signedIn) _load(first: true);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    if (p.pixels > p.maxScrollExtent - 600) _load();
  }

  Future<void> _load({bool first = false, bool force = false}) async {
    if (_loading || (!first && (!_hasNext || !_loaded))) return;
    _loading = true;
    _error = null;
    if (mounted) setState(() {});
    final before = _shown.length;
    try {
      final page = await _service.page(cursor: first ? null : _cursor, force: force);
      if (!mounted) return;
      setState(() {
        if (first) {
          _items.clear();
          _ids.clear();
        }
        for (final n in page.items) {
          if (_ids.add(n.id)) _items.add(n);
        }
        _cursor = page.nextCursor;
        _hasNext = page.hasNext;
        _loaded = true;
        _emptyPages = _shown.length > before || first ? 0 : _emptyPages + 1;
      });
      if (first) _markSeen(page);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      _loading = false;
      if (mounted) setState(() {});
    }
  }

  /// The inbox is on screen: Kitsu forgets the unseen count of the first page.
  Future<void> _markSeen(KitsuNotificationPage page) async {
    final unseen = [for (final n in page.items) if (!n.isSeen) n.id];
    if (unseen.isEmpty) {
      _unread.update(page.unseenCount);
      return;
    }
    try {
      await _service.markSeen(unseen);
      _unread.markedSeen();
    } catch (_) {
      // The badge stays; the rows are unchanged.
    }
  }

  Future<void> _open(KitsuNotification n) async {
    if (!n.isRead) {
      setState(() => _replace(n.copyWith(isRead: true, isSeen: true)));
      _service.markRead([n.id]).catchError((Object _) {}).ignore();
    }
    await openKitsuNotification(context, n);
  }

  void _replace(KitsuNotification n) {
    final i = _items.indexWhere((e) => e.id == n.id);
    if (i >= 0) _items[i] = n;
  }

  /// "Mark all as read": every loaded unread row, in one request.
  Future<void> _markAllRead() async {
    if (_marking) return;
    final unread = [for (final n in _items) if (!n.isRead) n.id];
    if (unread.isEmpty) return;
    setState(() => _marking = true);
    try {
      await _service.markRead(unread);
      _unread.markedSeen();
      if (mounted) {
        setState(() {
          for (var i = 0; i < _items.length; i++) {
            _items[i] = _items[i].copyWith(isRead: true, isSeen: true);
          }
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(S.current.Ksh_Notif_Mark_Failed)));
      }
    } finally {
      if (mounted) setState(() => _marking = false);
    }
  }

  Future<void> _refresh() => _load(first: true, force: true);

  void _select(KitsuNotificationGroup group) {
    if (group == _group) return;
    setState(() {
      _group = group;
      _emptyPages = 0;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  String _label(S s, KitsuNotificationGroup g) => switch (g) {
        KitsuNotificationGroup.all => s.Kitsu_List_All,
        KitsuNotificationGroup.episodes => s.Ksh_Notif_Group_Episodes,
        KitsuNotificationGroup.activity => s.Kitsu_Tab_Activity,
        KitsuNotificationGroup.follows => s.Kit_Group_Follows,
      };

  Widget _message(BuildContext context, {required IconData icon, required String title, Widget? action}) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 56, color: theme.colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
                  if (action != null) ...[const SizedBox(height: 20), action],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _signIn(BuildContext context, {required bool expired}) {
    final s = S.of(context);
    return _message(
      context,
      icon: Icons.notifications_none,
      title: expired ? s.Kitsu_Session_Expired : s.Kit_Notifications_Sign_In,
      action: FilledButton(
        onPressed: () => AppRoutes.signInAgain(context, AccountType.kitsu),
        child: Text(expired ? s.Kit_Sign_In_Again : s.Kit_Sign_In),
      ),
    );
  }

  Widget _footer(BuildContext context) {
    final s = S.of(context);
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5))),
      );
    }
    if (_error != null) {
      return Center(child: TextButton(onPressed: _load, child: Text(s.Ksh_Retry)));
    }
    if (!_hasNext) return SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom);
    if (_emptyPages >= _maxEmptyPages) {
      return Center(child: TextButton(onPressed: _load, child: Text(s.Load_More)));
    }
    // The end of the group shows: read the next page.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
    return const SizedBox(height: 64);
  }

  Widget _body(BuildContext context) {
    final s = S.of(context);
    if (!_service.signedIn) return _signIn(context, expired: false);
    if (_error is KitsuSessionExpired) return _signIn(context, expired: true);
    if (!_loaded) {
      if (_error != null) {
        return _message(
          context,
          icon: Icons.cloud_off_outlined,
          title: s.Kit_Notifications_Error,
          action: FilledButton(onPressed: () => _load(first: true), child: Text(s.Ksh_Retry)),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }
    final shown = _shown;
    if (shown.isEmpty && !_hasNext) {
      return RefreshIndicator(
        onRefresh: _refresh,
        child: _message(context, icon: Icons.notifications_none, title: s.Kit_Notifications_Empty),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: shown.length + 1,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, i) {
          if (i == shown.length) return _footer(context);
          final n = shown[i];
          return KitsuNotificationTile(key: ValueKey(n.id), notification: n, onOpen: () => _open(n));
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.Kit_Notifications_Title),
        actions: [
          if (_service.signedIn && _items.any((n) => !n.isRead))
            IconButton(
              key: const ValueKey('kitsu-notifications-read-all'),
              tooltip: s.Kit_Mark_All_Read,
              icon: const Icon(Icons.done_all_rounded),
              onPressed: _marking ? null : _markAllRead,
            ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 52,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              itemCount: KitsuNotificationGroup.values.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final g = KitsuNotificationGroup.values[i];
                return ChoiceChip(
                  label: Text(_label(s, g)),
                  selected: g == _group,
                  onSelected: (_) => _select(g),
                );
              },
            ),
          ),
          Expanded(child: _body(context)),
        ],
      ),
    );
  }
}
