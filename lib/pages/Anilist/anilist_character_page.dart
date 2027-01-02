import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_staff_page.dart';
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

/// Opens the AniList character [id] in the app.
Future<void> openAnilistCharacter(BuildContext context, int id) =>
    AppRoutes.push<void>(context, AnilistCharacterPage(characterId: id));

/// An AniList character on MAL's person page: the round picture (tap to zoom), the name and
/// its native form, the favourites pill (a tap toggles the favourite, like the heart of the
/// app bar), then About (names with the spoiler ones behind a tap, facts, description) and
/// Details (every voice actor with the language, Japanese first, like MAL; the anime and manga appearances with the
/// role and the user's list badge, sortable, as a grid or a list). The first screen is one
/// request; the next pages load near the end.
class AnilistCharacterPage extends StatefulWidget {
  const AnilistCharacterPage({super.key, required this.characterId, this.service});

  final int characterId;
  final AnilistPeopleService? service;

  @override
  State<AnilistCharacterPage> createState() => _AnilistCharacterPageState();
}

class _AnilistCharacterPageState extends State<AnilistCharacterPage> {
  AnilistCharacterDetail? _character;
  Object? _error;
  bool _toggling = false;

  int _tab = 0;
  String _type = 'ANIME';
  bool _onList = false;
  AnilistPeopleSort _sort = AnilistPeopleSort.popularity;
  bool _grid = AnilistPersonPrefs.grid;

  /// Whether the character has anime / manga at all (from the first screen).
  bool _hasAnime = false;
  bool _hasManga = false;

  AnilistPersonPager<AnilistAppearance>? _anime;
  AnilistPersonPager<AnilistAppearance>? _manga;

  /// The filters each list was loaded with; a list shown with other filters reloads.
  Object? _animeKey;
  Object? _mangaKey;

  List<AnilistPersonRef> _voiceActors = const [];
  List<AnilistAppearance>? _voiceActorsOf;

  final GlobalKey _nameKey = GlobalKey();

  AnilistPeopleService get _service => widget.service ?? AnilistPeopleService.instance;

  Object get _filterKey => (_sort, _onList);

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
    _anime?.dispose();
    _manga?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final bundle = await _service.characterPage(widget.characterId);
      if (!mounted) return;
      _anime?.dispose();
      _manga?.dispose();
      setState(() {
        _character = bundle.detail;
        _hasAnime = bundle.anime.items.isNotEmpty;
        _hasManga = bundle.manga.items.isNotEmpty;
        _type = !_hasAnime && _hasManga ? 'MANGA' : 'ANIME';
        _anime = AnilistPersonPager(_loader('ANIME'), first: bundle.anime)..addListener(_changed);
        _manga = AnilistPersonPager(_loader('MANGA'), first: bundle.manga)..addListener(_changed);
        _animeKey = _filterKey;
        _mangaKey = _filterKey;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<AnilistPeoplePage<AnilistAppearance>> Function(int) _loader(String type) {
    final sort = _sort, onList = _onList;
    return (page) => _service.characterMedia(
          widget.characterId,
          type: type,
          page: page,
          sort: sort,
          onList: onList,
        );
  }

  AnilistPersonPager<AnilistAppearance>? get _shown => _type == 'ANIME' ? _anime : _manga;

  /// Reloads the shown list when its filters are not the current ones.
  void _refreshShown() {
    if (_type == 'ANIME') {
      if (_animeKey != _filterKey) {
        _animeKey = _filterKey;
        _anime?.reload(_loader('ANIME'));
      }
    } else if (_mangaKey != _filterKey) {
      _mangaKey = _filterKey;
      _manga?.reload(_loader('MANGA'));
    }
  }

  void _setFilters({AnilistPeopleSort? sort, bool? onList}) {
    setState(() {
      _sort = sort ?? _sort;
      _onList = onList ?? _onList;
    });
    _refreshShown();
  }

  void _setType(String type) {
    if (type == _type) return;
    setState(() => _type = type);
    _refreshShown();
  }

  void _setGrid(bool grid) {
    setState(() => _grid = grid);
    unawaited(AnilistPersonPrefs.save(grid));
  }

  void _nearEnd() {
    if (_tab != 1) return;
    final pager = _shown;
    if (pager != null && pager.canLoadMore) unawaited(pager.loadMore());
  }

  Future<void> _toggleFavourite() async {
    final character = _character;
    if (character == null || _toggling) return;
    setState(() => _toggling = true);
    final done = await toggleAnilistPersonFavourite(
        context, _service, AnilistFavouriteKind.character, character.id);
    if (!mounted) return;
    setState(() {
      _toggling = false;
      final now = _character ?? character;
      if (done) {
        _character = now.copyWith(
          isFavourite: !now.isFavourite,
          favourites: now.favourites + (now.isFavourite ? -1 : 1),
        );
      }
    });
  }

  String get _url => 'https://anilist.co/character/${widget.characterId}';

  void _share(AnilistCharacterDetail c) => showShareBuilder(
        context,
        subject: c.names.display,
        title: S.current.Fch_Share_Character,
        fields: personShareFields(
          url: _url,
          name: c.names.display,
          favorites: c.favourites,
          about: AnilistDescription.plainText(c.description.body),
        ),
      );

  /// The voice actors of the loaded anime, each once, in the order of the titles, the
  /// Japanese ones first (MAL's character page lists them all with their language).
  List<AnilistPersonRef> get _actors {
    final items = _anime?.items ?? const <AnilistAppearance>[];
    if (!identical(items, _voiceActorsOf)) {
      _voiceActorsOf = items;
      final seen = <int>{};
      _voiceActors = anilistJapaneseFirst([
        for (final a in items)
          for (final va in a.voiceActors)
            if (seen.add(va.id)) va,
      ], (p) => p.language);
    }
    return _voiceActors;
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final character = _character;
    return AnilistPersonFrame(
      title: character?.names.display ?? S.current.Fch_Character,
      nameKey: _nameKey,
      onNearEnd: character == null ? null : _nearEnd,
      actions: [
        if (character != null) ...[
          AnilistFavouriteAction(isFavourite: character.isFavourite, onPressed: _toggleFavourite),
          AppBarMenu(
            onShare: () => _share(character),
            onOpenInBrowser: () => openInBrowser(context, _url),
          ),
        ],
      ],
      slivers: _body(character),
    );
  }

  List<Widget> _body(AnilistCharacterDetail? character) {
    if (character == null) {
      if (_error != null) {
        return [
          SliverFillRemaining(
            hasScrollBody: false,
            child: AnilistPersonMessage.error(error: _error!, onRetry: _load, height: 240),
          ),
        ];
      }
      return const [SliverToBoxAdapter(child: AnilistPersonSkeleton())];
    }
    final names = character.names;
    return [
      SliverToBoxAdapter(
        child: AnilistPersonHeader(
          name: names.display,
          imageUrl: character.imageUrl,
          heroTag: 'anilist-character-${character.id}',
          nameKey: _nameKey,
          subtitles: [if (names.native != null && names.native != names.display) names.native!],
          favourites: character.favourites,
          isFavourite: character.isFavourite,
          onFavourite: _toggleFavourite,
        ),
      ),
      SliverToBoxAdapter(child: AnilistPersonSwitch(tab: _tab, onChanged: (t) => setState(() => _tab = t))),
      if (_tab == 0) ..._about(character) else ..._details(),
    ];
  }

  List<Widget> _about(AnilistCharacterDetail c) {
    final s = S.current;
    final facts = [
      if (c.birthday != null) AnilistFactRow(Icons.cake_outlined, s.Alp_Birthday, formatAnilistFuzzyDate(c.birthday!)),
      if (c.age != null) AnilistFactRow(Icons.hourglass_empty_rounded, s.Alp_Age, c.age!),
      if (c.gender != null) AnilistFactRow(Icons.wc_rounded, s.Gender, c.gender!),
      if (c.bloodType != null) AnilistFactRow(Icons.bloodtype_outlined, s.Alp_Blood_Type, c.bloodType!),
      ...anilistDescriptionFactRows(c.description.facts, known: {
        if (c.birthday != null) ...{'birthday', 'dateofbirth', 'birthdate'},
        if (c.age != null) 'age',
        if (c.gender != null) 'gender',
        if (c.bloodType != null) 'bloodtype',
      }),
    ];
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [AnilistNames(names: c.names), AnilistFacts(rows: facts)],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        sliver: SliverToBoxAdapter(child: AnilistPersonDescription(html: c.description.body)),
      ),
    ];
  }

  List<Widget> _details() {
    if (!_hasAnime && !_hasManga) {
      return [
        SliverToBoxAdapter(
          child: AnilistPersonMessage(icon: Icons.movie_outlined, message: S.current.Alp_Nothing_Found),
        ),
      ];
    }
    final pager = _shown!;
    final anime = _type == 'ANIME';
    final actors = _actors;
    return [
      if (_hasAnime && anime) ...[
        SliverToBoxAdapter(
          child: AnilistSectionHeader(title: S.current.Fch_Voice_Actors),
        ),
        SliverToBoxAdapter(
          child: actors.isEmpty
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text(
                    _anime!.loading ? '' : S.current.Alp_Nothing_Found,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                )
              : SizedBox(
                  height: 148,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemExtent: 112,
                    itemCount: actors.length,
                    itemBuilder: (context, i) => AnilistPersonCard(
                      key: ValueKey('va-${actors[i].id}'),
                      person: actors[i],
                      subtitle: actors[i].language == null ? null : anilistLanguageLabel(actors[i].language!),
                      onTap: () => openAnilistStaff(context, actors[i].id),
                    ),
                  ),
                ),
        ),
      ],
      SliverToBoxAdapter(
        child: AnilistSectionHeader(
          title: S.current.Alpe_Appearances,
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
            if (_hasAnime && _hasManga) ...[
              AnilistChoiceChip(label: S.current.Alp_Anime, selected: anime, onTap: () => _setType('ANIME')),
              AnilistChoiceChip(label: S.current.Alp_Manga, selected: !anime, onTap: () => _setType('MANGA')),
            ],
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
        if (_grid)
          anilistPosterGrid<AnilistAppearance>(
            items: pager.items,
            itemBuilder: (context, a) => anilistPeopleTitleCard(
              key: ValueKey('appearance-grid-${a.media.id}'),
              subtitle: anilistRoleLabel(a.role),
              onTap: () => _openTitle(a.media),
              media: a.media,
            ),
          )
        else
          anilistCardList<AnilistAppearance>(
            items: pager.items,
            itemBuilder: (context, a) => AnilistAppearanceTile(
              key: ValueKey('appearance-${a.media.id}'),
              media: a.media,
              role: anilistRoleLabel(a.role),
              onTap: () => _openTitle(a.media),
              below: a.voiceActors.isEmpty
                  ? null
                  : AnilistPeopleRow(
                      people: _rowActors(a.voiceActors),
                      showLanguage: !a.voiceActors.first.isJapanese,
                      onTap: (p) => openAnilistStaff(context, p.id),
                    ),
            ),
          ),
      ...anilistPagerState(pager),
    ];
  }

  /// Under a title of the list: its Japanese voice actors, like MAL's row (every language is
  /// in the Voice actors section above); a title without one shows the others with their
  /// language. [actors] come Japanese first.
  static List<AnilistPersonRef> _rowActors(List<AnilistPersonRef> actors) {
    final japanese = [for (final p in actors) if (p.isJapanese) p];
    return japanese.isEmpty ? actors : japanese;
  }

  void _openTitle(AnilistPeopleMedia m) =>
      openAnilistTitle(context, category: m.category, id: m.id, title: m.title, coverUrl: m.coverUrl);
}
