import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:mywatchlist/apps/simkl/simkl_settings_page.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/simkl_calendar_screen.dart';
import 'package:mywatchlist/pages/Simkl/simkl_search_all_page.dart';
import 'package:mywatchlist/utils/app_routes.dart';

/// The header of the Simkl app's tabs, built like MyAnimeList's home header: the logo (or
/// [title] / [titleWidget]) then the shortcut buttons: search over every Simkl catalogue,
/// bookmarks, the Simkl calendar and the Simkl settings. The account switcher is the long
/// press of the Profile tab, as on MyAnimeList; there is no sidebar.
class SimklAppBar extends StatelessWidget implements PreferredSizeWidget {
  const SimklAppBar({
    super.key,
    this.title,
    this.titleWidget,
    this.showSearch = true,
    this.showBookmarks = true,
    this.showCalendar = true,
    this.showSettings = true,
    this.transparent = false,
    this.trailingActions = const [],
  });

  final String? title;
  final Widget? titleWidget;
  final bool showSearch;
  final bool showBookmarks;
  final bool showCalendar;
  final bool showSettings;
  final bool transparent;
  final List<Widget> trailingActions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight + 8);

  static void openSearch(BuildContext context) => unawaited(Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const SimklSearchAllPage())));

  static void openCalendar(BuildContext context) => unawaited(Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const SimklCalendarScreen())));

  static void openSettings(BuildContext context) => unawaited(Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const SimklSettingsPage())));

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
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Align(alignment: AlignmentDirectional.centerStart, child: _title(theme)),
                ),
                _actions(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _title(ThemeData theme) {
    // The list's Movies / TV shows / Anime switch shrinks rather than overflows.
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

  Widget _actions(BuildContext context) {
    final s = S.current;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showSearch)
          _BarButton(
            key: const ValueKey('simkl-bar-search'),
            icon: Icons.search_rounded,
            iconSize: 23,
            tooltip: s.Hw_Search,
            onTap: () => openSearch(context),
          ),
        if (showBookmarks)
          _BarButton(
            key: const ValueKey('simkl-bar-bookmarks'),
            icon: Icons.bookmark_outline_rounded,
            iconSize: 23.5,
            tooltip: s.Hw_Bookmarks,
            onTap: () => unawaited(AppRoutes.openBookmarks(context)),
          ),
        if (showCalendar)
          _BarButton(
            key: const ValueKey('simkl-bar-calendar'),
            icon: Icons.calendar_today_rounded,
            iconSize: 20,
            tooltip: s.Hw_Calendar,
            onTap: () => openCalendar(context),
          ),
        if (showSettings)
          _BarButton(
            key: const ValueKey('simkl-bar-settings'),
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
