import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:line_icons/line_icons.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/person/simkl_person_routes.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_lookup.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/Simkl/person/simkl_person_widgets.dart';
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:mywatchlist/widgets/common/app_popup_menu.dart';
import 'package:mywatchlist/widgets/common/share_builder.dart';
import 'package:mywatchlist/widgets/common/social_links.dart';
import 'package:mywatchlist/widgets/common/translator.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which titles the filmography shows.
enum SimklCreditMedia { all, movie, tv }

/// Order of the filmography.
enum SimklCreditSort { newest, oldest, popular, title }

/// The filmography of [person] in [department] for [media], in [sort] order. Titles without a
/// date come last in the date orders.
List<SimklTmdbCredit> simklFilmography(
  SimklTmdbPerson person, {
  required String? department,
  SimklCreditMedia media = SimklCreditMedia.all,
  SimklCreditSort sort = SimklCreditSort.newest,
}) {
  final list = [
    for (final c in person.credits)
      if ((department == null || c.department == department) &&
          switch (media) {
            SimklCreditMedia.all => true,
            SimklCreditMedia.movie => !c.isTv,
            SimklCreditMedia.tv => c.isTv,
          })
        c,
  ];
  // Each title lowered once, not in every comparison.
  final lower = {for (final c in list) c: c.title.toLowerCase()};
  int byTitle(SimklTmdbCredit a, SimklTmdbCredit b) => lower[a]!.compareTo(lower[b]!);
  int byDate(SimklTmdbCredit a, SimklTmdbCredit b, {required bool newest}) {
    final da = a.date, db = b.date;
    if (da == null && db == null) return byTitle(a, b);
    if (da == null) return 1;
    if (db == null) return -1;
    return newest ? db.compareTo(da) : da.compareTo(db);
  }

  list.sort(switch (sort) {
    SimklCreditSort.newest => (a, b) => byDate(a, b, newest: true),
    SimklCreditSort.oldest => (a, b) => byDate(a, b, newest: false),
    SimklCreditSort.popular => (a, b) {
        final v = b.voteCount.compareTo(a.voteCount);
        return v != 0 ? v : b.popularity.compareTo(a.popularity);
      },
    SimklCreditSort.title => byTitle,
  });
  return list;
}

/// A person on the Simkl side, from TMDB (through the metadata API): the MAL person page's
/// layout (round photo carousel, name, About / Filmography switch, the roles as a grid or a
/// list), with TMDB's data. A credit opens the title's Simkl page.
class SimklPersonScreen extends StatefulWidget {
  final int tmdbPersonId;
  final String? name;
  final SimklTmdbClient? client;
  final SimklTmdbLookup? lookup;

  /// Today, for the age (tests).
  final DateTime Function()? now;

  const SimklPersonScreen({
    super.key,
    required this.tmdbPersonId,
    this.name,
    this.client,
    this.lookup,
    this.now,
  });

  @override
  State<SimklPersonScreen> createState() => _SimklPersonScreenState();
}

class _SimklPersonScreenState extends State<SimklPersonScreen> {
  static const String _gridKey = 'simkl_person_credits_grid';
  static bool _savedGrid = false;

  SimklTmdbPerson? _person;
  bool _failed = false;

  /// About (0) or Filmography (1).
  int _tab = 0;
  bool _grid = _savedGrid;
  SimklCreditMedia _media = SimklCreditMedia.all;
  SimklCreditSort _sort = SimklCreditSort.newest;
  String? _department;

  /// Computed once per person ([_setPerson]) and per filter: a tap rebuilds without sorting
  /// the whole filmography again.
  List<String> _departments = const [];
  List<SimklTmdbCredit> _knownFor = const [];
  (SimklTmdbPerson, String?, SimklCreditMedia, SimklCreditSort)? _filmographyFor;
  List<SimklTmdbCredit> _filmography = const [];

  List<SimklTmdbCredit> _filmographyOf(SimklTmdbPerson person) {
    final key = (person, _department, _media, _sort);
    if (_filmographyFor != key) {
      _filmographyFor = key;
      _filmography = simklFilmography(person, department: _department, media: _media, sort: _sort);
    }
    return _filmography;
  }

  final ScrollController _scroll = ScrollController();
  final ValueNotifier<bool> _showBarTitle = ValueNotifier(false);
  final GlobalKey _nameKey = GlobalKey();

  SimklTmdbClient get _client => widget.client ?? SimklTmdbClient.instance;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    final cached = _client.peekPerson(widget.tmdbPersonId);
    if (cached != null) {
      _setPerson(cached);
    } else {
      unawaited(_load());
    }
    unawaited(_loadView());
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _showBarTitle.dispose();
    super.dispose();
  }

  void _onScroll() {
    final ctx = _nameKey.currentContext;
    if (ctx == null) {
      if (_showBarTitle.value) _showBarTitle.value = false;
      return;
    }
    final box = ctx.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return;
    final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
    final show = bottom <= MediaQuery.paddingOf(context).top + kToolbarHeight;
    if (_showBarTitle.value != show) _showBarTitle.value = show;
  }

  Future<void> _loadView() async {
    try {
      final grid = (await SharedPreferences.getInstance()).getBool(_gridKey) ?? false;
      _savedGrid = grid;
      if (mounted && grid != _grid) setState(() => _grid = grid);
    } catch (_) {}
  }

  Future<void> _setGrid(bool grid) async {
    setState(() => _grid = grid);
    _savedGrid = grid;
    try {
      await (await SharedPreferences.getInstance()).setBool(_gridKey, grid);
    } catch (_) {}
  }

  void _setPerson(SimklTmdbPerson person) {
    _person = person;
    _failed = false;
    final depts = person.departments;
    _departments = depts;
    _knownFor = person.knownFor();
    _department = depts.isEmpty ? null : depts.first;
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    final person = await _client.person(widget.tmdbPersonId);
    if (!mounted) return;
    setState(() {
      if (person == null) {
        _failed = true;
      } else {
        _setPerson(person);
      }
    });
  }

  void _share(SimklTmdbPerson p) {
    showShareBuilder(
      context,
      subject: p.name,
      title: S.current.Skpe_Share,
      fields: personShareFields(url: p.pageUrl, name: p.name, about: p.biography),
    );
  }

  void _openCredit(SimklTmdbCredit c) =>
      openSimklTmdbTitle(context, tmdbId: c.id, isTv: c.isTv, lookup: widget.lookup);

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final person = _person;
    final title = person?.name ?? widget.name ?? S.current.Skpe_Person;
    return Scaffold(
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverAppBar(
            pinned: true,
            title: ValueListenableBuilder<bool>(
              valueListenable: _showBarTitle,
              builder: (context, show, child) => AnimatedOpacity(
                opacity: (person != null && show) ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: child,
              ),
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            actions: [
              if (person != null)
                AppBarMenu(
                  onShare: () => _share(person),
                  onOpenInBrowser: () => openInBrowser(context, person.pageUrl),
                ),
            ],
          ),
          ..._body(person),
          const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
        ],
      ),
    );
  }

  List<Widget> _body(SimklTmdbPerson? person) {
    if (_failed) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: SimklPersonMessage.error(height: 240, onRetry: _load),
        ),
      ];
    }
    if (person == null) return [const SliverToBoxAdapter(child: SimklPersonSkeleton())];
    return [
      SliverToBoxAdapter(child: _header(person)),
      _tabSwitch(),
      if (_tab == 0) ..._aboutSlivers(person) else ..._filmographySlivers(person),
    ];
  }

  Widget _header(SimklTmdbPerson person) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      children: [
        SimklPersonGallery(
          pictures: person.pictureUrls,
          heroPrefix: 'simkl-person-${person.id}',
          paused: _showBarTitle,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Column(
            children: [
              Text(
                person.name,
                key: _nameKey,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (person.knownForDepartment case final dept?) ...[
                const SizedBox(height: 4),
                Text(
                  simklDepartmentLabel(dept),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// The About / Filmography switch under the header (the MAL person page's).
  Widget _tabSwitch() => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: 0, label: Text(S.current.Skpe_About)),
              ButtonSegment(value: 1, label: Text(S.current.Skpe_Filmography)),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
        ),
      );

  List<SocialLink> _links(SimklTmdbPerson person) => [
        for (final l in findSocialLinks('', extra: person.linkUrls))
          if (l.url.contains('imdb.com/'))
            SocialLink(l.url, 'IMDb', LineIcons.imdb)
          else if (l.icon == Icons.language_rounded)
            SocialLink(l.url, S.current.Skpe_Website, l.icon)
          else
            l,
      ];

  List<Widget> _aboutSlivers(SimklTmdbPerson person) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final links = _links(person);
    final knownFor = _knownFor;
    final info = _infoRows(person);
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, height: 1.5);
    return [
      if (links.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverToBoxAdapter(child: SocialLinksRow(links: links)),
        ),
      if (info.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          sliver: SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: info)),
        ),
      if (knownFor.isNotEmpty) ...[
        SliverToBoxAdapter(child: SimklSectionHeader(title: S.current.Skpe_Known_For)),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 218,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemExtent: 112,
              itemCount: knownFor.length,
              itemBuilder: (_, i) => SimklCreditGridCard(
                key: ValueKey('known-${knownFor[i].mediaType.name}-${knownFor[i].id}'),
                credit: knownFor[i],
                onTap: () => _openCredit(knownFor[i]),
              ),
            ),
          ),
        ),
      ],
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                S.current.Skpe_Biography,
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              if (person.biography.isEmpty)
                Text(S.current.Skpe_No_Biography, style: bodyStyle)
              else
                TranslatorWidget(
                  content: person.biography,
                  sourceLanguage: person.biographyLanguage,
                  reversed: true,
                  builder: (context, text) => SelectionArea(child: Text(text, style: bodyStyle)),
                ),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _infoRows(SimklTmdbPerson person) {
    final now = (widget.now ?? DateTime.now)();
    final dateFormat = DateFormat.yMMMMd(Intl.getCurrentLocale());
    final age = person.ageAt(now);
    final rows = <(IconData, String, String)>[
      if (person.birthday case final b?)
        (
          Icons.cake_outlined,
          S.current.Skpe_Born,
          [
            dateFormat.format(b),
            if (person.deathday == null && age != null) S.current.Skpe_Age(age),
          ].join(' · '),
        ),
      if (person.deathday case final d?)
        (
          Icons.local_florist_outlined,
          S.current.Skpe_Died,
          [dateFormat.format(d), if (age != null) S.current.Skpe_Age(age)].join(' · '),
        ),
      if (person.placeOfBirth case final p?) (Icons.place_outlined, S.current.Skpe_Place_Of_Birth, p),
      if (person.alsoKnownAs.isNotEmpty)
        (Icons.badge_outlined, S.current.Skpe_Also_Known_As, person.alsoKnownAs.join(', ')),
    ];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return [
      for (final (icon, label, value) in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: scheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 2),
                    SelectableText(value, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
        ),
    ];
  }

  Widget _viewButton() => IconButton(
        tooltip: _grid ? S.current.Skpe_View_List : S.current.Skpe_View_Grid,
        icon: Icon(_grid ? Icons.view_agenda_outlined : Icons.grid_view_rounded),
        onPressed: () => _setGrid(!_grid),
      );

  Widget _sortButton() {
    String label(SimklCreditSort s) => switch (s) {
          SimklCreditSort.newest => S.current.Skpe_Sort_Newest,
          SimklCreditSort.oldest => S.current.Skpe_Sort_Oldest,
          SimklCreditSort.popular => S.current.Skpe_Sort_Popular,
          SimklCreditSort.title => S.current.Skpe_Sort_Title,
        };
    return AppPopupMenu<SimklCreditSort>(
      tooltip: S.current.Skpe_Sort,
      icon: const Icon(Icons.sort),
      onSelected: (s) => setState(() => _sort = s),
      itemBuilder: (_) => [
        for (final s in SimklCreditSort.values) AppMenuItem<SimklCreditSort>(value: s, label: label(s), selected: s == _sort),
      ],
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        selected: selected,
        label: Text(label),
        onSelected: (_) => onTap(),
        showCheckmark: false,
        selectedColor: scheme.primaryContainer,
        labelStyle: TextStyle(
          fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
        ),
      ),
    );
  }

  List<Widget> _filmographySlivers(SimklTmdbPerson person) {
    if (person.credits.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: SimklPersonMessage(icon: Icons.movie_outlined, message: S.current.Skpe_No_Credits),
        ),
      ];
    }
    final depts = _departments;
    final entries = _filmographyOf(person);
    return [
      SliverToBoxAdapter(
        child: SimklSectionHeader(
          title: S.current.Skpe_Filmography,
          count: entries.length,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [_viewButton(), _sortButton()]),
        ),
      ),
      SliverToBoxAdapter(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final (m, label) in [
                (SimklCreditMedia.all, S.current.Skpe_All),
                (SimklCreditMedia.movie, S.current.Skpe_Movies),
                (SimklCreditMedia.tv, S.current.Skpe_Shows),
              ])
                _chip(label, _media == m, () => setState(() => _media = m)),
            ],
          ),
        ),
      ),
      if (depts.length > 1)
        SliverToBoxAdapter(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Row(
              children: [
                for (final d in depts) _chip(simklDepartmentLabel(d), _department == d, () => setState(() => _department = d)),
              ],
            ),
          ),
        ),
      if (entries.isEmpty)
        SliverToBoxAdapter(
          child: SimklPersonMessage(icon: Icons.filter_alt_off_outlined, message: S.current.Skpe_No_Match),
        )
      else if (_grid)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 120, mainAxisExtent: 200),
            itemCount: entries.length,
            itemBuilder: (_, i) => SimklCreditGridCard(
              key: ValueKey('credit-grid-${entries[i].mediaType.name}-${entries[i].id}'),
              credit: entries[i],
              onTap: () => _openCredit(entries[i]),
            ),
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          sliver: SliverList.separated(
            itemCount: entries.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) => SimklCreditListCard(
              key: ValueKey('credit-list-${entries[i].mediaType.name}-${entries[i].id}'),
              credit: entries[i],
              onTap: () => _openCredit(entries[i]),
            ),
          ),
        ),
    ];
  }
}
