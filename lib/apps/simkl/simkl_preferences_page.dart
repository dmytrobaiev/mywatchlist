import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart' show PrefGroup, SettingsSliverHeader;
import 'package:mywatchlist/services/api/SimKl/simkl_title_language.dart';
import 'package:mywatchlist/user/Simkl/simkl_quick_add.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show launchWebView;
import 'package:mywatchlist/widgets/Simkl/simkl_start_tab.dart';
import 'package:mywatchlist/widgets/common/select/select.dart';
import 'package:mywatchlist/widgets/common/tracker_add_status.dart';
import 'package:mywatchlist/widgets/common/tracker_youtube_player.dart';

const EdgeInsetsGeometry _tilePadding = EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4);

/// Simkl settings > Simkl preferences: what the Simkl app itself keeps (start page, the "+"
/// of a title, the status of added titles, trailers) and what Simkl keeps in the account on
/// simkl.com (title language and the rest), grouped like MyAnimeList's preference pages.
class SimklPreferencesPage extends StatelessWidget {
  const SimklPreferencesPage({super.key});

  static const String simklSettingsUrl = 'https://simkl.com/settings/';

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SettingsSliverHeader(title: s.Ssh_Prefs_Title),
          SliverList.list(
            children: [
              PrefGroup(
                title: s.Prefs_Sec_Display,
                children: const [
                  SimklStartTabTile(),
                  TrackerYoutubeSwitch(tracker: AccountType.simkl),
                ],
              ),
              PrefGroup(
                title: s.Prefs_Sec_Adding,
                children: [
                  const SimklQuickAddTile(),
                  TrackerAddStatusTile(tracker: AccountType.simkl, anime: true, title: s.Tas_Add_Titles),
                ],
              ),
              PrefGroup(
                title: s.Ssh_Sec_On_Simkl,
                children: [
                  ListTile(
                    key: const ValueKey('simkl-title-language'),
                    contentPadding: _tilePadding,
                    leading: const Icon(Icons.translate_rounded),
                    title: Text(s.Skm_Settings_Title_Language),
                    subtitle: Text(switch (SimklTitlePreference.language) {
                      SimklTitleLanguage.english => s.Skm_Title_English,
                      SimklTitleLanguage.romaji => s.Skm_Title_Romaji,
                      SimklTitleLanguage.original => s.Skm_Title_Original,
                    }),
                    trailing: const Icon(Icons.open_in_new_rounded),
                    // Simkl keeps it in the account: it is changed on simkl.com and read from there.
                    onTap: () => launchWebView(simklSettingsUrl, context: context),
                  ),
                  ListTile(
                    key: const ValueKey('simkl-account-on-site'),
                    contentPadding: _tilePadding,
                    leading: const Icon(Icons.manage_accounts_outlined),
                    title: Text(s.Skm_Settings_On_Simkl),
                    subtitle: Text(s.Skm_Settings_On_Simkl_Desc),
                    trailing: const Icon(Icons.open_in_new_rounded),
                    onTap: () => launchWebView(simklSettingsUrl, context: context),
                  ),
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

/// The tab the Simkl app opens on, picked in a dialog.
class SimklStartTabTile extends StatelessWidget {
  const SimklStartTabTile({super.key});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return ValueListenableBuilder<SimklTab>(
      valueListenable: SimklStartTab.instance,
      builder: (context, tab, _) => ListTile(
        key: const ValueKey('simkl-start-tab'),
        contentPadding: _tilePadding,
        leading: Icon(simklTabIcon(tab)),
        title: Text(s.Prefs_Startup),
        subtitle: Text(simklTabLabel(tab)),
        onTap: () async {
          final picked = await showDialog<SimklTab>(
            context: context,
            builder: (context) => SimpleDialog(
              title: Text(s.Prefs_Startup),
              children: [
                for (final t in SimklTab.values)
                  ListTile(
                    leading: Icon(simklTabIcon(t)),
                    title: Text(simklTabLabel(t)),
                    trailing: t == tab ? const Icon(Icons.check_rounded) : null,
                    onTap: () => Navigator.of(context).pop(t),
                  ),
              ],
            ),
          );
          if (picked != null) SimklStartTab.instance.pick(picked);
        },
      ),
    );
  }
}

/// What the "+" of a title off the list does on Simkl: add it at once or open the edit sheet
/// (MyAnimeList's "Add to list action" row and picker, with Simkl's own saved choice).
class SimklQuickAddTile extends StatelessWidget {
  const SimklQuickAddTile({super.key});

  static List<SelectOption<SimklQuickAddAction>> options() => [
        SelectOption(SimklQuickAddAction.addToList, S.current.Prefs_Quick_Add_Direct,
            icon: Icons.playlist_add_rounded),
        SelectOption(SimklQuickAddAction.openSheet, S.current.Prefs_Quick_Add_Sheet, icon: Icons.edit_outlined),
      ];

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    return ValueListenableBuilder<SimklQuickAddAction>(
      valueListenable: SimklQuickAdd.notifier,
      builder: (context, current, _) {
        final all = options();
        return ListTile(
          key: const ValueKey('simkl-quick-add-action'),
          contentPadding: _tilePadding,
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
            final picked = await showSelectSheet<SimklQuickAddAction>(
              context,
              options: all,
              selected: current,
              title: s.Prefs_Quick_Add_Action,
            );
            if (picked != null) SimklQuickAdd.set(picked);
          },
        );
      },
    );
  }
}
