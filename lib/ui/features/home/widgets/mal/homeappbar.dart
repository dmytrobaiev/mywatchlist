import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/social/views/mal_web/notifications_screen.dart' show MalNotificationsScreen;
import 'package:mywatchlist/data/services/auth/mal_web_session.dart' show MalWebSession;
import 'package:mywatchlist/data/services/notifications/mal_hub.dart' show MalNotificationsHub;
import 'package:mywatchlist/data/services/user/accounts/account_bloc.dart';
import 'package:mywatchlist/data/services/user/accounts/active_tracker_session.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:mywatchlist/ui/features/social/widgets/anilist/notifications/anilist_notification_bell.dart';
import 'package:mywatchlist/ui/features/social/widgets/mal_web/notification_tiles.dart' show MalNotificationsBell;

/// The header of the home tabs: logo (or [titleWidget]) and the shortcut buttons.
///
/// Search now lives on its own bottom navigation tab, so [showSearch] defaults
/// to `false`. Account switching lives on the right-most Profile tab long-press
/// menu (the sidebar and top-right avatar have been removed).
class AppBarHome extends StatelessWidget implements PreferredSizeWidget {
  /// Kept for source compatibility with callers; unused now that the top-right
  /// account avatar has been removed.
  final VoidCallback? onUiChange;
  final Widget? titleWidget;
  final String? title;

  /// Kept for source compatibility; top-right avatar is no longer shown.
  final bool showAvatar;
  final bool showSearch;
  final bool showBookmarks;
  final bool showCalendar;
  final bool showMessages;
  final bool showSettings;

  /// Settings sit before the bell (My List) instead of at the end (home).
  final bool settingsBeforeNotifications;

  /// The active tracker's notification bell (MyAnimeList and AniList).
  final bool showNotifications;
  final bool transparent;
  final Color? backgroundColor;
  final VoidCallback? onSearchTap;
  final VoidCallback? onBookmarksTap;
  final VoidCallback? onCalendarTap;
  final VoidCallback? onSettingsTap;
  final MalWebSession? malSession;
  final List<Widget> trailingActions;

  const AppBarHome({
    super.key,
    this.onUiChange,
    this.titleWidget,
    this.title,
    this.showAvatar = false,
    this.showSearch = false,
    this.showBookmarks = true,
    this.showCalendar = true,
    this.showMessages = false,
    this.showSettings = false,
    this.settingsBeforeNotifications = false,
    this.showNotifications = true,
    this.transparent = false,
    this.backgroundColor,
    this.onSearchTap,
    this.onBookmarksTap,
    this.onCalendarTap,
    this.onSettingsTap,
    this.malSession,
    this.trailingActions = const [],
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight + 8);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: transparent
            ? Colors.transparent
            : backgroundColor ?? theme.scaffoldBackgroundColor,
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: kToolbarHeight,
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _buildTitle(context, theme),
                  ),
                ),
                _buildActionButtons(context, theme),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTitle(BuildContext context, ThemeData theme) {
    if (titleWidget != null) return titleWidget!;
    if (title != null) {
      return Text(title!, style: theme.textTheme.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    return CircleAvatar(
      radius: 18,
      backgroundImage: const AssetImage('assets/images/mwl-black-bg.png'),
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
    );
  }

  Widget _buildActionButtons(BuildContext context, ThemeData theme) {
    if (!(showSearch ||
        showBookmarks ||
        showCalendar ||
        showMessages ||
        showSettings ||
        showNotifications ||
        trailingActions.isNotEmpty)) {
      return const SizedBox.shrink();
    }
    final s = S.current;
    final settings = _BarButton(
      icon: Icons.settings_outlined,
      iconSize: 22.0,
      tooltip: s.Hw_Settings,
      onTap: onSettingsTap ?? () => unawaited(AppRoutes.openSettings(context)),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showSearch)
          _BarButton(
            icon: Icons.search_rounded,
            iconSize: 23.0,
            tooltip: s.Hw_Search,
            onTap: onSearchTap ?? () => unawaited(AppRoutes.openSearch(context)),
          ),
        if (showBookmarks)
          _BarButton(
            icon: Icons.bookmark_outline_rounded,
            iconSize: 23.5,
            tooltip: s.Hw_Bookmarks,
            onTap: onBookmarksTap ?? () => unawaited(AppRoutes.openBookmarks(context)),
          ),
        if (showCalendar)
          _BarButton(
            icon: Icons.calendar_today_rounded,
            iconSize: 20.0,
            tooltip: s.Hw_Calendar,
            onTap: onCalendarTap ?? () => unawaited(AppRoutes.openCalendar(context)),
          ),
        if (showMessages)
          _AccountTrackerBuilder(
            builder: (context, tracker) => tracker == AccountType.myanimelist
                ? _MalMessagesButton(session: malSession)
                : const SizedBox.shrink(),
          ),
        if (showSettings && settingsBeforeNotifications) settings,
        if (showNotifications)
          _AccountTrackerBuilder(
            builder: (context, tracker) => switch (tracker) {
              AccountType.myanimelist => const MalBellWithLabel(),
              AccountType.anilist => const _AnilistBell(),
              _ => const SizedBox.shrink(),
            },
          ),
        if (showSettings && !settingsBeforeNotifications) settings,
        ...trailingActions,
      ],
    );
  }
}

class _MalMessagesButton extends StatelessWidget {
  final MalWebSession? session;

  const _MalMessagesButton({this.session});

  @override
  Widget build(BuildContext context) {
    final active = session ?? MalWebSession.instance;
    return ListenableBuilder(
      listenable: active,
      builder: (context, _) {
        if (!active.isConnected) return const SizedBox.shrink();
        return _BarButton(
          icon: Icons.mail_outline_rounded,
          iconSize: 22,
          tooltip: S.current.Pm_Title,
          onTap: () => unawaited(AppRoutes.openMalMessages(context)),
        );
      },
    );
  }
}

class _AnilistBell extends StatelessWidget {
  const _AnilistBell();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: IconButton.styleFrom(
          iconSize: 23.5,
          foregroundColor: theme.colorScheme.onSurface,
          fixedSize: const Size(42, 44),
          minimumSize: const Size(42, 44),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
        ),
      ),
      child: const AnilistNotificationBell(),
    );
  }
}

class _BarButton extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final String tooltip;
  final VoidCallback onTap;

  const _BarButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconSize = 23,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: iconSize),
      tooltip: tooltip,
      onPressed: onTap,
      color: Theme.of(context).colorScheme.onSurface,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 42, height: 44),
      padding: EdgeInsets.zero,
    );
  }
}

/// The MAL bell with a spoken label that carries the count ("Notifications, 25 unread"):
/// the badge alone would be read as a bare number.
class MalBellWithLabel extends StatelessWidget {
  const MalBellWithLabel({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: MalNotificationsHub.instance.unread,
      child: const MalNotificationsBell(),
      builder: (context, count, bell) => Semantics(
        container: true,
        button: true,
        excludeSemantics: true,
        label: bellSemanticsLabel(count),
        onTap: () => unawaited(MalNotificationsScreen.open(context)),
        child: bell,
      ),
    );
  }
}

/// What a screen reader says for the bell with [unread] notifications.
String bellSemanticsLabel(int unread) =>
    unread > 0 ? S.current.Mpl_Bell_Unread(unread) : S.current.Mn_Title;

class _AccountTrackerBuilder extends StatelessWidget {
  const _AccountTrackerBuilder({required this.builder});

  final Widget Function(BuildContext context, AccountType tracker) builder;

  @override
  Widget build(BuildContext context) {
    AccountBloc? bloc;
    try {
      bloc = context.read<AccountBloc>();
    } catch (_) {
      bloc = null;
    }
    if (bloc == null) {
      return builder(context, ActiveTrackerSession.current.active);
    }
    return BlocSelector<AccountBloc, AccountState, AccountType>(
      bloc: bloc,
      selector: (state) =>
          state is AccountLoaded ? state.selectedAccountType : AccountType.none,
      builder: builder,
    );
  }
}
