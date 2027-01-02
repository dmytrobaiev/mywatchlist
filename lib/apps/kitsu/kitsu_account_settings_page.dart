import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart' show SettingsSliverHeader;
import 'package:mywatchlist/services/api/Kitsu/kitsu_account_settings_service.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuRatingSystem;
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart' show KitsuSessionExpired;
import 'package:mywatchlist/user/base_user.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/settings/kitsu_settings_tiles.dart';
import 'package:mywatchlist/widgets/user/profile/profile_states.dart' show ProfileMessage;

/// One page of the Kitsu account settings, as the Kitsu settings hub opens them.
enum KitsuSettingsPart {
  /// Titles, ratings and adult content (`account.update`).
  account,

  /// What Kitsu notifies and where (`/notification-settings`).
  notifications,
}

/// Translated names of the account settings values.
abstract final class KitsuSettingsLabels {
  static String titleLanguage(KitsuTitleLanguage? v) => switch (v) {
        KitsuTitleLanguage.canonical => S.current.Ksh_Title_Canonical,
        KitsuTitleLanguage.romanized => S.current.Ksh_Title_Romanized,
        KitsuTitleLanguage.localized => S.current.Ksh_Title_Localized,
        null => '',
      };

  static String ratingSystem(KitsuRatingSystem? v) => switch (v) {
        KitsuRatingSystem.simple => S.current.Ksh_Rating_Simple,
        KitsuRatingSystem.regular => S.current.Ksh_Rating_Regular,
        KitsuRatingSystem.advanced => S.current.Ksh_Rating_Advanced,
        null => '',
      };

  static String sfwFilter(KitsuSfwFilter? v) => switch (v) {
        KitsuSfwFilter.sfw => S.current.Ksh_Sfw_Hide,
        KitsuSfwFilter.nsfwSometimes => S.current.Ksh_Sfw_Following,
        KitsuSfwFilter.nsfwEverywhere => S.current.Ksh_Sfw_Everywhere,
        null => '',
      };

  static String notificationType(KitsuNotificationType t) => switch (t) {
        KitsuNotificationType.mentions => S.current.Ksh_Notif_Type_Mentions,
        KitsuNotificationType.replies => S.current.Ksh_Notif_Type_Replies,
        KitsuNotificationType.likes => S.current.Ksh_Notif_Type_Likes,
        KitsuNotificationType.follows => S.current.Ksh_Notif_Type_Follows,
        KitsuNotificationType.posts => S.current.Ksh_Notif_Type_Posts,
        KitsuNotificationType.reactionVotes => S.current.Ksh_Notif_Type_Reaction_Votes,
        KitsuNotificationType.airing => S.current.Ksh_Notif_Type_Airing,
      };

  static String channel(KitsuNotificationChannel c) => switch (c) {
        KitsuNotificationChannel.web => S.current.Ksh_Channel_Web,
        KitsuNotificationChannel.mobile => S.current.Ksh_Channel_Mobile,
        KitsuNotificationChannel.email => S.current.Ksh_Channel_Email,
      };
}

/// The signed-in Kitsu account's settings, one [part] at a time. Every change is one write to
/// Kitsu and the page shows what Kitsu answers; a failure leaves the value as it was.
class KitsuAccountSettingsPage extends StatefulWidget {
  const KitsuAccountSettingsPage({super.key, required this.part, this.service, this.signedIn});

  final KitsuSettingsPart part;

  /// Replaced in tests; defaults to [KitsuAccountSettingsService.instance].
  final KitsuAccountSettingsService? service;

  /// Tests: signed in without a Kitsu session.
  final bool? signedIn;

  static String titleOf(KitsuSettingsPart part) => switch (part) {
        KitsuSettingsPart.account => S.current.Ksh_Account_Settings,
        KitsuSettingsPart.notifications => S.current.Ksh_Notif_Settings,
      };

  @override
  State<KitsuAccountSettingsPage> createState() => _KitsuAccountSettingsPageState();
}

class _KitsuAccountSettingsPageState extends State<KitsuAccountSettingsPage> {
  KitsuAccountSettingsService get _service => widget.service ?? KitsuAccountSettingsService.instance;

  bool get _signedIn => widget.signedIn ?? UserKitsuV2.instance.status == AuthStatus.AUTHENTICATED;

  KitsuAccountSettings? _account;
  List<KitsuNotificationSetting>? _notifications;
  Object? _error;
  bool _loading = true;
  bool _busy = false;

  bool get _loaded => switch (widget.part) {
        KitsuSettingsPart.account => _account != null,
        KitsuSettingsPart.notifications => _notifications != null,
      };

  @override
  void initState() {
    super.initState();
    if (_signedIn) {
      _load();
    } else {
      _loading = false;
    }
  }

  Future<void> _load({bool force = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      switch (widget.part) {
        case KitsuSettingsPart.account:
          final a = await _service.load(force: force);
          if (mounted) setState(() => _account = a);
        case KitsuSettingsPart.notifications:
          final n = await _service.notificationSettings(force: force);
          if (mounted) setState(() => _notifications = n);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Runs one write; a failure leaves the settings as they were and says so.
  Future<void> _run(Future<void> Function() write) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await write();
    } catch (e) {
      if (!mounted) return;
      if (e is KitsuSessionExpired) {
        setState(() => _error = e);
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(S.current.Ksh_Save_Failed)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _updateAccount({KitsuTitleLanguage? titleLanguage, KitsuRatingSystem? ratingSystem, KitsuSfwFilter? sfw}) =>
      _run(() async {
        final a = await _service.update(titleLanguage: titleLanguage, ratingSystem: ratingSystem, sfwFilter: sfw);
        if (mounted) setState(() => _account = a);
      });

  void _toggle(KitsuNotificationSetting setting, KitsuNotificationChannel channel, bool on) => _run(() async {
        final saved = await _service.setNotification(setting, channel, on);
        if (!mounted) return;
        setState(() {
          _notifications = [for (final s in _notifications ?? const <KitsuNotificationSetting>[]) s.id == saved.id ? saved : s];
        });
      });

  List<Widget> _accountRows(KitsuAccountSettings a) {
    final s = S.current;
    return [
      KitsuSettingsGroup(title: s.Ksh_Group_Titles, children: [
        KitsuChoiceRow<KitsuTitleLanguage?>(
          key: const ValueKey('kitsu-title-language'),
          title: s.Ksh_Title_Language,
          value: a.titleLanguage,
          options: KitsuTitleLanguage.values,
          label: KitsuSettingsLabels.titleLanguage,
          enabled: !_busy,
          onChanged: (v) => _updateAccount(titleLanguage: v),
        ),
      ]),
      KitsuSettingsGroup(title: s.Ksh_Group_Ratings, children: [
        KitsuChoiceRow<KitsuRatingSystem?>(
          key: const ValueKey('kitsu-rating-system'),
          title: s.Ksh_Rating_System,
          value: a.ratingSystem,
          options: KitsuRatingSystem.values,
          label: KitsuSettingsLabels.ratingSystem,
          enabled: !_busy,
          onChanged: (v) => _updateAccount(ratingSystem: v),
        ),
      ]),
      KitsuSettingsGroup(title: s.Ksh_Group_Adult, children: [
        KitsuChoiceRow<KitsuSfwFilter?>(
          key: const ValueKey('kitsu-sfw-filter'),
          title: s.Ksh_Sfw_Filter,
          value: a.sfwFilter,
          options: KitsuSfwFilter.values,
          label: KitsuSettingsLabels.sfwFilter,
          enabled: !_busy,
          onChanged: (v) => _updateAccount(sfw: v),
        ),
      ]),
    ];
  }

  List<Widget> _notificationRows(List<KitsuNotificationSetting> list) => [
        for (final setting in list)
          KitsuSettingsGroup(title: KitsuSettingsLabels.notificationType(setting.type), children: [
            for (final channel in KitsuNotificationChannel.values)
              KitsuSwitchRow(
                key: ValueKey('kitsu-notif-${setting.type.name}-${channel.name}'),
                title: KitsuSettingsLabels.channel(channel),
                value: setting.enabled(channel),
                onChanged: _busy ? null : (on) => _toggle(setting, channel, on),
              ),
          ]),
      ];

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final title = KitsuAccountSettingsPage.titleOf(widget.part);
    if (!_signedIn || _error is KitsuSessionExpired) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ProfileMessage(
          icon: Icons.settings_rounded,
          title: s.Prof_Sign_In_Title,
          actionLabel: s.Prof_Sign_In,
          onAction: () => AppRoutes.signInAgain(context, AccountType.kitsu),
        ),
      );
    }
    if (!_loaded) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ProfileMessage(
                icon: Icons.cloud_off_outlined,
                title: s.Ksh_Load_Failed,
                actionLabel: s.Ksh_Retry,
                onAction: _load,
              ),
      );
    }
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => _load(force: true),
        child: CustomScrollView(
          slivers: [
            SettingsSliverHeader(title: title),
            SliverList.list(
              children: switch (widget.part) {
                KitsuSettingsPart.account => _accountRows(_account!),
                KitsuSettingsPart.notifications => _notificationRows(_notifications!),
              },
            ),
            SliverToBoxAdapter(child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom)),
          ],
        ),
      ),
    );
  }
}
