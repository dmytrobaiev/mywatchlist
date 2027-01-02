import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_app_bar.dart';

/// The buttons of an AniList page bar, kept for the pages that build their own bar (the list,
/// Explore, the forum): the buttons of the AniList header ([AnilistBarButtons]: search,
/// bookmarks, calendar, bell, settings). The account switcher is the long press of the
/// Profile tab of the bottom bar, as on MyAnimeList.
class AnilistBarActions extends StatelessWidget {
  const AnilistBarActions({super.key, this.showSearch = true});

  final bool showSearch;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: AnilistBarButtons(showSearch: showSearch),
      );
}

/// The app bar of an AniList page pushed over the app: its title, then [AnilistBarActions].
class AnilistTopBar extends StatelessWidget implements PreferredSizeWidget {
  const AnilistTopBar({super.key, required this.title, this.bottom, this.showSearch = true});

  final String title;
  final PreferredSizeWidget? bottom;
  final bool showSearch;

  @override
  Size get preferredSize => Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) => AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: Colors.transparent,
        centerTitle: false,
        title: Text(title),
        bottom: bottom,
        actions: [AnilistBarActions(showSearch: showSearch)],
      );
}
