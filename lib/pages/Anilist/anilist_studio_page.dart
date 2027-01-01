import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_actions.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_people_service.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/Anilist/people/anilist_people_ui.dart';
import 'package:mywatchlist/widgets/Anilist/people/anilist_person_prefs.dart';
import 'package:mywatchlist/widgets/Anilist/people/anilist_person_widgets.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_links.dart';
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:mywatchlist/widgets/common/share_builder.dart';

/// Opens the AniList studio [id] in the app.
Future<void> openAnilistStudio(BuildContext context, int id) =>
    AppRoutes.push<void>(context, AnilistStudioPage(studioId: id));

/// Which titles of the studio are shown.
enum _StudioRole { all, main, other }

/// Rows of [works] under a heading per year ([undated] for titles without one), in order.
List<(String, List<AnilistStudioWork>)> anilistStudioGroups(List<AnilistStudioWork> works, String undated) {
  final groups = <(String, List<AnilistStudioWork>)>[];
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

/// An AniList studio on MAL's person page: the name, its kind and the favourites pill (a tap
/// toggles the favourite, like the heart of the app bar), then its titles as a grid or a list,
/// under a heading per year in the date orders, with the user's list badges: all of them,
/// those it is the main studio of, or the others; sortable, filterable to the user's list.
class AnilistStudioPage extends StatefulWidget {
  const AnilistStudioPage({super.key, required this.studioId, this.service});

  final int studioId;
  final AnilistPeopleService? service;

  @override
  State<AnilistStudioPage> createState() => _AnilistStudioPageState();
}

class _AnilistStudioPageState extends State<AnilistStudioPage> {
  AnilistStudioDetail? _studio;
  Object? _error;
  bool _toggling = false;

  bool _onList = false;
  _StudioRole _role = _StudioRole.all;
  AnilistPeopleSort _sort = AnilistPeopleSort.startDate;
  bool _grid = AnilistPersonPrefs.grid;

  AnilistPersonPager<AnilistStudioWork>? _works;
  List<AnilistStudioWork>? _groupedOf;
  List<(String, List<AnilistStudioWork>)> _groups = const [];

  final GlobalKey _nameKey = GlobalKey();

  AnilistPeopleService get _service => widget.service ?? AnilistPeopleService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(AnilistPersonPrefs.load().then((grid) {
      if (mounted && grid != _grid) setState(() => _grid = grid);
    }));
  }

  @override
  void dispose() {
    _works?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final bundle = await _service.studioPage(widget.studioId);
      if (!mounted) return;
      _works?.dispose();
      setState(() {
        _studio = bundle.detail;
        _onList = false;
        _role = _StudioRole.all;
        _sort = AnilistPeopleSort.startDate;
        _works = AnilistPersonPager(_loader(), first: bundle.works)..addListener(_changed);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<AnilistPeoplePage<AnilistStudioWork>> Function(int) _loader() {
    final sort = _sort, onList = _onList, role = _role;
    return (page) => _service.studioMedia(
          widget.studioId,
          page: page,
          sort: sort,
          mainOnly: role == _StudioRole.main,
          isMain: role == _StudioRole.other ? false : null,
          onList: onList,
        );
  }

  void _setFilters({AnilistPeopleSort? sort, bool? onList, _StudioRole? role}) {
    final next = (sort ?? _sort, onList ?? _onList, role ?? _role);
    if (next == (_sort, _onList, _role)) return;
    setState(() {
      _sort = next.$1;
      _onList = next.$2;
      _role = next.$3;
    });
    _works?.reload(_loader());
  }

  void _setGrid(bool grid) {
    setState(() => _grid = grid);
    unawaited(AnilistPersonPrefs.save(grid));
  }

  void _nearEnd() {
    final pager = _works;
    if (pager != null && pager.canLoadMore) unawaited(pager.loadMore());
  }

  Future<void> _toggleFavourite() async {
    final studio = _studio;
    if (studio == null || _toggling) return;
    setState(() => _toggling = true);
    final done = await toggleAnilistPersonFavourite(context, _service, AnilistFavouriteKind.studio, studio.id);
    if (!mounted) return;
    setState(() {
      _toggling = false;
      final now = _studio ?? studio;
      if (done) {
        _studio = now.copyWith(
          isFavourite: !now.isFavourite,
          favourites: now.favourites + (now.isFavourite ? -1 : 1),
        );
      }
    });
  }

  String get _url => 'https://anilist.co/studio/${widget.studioId}';

  void _share(AnilistStudioDetail st) => showShareBuilder(
        context,
        subject: st.name,
        title: S.current.Alpe_Share_Studio,
        fields: personShareFields(url: _url, name: st.name, favorites: st.favourites),
      );

  List<(String, List<AnilistStudioWork>)> get _grouped {
    final items = _works?.items ?? const <AnilistStudioWork>[];
    if (!identical(items, _groupedOf)) {
      _groupedOf = items;
      _groups = _sort.byDate ? anilistStudioGroups(items, S.current.Alp_Tba) : [('', items)];
    }
    return _groups;
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final studio = _studio;
    return AnilistPersonFrame(
      title: studio?.name ?? S.current.Alpe_Studio,
      nameKey: _nameKey,
      onNearEnd: studio == null ? null : _nearEnd,
      actions: [
        if (studio != null) ...[
          AnilistFavouriteAction(isFavourite: studio.isFavourite, onPressed: _toggleFavourite),
          AppBarMenu(
            onShare: () => _share(studio),
            onOpenInBrowser: () => openInBrowser(context, _url),
          ),
        ],
      ],
      slivers: _body(studio),
    );
  }

  List<Widget> _body(AnilistStudioDetail? studio) {
    if (studio == null) {
      if (_error != null) {
        return [
          SliverFillRemaining(
            hasScrollBody: false,
            child: AnilistPersonMessage.error(error: _error!, onRetry: _load, height: 240),
          ),
        ];
      }
      return const [SliverToBoxAdapter(child: AnilistPersonSkeleton(picture: false))];
    }
    final pager = _works!;
    return [
      SliverToBoxAdapter(
        child: AnilistPersonHeader(
          name: studio.name,
          nameKey: _nameKey,
          subtitles: [studio.isAnimationStudio ? S.current.Alpe_Animation_Studio : S.current.Alpe_Producer],
          favourites: studio.favourites,
          isFavourite: studio.isFavourite,
          onFavourite: _toggleFavourite,
        ),
      ),
      SliverToBoxAdapter(
        child: AnilistSectionHeader(
          title: S.current.Alpe_Titles,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnilistViewButton(grid: _grid, onChanged: _setGrid),
              AnilistSortButton(sort: _sort, onChanged: (v) => _setFilters(sort: v)),
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: AnilistChipRow(
          children: [
            for (final (r, label) in [
              (_StudioRole.all, S.current.Skpe_All),
              (_StudioRole.main, S.current.Alp_Main_Studio_Only),
              (_StudioRole.other, S.current.Alpe_Co_Productions),
            ])
              AnilistChoiceChip(label: label, selected: _role == r, onTap: () => _setFilters(role: r)),
            if (_service.signedIn)
              AnilistChoiceChip(
                label: S.current.Alp_On_My_List,
                selected: _onList,
                onTap: () => _setFilters(onList: !_onList),
              ),
          ],
        ),
      ),
      if (pager.items.isNotEmpty)
        for (final (label, works) in _grouped) ...[
          if (label.isNotEmpty)
            SliverToBoxAdapter(
              child: AnilistSectionHeader(
                title: label,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              ),
            ),
          if (_grid)
            anilistPosterGrid<AnilistStudioWork>(
              items: works,
              itemBuilder: (context, w) => anilistPeopleTitleCard(
                key: ValueKey('work-grid-${w.media.id}'),
                onTap: () => _openTitle(w.media),
                media: w.media,
              ),
            )
          else
            anilistCardList<AnilistStudioWork>(
              items: works,
              itemBuilder: (context, w) => AnilistAppearanceTile(
                key: ValueKey('work-${w.media.id}'),
                media: w.media,
                detail: w.isMain ? null : S.current.Alpe_Co_Production,
                onTap: () => _openTitle(w.media),
              ),
            ),
        ],
      ...anilistPagerState(pager),
    ];
  }

  void _openTitle(AnilistPeopleMedia m) =>
      openAnilistTitle(context, category: m.category, id: m.id, title: m.title, coverUrl: m.coverUrl);
}
