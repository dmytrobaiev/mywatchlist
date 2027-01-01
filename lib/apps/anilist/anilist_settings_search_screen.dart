import 'package:flutter/material.dart';
import 'package:mywatchlist/apps/anilist/anilist_app_settings_page.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_settings_page.dart';
import 'package:mywatchlist/screens/settings/settings_search_index.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/select/searchable_select.dart' show foldForSearch;

/// The page of the AniList settings a search result opens.
enum AnilistSettingsTarget { anilistPart, preferences, home, appSection }

/// One result of the AniList settings search: a page, or one option of a page.
class AnilistSettingsHit {
  final AnilistSettingsTarget target;

  /// The AniList account page, for [AnilistSettingsTarget.anilistPart].
  final AnilistSettingsPart? part;

  /// The MyWatchList page, for [AnilistSettingsTarget.appSection].
  final SettingsSection? section;

  /// Null for the page itself.
  final String? option;
  final String? detail;

  const AnilistSettingsHit(this.target, {this.part, this.section, this.option, this.detail});

  String get pageTitle => switch (target) {
        AnilistSettingsTarget.anilistPart => AnilistSettingsPage.titleOf(part),
        AnilistSettingsTarget.preferences => S.current.Alsh_Prefs_Title,
        AnilistSettingsTarget.home => S.current.Hw_Set_Title,
        AnilistSettingsTarget.appSection => section!.title,
      };

  String get pageDescription => switch (target) {
        AnilistSettingsTarget.anilistPart => AnilistAppSettingsPage.partDescription(part!),
        AnilistSettingsTarget.preferences => S.current.Alsh_Prefs_Desc,
        AnilistSettingsTarget.home => S.current.Skh_Settings_Desc,
        AnilistSettingsTarget.appSection => section!.description,
      };

  IconData get icon => switch (target) {
        AnilistSettingsTarget.anilistPart => AnilistAppSettingsPage.partIcon(part!),
        AnilistSettingsTarget.preferences => Icons.tune,
        AnilistSettingsTarget.home => Icons.dashboard_customize_outlined,
        AnilistSettingsTarget.appSection => section!.icon,
      };

  Future<void> open(BuildContext context) => switch (target) {
        AnilistSettingsTarget.anilistPart => AnilistAppSettingsPage.openPart(context, part!),
        AnilistSettingsTarget.preferences => AnilistAppSettingsPage.openPreferences(context),
        AnilistSettingsTarget.home => AnilistAppSettingsPage.openHomeSettings(context),
        AnilistSettingsTarget.appSection => AppRoutes.openSettingsPage(context, section!),
      };
}

/// The options of the AniList preferences page (title, description), for the search.
final List<(String Function(), String Function()?)> anilistPreferencesIndex = [
  (() => S.current.Prefs_Sec_Display, null),
  (() => S.current.Prefs_Startup, null),
  (() => S.current.Prefs_Youtube, () => S.current.Prefs_Youtube_Desc),
  (() => S.current.Prefs_Sec_Adding, null),
  (() => S.current.Prefs_Add_Anime, () => S.current.Prefs_Add_Anime_Desc),
  (() => S.current.Prefs_Add_Manga, () => S.current.Prefs_Add_Manga_Desc),
];

/// The options of each AniList account page, for the search.
final Map<AnilistSettingsPart, List<String Function()>> anilistAccountIndex = {
  AnilistSettingsPart.account: [
    () => S.current.Als_Group_Titles,
    () => S.current.Als_Title_Language,
    () => S.current.Als_Staff_Language,
    () => S.current.Als_Group_Adult,
    () => S.current.Als_Adult_Display,
    () => S.current.Als_Adult_Search,
    () => S.current.Als_Adult_Quick,
    () => S.current.Als_Adult_Activities,
    () => S.current.Als_Group_Activity,
    () => S.current.Als_Timezone,
    () => S.current.Als_Merge_Time,
    () => S.current.Als_Restrict_Messages,
    () => S.current.Als_Disable_Activity,
    () => S.current.Als_Group_Profile,
    () => S.current.Als_About_Edit,
    () => S.current.Als_Profile_Color,
  ],
  AnilistSettingsPart.lists: [
    () => S.current.Als_Score_Format,
    () => S.current.Als_Row_Order,
    () => S.current.Als_Anime_Lists,
    () => S.current.Als_Manga_Lists,
  ],
  AnilistSettingsPart.notifications: [
    () => S.current.Als_Airing,
    () => S.current.Als_Notif_Types,
  ],
};

/// AniList pages and options, then the MyWatchList pages of the AniList hub and their options,
/// whose title or description contain every word of [query] (accents and case ignored).
/// MyAnimeList's own pages are never found.
List<AnilistSettingsHit> searchAnilistSettings(String query) {
  final words = foldForSearch(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];
  bool matches(Iterable<String?> texts) {
    final haystack = foldForSearch(texts.whereType<String>().join(' '));
    return words.every(haystack.contains);
  }

  final sections = AnilistAppSettingsPage.appSections.toSet();
  final pages = [
    for (final part in AnilistAppSettingsPage.anilistParts)
      AnilistSettingsHit(AnilistSettingsTarget.anilistPart, part: part),
    const AnilistSettingsHit(AnilistSettingsTarget.preferences),
    const AnilistSettingsHit(AnilistSettingsTarget.home),
  ];
  return [
    for (final page in pages)
      if (matches([page.pageTitle, page.pageDescription])) page,
    for (final section in AnilistAppSettingsPage.appSections)
      if (matches([section.title, section.description]))
        AnilistSettingsHit(AnilistSettingsTarget.appSection, section: section),
    for (final MapEntry(key: part, value: options) in anilistAccountIndex.entries)
      for (final title in options)
        if (matches([title()])) AnilistSettingsHit(AnilistSettingsTarget.anilistPart, part: part, option: title()),
    for (final (title, subtitle) in anilistPreferencesIndex)
      if (matches([title(), subtitle?.call()]))
        AnilistSettingsHit(AnilistSettingsTarget.preferences, option: title(), detail: subtitle?.call()),
    for (final entry in settingsSearchIndex)
      if (sections.contains(entry.section) && matches([entry.title(), entry.subtitle?.call()]))
        AnilistSettingsHit(AnilistSettingsTarget.appSection,
            section: entry.section, option: entry.title(), detail: entry.subtitle?.call()),
  ];
}

/// AniList settings > search: type a word, open the page that holds the option.
class AnilistSettingsSearchScreen extends StatefulWidget {
  const AnilistSettingsSearchScreen({super.key});

  @override
  State<AnilistSettingsSearchScreen> createState() => _AnilistSettingsSearchScreenState();
}

class _AnilistSettingsSearchScreenState extends State<AnilistSettingsSearchScreen> {
  final TextEditingController _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hits = searchAnilistSettings(_query);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: S.current.Search,
            border: InputBorder.none,
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close_rounded),
                    tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                    onPressed: () {
                      _controller.clear();
                      setState(() => _query = '');
                    },
                  ),
          ),
          onChanged: (value) => setState(() => _query = value),
        ),
      ),
      body: _query.trim().isEmpty
          ? const SizedBox.shrink()
          : hits.isEmpty
              ? Center(
                  child: Text(
                    S.current.Srch_No_Results,
                    style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                )
              : ListView.builder(
                  itemCount: hits.length,
                  itemBuilder: (context, i) {
                    final hit = hits[i];
                    final page = hit.pageTitle;
                    return ListTile(
                      leading: Icon(hit.icon),
                      title: Text(hit.option ?? page),
                      subtitle: Text(
                        hit.option == null
                            ? hit.pageDescription
                            : [page, if (hit.detail != null) hit.detail!].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => hit.open(context),
                    );
                  },
                ),
    );
  }
}
