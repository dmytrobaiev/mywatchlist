import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/settings_search_index.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/select/searchable_select.dart' show foldForSearch;

/// One result of the settings search: a whole page, or one option of a page.
class SettingsSearchHit {
  final SettingsSection section;

  /// Null for the page itself.
  final String? option;
  final String? detail;

  const SettingsSearchHit(this.section, {this.option, this.detail});
}

/// Pages and options whose title or description contain every word of [query]
/// (accents and case ignored), pages first.
List<SettingsSearchHit> searchSettings(String query, {List<SettingsSearchEntry>? index}) {
  final words = foldForSearch(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];
  bool matches(Iterable<String?> texts) {
    final haystack = foldForSearch(texts.whereType<String>().join(' '));
    return words.every(haystack.contains);
  }

  return [
    for (final section in SettingsSection.values)
      if (matches([section.title, section.description])) SettingsSearchHit(section),
    for (final entry in index ?? settingsSearchIndex)
      if (matches([entry.title(), entry.subtitle?.call()]))
        SettingsSearchHit(entry.section, option: entry.title(), detail: entry.subtitle?.call()),
  ];
}

/// Settings > search: type a word, open the page that holds the option.
class SettingsSearchScreen extends StatefulWidget {
  const SettingsSearchScreen({super.key});

  @override
  State<SettingsSearchScreen> createState() => _SettingsSearchScreenState();
}

class _SettingsSearchScreenState extends State<SettingsSearchScreen> {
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
    final hits = searchSettings(_query);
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
                    final page = hit.section.title;
                    return ListTile(
                      leading: Icon(hit.section.icon),
                      title: Text(hit.option ?? page),
                      subtitle: Text(
                        hit.option == null
                            ? hit.section.description
                            : [page, if (hit.detail != null) hit.detail!].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => AppRoutes.openSettingsPage(context, hit.section),
                    );
                  },
                ),
    );
  }
}
