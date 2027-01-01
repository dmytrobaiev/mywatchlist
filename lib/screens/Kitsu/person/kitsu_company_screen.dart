import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_people_service.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart' show KitsuCardScope;
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';
import 'package:mywatchlist/widgets/Kitsu/people/kitsu_people_ui.dart';
import 'package:mywatchlist/widgets/Kitsu/people/kitsu_people_widgets.dart';
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:mywatchlist/widgets/common/share_builder.dart';

/// Rows of [works] under a heading per year ([undated] for titles without one), in order.
List<(String, List<KitsuCompanyWork>)> kitsuCompanyGroups(List<KitsuCompanyWork> works, String undated) {
  final groups = <(String, List<KitsuCompanyWork>)>[];
  for (final w in works) {
    final label = w.media.year?.toString() ?? undated;
    if (groups.isNotEmpty && groups.last.$1 == label) {
      groups.last.$2.add(w);
    } else {
      groups.add((label, [w]));
    }
  }
  return groups;
}

/// A Kitsu company (studio, producer, licensor, magazine) on MyAnimeList's person page: the
/// name and its roles (Kitsu has no picture nor description of a company), then its titles as a
/// grid or a list, under a heading per year in the date orders, with the user's list corner:
/// every title, or those of one role; sortable, filterable to the user's list. One request
/// brings every title (kept 30 min in memory and on the device); the rows are built lazily.
class KitsuCompanyScreen extends StatefulWidget {
  const KitsuCompanyScreen({super.key, required this.companyId, this.service});

  final String companyId;
  final KitsuPeopleService? service;

  @override
  State<KitsuCompanyScreen> createState() => _KitsuCompanyScreenState();
}

class _KitsuCompanyScreenState extends State<KitsuCompanyScreen> {
  KitsuCompanyPage? _page;
  Object? _error;

  bool _onList = false;

  /// One of [kitsuCompanyRoles], null for every title.
  String? _role;
  KitsuPeopleSort _sort = KitsuPeopleSort.newest;
  bool _grid = KitsuPeoplePrefs.grid;

  final GlobalKey _nameKey = GlobalKey();

  KitsuPeopleService get _service => widget.service ?? KitsuPeopleService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(KitsuPeoplePrefs.load().then((grid) {
      if (mounted && grid != _grid) setState(() => _grid = grid);
    }));
  }

  Future<void> _load({bool force = false}) async {
    setState(() => _error = null);
    try {
      final page = await _service.companyPage(widget.companyId, force: force);
      if (!mounted) return;
      setState(() {
        _page = page;
        if (_role != null && !page.roles.contains(_role)) _role = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _setGrid(bool grid) {
    setState(() => _grid = grid);
    unawaited(KitsuPeoplePrefs.save(grid));
  }

  void _share(KitsuCompanyPage c) => showShareBuilder(
        context,
        subject: c.name,
        title: S.current.Kpe_Share_Company,
        fields: personShareFields(name: c.name),
      );

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final page = _page;
    return KitsuPersonFrame(
      title: page?.name ?? S.current.Kpe_Company,
      nameKey: _nameKey,
      onRefresh: () => _load(force: true),
      actions: [if (page != null) AppBarMenu(onShare: () => _share(page))],
      slivers: _body(page),
    );
  }

  List<Widget> _body(KitsuCompanyPage? page) {
    if (page == null) {
      if (_error != null) {
        return [
          SliverFillRemaining(
            hasScrollBody: false,
            child: KitsuPersonMessage.error(error: _error!, onRetry: _load, height: 240),
          ),
        ];
      }
      return const [SliverToBoxAdapter(child: KitsuPersonSkeleton(picture: false))];
    }
    final roles = page.roles;
    final env = KitsuCardScope.of(context);
    final shown = kitsuSortPeopleMedia(
      [
        for (final w in page.works)
          if ((_role == null || w.roles.contains(_role)) &&
              (!_onList ||
                  env.cache.entryOf(w.media.intId, category: w.media.category, tracker: AccountType.kitsu) != null))
            w,
      ],
      _sort,
      (w) => w.media,
    );
    final groups = kitsuSortByDate(_sort) ? kitsuCompanyGroups(shown, S.current.Kpe_Tba) : [('', shown)];
    return [
      SliverToBoxAdapter(
        child: KitsuPersonHeader(
          name: page.name,
          nameKey: _nameKey,
          subtitles: [if (roles.isNotEmpty) roles.map(kitsuCompanyRoleLabel).join(' · ')],
        ),
      ),
      SliverToBoxAdapter(
        child: KitsuSectionHeader(
          title: S.current.Kpe_Titles,
          count: page.works.length,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              KitsuViewButton(grid: _grid, onChanged: _setGrid),
              KitsuSortButton(sort: _sort, onChanged: (v) => setState(() => _sort = v)),
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: KitsuChipRow(
          children: [
            if (roles.length > 1) ...[
              KitsuChoiceChip(label: S.current.Kpe_All, selected: _role == null, onTap: () => setState(() => _role = null)),
              for (final r in roles)
                KitsuChoiceChip(
                  label: kitsuCompanyRoleLabel(r),
                  selected: _role == r,
                  onTap: () => setState(() => _role = r),
                ),
            ],
            if (env.signedIn)
              KitsuChoiceChip(
                label: S.current.Kpe_On_My_List,
                selected: _onList,
                onTap: () => setState(() => _onList = !_onList),
              ),
          ],
        ),
      ),
      if (shown.isNotEmpty)
        for (final (label, works) in groups) ...[
          if (label.isNotEmpty)
            SliverToBoxAdapter(
              child: KitsuSectionHeader(title: label, padding: const EdgeInsets.fromLTRB(16, 16, 16, 0)),
            ),
          if (_grid)
            kitsuPosterGrid<KitsuCompanyWork>(
              items: works,
              itemBuilder: (context, w) => kitsuPeopleTitleCard(
                key: ValueKey('work-grid-${w.media.category}-${w.media.id}'),
                subtitle: roles.length > 1 ? w.roles.map(kitsuCompanyRoleLabel).join(', ') : null,
                onTap: () => _openTitle(w.media),
                media: w.media,
              ),
            )
          else
            kitsuCardList<KitsuCompanyWork>(
              items: works,
              itemBuilder: (context, w) => KitsuAppearanceTile(
                key: ValueKey('work-${w.media.category}-${w.media.id}'),
                media: w.media,
                detail: w.roles.map(kitsuCompanyRoleLabel).join(', '),
                onTap: () => _openTitle(w.media),
              ),
            ),
        ],
      ...kitsuPagerState(empty: shown.isEmpty),
    ];
  }

  void _openTitle(KitsuPeopleMedia m) =>
      openKitsuTitle(context, kind: m.kind, id: m.id, title: m.title, posterUrl: m.posterUrl);
}
