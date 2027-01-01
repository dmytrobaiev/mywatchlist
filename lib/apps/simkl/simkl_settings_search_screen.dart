import 'package:flutter/material.dart';
import 'package:mywatchlist/apps/simkl/simkl_settings_page.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/settings_search_index.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/select/searchable_select.dart' show foldForSearch;

/// The page of the Simkl settings a search result opens.
enum SimklSettingsTarget { homeSettings, preferences, appSection }

/// One result of the Simkl settings search: a page, or one option of a page.
class SimklSettingsHit {
  final SimklSettingsTarget target;

  /// The MyWatchList page, for [SimklSettingsTarget.appSection].
  final SettingsSection? section;

  /// Null for the page itself.
  final String? option;
  final String? detail;

  const SimklSettingsHit(this.target, {this.section, this.option, this.detail});

  String get pageTitle => switch (target) {
        SimklSettingsTarget.homeSettings => S.current.Hw_Set_Title,
        SimklSettingsTarget.preferences => S.current.Ssh_Prefs_Title,
        SimklSettingsTarget.appSection => section!.title,
      };

  String get pageDescription => switch (target) {
        SimklSettingsTarget.homeSettings => S.current.Skh_Settings_Desc,
        SimklSettingsTarget.preferences => S.current.Ssh_Prefs_Desc,
        SimklSettingsTarget.appSection => section!.description,
      };

  IconData get icon => switch (target) {
        SimklSettingsTarget.homeSettings => Icons.dashboard_customize_outlined,
        SimklSettingsTarget.preferences => Icons.tune,
        SimklSettingsTarget.appSection => section!.icon,
      };

  Future<void> open(BuildContext context) => switch (target) {
        SimklSettingsTarget.homeSettings => SimklSettingsPage.openHomeSettings(context),
        SimklSettingsTarget.preferences => SimklSettingsPage.openPreferences(context),
        SimklSettingsTarget.appSection => AppRoutes.openSettingsPage(context, section!),
      };
}

/// The options of the Simkl preferences page (title, description), for the search.
final List<(String Function(), String Function()?)> simklPreferencesIndex = [
  (() => S.current.Prefs_Sec_Display, null),
  (() => S.current.Prefs_Startup, null),
  (() => S.current.Prefs_Youtube, () => S.current.Prefs_Youtube_Desc),
  (() => S.current.Prefs_Sec_Adding, null),
  (() => S.current.Prefs_Quick_Add_Action, () => S.current.Prefs_Quick_Add_Action_Desc),
  (() => S.current.Tas_Add_Titles, null),
  (() => S.current.Ssh_Sec_On_Simkl, null),
  (() => S.current.Skm_Settings_Title_Language, null),
  (() => S.current.Skm_Settings_On_Simkl, () => S.current.Skm_Settings_On_Simkl_Desc),
];

/// Simkl pages and options, then the MyWatchList pages of the Simkl hub and their options,
/// whose title or description contain every word of [query] (accents and case ignored).
/// MyAnimeList's own pages are never found.
List<SimklSettingsHit> searchSimklSettings(String query) {
  final words = foldForSearch(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];
  bool matches(Iterable<String?> texts) {
    final haystack = foldForSearch(texts.whereType<String>().join(' '));
    return words.every(haystack.contains);
  }

  final sections = SimklSettingsPage.appSections.toSet();
  const home = SimklSettingsHit(SimklSettingsTarget.homeSettings);
  const prefs = SimklSettingsHit(SimklSettingsTarget.preferences);
  return [
    for (final page in const [home, prefs])
      if (matches([page.pageTitle, page.pageDescription])) page,
    for (final section in SimklSettingsPage.appSections)
      if (matches([section.title, section.description]))
        SimklSettingsHit(SimklSettingsTarget.appSection, section: section),
    for (final (title, subtitle) in simklPreferencesIndex)
      if (matches([title(), subtitle?.call()]))
        SimklSettingsHit(SimklSettingsTarget.preferences, option: title(), detail: subtitle?.call()),
    for (final entry in settingsSearchIndex)
      if (sections.contains(entry.section) && matches([entry.title(), entry.subtitle?.call()]))
        SimklSettingsHit(SimklSettingsTarget.appSection,
            section: entry.section, option: entry.title(), detail: entry.subtitle?.call()),
  ];
}

/// Simkl settings > search: type a word, open the page that holds the option.
class SimklSettingsSearchScreen extends StatefulWidget {
  const SimklSettingsSearchScreen({super.key});

  @override
  State<SimklSettingsSearchScreen> createState() => _SimklSettingsSearchScreenState();
}

class _SimklSettingsSearchScreenState extends State<SimklSettingsSearchScreen> {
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
    final hits = searchSimklSettings(_query);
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
