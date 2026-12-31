import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/prefs/detail_tabs_editor.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/common/select/select.dart';

/// Settings page "Anime/Manga page settings" (DailyAL `AnimeMangaSettings`): detail page
/// switches, time zone, status of added entries and the order of the page sections. UI only:
/// every value lives in `PreferencesBloc`.
class AnimeMangaSettingsPage extends StatelessWidget {
  const AnimeMangaSettingsPage({super.key});

  static List<SelectOption<TimezonePref>> _timezoneOptions() => [
        SelectOption(TimezonePref.local, S.current.Prefs_Timezone_Local),
        SelectOption(TimezonePref.jst, S.current.Prefs_Timezone_Jst),
        SelectOption(TimezonePref.utc, S.current.Prefs_Timezone_Utc),
      ];

  static List<SelectOption<QuickAddAction>> _quickAddOptions() => [
        SelectOption(
          QuickAddAction.addToList,
          S.current.Prefs_Quick_Add_Direct,
          icon: Icons.playlist_add_rounded,
        ),
        SelectOption(
          QuickAddAction.openSheet,
          S.current.Prefs_Quick_Add_Sheet,
          icon: Icons.edit_outlined,
        ),
      ];

  /// Puts back the defaults of this page.
  static void _reset(PreferencesBloc bloc) {
    const d = ContentPreferences();
    bloc.add(ContentPreferencesChanged((p) => p.copyWith(
          themePlayerCorner: d.themePlayerCorner,
          showCountdownOnDetail: d.showCountdownOnDetail,
          showDetailBackground: d.showDetailBackground,
          showPrivateNotes: d.showPrivateNotes,
          hideScore: d.hideScore,
          hideForums: d.hideForums,
          hideClubs: d.hideClubs,
          hideForumsOnDetail: d.hideForumsOnDetail,
          hideForumsInSearch: d.hideForumsInSearch,
          hideClubsOnDetail: d.hideClubsOnDetail,
          hideClubsInSearch: d.hideClubsInSearch,
          hideClubsOnProfiles: d.hideClubsOnProfiles,
          globalSeasonalFilter: d.globalSeasonalFilter,
          timezone: d.timezone,
          defaultAnimeAddStatus: d.defaultAnimeAddStatus,
          defaultMangaAddStatus: d.defaultMangaAddStatus,
          quickAddAction: d.quickAddAction,
          animeTabs: d.animeTabs,
          mangaTabs: d.mangaTabs,
        )));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    return PrefsPage(
      trackerScoped: true,
      title: s.Anime_Manga_settings,
      onReset: _reset,
      trailingSlivers: const [DetailTabsEditor()],
      children: [
        PrefGroup(
          title: s.Prefs_Sec_Detail_Page,
          children: [
            PrefSwitchTile(
              icon: Icons.timer_outlined,
              title: s.Prefs_Countdown,
              subtitle: s.Prefs_Countdown_Desc,
              read: (p) => p.content.showCountdownOnDetail,
              toEvent: (v) =>
                  ContentPreferencesChanged((p) => p.copyWith(showCountdownOnDetail: v)),
            ),
            PrefSwitchTile(
              icon: Icons.wallpaper_outlined,
              title: s.Prefs_Detail_Bg,
              subtitle: s.Prefs_Detail_Bg_Desc,
              read: (p) => p.content.showDetailBackground,
              toEvent: (v) => ContentPreferencesChanged((p) => p.copyWith(showDetailBackground: v)),
            ),
            PrefSelectTile<ThemePlayerCorner>(
              icon: Icons.music_note_outlined,
              title: s.Ath_Corner,
              subtitle: s.Ath_Corner_Desc,
              options: [
                SelectOption(ThemePlayerCorner.bottomLeft, s.Ath_Corner_Bottom_Left),
                SelectOption(ThemePlayerCorner.bottomRight, s.Ath_Corner_Bottom_Right),
                SelectOption(ThemePlayerCorner.topLeft, s.Ath_Corner_Top_Left),
                SelectOption(ThemePlayerCorner.topRight, s.Ath_Corner_Top_Right),
              ],
              read: (p) => p.content.themePlayerCorner,
              toEvent: (v) => ContentPreferencesChanged((p) => p.copyWith(themePlayerCorner: v)),
            ),
            PrefSwitchTile(
              icon: Icons.notes_rounded,
              title: s.Prefs_Private_Notes,
              malOnly: true,
              subtitle: s.Prefs_Private_Notes_Desc,
              read: (p) => p.content.showPrivateNotes,
              toEvent: (v) => ContentPreferencesChanged((p) => p.copyWith(showPrivateNotes: v)),
            ),
            PrefSwitchTile(
              icon: Icons.star_border_rounded,
              title: s.Prefs_Hide_Score,
              subtitle: s.Prefs_Hide_Score_Desc,
              read: (p) => p.content.hideScore,
              toEvent: (v) => ContentPreferencesChanged((p) => p.copyWith(hideScore: v)),
            ),
            PrefSwitchTile(
              icon: Icons.forum_outlined,
              title: s.Fcv_Forums_Home,
              read: (p) => p.content.hideForums,
              toEvent: (v) => ContentPreferencesChanged((p) => p.copyWith(hideForums: v)),
            ),
            PrefSwitchTile(
              icon: Icons.forum_outlined,
              title: s.Fcv_Forums_Detail,
              read: (p) => p.content.hideForumsOnDetail,
              toEvent: (v) => ContentPreferencesChanged((p) => p.copyWith(hideForumsOnDetail: v)),
            ),
            PrefSwitchTile(
              icon: Icons.forum_outlined,
              title: s.Fcv_Forums_Search,
              read: (p) => p.content.hideForumsInSearch,
              toEvent: (v) => ContentPreferencesChanged((p) => p.copyWith(hideForumsInSearch: v)),
            ),
            PrefSwitchTile(
              icon: Icons.groups_outlined,
              title: s.Fcv_Clubs_Home,
              malOnly: true,
              read: (p) => p.content.hideClubs,
              toEvent: (v) => ContentPreferencesChanged((p) => p.copyWith(hideClubs: v)),
            ),
            PrefSwitchTile(
              icon: Icons.groups_outlined,
              title: s.Fcv_Clubs_Detail,
              malOnly: true,
              read: (p) => p.content.hideClubsOnDetail,
              toEvent: (v) => ContentPreferencesChanged((p) => p.copyWith(hideClubsOnDetail: v)),
            ),
            PrefSwitchTile(
              icon: Icons.groups_outlined,
              title: s.Fcv_Clubs_Search,
              malOnly: true,
              read: (p) => p.content.hideClubsInSearch,
              toEvent: (v) => ContentPreferencesChanged((p) => p.copyWith(hideClubsInSearch: v)),
            ),
            PrefSwitchTile(
              icon: Icons.groups_outlined,
              title: s.Fcv_Clubs_Profiles,
              malOnly: true,
              read: (p) => p.content.hideClubsOnProfiles,
              toEvent: (v) => ContentPreferencesChanged((p) => p.copyWith(hideClubsOnProfiles: v)),
            ),
            PrefSwitchTile(
              icon: Icons.filter_alt_outlined,
              title: s.Prefs_Global_Seasonal,
              subtitle: s.Prefs_Global_Seasonal_Desc,
              read: (p) => p.content.globalSeasonalFilter,
              toEvent: (v) => ContentPreferencesChanged((p) => p.copyWith(globalSeasonalFilter: v)),
            ),
          ],
        ),
        PrefGroup(
          title: s.Prefs_Sec_Titles_Time,
          children: [
            PrefSelectTile<TimezonePref>(
              icon: Icons.schedule,
              title: s.Prefs_Timezone,
              subtitle: s.Prefs_Timezone_Desc,
              options: _timezoneOptions(),
              read: (p) => p.content.timezone,
              toEvent: (v) => ContentPreferencesChanged((p) => p.copyWith(timezone: v)),
            ),
          ],
        ),
        PrefGroup(
          title: s.Prefs_Sec_Adding,
          children: [
            PrefSelectTile<QuickAddAction>(
              icon: Icons.add_circle_outline_rounded,
              title: s.Prefs_Quick_Add_Action,
              subtitle: s.Prefs_Quick_Add_Action_Desc,
              options: _quickAddOptions(),
              read: (p) => p.content.quickAddAction,
              toEvent: (v) =>
                  ContentPreferencesChanged((p) => p.copyWith(quickAddAction: v)),
            ),
            PrefSelectTile<String>(
              icon: Icons.playlist_add_check,
              title: s.Prefs_Add_Anime,
              malOnly: true,
              subtitle: s.Prefs_Add_Anime_Desc,
              options: PrefStatusLabels.options(PrefStatusLabels.animeAdd),
              read: (p) => p.content.defaultAnimeAddStatus,
              toEvent: (v) =>
                  ContentPreferencesChanged((p) => p.copyWith(defaultAnimeAddStatus: v)),
            ),
            PrefSelectTile<String>(
              icon: Icons.playlist_add_check,
              title: s.Prefs_Add_Manga,
              malOnly: true,
              subtitle: s.Prefs_Add_Manga_Desc,
              options: PrefStatusLabels.options(PrefStatusLabels.mangaAdd),
              read: (p) => p.content.defaultMangaAddStatus,
              toEvent: (v) =>
                  ContentPreferencesChanged((p) => p.copyWith(defaultMangaAddStatus: v)),
            ),
          ],
        ),
      ],
    );
  }
}
