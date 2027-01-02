import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_person_routes.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_people_service.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart' show KitsuCardScope;
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';
import 'package:mywatchlist/widgets/Kitsu/people/kitsu_people_ui.dart';
import 'package:mywatchlist/widgets/Kitsu/people/kitsu_people_widgets.dart';
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:mywatchlist/widgets/common/share_builder.dart';

/// A Kitsu character on MyAnimeList's character page: the round picture (tap to zoom), the
/// name, then About (the original, romanized and per-language names, the other names, Kitsu's
/// description with its spoilers behind a tap) and Details (every voice actor with the
/// language, Japanese first; the anime and manga appearances with the role and the user's list
/// corner, sortable, as a grid or a list). The heart adds the character to the user's Kitsu
/// favourites. The first screen is one JSON:API request with every appearance and every voice
/// (Kitsu's GraphQL has none for a character), kept 30 min in memory and on the device.
class KitsuCharacterScreen extends StatefulWidget {
  const KitsuCharacterScreen({super.key, required this.characterId, this.service});

  final String characterId;
  final KitsuPeopleService? service;

  @override
  State<KitsuCharacterScreen> createState() => _KitsuCharacterScreenState();
}

class _KitsuCharacterScreenState extends State<KitsuCharacterScreen> {
  KitsuCharacterPage? _page;
  Object? _error;
  bool _toggling = false;

  int _tab = 0;
  bool _anime = true;
  bool _onList = false;
  KitsuPeopleSort _sort = KitsuPeopleSort.newest;
  bool _grid = KitsuPeoplePrefs.grid;

  KitsuPeoplePager<KitsuAppearance, KitsuAppearance>? _pager;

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

  @override
  void dispose() {
    _pager?.dispose();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    setState(() => _error = null);
    try {
      final page = await _service.characterPage(widget.characterId, force: force);
      if (!mounted) return;
      _pager?.dispose();
      setState(() {
        _page = page;
        final items = page.appearances.items;
        _anime = items.any((a) => a.media.isAnime) || items.isEmpty;
        _pager = KitsuPeoplePager(
          (cursor) => _service.characterMedia(widget.characterId, cursor),
          first: page.appearances,
          merge: _merge,
        )..addListener(_changed);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  static List<KitsuAppearance> _merge(List<KitsuAppearance> existing, List<KitsuAppearance> more) {
    final seen = {for (final a in existing) a.media.category + a.media.id};
    return [...existing, for (final a in more) if (seen.add(a.media.category + a.media.id)) a];
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _setGrid(bool grid) {
    setState(() => _grid = grid);
    unawaited(KitsuPeoplePrefs.save(grid));
  }

  void _nearEnd() {
    if (_tab != 1) return;
    final pager = _pager;
    if (pager != null && pager.canLoadMore) unawaited(pager.loadMore());
  }

  Future<void> _toggleFavourite() async {
    final page = _page;
    if (page == null || _toggling) return;
    setState(() => _toggling = true);
    final id = await toggleKitsuPeopleFavourite(
        context, _service, KitsuFavouriteKind.character, page.detail.id, page.favouriteId);
    if (!mounted) return;
    setState(() {
      _toggling = false;
      _page = (_page ?? page).withFavourite(id);
    });
  }

  void _share(KitsuCharacterDetail c) => showShareBuilder(
        context,
        subject: c.name,
        title: S.current.Kpe_Share_Character,
        fields: personShareFields(name: c.name, about: c.description),
      );

  /// Every voice actor of the loaded appearances, each once, Japanese first.
  List<KitsuPeopleRef> _actors(List<KitsuAppearance> items) {
    final seen = <String>{};
    return kitsuJapaneseFirst([
      for (final a in items)
        for (final v in a.voices)
          if (seen.add(v.id)) v,
    ]);
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final page = _page;
    final signedIn = KitsuCardScope.of(context).signedIn && _service.signedIn;
    return KitsuPersonFrame(
      title: page?.detail.name ?? S.current.Kpe_Character,
      nameKey: _nameKey,
      onNearEnd: page == null ? null : _nearEnd,
      onRefresh: () => _load(force: true),
      actions: [
        if (page != null) ...[
          if (signedIn)
            KitsuFavouriteAction(
              isFavourite: page.favouriteId != null,
              busy: _toggling,
              onPressed: _toggleFavourite,
            ),
          AppBarMenu(onShare: () => _share(page.detail)),
        ],
      ],
      slivers: _body(page),
    );
  }

  List<Widget> _body(KitsuCharacterPage? page) {
    if (page == null) {
      if (_error != null) {
        return [
          SliverFillRemaining(
            hasScrollBody: false,
            child: KitsuPersonMessage.error(error: _error!, onRetry: _load, height: 240),
          ),
        ];
      }
      return const [SliverToBoxAdapter(child: KitsuPersonSkeleton())];
    }
    final c = page.detail;
    return [
      SliverToBoxAdapter(
        child: KitsuPersonHeader(
          name: c.name,
          imageUrl: c.imageUrl,
          heroTag: 'kitsu-character-${c.id}',
          nameKey: _nameKey,
          subtitles: [if (c.names.original != null) c.names.original!],
        ),
      ),
      SliverToBoxAdapter(child: KitsuPersonSwitch(tab: _tab, onChanged: (t) => setState(() => _tab = t))),
      if (_tab == 0) ..._about(c) else ..._details(),
    ];
  }

  List<Widget> _about(KitsuCharacterDetail c) => [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          sliver: SliverToBoxAdapter(child: KitsuNames(names: c.names)),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          sliver: SliverToBoxAdapter(child: KitsuPersonDescription(text: c.description)),
        ),
      ];

  List<Widget> _details() {
    final pager = _pager!;
    final all = pager.items;
    final hasAnime = all.any((a) => a.media.isAnime);
    final hasManga = all.any((a) => !a.media.isAnime);
    if (all.isEmpty && !pager.hasNext) {
      return [
        SliverToBoxAdapter(
          child: KitsuPersonMessage(icon: Icons.movie_outlined, message: S.current.Kpe_Nothing_Found),
        ),
      ];
    }
    final anime = hasAnime && (_anime || !hasManga);
    final cache = KitsuCardScope.of(context).cache;
    final shown = kitsuSortPeopleMedia(
      [
        for (final a in all)
          if (a.media.isAnime == anime &&
              (!_onList || cache.entryOf(a.media.intId, category: a.media.category, tracker: AccountType.kitsu) != null))
            a,
      ],
      _sort,
      (a) => a.media,
    );
    final actors = anime ? _actors(all.where((a) => a.media.isAnime).toList()) : const <KitsuPeopleRef>[];
    return [
      if (actors.isNotEmpty) ...[
        SliverToBoxAdapter(child: KitsuSectionHeader(title: S.current.Kpe_Voice_Actors, count: actors.length)),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 148,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemExtent: 112,
              itemCount: actors.length,
              itemBuilder: (context, i) => KitsuPersonCard(
                key: ValueKey('va-${actors[i].id}'),
                person: actors[i],
                subtitle: actors[i].locale == null ? null : kitsuLocaleLabel(actors[i].locale!),
                onTap: () => openKitsuPerson(context, actors[i].id),
              ),
            ),
          ),
        ),
      ],
      SliverToBoxAdapter(
        child: KitsuSectionHeader(
          title: S.current.Kpe_Appearances,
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
            if (hasAnime && hasManga) ...[
              KitsuChoiceChip(label: S.current.Kpe_Anime, selected: anime, onTap: () => setState(() => _anime = true)),
              KitsuChoiceChip(label: S.current.Kpe_Manga, selected: !anime, onTap: () => setState(() => _anime = false)),
            ],
            if (KitsuCardScope.of(context).signedIn)
              KitsuChoiceChip(
                label: S.current.Kpe_On_My_List,
                selected: _onList,
                onTap: () => setState(() => _onList = !_onList),
              ),
          ],
        ),
      ),
      if (shown.isNotEmpty)
        if (_grid)
          kitsuPosterGrid<KitsuAppearance>(
            items: shown,
            itemBuilder: (context, a) => kitsuPeopleTitleCard(
              key: ValueKey('appearance-grid-${a.media.category}-${a.media.id}'),
              subtitle: kitsuRoleLabel(a.role),
              onTap: () => _openTitle(a.media),
              media: a.media,
            ),
          )
        else
          kitsuCardList<KitsuAppearance>(
            items: shown,
            itemBuilder: (context, a) => KitsuAppearanceTile(
              key: ValueKey('appearance-${a.media.category}-${a.media.id}'),
              media: a.media,
              role: kitsuRoleLabel(a.role),
              onTap: () => _openTitle(a.media),
              below: a.voices.isEmpty
                  ? null
                  : KitsuPeopleRow(
                      people: _rowActors(a.voices),
                      showLanguage: !a.voices.first.isJapanese,
                      onTap: (p) => openKitsuPerson(context, p.id),
                    ),
            ),
          ),
      ...kitsuPagerState(empty: shown.isEmpty, pager: pager),
    ];
  }

  /// Under a title of the list: its Japanese voices, like MyAnimeList's row (every language is
  /// in the Voice actors section); a title without one shows the others with their language.
  static List<KitsuPeopleRef> _rowActors(List<KitsuPeopleRef> voices) {
    final japanese = [for (final p in voices) if (p.isJapanese) p];
    return japanese.isEmpty ? voices : japanese;
  }

  void _openTitle(KitsuPeopleMedia m) =>
      openKitsuTitle(context, kind: m.kind, id: m.id, title: m.title, posterUrl: m.posterUrl);
}
