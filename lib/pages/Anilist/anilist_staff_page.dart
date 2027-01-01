import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_character_page.dart';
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

/// Opens the AniList staff member [id] in the app.
Future<void> openAnilistStaff(BuildContext context, int id) =>
    AppRoutes.push<void>(context, AnilistStaffPage(staffId: id));

/// Which titles the production credits show.
enum _CreditType { all, anime, manga }

/// An AniList staff member (voice actor, director, mangaka…) on MAL's person page: the round
/// picture (tap to zoom), the name, native name and occupations, the favourites pill (a tap
/// toggles the favourite), then About (names, birth and death, age, years active, hometown,
/// gender, blood type, language, the description) and Details: the voice roles (one card per
/// title with the characters voiced) and the production credits (the roles of each title,
/// anime or manga), each sortable and filterable to the user's list. The first screen is one
/// request; the next pages load near the end.
class AnilistStaffPage extends StatefulWidget {
  const AnilistStaffPage({super.key, required this.staffId, this.service, this.now});

  final int staffId;
  final AnilistPeopleService? service;

  /// Today, for the age (tests).
  final DateTime Function()? now;

  @override
  State<AnilistStaffPage> createState() => _AnilistStaffPageState();
}

class _AnilistStaffPageState extends State<AnilistStaffPage> {
  AnilistStaffDetail? _staff;
  Object? _error;
  bool _toggling = false;

  int _tab = 0;

  /// Voice roles (0) or production credits (1).
  int _part = 0;
  bool _onList = false;
  AnilistPeopleSort _sort = AnilistPeopleSort.startDate;
  _CreditType _creditType = _CreditType.all;
  bool _grid = AnilistPersonPrefs.grid;

  bool _hasVoice = false;
  bool _hasCredits = false;

  AnilistPersonPager<AnilistVoiceRole>? _voice;
  AnilistPersonPager<AnilistStaffCredit>? _credits;
  Object? _voiceKey;
  Object? _creditsKey;

  final GlobalKey _nameKey = GlobalKey();

  AnilistPeopleService get _service => widget.service ?? AnilistPeopleService.instance;

  Object get _voiceFilter => (_sort, _onList);
  Object get _creditFilter => (_sort, _onList, _creditType);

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
    _voice?.dispose();
    _credits?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final bundle = await _service.staffPage(widget.staffId);
      if (!mounted) return;
      _voice?.dispose();
      _credits?.dispose();
      setState(() {
        _staff = bundle.detail;
        _hasVoice = bundle.voiceRoles.items.isNotEmpty;
        _hasCredits = bundle.staffRoles.items.isNotEmpty;
        _part = _hasVoice || !_hasCredits ? 0 : 1;
        _voice = AnilistPersonPager(_voiceLoader(), first: bundle.voiceRoles, merge: _mergeVoice)
          ..addListener(_changed);
        _credits = AnilistPersonPager(
          _creditLoader(),
          first: AnilistPeoplePage(AnilistStaffCredit.ofRoles(bundle.staffRoles.items),
              hasNext: bundle.staffRoles.hasNext),
          merge: AnilistStaffCredit.merge,
        )..addListener(_changed);
        _voiceKey = _voiceFilter;
        _creditsKey = _creditFilter;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// One card per title: a title seen again on a later page adds its characters.
  static List<AnilistVoiceRole> _mergeVoice(List<AnilistVoiceRole> existing, List<AnilistVoiceRole> more) {
    final out = [...existing];
    final byId = {for (var i = 0; i < out.length; i++) out[i].media.id: i};
    for (final r in more) {
      final at = byId[r.media.id];
      if (at == null) {
        byId[r.media.id] = out.length;
        out.add(r);
      } else {
        final seen = {for (final c in out[at].characters) c.id};
        out[at] = AnilistVoiceRole(
          media: out[at].media,
          role: out[at].role ?? r.role,
          characters: [...out[at].characters, for (final c in r.characters) if (seen.add(c.id)) c],
        );
      }
    }
    return out;
  }

  Future<AnilistPeoplePage<AnilistVoiceRole>> Function(int) _voiceLoader() {
    final sort = _sort, onList = _onList;
    return (page) => _service.staffVoiceRoles(widget.staffId, page: page, sort: sort, onList: onList);
  }

  Future<AnilistPeoplePage<AnilistStaffCredit>> Function(int) _creditLoader() {
    final sort = _sort, onList = _onList;
    final type = switch (_creditType) {
      _CreditType.all => null,
      _CreditType.anime => 'ANIME',
      _CreditType.manga => 'MANGA',
    };
    return (page) async {
      final roles = await _service.staffRoles(widget.staffId, page: page, sort: sort, onList: onList, type: type);
      return AnilistPeoplePage(AnilistStaffCredit.ofRoles(roles.items), hasNext: roles.hasNext);
    };
  }

  AnilistPersonPager<Object?>? get _shown => _part == 0 ? _voice : _credits;

  void _refreshShown() {
    if (_part == 0) {
      if (_voiceKey != _voiceFilter) {
        _voiceKey = _voiceFilter;
        _voice?.reload(_voiceLoader());
      }
    } else if (_creditsKey != _creditFilter) {
      _creditsKey = _creditFilter;
      _credits?.reload(_creditLoader());
    }
  }

  void _setFilters({AnilistPeopleSort? sort, bool? onList, _CreditType? type, int? part}) {
    setState(() {
      _sort = sort ?? _sort;
      _onList = onList ?? _onList;
      _creditType = type ?? _creditType;
      _part = part ?? _part;
    });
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
    final staff = _staff;
    if (staff == null || _toggling) return;
    setState(() => _toggling = true);
    final done = await toggleAnilistPersonFavourite(context, _service, AnilistFavouriteKind.staff, staff.id);
    if (!mounted) return;
    setState(() {
      _toggling = false;
      final now = _staff ?? staff;
      if (done) {
        _staff = now.copyWith(
          isFavourite: !now.isFavourite,
          favourites: now.favourites + (now.isFavourite ? -1 : 1),
        );
      }
    });
  }

  String get _url => 'https://anilist.co/staff/${widget.staffId}';

  void _share(AnilistStaffDetail p) => showShareBuilder(
        context,
        subject: p.names.display,
        title: S.current.Fch_Share_Person,
        fields: personShareFields(
          url: _url,
          name: p.names.display,
          favorites: p.favourites,
          about: AnilistDescription.plainText(p.description.body),
        ),
      );

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final staff = _staff;
    return AnilistPersonFrame(
      title: staff?.names.display ?? S.current.Fch_Person,
      nameKey: _nameKey,
      onNearEnd: staff == null ? null : _nearEnd,
      actions: [
        if (staff != null) ...[
          AnilistFavouriteAction(isFavourite: staff.isFavourite, onPressed: _toggleFavourite),
          AppBarMenu(
            onShare: () => _share(staff),
            onOpenInBrowser: () => openInBrowser(context, _url),
          ),
        ],
      ],
      slivers: _body(staff),
    );
  }

  List<Widget> _body(AnilistStaffDetail? staff) {
    if (staff == null) {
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
    final names = staff.names;
    return [
      SliverToBoxAdapter(
        child: AnilistPersonHeader(
          name: names.display,
          imageUrl: staff.imageUrl,
          heroTag: 'anilist-staff-${staff.id}',
          nameKey: _nameKey,
          subtitles: [
            if (names.native != null && names.native != names.display) names.native!,
            if (staff.occupations.isNotEmpty) staff.occupations.join(' · '),
          ],
          favourites: staff.favourites,
          isFavourite: staff.isFavourite,
          onFavourite: _toggleFavourite,
        ),
      ),
      SliverToBoxAdapter(child: AnilistPersonSwitch(tab: _tab, onChanged: (t) => setState(() => _tab = t))),
      if (_tab == 0) ..._about(staff) else ..._details(),
    ];
  }

  /// Full years between [from] and [to], when the date is whole.
  static int? _yearsBetween(AnilistFuzzyDate from, DateTime to) {
    final y = from.year, m = from.month, d = from.day;
    if (y == null || m == null || d == null) return null;
    var age = to.year - y;
    if (to.month < m || (to.month == m && to.day < d)) age--;
    return age < 0 ? null : age;
  }

  static DateTime? _dateOf(AnilistFuzzyDate? d) =>
      d?.year == null ? null : DateTime(d!.year!, d.month ?? 12, d.day ?? 28);

  List<Widget> _about(AnilistStaffDetail p) {
    final s = S.current;
    final today = (widget.now ?? DateTime.now)();
    final deathDate = _dateOf(p.death);
    final birthAge = p.birthday == null ? null : _yearsBetween(p.birthday!, deathDate ?? today);
    final age = birthAge ?? p.age;
    final years = p.yearsActive;
    final facts = [
      if (p.birthday != null)
        AnilistFactRow(
          Icons.cake_outlined,
          s.Skpe_Born,
          [formatAnilistFuzzyDate(p.birthday!), if (p.death == null && age != null) s.Skpe_Age(age)].join(' · '),
        )
      else if (p.age != null && p.death == null)
        AnilistFactRow(Icons.hourglass_empty_rounded, s.Alp_Age, s.Skpe_Age(p.age!)),
      if (p.death != null)
        AnilistFactRow(
          Icons.local_florist_outlined,
          s.Alp_Died,
          [formatAnilistFuzzyDate(p.death!), if (age != null) s.Skpe_Age(age)].join(' · '),
        ),
      if (years.isNotEmpty)
        AnilistFactRow(
          Icons.work_history_outlined,
          s.Alp_Years_Active,
          years.length == 1 ? s.Alp_Since_Year(years.first) : s.Alp_Years_Range(years.first, years.last),
        ),
      if (p.homeTown != null) AnilistFactRow(Icons.place_outlined, s.Alp_Hometown, p.homeTown!),
      if (p.gender != null) AnilistFactRow(Icons.wc_rounded, s.Gender, p.gender!),
      if (p.bloodType != null) AnilistFactRow(Icons.bloodtype_outlined, s.Alp_Blood_Type, p.bloodType!),
      if (p.language != null)
        AnilistFactRow(Icons.record_voice_over_outlined, s.Alp_Language, anilistLanguageLabel(p.language!)),
      ...anilistDescriptionFactRows(p.description.facts, known: {
        if (p.birthday != null) ...{'birthday', 'birth', 'born', 'dateofbirth', 'birthdate'},
        if (p.homeTown != null) ...{'hometown', 'birthplace', 'placeofbirth'},
        if (p.gender != null) 'gender',
        if (p.bloodType != null) 'bloodtype',
        if (years.isNotEmpty) 'yearsactive',
      }),
    ];
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [AnilistNames(names: p.names), AnilistFacts(rows: facts)],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        sliver: SliverToBoxAdapter(child: AnilistPersonDescription(html: p.description.body)),
      ),
    ];
  }

  List<Widget> _details() {
    if (!_hasVoice && !_hasCredits) {
      return [
        SliverToBoxAdapter(
          child: AnilistPersonMessage(icon: Icons.movie_outlined, message: S.current.Alp_Nothing_Found),
        ),
      ];
    }
    final voice = _part == 0;
    return [
      if (_hasVoice && _hasCredits)
        SliverToBoxAdapter(
          child: AnilistChipRow(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            children: [
              AnilistChoiceChip(label: S.current.Alp_Voice_Roles, selected: voice, onTap: () => _setFilters(part: 0)),
              AnilistChoiceChip(label: S.current.Alpe_Production, selected: !voice, onTap: () => _setFilters(part: 1)),
            ],
          ),
        ),
      SliverToBoxAdapter(
        child: AnilistSectionHeader(
          title: voice ? S.current.Fch_Voice_Roles : S.current.Alpe_Production,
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
            if (!voice)
              for (final (t, label) in [
                (_CreditType.all, S.current.Skpe_All),
                (_CreditType.anime, S.current.Alp_Anime),
                (_CreditType.manga, S.current.Alp_Manga),
              ])
                AnilistChoiceChip(label: label, selected: _creditType == t, onTap: () => _setFilters(type: t)),
            if (_service.signedIn)
              AnilistChoiceChip(
                label: S.current.Alp_On_My_List,
                selected: _onList,
                onTap: () => _setFilters(onList: !_onList),
              ),
          ],
        ),
      ),
      if (voice) ..._voiceSlivers() else ..._creditSlivers(),
    ];
  }

  List<Widget> _voiceSlivers() {
    final pager = _voice!;
    return [
      if (pager.items.isNotEmpty)
        if (_grid)
          anilistPosterGrid<AnilistVoiceRole>(
            items: pager.items,
            itemBuilder: (context, r) => anilistPeopleTitleCard(
              key: ValueKey('voice-grid-${r.media.id}'),
              subtitle: r.characters.map((c) => c.name).join(', '),
              onTap: () => _openTitle(r.media),
              media: r.media,
            ),
          )
        else
          anilistCardList<AnilistVoiceRole>(
            items: pager.items,
            itemBuilder: (context, r) => AnilistAppearanceTile(
              key: ValueKey('voice-${r.media.id}'),
              media: r.media,
              role: anilistRoleLabel(r.role),
              onTap: () => _openTitle(r.media),
              below: r.characters.isEmpty
                  ? null
                  : AnilistPeopleRow(
                      people: r.characters,
                      onTap: (c) => openAnilistCharacter(context, c.id),
                    ),
            ),
          ),
      ...anilistPagerState(pager),
    ];
  }

  List<Widget> _creditSlivers() {
    final pager = _credits!;
    return [
      if (pager.items.isNotEmpty)
        if (_grid)
          anilistPosterGrid<AnilistStaffCredit>(
            items: pager.items,
            itemBuilder: (context, c) => anilistPeopleTitleCard(
              key: ValueKey('credit-grid-${c.media.id}'),
              subtitle: c.roles.join(', '),
              onTap: () => _openTitle(c.media),
              media: c.media,
            ),
          )
        else
          anilistCardList<AnilistStaffCredit>(
            items: pager.items,
            itemBuilder: (context, c) => AnilistAppearanceTile(
              key: ValueKey('credit-${c.media.id}'),
              media: c.media,
              detail: c.roles.join(', '),
              onTap: () => _openTitle(c.media),
            ),
          ),
      ...anilistPagerState(pager),
    ];
  }

  void _openTitle(AnilistPeopleMedia m) =>
      openAnilistTitle(context, category: m.category, id: m.id, title: m.title, coverUrl: m.coverUrl);
}
