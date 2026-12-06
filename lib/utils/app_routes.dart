import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/pages/Anilist/anilist_media_page.dart' show openAnilistMediaPage;
import 'package:mywatchlist/pages/Anilist/anilist_notifications_page.dart' show openAnilistNotifications;
import 'package:mywatchlist/pages/Anilist/anilist_user_profile_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_browse_screen.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_user_profile_page.dart';
import 'package:mywatchlist/pages/Simkl/simkl_user_profile_page.dart';
import 'package:mywatchlist/pages/settings/settings_section.dart';
import 'package:mywatchlist/pages/side_bar.dart';
import 'package:mywatchlist/screens/MAL/contentdetailedscreen.dart';
import 'package:mywatchlist/screens/bookmarks_screen.dart';
import 'package:mywatchlist/screens/calendar/calendar_screen.dart';
import 'package:mywatchlist/screens/home_screen.dart';
import 'package:mywatchlist/screens/mal_web/mal_chat_screen.dart';
import 'package:mywatchlist/screens/mal_web/messages_screen.dart';
import 'package:mywatchlist/screens/mal_web/notifications_screen.dart' show MalNotificationsScreen;
import 'package:mywatchlist/screens/manage_accounts_page.dart';
import 'package:mywatchlist/screens/search/general_search_screen.dart';
import 'package:mywatchlist/screens/search/search_filters.dart';
import 'package:mywatchlist/screens/settings/data_source_settings.dart';
import 'package:mywatchlist/screens/settings/about_settings.dart';
import 'package:mywatchlist/screens/settings/anime_manga_settings.dart';
import 'package:mywatchlist/screens/settings/backup_settings.dart';
import 'package:mywatchlist/screens/settings/download_settings.dart';
import 'package:mywatchlist/screens/settings/dub_settings.dart';
import 'package:mywatchlist/screens/settings/language_settings.dart';
import 'package:mywatchlist/screens/settings/list_prefs_settings.dart';
import 'package:mywatchlist/screens/settings/mal_home_settings.dart';
import 'package:mywatchlist/screens/settings/notifications_settings.dart';
import 'package:mywatchlist/screens/settings/prefs/sidebar_editor.dart';
import 'package:mywatchlist/screens/settings/settings_page.dart';
import 'package:mywatchlist/screens/settings/storage_settings.dart';
import 'package:mywatchlist/screens/settings/theme_settings.dart';
import 'package:mywatchlist/screens/settings/user_prefs_settings.dart';
import 'package:mywatchlist/screens/user_profile/user_profile_screen.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart' show AnilistSearchKind;
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind;
import 'package:mywatchlist/services/auth/anilist_auth_v2.dart';
import 'package:mywatchlist/services/auth/mal_auth_v2.dart';
import 'package:mywatchlist/services/auth/simkl_auth_v2.dart';
import 'package:mywatchlist/services/notifications/mal_hub.dart' show MalHubStatus, MalNotificationsHub;
import 'package:mywatchlist/services/notifications/mal_hub_poller.dart' show MalMessageLink;
import 'package:mywatchlist/services/notifications/notification_payload.dart'
    show NotificationPayload, PayloadKind;
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/base_user.dart' show AuthStatus;
import 'package:mywatchlist/user/user_anilist_v2.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show openLink;
import 'package:mywatchlist/widgets/Anilist/anilist_chips.dart' show openAnilistSearch;
import 'package:mywatchlist/widgets/Anilist/anilist_profile_view.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_page.dart';
import 'package:mywatchlist/widgets/Kitsu/calendar/kitsu_calendar_page.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart' show openKitsuTitle;
import 'package:mywatchlist/widgets/Kitsu/kitsu_profile_view.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar.dart';
import 'package:mywatchlist/widgets/Simkl/search/simkl_search_screen.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart' show openSimklTitle;
import 'package:mywatchlist/widgets/Simkl/simkl_profile_view.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_states.dart' show simklSignedIn;
import 'package:mywatchlist/widgets/user/profile/user_pop_sheet.dart';

export 'package:mywatchlist/pages/settings/settings_section.dart';

/// Cross-unit navigation: every feature links to another feature through these helpers,
/// so no unit has to import (or edit) another unit's screens.
///
/// Each helper pushes a [MaterialPageRoute] on the nearest navigator (no forced text
/// direction, so right-to-left languages keep working).
abstract final class AppRoutes {
  /// Pushes [page] on the navigator of [context]; the base of every helper below.
  static Future<T?> push<T>(BuildContext context, Widget page) {
    return Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));
  }

  /// Resolves the active tracker from [override], then [AccountBloc], then [UserManager],
  /// falling back to [AccountType.myanimelist].
  static AccountType _activeTracker(BuildContext context, {AccountType? override}) {
    if (override != null && override != AccountType.none) return override;
    try {
      final state = context.read<AccountBloc>().state;
      if (state is AccountLoaded && state.selectedAccountType != AccountType.none) {
        return state.selectedAccountType;
      }
    } catch (_) {
      // No AccountBloc above context.
    }
    final current = UserManager.instance.currentTracker;
    if (current != AccountType.none) return current;
    return AccountType.myanimelist;
  }

  /// Opens the settings hub (one tile per [SettingsSection]).
  static Future<void> openSettings(BuildContext context) =>
      push<void>(context, const SettingsPage());

  /// Opens one settings page directly, e.g. `openSettingsPage(context, SettingsSection.theme)`.
  static Future<void> openSettingsPage(
          BuildContext context, SettingsSection section) =>
      push<void>(context, settingsPageFor(section));

  /// The widget of a settings page (used by the hub and by [openSettingsPage]).
  static Widget settingsPageFor(SettingsSection section) {
    switch (section) {
      case SettingsSection.accounts:
        return const ManageAccountsPage();
      case SettingsSection.theme:
        return const ThemeSettings();
      case SettingsSection.language:
        return const LanguageSettings();
      case SettingsSection.homePage:
        return const HomeSettingsPage();
      case SettingsSection.sidebar:
        return const SidebarEditorPage();
      case SettingsSection.notifications:
        return const NotificationSettingsPage();
      case SettingsSection.userPreferences:
        return const UserPrefSettingsPage();
      case SettingsSection.listPreferences:
        return const ListPreferenceSettingsPage();
      case SettingsSection.animeManga:
        return const AnimeMangaSettingsPage();
      case SettingsSection.dub:
        return const DubSettingsPage();
      case SettingsSection.downloads:
        return const DownloadSettings();
      case SettingsSection.backup:
        return const BackupRestoreSettingsPage();
      case SettingsSection.storage:
        return const StorageSettingsPage();
      case SettingsSection.dataSources:
        return const DataSourceSettingsPage();
      case SettingsSection.about:
        return const AboutSettingsPage();
    }
  }

  /// Opens the About page (shortcut for `openSettingsPage(context, SettingsSection.about)`).
  static Future<void> openAbout(BuildContext context) =>
      openSettingsPage(context, SettingsSection.about);

  /// Opens the bookmarks screen (`lib/screens/bookmarks_screen.dart`) scoped to [tracker]
  /// (defaults to the active tracker).
  static Future<void> openBookmarks(BuildContext context, {AccountType? tracker}) {
    final active = _activeTracker(context, override: tracker);
    return push<void>(context, BookmarksScreen(tracker: active));
  }

  /// Opens the weekly airing calendar for [tracker] (defaults to the active tracker):
  /// AniList -> [AnilistCalendarPage], Kitsu -> [KitsuCalendarPage],
  /// Simkl -> [SimklCalendarPage], MyAnimeList -> [CalendarScreen].
  static Future<void> openCalendar(BuildContext context, {AccountType? tracker}) {
    final active = _activeTracker(context, override: tracker);
    final Widget page = switch (active) {
      AccountType.anilist => const AnilistCalendarPage(),
      AccountType.kitsu => const KitsuCalendarPage(),
      AccountType.simkl => const SimklCalendarPage(),
      AccountType.myanimelist || AccountType.none => const CalendarScreen(),
    };
    return push<void>(context, page);
  }

  /// Opens MyAnimeList's global search screen directly, with optional [query], [category]
  /// and [filters]. For ready-made MAL searches see the static entry points of
  /// [GeneralSearchScreen].
  static Future<void> openMalSearch(
    BuildContext context, {
    String? query,
    String category = SearchCategory.all,
    SearchFilters? filters,
  }) =>
      push<void>(
        context,
        GeneralSearchScreen(
          searchQuery: query,
          category: category,
          filters: filters,
          showBackButton: true,
        ),
      );

  /// Opens the active tracker's search screen (or [tracker]'s when explicitly provided):
  /// AniList -> [openAnilistSearch], Kitsu -> [KitsuBrowseScreen.search],
  /// Simkl -> [SimklSearchScreen], MyAnimeList -> [GeneralSearchScreen].
  static Future<void> openSearch(
    BuildContext context, {
    AccountType? tracker,
    String? query,
    String category = SearchCategory.all,
    SearchFilters? filters,
  }) {
    final active = _activeTracker(context, override: tracker);
    switch (active) {
      case AccountType.anilist:
        final alCategory = category == SearchCategory.manga ? 'manga' : 'anime';
        final alKind = switch (category) {
          SearchCategory.manga => AnilistSearchKind.manga,
          SearchCategory.character => AnilistSearchKind.characters,
          SearchCategory.person => AnilistSearchKind.staff,
          SearchCategory.user => AnilistSearchKind.users,
          _ => null,
        };
        openAnilistSearch(context, category: alCategory, text: query, kind: alKind);
        return Future<void>.value();
      case AccountType.kitsu:
        return push<void>(
          context,
          KitsuBrowseScreen.search(isAnime: category != SearchCategory.manga),
        );
      case AccountType.simkl:
        return push<void>(context, SimklSearchScreen(initialQuery: query));
      case AccountType.myanimelist:
      case AccountType.none:
        return openMalSearch(
          context,
          query: query,
          category: category,
          filters: filters,
        );
    }
  }

  /// The profile screen of [tracker] pushed as a page. AniList shows any public profile by
  /// username, Kitsu one by user id (a username that is not a number opens the signed-in
  /// profile), Simkl only the signed-in one.
  static Widget _profileScreen(AccountType tracker, String? username,
      {UserProfileTab? tab}) {
    switch (tracker) {
      case AccountType.anilist:
      case AccountType.kitsu:
      case AccountType.simkl:
        return TrackerProfileScreen(tracker: tracker, username: username);
      case AccountType.myanimelist:
      case AccountType.none:
        return UserProfileScreen(
            username: username, initialTab: tab ?? UserProfileTab.stats);
    }
  }

  /// Opens the profile of [username] on [tracker]; null [username] = the signed-in user.
  /// [tab] picks the MyAnimeList profile tab (another user's opens on their list by
  /// default); other trackers have a single profile page and ignore it.
  static Future<void> openUserProfile(
    BuildContext context, {
    required AccountType tracker,
    String? username,
    UserProfileTab? tab,
  }) =>
      push<void>(context, _profileScreen(tracker, username, tab: tab));

  /// Opens the list statistics of [username] on [tracker] (the profile, on its Stats tab);
  /// null [username] = the signed-in user.
  static Future<void> openUserStats(
    BuildContext context, {
    required AccountType tracker,
    String? username,
  }) =>
      push<void>(
          context, _profileScreen(tracker, username, tab: UserProfileTab.stats));

  /// Opens the quick profile sheet (header, main numbers, actions) of a MyAnimeList user;
  /// null [username] = the signed-in user. Other trackers open their full profile page.
  static Future<void> openUserPop(
    BuildContext context, {
    required AccountType tracker,
    String? username,
  }) {
    if (tracker != AccountType.myanimelist && tracker != AccountType.none) {
      return openUserProfile(context, tracker: tracker, username: username);
    }
    return showUserPopSheet(context, username: username);
  }

  /// Opens the anime or manga detail screen of MAL id [id] ([category] = `anime` | `manga`).
  static Future<void> openContent(BuildContext context,
          {required int id, String category = 'anime'}) =>
      push<void>(
        context,
        ContentDetailedScreen(node: null, id: id, category: category),
      );

  /// Opens [tracker]'s native anime or manga detail screen for its own [id].
  static Future<void> openTrackerContent(
    BuildContext context, {
    required AccountType tracker,
    required int id,
    String category = 'anime',
  }) {
    switch (tracker) {
      case AccountType.anilist:
        return openAnilistMediaPage(context, id: id);
      case AccountType.kitsu:
        return openKitsuTitle(
          context,
          kind: category == 'manga' ? KitsuMediaKind.manga : KitsuMediaKind.anime,
          id: '$id',
        );
      case AccountType.simkl:
        return openSimklTitle(context, simklId: id);
      case AccountType.myanimelist:
      case AccountType.none:
        return openContent(context, id: id, category: category);
    }
  }

  /// Opens the MyAnimeList private messages on the inbox, or on the sent box with [sent].
  static Future<void> openMalMessages(BuildContext context, {bool sent = false}) =>
      push<void>(context, MalMessagesScreen(initialTab: sent ? 1 : 0));

  /// Opens the chat that holds MyAnimeList message [id] (a message of the sent box with
  /// [sent]). Only the id is known (a notification, a link): the person comes from MAL.
  static Future<void> openMalMessage(BuildContext context,
          {required int id, bool sent = false, int? threadId}) =>
      push<void>(
        context,
        MalChatScreen(counterpart: '', messageId: id, messageSent: sent, messageThreadId: threadId),
      );

  /// Opens the login screen (tracker picker), replacing nothing.
  static Future<void> openLogin(BuildContext context) =>
      Navigator.of(context).pushNamed<void>('/login');

  /// Opens the tracker manager (connect, switch, sign out).
  static Future<void> openManageAccounts(BuildContext context) =>
      push<void>(context, const ManageAccountsPage());

  /// Opens the sidebar of the home shell; outside the shell, pushes it as a page.
  static void openSidebar(BuildContext context) {
    final shell = HomeShell.maybeOf(context);
    if (shell != null) {
      shell.openSidebar();
      return;
    }
    unawaited(push<void>(
      context,
      const Scaffold(body: SafeArea(child: AppSidebar())),
    ));
  }

  /// Starts the sign-in flow of [tracker] again (session expired). OAuth trackers open
  /// their browser flow directly; Kitsu (username/password) opens the tracker manager.
  static Future<void> signInAgain(BuildContext context, AccountType tracker) async {
    switch (tracker) {
      case AccountType.myanimelist:
        await MalAuthV2().handleSignIn(context: context);
      case AccountType.anilist:
        await AnilistAuthV2().handleSignIn(context: context);
      case AccountType.simkl:
        await SimklAuthV2().handleSignIn(context: context);
      case AccountType.kitsu:
        await openManageAccounts(context);
      case AccountType.none:
        await openLogin(context);
    }
  }

  /// Switches the active account to [target] when it is connected and differs from the
  /// currently active account.
  static void _switchTrackerForNotification(BuildContext context, AccountType target) {
    if (target == AccountType.none) return;
    AccountBloc? bloc;
    try {
      bloc = context.read<AccountBloc>();
    } catch (_) {
      return;
    }
    final state = bloc.state;
    final current = state is AccountLoaded ? state.selectedAccountType : AccountType.none;
    if (current == target) return;
    final inBloc = state is AccountLoaded &&
        state.availableAccounts.any((a) => a.typeAcc == target);
    final connected = inBloc || UserManager.instance.isAuthenticated(target);
    if (!connected) return;
    bloc.add(ChangeAccountEvent(target));
  }

  /// Routes a notification payload (parsed via [NotificationPayload.parse]); unknown or
  /// empty payloads do nothing. When the payload targets another connected tracker, switches
  /// the active account to that tracker first, then opens its native destination screen.
  static Future<void> openFromNotification(
      BuildContext context, String? payload) async {
    final parsed = NotificationPayload.parse(payload);
    if (parsed == null) return;
    final target = parsed.tracker;
    _switchTrackerForNotification(context, target);
    switch (parsed.kind) {
      case PayloadKind.anime:
        final id = parsed.intId;
        if (id != null) {
          await openTrackerContent(context, tracker: target, id: id, category: 'anime');
        }
      case PayloadKind.manga:
        final id = parsed.intId;
        if (id != null) {
          await openTrackerContent(context, tracker: target, id: id, category: 'manga');
        }
      case PayloadKind.calendar:
        await openCalendar(context, tracker: target);
      case PayloadKind.bookmarks:
        await openBookmarks(context, tracker: target);
      case PayloadKind.notifications:
        switch (target) {
          case AccountType.anilist:
            await openAnilistNotifications(context);
          case AccountType.myanimelist:
            await MalNotificationsScreen.open(context);
          case AccountType.kitsu:
          case AccountType.simkl:
          case AccountType.none:
            break;
        }
      case PayloadKind.message:
        final id = parsed.intId;
        if (id != null) {
          await openMalMessage(context, id: id, threadId: parsed.intExtra);
        }
      case PayloadKind.messages:
        await openMalMessages(context);
      case PayloadKind.hub:
        final link = MalMessageLink.parse(parsed.extra);
        if (link != null) {
          if (link.isThread) {
            await openMalMessage(
              context,
              id: link.id!,
              sent: link.sent,
              threadId: link.threadId,
            );
          } else {
            await openMalMessages(context, sent: link.sent);
          }
          return;
        }
        final hub = MalNotificationsHub.instance;
        final itemId = parsed.id;
        if (itemId != null && hub.access == MalHubStatus.ready) {
          unawaited(() async {
            if (!hub.items.any((i) => i.id == itemId)) await hub.refresh(quiet: true);
            final matches = hub.items.where((i) => i.id == itemId && !i.isRead).toList();
            if (matches.isNotEmpty) await hub.markRead(matches);
          }());
        }
        final url = parsed.extra;
        if (url == null) {
          await MalNotificationsScreen.open(context);
        } else {
          await openLink(context, url, confirm: false);
        }
    }
  }

  /// Display name of a tracker (brand names, never translated).
  static String trackerLabel(AccountType tracker) {
    switch (tracker) {
      case AccountType.myanimelist:
        return 'MyAnimeList';
      case AccountType.anilist:
        return 'AniList';
      case AccountType.kitsu:
        return 'Kitsu';
      case AccountType.simkl:
        return 'Simkl';
      case AccountType.none:
        return '';
    }
  }
}

enum NotificationRouteKind {
  content,
  calendar,
  bookmarks,
  notifications,
  malHub,
  malMessage,
  malMessages,
}

/// Destination encoded in a local notification payload (wrapper around [NotificationPayload]
/// preserving the historical API for callers and tests).
class NotificationRoute {
  final NotificationRouteKind kind;

  /// The tracker targeted by the payload (defaults to [AccountType.myanimelist] for legacy
  /// untagged payloads).
  final AccountType tracker;
  final String? category;

  /// The content id (on [tracker]), or the MAL message id.
  final int? id;

  /// A message (or box) of the sent box.
  final bool sent;

  /// The message's thread, when the payload has it.
  final int? threadId;

  /// MAL hub notification item id, when the payload carries one.
  final String? hubItemId;

  /// Target url of a MAL hub payload, when present.
  final String? url;

  const NotificationRoute._(
    this.kind, {
    this.tracker = AccountType.myanimelist,
    this.category,
    this.id,
    this.sent = false,
    this.threadId,
    this.hubItemId,
    this.url,
  });

  /// Payload for the detail screen of [category] (`anime` | `manga`) [id].
  ///
  /// When [tracker] is omitted, returns the legacy `anime:<id>` / `manga:<id>` string; when
  /// [tracker] is provided, returns the tracker-tagged [NotificationPayload] string.
  static String contentPayload(String category, int id, {AccountType? tracker}) {
    if (tracker != null && tracker != AccountType.none) {
      final payload = category == 'manga'
          ? NotificationPayload.manga(tracker, id)
          : NotificationPayload.anime(tracker, id);
      return payload.encode();
    }
    return '$category:$id';
  }

  /// Parses [payload] via [NotificationPayload.parse]; null when empty, unknown or a legacy
  /// non-message `malhub:` payload (which stays with `openMalHubPayload`).
  static NotificationRoute? parse(String? payload) {
    final parsed = NotificationPayload.parse(payload);
    if (parsed == null) return null;
    switch (parsed.kind) {
      case PayloadKind.anime:
        return NotificationRoute._(
          NotificationRouteKind.content,
          tracker: parsed.tracker,
          category: 'anime',
          id: parsed.intId,
        );
      case PayloadKind.manga:
        return NotificationRoute._(
          NotificationRouteKind.content,
          tracker: parsed.tracker,
          category: 'manga',
          id: parsed.intId,
        );
      case PayloadKind.calendar:
        return NotificationRoute._(
          NotificationRouteKind.calendar,
          tracker: parsed.tracker,
        );
      case PayloadKind.bookmarks:
        return NotificationRoute._(
          NotificationRouteKind.bookmarks,
          tracker: parsed.tracker,
        );
      case PayloadKind.notifications:
        if (parsed.isLegacy) return null;
        return NotificationRoute._(
          NotificationRouteKind.notifications,
          tracker: parsed.tracker,
        );
      case PayloadKind.message:
        return NotificationRoute._(
          NotificationRouteKind.malMessage,
          tracker: parsed.tracker,
          id: parsed.intId,
          threadId: parsed.intExtra,
        );
      case PayloadKind.messages:
        return NotificationRoute._(
          NotificationRouteKind.malMessages,
          tracker: parsed.tracker,
        );
      case PayloadKind.hub:
        final link = MalMessageLink.parse(parsed.extra);
        if (link != null) {
          return link.isThread
              ? NotificationRoute._(
                  NotificationRouteKind.malMessage,
                  tracker: parsed.tracker,
                  id: link.id,
                  sent: link.sent,
                  threadId: link.threadId,
                )
              : NotificationRoute._(
                  NotificationRouteKind.malMessages,
                  tracker: parsed.tracker,
                  sent: link.sent,
                );
        }
        if (parsed.isLegacy) return null;
        return NotificationRoute._(
          NotificationRouteKind.malHub,
          tracker: parsed.tracker,
          hubItemId: parsed.id,
          url: parsed.extra,
        );
    }
  }
}

/// A pushed profile page of AniList, Kitsu or Simkl: the tracker's profile view with a back
/// button when the account is connected (or when another AniList user is shown), else the
/// tracker's own sign-in prompt under a plain app bar.
@visibleForTesting
class TrackerProfileScreen extends StatelessWidget {
  final AccountType tracker;
  final String? username;

  const TrackerProfileScreen({super.key, required this.tracker, this.username});

  @override
  Widget build(BuildContext context) {
    switch (tracker) {
      case AccountType.anilist:
        if (username != null) {
          return Scaffold(
              body: AnilistProfileView(username: username, showBack: true));
        }
        return _own(
          UserAnilistV2.instance,
          signedIn: (u) => u.status == AuthStatus.AUTHENTICATED,
          view: (u) => AnilistProfileView(key: ValueKey(u.username), showBack: true),
          prompt: const AnilistUserProfilePage(isSelf: true),
        );
      case AccountType.kitsu:
        final id = username == null ? null : int.tryParse(username!.trim());
        if (id != null) {
          return Scaffold(
              body: KitsuProfileView(userId: '$id', showBack: true));
        }
        return _own(
          UserKitsuV2.instance,
          signedIn: (u) => u.status == AuthStatus.AUTHENTICATED,
          view: (u) => KitsuProfileView(key: ValueKey(u.username), showBack: true),
          prompt: const KitsuUserProfilePage(isSelf: true),
        );
      case AccountType.simkl:
        return _own(
          UserSimklV2.instance,
          signedIn: (_) => simklSignedIn,
          view: (u) => SimklProfileView(key: ValueKey(u.username), showBack: true),
          prompt: const SimklUserProfilePage(isSelf: true),
        );
      case AccountType.myanimelist:
      case AccountType.none:
        return UserProfileScreen(username: username);
    }
  }

  Widget _own<U extends ChangeNotifier>(
    U user, {
    required bool Function(U user) signedIn,
    required Widget Function(U user) view,
    required Widget prompt,
  }) {
    return ListenableBuilder(
      listenable: user,
      builder: (context, _) => signedIn(user)
          ? Scaffold(body: view(user))
          : Scaffold(appBar: AppBar(), body: prompt),
    );
  }
}
