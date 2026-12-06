import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/main.dart' show MalBackgroundPolling, MalMessagesWatcher;
import 'package:mywatchlist/screens/settings/mal_session_settings.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart';
import 'package:mywatchlist/services/notifications/mal_hub_poller.dart';
import 'package:mywatchlist/services/notifications/notification_gate.dart';
import 'package:mywatchlist/services/notifications/notification_service.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

/// Settings page "Notifications": global [NotificationGate] switch, airing reminder list
/// options, and one dedicated group of switches for every connected tracker (MyAnimeList,
/// AniList, Kitsu, Simkl), plus status, test notification, and full reschedule.
class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage({super.key, this.service, this.gate});

  /// Replaced by a fake in tests.
  final NotificationService? service;

  /// Replaced by a fake in tests.
  final NotificationGate? gate;

  @override
  State<NotificationSettingsPage> createState() => _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends State<NotificationSettingsPage>
    with WidgetsBindingObserver {
  NotificationPermissions? _permissions;
  NotificationGate? _gate;
  bool _gateSwitchOn = NotificationGate.defaultSwitch;
  bool _busy = false;

  NotificationService get _service => widget.service ?? NotificationService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadGate());
    unawaited(_loadPermissions());
    // The page shows what is scheduled right away, even when no run is due.
    if (Preferences.notifications.anyAiringEnabled) unawaited(_service.scheduleAll());
  }

  Future<void> _loadGate() async {
    final g = widget.gate ?? await NotificationGate.shared();
    if (!mounted) return;
    _gate = g;
    g.switchListenable.addListener(_syncGateState);
    setState(() => _gateSwitchOn = g.switchOn);
  }

  void _syncGateState() {
    final g = _gate;
    if (g != null && mounted) setState(() => _gateSwitchOn = g.switchOn);
  }

  @override
  void dispose() {
    _gate?.switchListenable.removeListener(_syncGateState);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from the system settings: read the permissions again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_loadPermissions());
  }

  Future<void> _loadPermissions() async {
    final permissions = await _service.permissions();
    if (mounted) setState(() => _permissions = permissions);
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _setGateAllowed(bool on) async {
    final g = _gate ?? widget.gate ?? await NotificationGate.shared();
    _gate ??= g;
    if (!on) {
      await g.setAllowed(false, requestPermission: false);
      await MalBackgroundPolling.instance.sync();
      if (mounted) setState(() => _gateSwitchOn = false);
      return;
    }
    final granted = await _service.requestPermissions();
    if (!mounted) return;
    setState(() => _permissions = granted);
    if (!granted.notifications) {
      _toast(S.current.Notif_Denied);
      return;
    }
    await g.setAllowed(true, requestPermission: false);
    await MalBackgroundPolling.instance.sync();
    if (mounted) setState(() => _gateSwitchOn = true);
  }

  Future<void> _setEnabled(bool on) async {
    final bloc = context.read<PreferencesBloc>();
    if (!on) {
      bloc.add(NotificationPreferencesChanged((p) => p.unsubscribed()));
      return;
    }
    final granted = await _service.requestPermissions();
    if (!mounted) return;
    setState(() => _permissions = granted);
    if (!granted.notifications) {
      _toast(S.current.Notif_Denied);
      return;
    }
    final g = _gate ?? widget.gate;
    if (g != null && !g.switchOn) {
      await g.setAllowed(true, requestPermission: false);
    }
    bloc.add(NotificationPreferencesChanged((p) => p.copyWith(subscribedAt: DateTime.now())));
  }

  Future<void> _setTrackerAiring(AccountType tracker, bool on) async {
    final bloc = context.read<PreferencesBloc>();
    if (on) {
      final perms = _permissions ?? await _service.permissions();
      if (!perms.notifications) {
        final granted = await _service.requestPermissions();
        if (!mounted) return;
        setState(() => _permissions = granted);
        if (!granted.notifications) {
          _toast(S.current.Notif_Denied);
          return;
        }
      }
    }
    bloc.add(NotificationPreferencesChanged((p) => p.withAiringFor(tracker, on)));
    await MalBackgroundPolling.instance.sync();
  }

  Future<void> _test() async {
    setState(() => _busy = true);
    final sent = await _service.sendTest();
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(sent ? S.current.Notif_Test_Sent : S.current.Notif_Test_Failed);
  }

  Future<void> _reschedule() async {
    setState(() => _busy = true);
    await _service.clearAndReschedule();
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(S.current.Notif_Reschedule_Done);
  }

  static void _reset(PreferencesBloc bloc) =>
      bloc.add(NotificationPreferencesChanged((p) => const NotificationPreferences().copyWith(
            subscribedAt: p.subscribedAt,
          )));

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final supported = _service.isSupported;
    final gateOn = _gate?.switchOn ?? _gateSwitchOn;
    final anyAiring = context.select((PreferencesBloc b) => b.state.notifications.anyAiringEnabled);
    return PrefsPage(
      title: SettingsSection.notifications.title,
      trackerScoped: false,
      onReset: _reset,
      children: [
        if (!supported)
          _Notice(icon: Icons.info_outline, message: s.Notif_Unsupported)
        else ...[
          _GateCard(enabled: gateOn, onChanged: _setGateAllowed),
          _MasterCard(onChanged: _setEnabled),
          _Status(
            service: _service,
            permissions: _permissions,
            gateOn: gateOn,
            onPermissions: _loadPermissions,
          ),
        ],
        PrefGroup(
          title: s.Notif_Sec_Notify,
          children: [
            PrefSwitchTile(
              icon: Icons.play_circle_outline,
              title: s.Notif_Watching_Title,
              subtitle: s.Notif_Watching_Desc,
              read: (p) => p.notifications.watchingList,
              toEvent: (v) => NotificationPreferencesChanged((p) => p.copyWith(watchingList: v)),
            ),
            PrefSwitchTile(
              icon: Icons.bookmark_border,
              title: s.Notif_Plan_Title,
              subtitle: s.Notif_Plan_Desc,
              read: (p) => p.notifications.planToWatchList,
              toEvent: (v) => NotificationPreferencesChanged((p) => p.copyWith(planToWatchList: v)),
            ),
          ],
        ),
        if (supported)
          _MalHubGroup(
            gateOn: gateOn,
            onAiringChanged: (v) => _setTrackerAiring(AccountType.myanimelist, v),
          ),
        if (supported)
          _AnilistGroup(
            gateOn: gateOn,
            onAiringChanged: (v) => _setTrackerAiring(AccountType.anilist, v),
          ),
        if (supported)
          _KitsuGroup(
            gateOn: gateOn,
            onAiringChanged: (v) => _setTrackerAiring(AccountType.kitsu, v),
          ),
        if (supported)
          _SimklGroup(
            gateOn: gateOn,
            onAiringChanged: (v) => _setTrackerAiring(AccountType.simkl, v),
          ),
        PrefGroup(
          title: s.Notif_Sec_Look,
          children: [
            PrefSwitchTile(
              icon: Icons.image_outlined,
              title: s.Notif_Large_Image_Title,
              subtitle: s.Notif_Large_Image_Desc,
              read: (p) => p.notifications.largeImage,
              toEvent: (v) => NotificationPreferencesChanged((p) => p.copyWith(largeImage: v)),
            ),
          ],
        ),
        if (supported)
          PrefGroup(
            title: s.Notif_Sec_Tools,
            children: [
              ListTile(
                contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
                leading: const PrefIcon(Icons.notifications_active_outlined),
                title: Text(s.Notif_Test_Title_Action),
                subtitle: Text(s.Notif_Test_Action_Desc),
                enabled: !_busy,
                onTap: _test,
              ),
              ListTile(
                contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
                leading: const PrefIcon(Icons.refresh_rounded),
                title: Text(s.Notif_Reschedule_Title),
                subtitle: Text(s.Notif_Reschedule_Desc),
                enabled: !_busy && gateOn && anyAiring,
                onTap: _reschedule,
              ),
            ],
          ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(28, 20, 28, 0),
          child: Text(
            s.Notif_Footer,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// Global [NotificationGate] kill switch: enables or pauses notifications across every
/// connected tracker without tying inbox/messages to airing reminders.
class _GateCard extends StatelessWidget {
  const _GateCard({required this.enabled, required this.onChanged});

  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final s = S.current;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Material(
        color: enabled ? colors.primaryContainer : colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: SwitchListTile(
          contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 8, 16, 8),
          secondary: Icon(
            enabled ? Icons.notifications_active : Icons.notifications_off_outlined,
            color: enabled ? colors.onPrimaryContainer : colors.onSurfaceVariant,
            size: 28,
          ),
          title: Text(
            s.Nat_Gate_Title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: enabled ? colors.onPrimaryContainer : colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
          ),
          subtitle: Text(
            s.Nat_Gate_Desc,
            style: TextStyle(color: enabled ? colors.onPrimaryContainer : colors.onSurfaceVariant),
          ),
          value: enabled,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// The MyAnimeList switches (airing, hub, friends' activity, private messages) and MAL website
/// session health notice. Shown when MAL is connected; gated by [NotificationGate] only.
class _MalHubGroup extends StatelessWidget {
  const _MalHubGroup({required this.gateOn, required this.onAiringChanged});

  final bool gateOn;
  final Future<void> Function(bool) onAiringChanged;

  @override
  Widget build(BuildContext context) {
    final signedIn =
        context.select<UserManager, bool>((m) => m.isAuthenticated(AccountType.myanimelist));
    if (!signedIn) return const SizedBox.shrink();
    final s = S.current;
    final airingOn = context.select(
      (PreferencesBloc b) => b.state.notifications.airingFor(AccountType.myanimelist),
    );
    final poller = MalHubPoller.instance;
    final messages = MalMessagesWatcher.instance;
    Future<void> after() => MalBackgroundPolling.instance.sync();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PrefGroup(
          title: s.Mhw_Section,
          children: [
            SwitchListTile(
              contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
              secondary: const PrefIcon(Icons.schedule_rounded),
              title: Text(s.Nat_Airing_Switch),
              value: airingOn,
              onChanged: gateOn ? onAiringChanged : null,
            ),
            _MalSwitch(
              icon: Icons.notifications_none_rounded,
              title: s.Mhw_Switch_Hub,
              value: poller.pushHub,
              enabled: gateOn,
              onChanged: (v) async {
                await poller.setPushHub(v);
                await after();
              },
            ),
            _MalSwitch(
              icon: Icons.people_outline_rounded,
              title: s.Mhw_Switch_Friends,
              value: poller.pushFriends,
              enabled: gateOn,
              onChanged: (v) async {
                await poller.setPushFriends(v);
                await after();
              },
            ),
            _MalSwitch(
              icon: Icons.mail_outline_rounded,
              title: s.Mhw_Switch_Messages,
              value: messages.push,
              enabled: gateOn,
              onChanged: (v) async {
                await messages.setPush(v);
                await after();
              },
            ),
          ],
        ),
        ValueListenableBuilder<MalPmSessionState>(
          valueListenable: messages.sessionState,
          builder: (context, sessionState, _) {
            if (sessionState != MalPmSessionState.missing &&
                sessionState != MalPmSessionState.expired) {
              return const SizedBox.shrink();
            }
            return _Notice(
              icon: Icons.lock_clock_outlined,
              message: sessionState == MalPmSessionState.expired
                  ? s.Pmn_Session_Expired
                  : s.Pmn_Session_Missing,
              action: s.Pmn_Reconnect,
              onAction: () => unawaited(
                Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const MalSessionSettingsPage()),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// The AniList switches: airing reminders + AniList inbox push. Shown when AniList is
/// connected; gated by [NotificationGate] only.
class _AnilistGroup extends StatelessWidget {
  const _AnilistGroup({required this.gateOn, required this.onAiringChanged});

  final bool gateOn;
  final Future<void> Function(bool) onAiringChanged;

  @override
  Widget build(BuildContext context) {
    final signedIn =
        context.select<UserManager, bool>((m) => m.isAuthenticated(AccountType.anilist));
    if (!signedIn) return const SizedBox.shrink();
    final s = S.current;
    final airingOn = context.select(
      (PreferencesBloc b) => b.state.notifications.airingFor(AccountType.anilist),
    );
    final notifier = AnilistBackgroundNotifier.instance;
    return PrefGroup(
      title: s.Ahx_Settings_Section,
      children: [
        SwitchListTile(
          contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
          secondary: const PrefIcon(Icons.schedule_rounded),
          title: Text(s.Nat_Airing_Switch),
          value: airingOn,
          onChanged: gateOn ? onAiringChanged : null,
        ),
        _MalSwitch(
          icon: Icons.notifications_none_rounded,
          title: s.Ahx_Switch_Push,
          value: notifier.push,
          enabled: gateOn,
          onChanged: (v) async {
            await notifier.setPush(v);
            await MalBackgroundPolling.instance.sync();
          },
        ),
      ],
    );
  }
}

/// The Kitsu group: airing reminders from the user's Kitsu library (Kitsu has no push inbox).
class _KitsuGroup extends StatelessWidget {
  const _KitsuGroup({required this.gateOn, required this.onAiringChanged});

  final bool gateOn;
  final Future<void> Function(bool) onAiringChanged;

  @override
  Widget build(BuildContext context) {
    final signedIn =
        context.select<UserManager, bool>((m) => m.isAuthenticated(AccountType.kitsu));
    if (!signedIn) return const SizedBox.shrink();
    final s = S.current;
    final airingOn = context.select(
      (PreferencesBloc b) => b.state.notifications.airingFor(AccountType.kitsu),
    );
    return PrefGroup(
      title: s.Nat_Kitsu_Section,
      children: [
        SwitchListTile(
          contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
          secondary: const PrefIcon(Icons.schedule_rounded),
          title: Text(s.Nat_Airing_Switch),
          subtitle: Text(s.Nat_Kitsu_No_Inbox),
          value: airingOn,
          onChanged: gateOn ? onAiringChanged : null,
        ),
      ],
    );
  }
}

/// The Simkl group: airing reminders from the Simkl calendar (Simkl has no push inbox).
class _SimklGroup extends StatelessWidget {
  const _SimklGroup({required this.gateOn, required this.onAiringChanged});

  final bool gateOn;
  final Future<void> Function(bool) onAiringChanged;

  @override
  Widget build(BuildContext context) {
    final signedIn =
        context.select<UserManager, bool>((m) => m.isAuthenticated(AccountType.simkl));
    if (!signedIn) return const SizedBox.shrink();
    final s = S.current;
    final airingOn = context.select(
      (PreferencesBloc b) => b.state.notifications.airingFor(AccountType.simkl),
    );
    return PrefGroup(
      title: s.Nat_Simkl_Section,
      children: [
        SwitchListTile(
          contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
          secondary: const PrefIcon(Icons.schedule_rounded),
          title: Text(s.Nat_Airing_Switch),
          subtitle: Text(s.Nat_Simkl_No_Inbox),
          value: airingOn,
          onChanged: gateOn ? onAiringChanged : null,
        ),
      ],
    );
  }
}

class _MalSwitch extends StatelessWidget {
  const _MalSwitch({
    required this.icon,
    required this.title,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final ValueListenable<bool> value;
  final bool enabled;
  final Future<void> Function(bool) onChanged;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: value,
      builder: (context, on, _) => SwitchListTile(
        contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
        secondary: PrefIcon(icon),
        title: Text(title),
        value: on,
        onChanged: enabled ? onChanged : null,
      ),
    );
  }
}

/// Airing reminders toggle card (enables/disables airing reminders across connected trackers).
class _MasterCard extends StatelessWidget {
  const _MasterCard({required this.onChanged});

  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = context.select((PreferencesBloc b) => b.state.notifications.anyAiringEnabled);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Material(
        color: enabled ? colors.secondaryContainer : colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: SwitchListTile(
          contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 8, 16, 8),
          secondary: Icon(
            enabled ? Icons.schedule_rounded : Icons.alarm_off_outlined,
            color: enabled ? colors.onSecondaryContainer : colors.onSurfaceVariant,
            size: 28,
          ),
          title: Text(
            S.current.Notif_Master_Title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: enabled ? colors.onSecondaryContainer : colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
          ),
          subtitle: Text(
            S.current.Notif_Master_Desc,
            style: TextStyle(color: enabled ? colors.onSecondaryContainer : colors.onSurfaceVariant),
          ),
          value: enabled,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// What the reminders are doing: permission problems, no account, progress, count and next.
class _Status extends StatelessWidget {
  const _Status({
    required this.service,
    required this.permissions,
    required this.gateOn,
    required this.onPermissions,
  });

  final NotificationService service;
  final NotificationPermissions? permissions;
  final bool gateOn;
  final VoidCallback onPermissions;

  static const _trackers = [
    AccountType.myanimelist,
    AccountType.anilist,
    AccountType.kitsu,
    AccountType.simkl,
  ];

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final anyAiring = context.select((PreferencesBloc b) => b.state.notifications.anyAiringEnabled);
    if (!gateOn || !anyAiring) return const SizedBox.shrink();
    final anyConnected =
        context.select<UserManager, bool>((m) => _trackers.any(m.isAuthenticated));
    final permissions = this.permissions;

    return ValueListenableBuilder<NotificationSummary>(
      valueListenable: service.summary,
      builder: (context, summary, _) {
        final children = <Widget>[];
        if (permissions != null && !permissions.notifications) {
          children.add(_Notice(
            icon: Icons.block,
            message: s.Notif_Blocked,
            action: s.Notif_Blocked_Action,
            onAction: openAppSettings,
            error: true,
          ));
        } else if (permissions != null && !permissions.exactAlarms) {
          children.add(_Notice(
            icon: Icons.alarm,
            message: s.Notif_Exact_Alarm,
            action: s.Notif_Exact_Alarm_Action,
            onAction: () async {
              await service.requestPermissions();
              onPermissions();
            },
          ));
        }
        if (!anyConnected || summary.needsMal) {
          children.add(_Notice(
            icon: Icons.link_off,
            message: s.Notif_Needs_Account,
            action: s.Notif_Needs_Account_Action,
            onAction: () => AppRoutes.openSettingsPage(context, SettingsSection.accounts),
          ));
        } else if (summary.running) {
          children.add(_Notice(icon: Icons.sync, message: s.Notif_Status_Working, busy: true));
        } else if (summary.failed) {
          children.add(_Notice(icon: Icons.cloud_off, message: s.Notif_Status_Failed));
        } else if (summary.scheduled == 0) {
          if (summary.updatedAt != null) {
            children.add(_Notice(icon: Icons.inbox_outlined, message: s.Notif_Status_Empty));
          }
        } else {
          final next = summary.next;
          final locale = Localizations.localeOf(context).toString();
          final date = next == null ? null : DateFormat.MMMEd(locale).add_Hm().format(next.toLocal());
          children.add(_Notice(
            icon: Icons.schedule,
            message: date == null
                ? s.Notif_Status_Scheduled(summary.scheduled)
                : '${s.Notif_Status_Scheduled(summary.scheduled)}\n${s.Notif_Status_Next(date)}',
          ));
        }
        return Column(children: children);
      },
    );
  }
}

/// A rounded line of information with an optional action.
class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.message,
    this.action,
    this.onAction,
    this.error = false,
    this.busy = false,
  });

  final IconData icon;
  final String message;
  final String? action;
  final VoidCallback? onAction;
  final bool error;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = error ? colors.onErrorContainer : colors.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Material(
        color: error ? colors.errorContainer : colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 8, 12),
          child: Row(
            children: [
              busy
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: foreground),
                    )
                  : Icon(icon, color: foreground),
              const SizedBox(width: 12),
              Expanded(
                child: Text(message,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: foreground)),
              ),
              if (action != null && onAction != null)
                TextButton(onPressed: onAction, child: Text(action!)),
            ],
          ),
        ),
      ),
    );
  }
}
