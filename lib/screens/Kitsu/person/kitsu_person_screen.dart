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

/// Which titles the staff credits show.
enum _CreditType { all, anime, manga }

/// A Kitsu person (voice actor, director, mangaka…) on MyAnimeList's person page: the round
/// picture (tap to zoom), the name and its original form, then About (names, birthday and age,
/// Kitsu's description) and Details: the voice roles (one card per title with the characters
/// voiced and their pictures) and the staff credits (the roles of each title, anime or manga),
/// each sortable and filterable to the user's list. The heart adds the person to the user's
/// Kitsu favourites. The first screen is one request (kept 30 min in memory and on the
/// device); the next pages load near the end.
class KitsuPersonScreen extends StatefulWidget {
  const KitsuPersonScreen({super.key, required this.personId, this.service, this.now});

  final String personId;
  final KitsuPeopleService? service;

  /// Today, for the age (tests).
  final DateTime Function()? now;

  @override
  State<KitsuPersonScreen> createState() => _KitsuPersonScreenState();
}

class _KitsuPersonScreenState extends State<KitsuPersonScreen> {
  KitsuPersonPage? _page;
  Object? _error;
  bool _toggling = false;

  int _tab = 0;

  /// Voice roles (0) or staff credits (1).
  int _part = 0;
  bool _onList = false;
  KitsuPeopleSort _sort = KitsuPeopleSort.newest;
  _CreditType _creditType = _CreditType.all;
  bool _grid = KitsuPeoplePrefs.grid;

  KitsuPeoplePager<KitsuVoiceRole, KitsuVoiceNode>? _voice;
  KitsuPeoplePager<KitsuStaffCredit, KitsuStaffNode>? _credits;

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
    _voice?.dispose();
    _credits?.dispose();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    setState(() => _error = null);
    try {
      final page = await _service.personPage(widget.personId, force: force);
      if (!mounted) return;
      _voice?.dispose();
      _credits?.dispose();
      setState(() {
        _page = page;
        final hasVoice = page.voices.items.isNotEmpty;
        final hasCredits = page.staff.items.isNotEmpty;
        _part = hasVoice || !hasCredits ? 0 : 1;
        _voice = KitsuPeoplePager(
          (cursor) => _service.personVoices(widget.personId, cursor),
          first: page.voices,
          merge: KitsuVoiceRole.merge,
        )..addListener(_changed);
        _credits = KitsuPeoplePager(
          (cursor) => _service.personStaff(widget.personId, cursor),
          first: page.staff,
          merge: KitsuStaffCredit.merge,
        )..addListener(_changed);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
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
    final KitsuPeoplePager<Object?, Object?>? pager = _part == 0 ? _voice : _credits;
    if (pager != null && pager.canLoadMore) unawaited(pager.loadMore());
  }

  Future<void> _toggleFavourite() async {
    final page = _page;
    if (page == null || _toggling) return;
    setState(() => _toggling = true);
    final id = await toggleKitsuPeopleFavourite(
        context, _service, KitsuFavouriteKind.person, page.detail.id, page.favouriteId);
    if (!mounted) return;
    setState(() {
      _toggling = false;
      _page = (_page ?? page).withFavourite(id);
    });
  }

  void _share(KitsuPersonDetail p) => showShareBuilder(
        context,
        subject: p.name,
        title: S.current.Kpe_Share_Person,
        fields: personShareFields(name: p.name, about: p.description),
      );

  bool _kept(KitsuPeopleMedia m) =>
      !_onList ||
      KitsuCardScope.of(context).cache.entryOf(m.intId, category: m.category, tracker: AccountType.kitsu) != null;

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final page = _page;
    final signedIn = KitsuCardScope.of(context).signedIn && _service.signedIn;
    return KitsuPersonFrame(
      title: page?.detail.name ?? S.current.Kpe_Person,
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

  List<Widget> _body(KitsuPersonPage? page) {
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
    final p = page.detail;
    return [
      SliverToBoxAdapter(
        child: KitsuPersonHeader(
          name: p.name,
          imageUrl: p.imageUrl,
          heroTag: 'kitsu-person-${p.id}',
          nameKey: _nameKey,
          subtitles: [if (p.names.original != null) p.names.original!],
        ),
      ),
      SliverToBoxAdapter(child: KitsuPersonSwitch(tab: _tab, onChanged: (t) => setState(() => _tab = t))),
      if (_tab == 0) ..._about(p) else ..._details(),
    ];
  }

  List<Widget> _about(KitsuPersonDetail p) {
    final s = S.current;
    final born = p.birthDate;
    final facts = [
      if (born != null)
        KitsuFactRow(
          Icons.cake_outlined,
          s.Kpe_Born,
          [
            kitsuFormatDate(born),
            if (kitsuYearsBetween(born, (widget.now ?? DateTime.now)()) case final age when age >= 0) s.Kpe_Age(age),
          ].join(' · '),
        ),
    ];
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [KitsuNames(names: p.names), KitsuFacts(rows: facts)],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        sliver: SliverToBoxAdapter(child: KitsuPersonDescription(text: p.description)),
      ),
    ];
  }

  List<Widget> _details() {
    final voice = _voice!, credits = _credits!;
    final hasVoice = voice.items.isNotEmpty;
    final hasCredits = credits.items.isNotEmpty;
    if (!hasVoice && !hasCredits && !voice.hasNext && !credits.hasNext) {
      return [
        SliverToBoxAdapter(
          child: KitsuPersonMessage(icon: Icons.movie_outlined, message: S.current.Kpe_Nothing_Found),
        ),
      ];
    }
    final voicePart = _part == 0;
    return [
      if (hasVoice && hasCredits)
        SliverToBoxAdapter(
          child: KitsuChipRow(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            children: [
              KitsuChoiceChip(
                  label: S.current.Kpe_Voice_Roles, selected: voicePart, onTap: () => setState(() => _part = 0)),
              KitsuChoiceChip(
                  label: S.current.Kpe_Production, selected: !voicePart, onTap: () => setState(() => _part = 1)),
            ],
          ),
        ),
      SliverToBoxAdapter(
        child: KitsuSectionHeader(
          title: voicePart ? S.current.Kpe_Voice_Roles : S.current.Kpe_Production,
          count: voicePart ? voice.items.length : credits.items.length,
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
            if (!voicePart && credits.items.any((c) => c.media.isAnime) && credits.items.any((c) => !c.media.isAnime))
              for (final (t, label) in [
                (_CreditType.all, S.current.Kpe_All),
                (_CreditType.anime, S.current.Kpe_Anime),
                (_CreditType.manga, S.current.Kpe_Manga),
              ])
                KitsuChoiceChip(label: label, selected: _creditType == t, onTap: () => setState(() => _creditType = t)),
            if (KitsuCardScope.of(context).signedIn)
              KitsuChoiceChip(
                label: S.current.Kpe_On_My_List,
                selected: _onList,
                onTap: () => setState(() => _onList = !_onList),
              ),
          ],
        ),
      ),
      if (voicePart) ..._voiceSlivers() else ..._creditSlivers(),
    ];
  }

  List<Widget> _voiceSlivers() {
    final pager = _voice!;
    final shown = kitsuSortPeopleMedia([for (final r in pager.items) if (_kept(r.media)) r], _sort, (r) => r.media);
    return [
      if (shown.isNotEmpty)
        if (_grid)
          kitsuPosterGrid<KitsuVoiceRole>(
            items: shown,
            itemBuilder: (context, r) => kitsuPeopleTitleCard(
              key: ValueKey('voice-grid-${r.media.category}-${r.media.id}'),
              subtitle: r.characters.map((c) => c.name).join(', '),
              onTap: () => _openTitle(r.media),
              media: r.media,
            ),
          )
        else
          kitsuCardList<KitsuVoiceRole>(
            items: shown,
            itemBuilder: (context, r) => KitsuAppearanceTile(
              key: ValueKey('voice-${r.media.category}-${r.media.id}'),
              media: r.media,
              role: kitsuRoleLabel(r.role),
              detail: _dubLabel(r.locales),
              onTap: () => _openTitle(r.media),
              below: r.characters.isEmpty
                  ? null
                  : KitsuPeopleRow(
                      people: r.characters,
                      onTap: (c) => openKitsuCharacter(context, c.id),
                    ),
            ),
          ),
      ...kitsuPagerState(empty: shown.isEmpty, pager: pager),
    ];
  }

  /// The dub languages of a voice role when it is not (only) the Japanese one.
  static String? _dubLabel(Set<String> locales) {
    final others = [for (final l in locales) if (!l.toLowerCase().startsWith('ja')) kitsuLocaleLabel(l)];
    return others.isEmpty ? null : others.join(', ');
  }

  List<Widget> _creditSlivers() {
    final pager = _credits!;
    final shown = kitsuSortPeopleMedia(
      [
        for (final c in pager.items)
          if (_kept(c.media) &&
              switch (_creditType) {
                _CreditType.all => true,
                _CreditType.anime => c.media.isAnime,
                _CreditType.manga => !c.media.isAnime,
              })
            c,
      ],
      _sort,
      (c) => c.media,
    );
    return [
      if (shown.isNotEmpty)
        if (_grid)
          kitsuPosterGrid<KitsuStaffCredit>(
            items: shown,
            itemBuilder: (context, c) => kitsuPeopleTitleCard(
              key: ValueKey('credit-grid-${c.media.category}-${c.media.id}'),
              subtitle: c.roles.join(', '),
              onTap: () => _openTitle(c.media),
              media: c.media,
            ),
          )
        else
          kitsuCardList<KitsuStaffCredit>(
            items: shown,
            itemBuilder: (context, c) => KitsuAppearanceTile(
              key: ValueKey('credit-${c.media.category}-${c.media.id}'),
              media: c.media,
              detail: c.roles.join(', '),
              onTap: () => _openTitle(c.media),
            ),
          ),
      ...kitsuPagerState(empty: shown.isEmpty, pager: pager),
    ];
  }

  void _openTitle(KitsuPeopleMedia m) =>
      openKitsuTitle(context, kind: m.kind, id: m.id, title: m.title, posterUrl: m.posterUrl);
}
