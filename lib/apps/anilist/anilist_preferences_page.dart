import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart' show PrefGroup, SettingsSliverHeader;
import 'package:mywatchlist/user/Anilist/anilist_quick_add.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_start_tab.dart';
import 'package:mywatchlist/widgets/common/select/select.dart';
import 'package:mywatchlist/widgets/common/tracker_add_status.dart';
import 'package:mywatchlist/widgets/common/tracker_youtube_player.dart';

/// AniList settings > AniList preferences: what the AniList app itself keeps (start page,
/// trailers, what the "+" of a title does, the status of added anime and manga), grouped like MyAnimeList's preference
/// pages. What AniList keeps in the account is on the "On AniList" pages of the hub.
class AnilistPreferencesPage extends StatelessWidget {
  const AnilistPreferencesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SettingsSliverHeader(title: s.Alsh_Prefs_Title),
          SliverList.list(
            children: [
              PrefGroup(
                title: s.Prefs_Sec_Display,
                children: const [
                  AnilistStartTabTile(),
                  TrackerYoutubeSwitch(tracker: AccountType.anilist),
                ],
              ),
              PrefGroup(
                title: s.Prefs_Sec_Adding,
                children: const [
                  AnilistQuickAddTile(),
                  TrackerAddStatusTile(tracker: AccountType.anilist, anime: true),
                  TrackerAddStatusTile(tracker: AccountType.anilist, anime: false),
                ],
              ),
            ],
          ),
          SliverToBoxAdapter(child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom)),
        ],
      ),
    );
  }
}

/// The tab the AniList app opens on, picked in a dialog.
class AnilistStartTabTile extends StatelessWidget {
  const AnilistStartTabTile({super.key});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return ValueListenableBuilder<AnilistTab>(
      valueListenable: AnilistStartTab.instance,
      builder: (context, tab, _) => ListTile(
        key: const ValueKey('anilist-start-tab'),
        contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
        leading: Icon(anilistTabIcon(tab)),
        title: Text(s.Prefs_Startup),
        subtitle: Text(anilistTabLabel(tab)),
        onTap: () async {
          final picked = await showDialog<AnilistTab>(
            context: context,
            builder: (context) => SimpleDialog(
              title: Text(s.Prefs_Startup),
              children: [
                for (final t in AnilistTab.values)
                  ListTile(
                    leading: Icon(anilistTabIcon(t)),
                    title: Text(anilistTabLabel(t)),
                    trailing: t == tab ? const Icon(Icons.check_rounded) : null,
                    onTap: () => Navigator.of(context).pop(t),
                  ),
              ],
            ),
          );
          if (picked != null) AnilistStartTab.instance.pick(picked);
        },
      ),
    );
  }
}

/// What the "+" of a title off the list does on AniList: add it at once with the status for
/// added titles, or open the AniList editor (MyAnimeList's "Add to list action" row and picker,
/// with AniList's own saved choice, [AnilistQuickAdd]).
class AnilistQuickAddTile extends StatelessWidget {
  const AnilistQuickAddTile({super.key});

  static List<SelectOption<AnilistQuickAddAction>> options() => [
        SelectOption(AnilistQuickAddAction.addToList, S.current.Prefs_Quick_Add_Direct,
            icon: Icons.playlist_add_rounded),
        SelectOption(AnilistQuickAddAction.openSheet, S.current.Prefs_Quick_Add_Sheet, icon: Icons.edit_outlined),
      ];

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    return ValueListenableBuilder<AnilistQuickAddAction>(
      valueListenable: AnilistQuickAdd.notifier,
      builder: (context, current, _) {
        final all = options();
        return ListTile(
          key: const ValueKey('anilist-quick-add-action'),
          contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
          leading: const Icon(Icons.add_circle_outline_rounded),
          title: Text(s.Prefs_Quick_Add_Action),
          subtitle: Text(s.Prefs_Quick_Add_Action_Desc),
          trailing: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 132),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    labelOf(all, current) ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
                  ),
                ),
                Icon(Icons.arrow_drop_down, color: theme.colorScheme.primary),
              ],
            ),
          ),
          onTap: () async {
            final picked = await showSelectSheet<AnilistQuickAddAction>(
              context,
              options: all,
              selected: current,
              title: s.Prefs_Quick_Add_Action,
            );
            if (picked != null) AnilistQuickAdd.set(picked);
          },
        );
      },
    );
  }
}
