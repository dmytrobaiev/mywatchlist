import 'package:flutter/material.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_account_settings_page.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_app_settings_page.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/settings_search_index.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_account_settings_service.dart' show KitsuNotificationType;
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/select/searchable_select.dart' show foldForSearch;

/// The page of the Kitsu settings a search result opens.
enum KitsuSettingsTarget { kitsuPart, onKitsu, preferences, home, appSection }

/// One result of the Kitsu settings search: a page, or one option of a page.
class KitsuSettingsHit {
  final KitsuSettingsTarget target;

  /// The Kitsu account page, for [KitsuSettingsTarget.kitsuPart].
  final KitsuSettingsPart? part;

  /// The MyWatchList page, for [KitsuSettingsTarget.appSection].
  final SettingsSection? section;

  /// Null for the page itself.
  final String? option;
  final String? detail;

  const KitsuSettingsHit(this.target, {this.part, this.section, this.option, this.detail});

  String get pageTitle => switch (target) {
        KitsuSettingsTarget.kitsuPart => KitsuAccountSettingsPage.titleOf(part!),
        KitsuSettingsTarget.onKitsu => S.current.Kta_Settings_On_Kitsu,
        KitsuSettingsTarget.preferences => S.current.Ksh_Prefs_Title,
        KitsuSettingsTarget.home => S.current.Hw_Set_Title,
        KitsuSettingsTarget.appSection => section!.title,
      };

  String get pageDescription => switch (target) {
        KitsuSettingsTarget.kitsuPart => KitsuAppSettingsPage.partDescription(part!),
        KitsuSettingsTarget.onKitsu => S.current.Kta_Settings_On_Kitsu_Desc,
        KitsuSettingsTarget.preferences => S.current.Ksh_Prefs_Desc,
        KitsuSettingsTarget.home => S.current.Skh_Settings_Desc,
        KitsuSettingsTarget.appSection => section!.description,
      };

  IconData get icon => switch (target) {
        KitsuSettingsTarget.kitsuPart => KitsuAppSettingsPage.partIcon(part!),
        KitsuSettingsTarget.onKitsu => Icons.open_in_new_rounded,
        KitsuSettingsTarget.preferences => Icons.tune,
        KitsuSettingsTarget.home => Icons.dashboard_customize_outlined,
        KitsuSettingsTarget.appSection => section!.icon,
      };

  Future<void> open(BuildContext context) => switch (target) {
        KitsuSettingsTarget.kitsuPart => KitsuAppSettingsPage.openPart(context, part!),
        KitsuSettingsTarget.onKitsu => KitsuAppSettingsPage.openOnKitsu(context),
        KitsuSettingsTarget.preferences => KitsuAppSettingsPage.openPreferences(context),
        KitsuSettingsTarget.home => KitsuAppSettingsPage.openHomeSettings(context),
        KitsuSettingsTarget.appSection => AppRoutes.openSettingsPage(context, section!),
      };
}

/// The options of the Kitsu preferences page (title, description), for the search.
final List<(String Function(), String Function()?)> kitsuPreferencesIndex = [
  (() => S.current.Prefs_Sec_Display, null),
  (() => S.current.Prefs_Startup, null),
  (() => S.current.Prefs_Youtube, () => S.current.Prefs_Youtube_Desc),
  (() => S.current.Prefs_Sec_Adding, null),
  (() => S.current.Prefs_Quick_Add_Action, () => S.current.Prefs_Quick_Add_Action_Desc),
  (() => S.current.Prefs_Add_Anime, () => S.current.Prefs_Add_Anime_Desc),
  (() => S.current.Prefs_Add_Manga, () => S.current.Prefs_Add_Manga_Desc),
];

/// The options of each Kitsu account page, for the search.
final Map<KitsuSettingsPart, List<String Function()>> kitsuAccountIndex = {
  KitsuSettingsPart.account: [
    () => S.current.Ksh_Group_Titles,
    () => S.current.Ksh_Title_Language,
    () => S.current.Ksh_Group_Ratings,
    () => S.current.Ksh_Rating_System,
    () => S.current.Ksh_Group_Adult,
    () => S.current.Ksh_Sfw_Filter,
  ],
  KitsuSettingsPart.notifications: [
    for (final type in KitsuNotificationType.values) () => KitsuSettingsLabels.notificationType(type),
    () => S.current.Ksh_Channel_Email,
    () => S.current.Ksh_Channel_Mobile,
    () => S.current.Ksh_Channel_Web,
  ],
};

/// Kitsu pages and options, then the MyWatchList pages of the Kitsu hub and their options,
/// whose title or description contain every word of [query] (accents and case ignored).
/// MyAnimeList's own pages are never found.
List<KitsuSettingsHit> searchKitsuSettings(String query) {
  final words = foldForSearch(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];
  bool matches(Iterable<String?> texts) {
    final haystack = foldForSearch(texts.whereType<String>().join(' '));
    return words.every(haystack.contains);
  }

  final sections = KitsuAppSettingsPage.appSections.toSet();
  final pages = [
    for (final part in KitsuAppSettingsPage.kitsuParts) KitsuSettingsHit(KitsuSettingsTarget.kitsuPart, part: part),
    const KitsuSettingsHit(KitsuSettingsTarget.onKitsu),
    const KitsuSettingsHit(KitsuSettingsTarget.preferences),
    if (KitsuAppSettingsPage.showHomeSettings) const KitsuSettingsHit(KitsuSettingsTarget.home),
  ];
  return [
    for (final page in pages)
      if (matches([page.pageTitle, page.pageDescription])) page,
    for (final section in KitsuAppSettingsPage.appSections)
      if (matches([section.title, section.description]))
        KitsuSettingsHit(KitsuSettingsTarget.appSection, section: section),
    for (final MapEntry(key: part, value: options) in kitsuAccountIndex.entries)
      for (final title in options)
        if (matches([title()])) KitsuSettingsHit(KitsuSettingsTarget.kitsuPart, part: part, option: title()),
    for (final (title, subtitle) in kitsuPreferencesIndex)
      if (matches([title(), subtitle?.call()]))
        KitsuSettingsHit(KitsuSettingsTarget.preferences, option: title(), detail: subtitle?.call()),
    for (final entry in settingsSearchIndex)
      if (sections.contains(entry.section) && matches([entry.title(), entry.subtitle?.call()]))
        KitsuSettingsHit(KitsuSettingsTarget.appSection,
            section: entry.section, option: entry.title(), detail: entry.subtitle?.call()),
  ];
}

/// Kitsu settings > search: type a word, open the page that holds the option.
class KitsuSettingsSearchScreen extends StatefulWidget {
  const KitsuSettingsSearchScreen({super.key});

  @override
  State<KitsuSettingsSearchScreen> createState() => _KitsuSettingsSearchScreenState();
}

class _KitsuSettingsSearchScreenState extends State<KitsuSettingsSearchScreen> {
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
    final hits = searchKitsuSettings(_query);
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
