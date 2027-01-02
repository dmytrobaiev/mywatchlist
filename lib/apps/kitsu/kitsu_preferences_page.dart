import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart' show PrefGroup, SettingsSliverHeader;
import 'package:mywatchlist/user/Kitsu/kitsu_quick_add.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_start_tab.dart';
import 'package:mywatchlist/widgets/common/select/select.dart';
import 'package:mywatchlist/widgets/common/tracker_add_status.dart';
import 'package:mywatchlist/widgets/common/tracker_youtube_player.dart';

/// Kitsu settings > Kitsu preferences: what the Kitsu app itself keeps (start page, trailers,
/// what the "+" of a title does, the status of added anime and manga), grouped like
/// MyAnimeList's preference pages. What Kitsu keeps in the account is on the "On Kitsu" pages
/// of the hub.
class KitsuPreferencesPage extends StatelessWidget {
  const KitsuPreferencesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SettingsSliverHeader(title: s.Ksh_Prefs_Title),
          SliverList.list(
            children: [
              PrefGroup(
                title: s.Prefs_Sec_Display,
                children: const [
                  KitsuStartTabTile(),
                  TrackerYoutubeSwitch(tracker: AccountType.kitsu),
                ],
              ),
              PrefGroup(
                title: s.Prefs_Sec_Adding,
                children: const [
                  KitsuQuickAddTile(),
                  TrackerAddStatusTile(tracker: AccountType.kitsu, anime: true),
                  TrackerAddStatusTile(tracker: AccountType.kitsu, anime: false),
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

/// The tab the Kitsu app opens on, picked in a dialog.
class KitsuStartTabTile extends StatelessWidget {
  const KitsuStartTabTile({super.key});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return ValueListenableBuilder<KitsuTab>(
      valueListenable: KitsuStartTab.instance,
      builder: (context, tab, _) => ListTile(
        key: const ValueKey('kitsu-start-tab'),
        contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
        leading: Icon(kitsuTabIcon(tab)),
        title: Text(s.Prefs_Startup),
        subtitle: Text(kitsuTabLabel(tab)),
        onTap: () async {
          final picked = await showDialog<KitsuTab>(
            context: context,
            builder: (context) => SimpleDialog(
              title: Text(s.Prefs_Startup),
              children: [
                for (final t in KitsuTab.values)
                  ListTile(
                    leading: Icon(kitsuTabIcon(t)),
                    title: Text(kitsuTabLabel(t)),
                    trailing: t == tab ? const Icon(Icons.check_rounded) : null,
                    onTap: () => Navigator.of(context).pop(t),
                  ),
              ],
            ),
          );
          if (picked != null) KitsuStartTab.instance.pick(picked);
        },
      ),
    );
  }
}

/// What the "+" of a title off the library does on Kitsu: add it at once with the status for
/// added titles, or open the Kitsu edit sheet (MyAnimeList's "Add to list action" row and
/// picker, with Kitsu's own saved choice, [KitsuQuickAdd]).
class KitsuQuickAddTile extends StatelessWidget {
  const KitsuQuickAddTile({super.key});

  static List<SelectOption<KitsuQuickAddAction>> options() => [
        SelectOption(KitsuQuickAddAction.addToList, S.current.Prefs_Quick_Add_Direct,
            icon: Icons.playlist_add_rounded),
        SelectOption(KitsuQuickAddAction.openSheet, S.current.Prefs_Quick_Add_Sheet, icon: Icons.edit_outlined),
      ];

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    return ValueListenableBuilder<KitsuQuickAddAction>(
      valueListenable: KitsuQuickAdd.notifier,
      builder: (context, current, _) {
        final all = options();
        return ListTile(
          key: const ValueKey('kitsu-quick-add-action'),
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
            final picked = await showSelectSheet<KitsuQuickAddAction>(
              context,
              options: all,
              selected: current,
              title: s.Prefs_Quick_Add_Action,
            );
            if (picked != null) KitsuQuickAdd.set(picked);
          },
        );
      },
    );
  }
}
