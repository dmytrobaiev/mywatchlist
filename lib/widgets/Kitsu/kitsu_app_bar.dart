import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:mywatchlist/screens/music/music_routes.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_app_settings_page.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_search_page.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/calendar/kitsu_calendar_page.dart';
import 'package:mywatchlist/widgets/Kitsu/notifications/kitsu_notification_bell.dart';

/// The header of the Kitsu app's tabs, built like MyAnimeList's home header: the logo (or
/// [title] / [titleWidget]) then the shortcut buttons ([KitsuBarButtons]). The account
/// switcher is the long press of the Profile tab, as on MyAnimeList; there is no sidebar.
class KitsuAppBar extends StatelessWidget implements PreferredSizeWidget {
  const KitsuAppBar({
    super.key,
    this.title,
    this.titleWidget,
    this.showSearch = true,
    this.showBookmarks = true,
    this.showMusic = true,
    this.showCalendar = true,
    this.showNotifications = true,
    this.showSettings = true,
    this.transparent = false,
    this.trailingActions = const [],
  });

  final String? title;
  final Widget? titleWidget;
  final bool showSearch;
  final bool showBookmarks;

  /// The music button (the home header only).
  final bool showMusic;
  final bool showCalendar;
  final bool showNotifications;
  final bool showSettings;
  final bool transparent;
  final List<Widget> trailingActions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight + 8);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: transparent ? Colors.transparent : theme.scaffoldBackgroundColor),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: kToolbarHeight,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
            child: Row(
              children: [
                Expanded(
                  child: Align(alignment: AlignmentDirectional.centerStart, child: _title(theme)),
                ),
                KitsuBarButtons(
                  showSearch: showSearch,
                  showBookmarks: showBookmarks,
                  showMusic: showMusic,
                  showCalendar: showCalendar,
                  showNotifications: showNotifications,
                  showSettings: showSettings,
                  trailingActions: trailingActions,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _title(ThemeData theme) {
    if (titleWidget != null) {
      return FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: titleWidget);
    }
    if (title != null) {
      return Text(title!, style: theme.textTheme.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    return CircleAvatar(
      radius: 18,
      backgroundImage: const AssetImage('assets/images/mwl-black-bg.png'),
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
    );
  }
}

/// The shortcut buttons of the Kitsu header, in MyAnimeList's order: search, bookmarks,
/// the Kitsu calendar, the Kitsu bell (unread badge) and the Kitsu settings.
class KitsuBarButtons extends StatelessWidget {
  const KitsuBarButtons({
    super.key,
    this.showSearch = true,
    this.showBookmarks = true,
    this.showMusic = false,
    this.showCalendar = true,
    this.showNotifications = true,
    this.showSettings = true,
    this.trailingActions = const [],
  });

  final bool showSearch;
  final bool showBookmarks;

  /// The music pages (AnimeThemes), in the search button's place: the home header only (the
  /// search is in the bottom bar).
  final bool showMusic;
  final bool showCalendar;
  final bool showNotifications;
  final bool showSettings;
  final List<Widget> trailingActions;

  static void openSearch(BuildContext context) => unawaited(Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const KitsuSearchPage())));

  static void openCalendar(BuildContext context) => unawaited(Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const KitsuCalendarPage())));

  static void openSettings(BuildContext context) => unawaited(Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const KitsuAppSettingsPage())));

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showMusic)
          _BarButton(
            key: const ValueKey('kitsu-bar-music'),
            icon: Icons.music_note_rounded,
            iconSize: 23,
            tooltip: s.Music_Title,
            onTap: () => unawaited(MusicRoutes.home(context)),
          ),
        if (showSearch && !showMusic)
          _BarButton(
            key: const ValueKey('kitsu-bar-search'),
            icon: Icons.search_rounded,
            iconSize: 23,
            tooltip: s.Hw_Search,
            onTap: () => openSearch(context),
          ),
        if (showBookmarks)
          _BarButton(
            key: const ValueKey('kitsu-bar-bookmarks'),
            icon: Icons.bookmark_outline_rounded,
            iconSize: 23.5,
            tooltip: s.Hw_Bookmarks,
            onTap: () => unawaited(AppRoutes.openBookmarks(context)),
          ),
        if (showCalendar)
          _BarButton(
            key: const ValueKey('kitsu-bar-calendar'),
            icon: Icons.calendar_today_rounded,
            iconSize: 20,
            tooltip: s.Hw_Calendar,
            onTap: () => openCalendar(context),
          ),
        if (showNotifications)
          const SizedBox(
            key: ValueKey('kitsu-bar-notifications'),
            width: 42,
            height: 44,
            child: KitsuNotificationBell(),
          ),
        if (showSettings)
          _BarButton(
            key: const ValueKey('kitsu-bar-settings'),
            icon: Icons.settings_outlined,
            iconSize: 22,
            tooltip: s.Hw_Settings,
            onTap: () => openSettings(context),
          ),
        ...trailingActions,
      ],
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({super.key, required this.icon, required this.tooltip, required this.onTap, this.iconSize = 23});

  final IconData icon;
  final double iconSize;
  final String tooltip;
  final VoidCallback onTap;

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
