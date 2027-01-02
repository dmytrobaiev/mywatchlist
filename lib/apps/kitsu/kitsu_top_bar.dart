import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_app_bar.dart';

/// The buttons of a Kitsu page bar, kept for the pages that build their own bar (the list,
/// Explore, the feed): the buttons of the Kitsu header ([KitsuBarButtons]: search, bookmarks,
/// calendar, bell, settings). The account switcher is the long press of the Profile tab of the
/// bottom bar, as on MyAnimeList.
class KitsuBarActions extends StatelessWidget {
  const KitsuBarActions({super.key, this.showSearch = true});

  final bool showSearch;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: KitsuBarButtons(showSearch: showSearch),
      );
}

/// The app bar of a Kitsu page pushed over the app: its title, then [KitsuBarActions].
class KitsuTopBar extends StatelessWidget implements PreferredSizeWidget {
  const KitsuTopBar({super.key, required this.title, this.bottom, this.showSearch = true});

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
        actions: [KitsuBarActions(showSearch: showSearch)],
      );
}

/// The title row of a Kitsu page whose own app bar stays (the list, Explore): [leading] or
/// [title], then [KitsuBarActions].
class KitsuTitleRow extends StatelessWidget {
  const KitsuTitleRow({super.key, this.title, this.leading, this.showSearch = true});

  final String? title;
  final Widget? leading;
  final bool showSearch;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          const SizedBox(width: 16),
          if (leading != null) leading!,
          if (title != null)
            Expanded(
              child: Text(title!,
                  style: Theme.of(context).textTheme.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          if (title == null) const Spacer(),
          KitsuBarActions(showSearch: showSearch),
        ],
      );
}
