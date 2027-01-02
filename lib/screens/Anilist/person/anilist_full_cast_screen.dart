import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_character_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_staff_page.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_people_service.dart'
    show AnilistCastMember, AnilistCrewMember, AnilistPeopleService, AnilistPersonRef;
import 'package:mywatchlist/services/api/Anilist/anilist_people_service.dart' as people show AnilistPeoplePage;
import 'package:mywatchlist/widgets/Anilist/people/anilist_people_ui.dart';
import 'package:mywatchlist/widgets/Anilist/people/anilist_person_widgets.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// The full cast and staff of an AniList title, laid out like MAL's "Characters & staff"
/// page: Characters / Staff chips, each character's portrait, name, role and favourites on the
/// left and its voice actor with the language on the right; several (every language AniList
/// has, Japanese first): a tap opens them, each with its language. No language filter, like
/// MAL. The staff as portrait, name and every role. Pages load near the end of the list.
///
/// The title page hands over the rows it already read ([firstCast], [firstStaff]): the page
/// only asks for the next ones, each starting where the last one ended
/// ([AnilistMediaDetailService.alignedPage]), and every page is kept with the title's.
/// An anime's title page rows carry only the Japanese voice actor, so the characters are read
/// again from the first page without a language (every voice actor in the one request); that
/// page is kept in the session ([AnilistMediaDetailService.characters]), so reopening the
/// full cast sends nothing. A manga has no voice actors: its title page rows are reused.
class AnilistFullCastScreen extends StatefulWidget {
  const AnilistFullCastScreen({
    super.key,
    required this.mediaId,
    this.title,
    this.initialTab = 0,
    this.isAnime = true,
    this.firstCast,
    this.firstStaff,
    this.service,
  });

  final int mediaId;

  /// The title's name, under the page's title.
  final String? title;

  /// Characters (0) or staff (1).
  final int initialTab;

  /// Anime (voice actors) or manga.
  final bool isAnime;

  /// The first rows, read with the title page. An anime's characters are used only by the
  /// manga (their Japanese voice actor alone is not the full cast): see the class doc.
  final AnilistPeoplePage<AnilistCastEdge>? firstCast;
  final AnilistPeoplePage<AnilistStaffEdge>? firstStaff;
  final AnilistMediaDetailService? service;

  @override
  State<AnilistFullCastScreen> createState() => _AnilistFullCastScreenState();
}

class _AnilistFullCastScreenState extends State<AnilistFullCastScreen> {
  late int _tab = widget.initialTab.clamp(0, 1);
  /// The first characters: a manga's from the title page, an anime's full first page when this
  /// session read it already (reopening shows it at once, no request), else none (read now).
  late final AnilistPeoplePage<AnilistCastEdge>? _firstCast = widget.isAnime
      ? _service.peekCharacters(widget.mediaId, perPage: AnilistMediaDetailService.alignedPage(0).perPage)
      : widget.firstCast;
  late int _castRows = _firstCast?.items.length ?? 0;
  late int _crewRows = widget.firstStaff?.items.length ?? 0;
  late final AnilistPersonPager<AnilistCastMember> _cast = AnilistPersonPager(
    _castLoader(),
    first: _castPage(_firstCast),
  )..addListener(_changed);
  late final AnilistPersonPager<AnilistCrewMember> _crew = AnilistPersonPager(
    _crewLoader(),
    first: _crewPage(widget.firstStaff),
    merge: AnilistPeopleService.mergeCrew,
  )..addListener(_changed);
  final ScrollController _scroll = ScrollController();

  AnilistMediaDetailService get _service => widget.service ?? AnilistMediaDetailService.instance;

  static AnilistPersonRef _ref(AnilistMediaPerson p) =>
      AnilistPersonRef(id: p.id, name: p.name, imageUrl: p.imageUrl, language: p.language, favourites: p.favourites);

  static people.AnilistPeoplePage<AnilistCastMember>? _castPage(AnilistPeoplePage<AnilistCastEdge>? page) =>
      page == null || page.items.isEmpty
          ? null
          : people.AnilistPeoplePage([
              for (final e in page.items)
                AnilistCastMember(
                  character: _ref(e.character),
                  role: e.role,
                  voiceActors: [for (final v in e.voiceActors) _ref(v)],
                ),
            ], hasNext: page.hasNext);

  static people.AnilistPeoplePage<AnilistCrewMember>? _crewPage(AnilistPeoplePage<AnilistStaffEdge>? page) =>
      page == null || page.items.isEmpty
          ? null
          : people.AnilistPeoplePage([
              for (final e in page.items)
                AnilistCrewMember(person: _ref(e.person), roles: [if (e.role != null) e.role!]),
            ], hasNext: page.hasNext);

  AnilistPersonPager<Object?> get _shown => _tab == 0 ? _cast : _crew;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_checkEnd);
    if (_shown.items.isEmpty) unawaited(_shown.loadMore());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkEnd();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _cast.dispose();
    _crew.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkEnd();
    });
  }

  void _checkEnd() {
    final pager = _shown;
    if (!pager.canLoadMore) return;
    if (!_scroll.hasClients || _scroll.position.maxScrollExtent - _scroll.position.pixels < 600) {
      unawaited(pager.loadMore());
    }
  }

  Future<people.AnilistPeoplePage<AnilistCastMember>> Function(int) _castLoader() => (_) async {
        final at = AnilistMediaDetailService.alignedPage(_castRows);
        final page = await _service.characters(widget.mediaId, page: at.page, perPage: at.perPage);
        _castRows += at.perPage;
        return _castPage(page) ?? people.AnilistPeoplePage(const [], hasNext: page.hasNext);
      };

  Future<people.AnilistPeoplePage<AnilistCrewMember>> Function(int) _crewLoader() => (_) async {
        final at = AnilistMediaDetailService.alignedPage(_crewRows);
        final page = await _service.staff(widget.mediaId, page: at.page, perPage: at.perPage);
        _crewRows += at.perPage;
        return _crewPage(page) ?? people.AnilistPeoplePage(const [], hasNext: page.hasNext);
      };

  void _setTab(int tab) {
    if (tab == _tab) return;
    setState(() => _tab = tab);
    if (_shown.items.isEmpty && _shown.canLoadMore) unawaited(_shown.loadMore());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(S.current.Dp_Characters_And_Staff),
            if (widget.title case final t? when t.isNotEmpty)
              Text(
                t,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverToBoxAdapter(
            child: AnilistChipRow(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              children: [
                AnilistChoiceChip(label: S.current.Dh_Tab_Characters, selected: _tab == 0, onTap: () => _setTab(0)),
                AnilistChoiceChip(label: S.current.Dh_Tab_Staff, selected: _tab == 1, onTap: () => _setTab(1)),
              ],
            ),
          ),
          if (_tab == 0)
            SliverList.builder(
              itemCount: _cast.items.length,
              itemBuilder: (context, i) =>
                  _CastRow(key: ValueKey('cast-${_cast.items[i].character.id}'), member: _cast.items[i]),
            )
          else
            SliverList.builder(
              itemCount: _crew.items.length,
              itemBuilder: (context, i) =>
                  _CrewRow(key: ValueKey('crew-${_crew.items[i].person.id}'), member: _crew.items[i]),
            ),
          ...anilistPagerState(_shown),
          const SliverToBoxAdapter(child: SizedBox(height: 30)),
        ],
      ),
    );
  }
}

/// The 60 x 80 rounded portrait of the MAL cast page.
class _Portrait extends StatelessWidget {
  const _Portrait({required this.url, required this.label, required this.onTap, this.width = 60, this.height = 80});

  final String? url;
  final String label;
  final VoidCallback onTap;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: AppImage(
          url: url,
          width: width,
          height: height,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          placeholderColor: scheme.surfaceContainerHighest,
          semanticLabel: label,
          errorWidget: (_) => SizedBox(width: width, height: height, child: AnilistPersonPlaceholder(size: width)),
        ),
      ),
    );
  }
}

Widget _nameAndLines(BuildContext context, String name, List<String> lines, {int? favourites, bool end = false}) {
  final scheme = Theme.of(context).colorScheme;
  final align = end ? CrossAxisAlignment.end : CrossAxisAlignment.start;
  return Column(
    crossAxisAlignment: align,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        name,
        style: const TextStyle(fontSize: 14),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: end ? TextAlign.end : TextAlign.start,
      ),
      for (final line in lines)
        if (line.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(
            line,
            style: TextStyle(fontSize: 11, color: scheme.onSurface.withValues(alpha: 0.8)),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: end ? TextAlign.end : TextAlign.start,
          ),
        ],
      if (favourites != null && favourites > 0) ...[
        const SizedBox(height: 5),
        Semantics(
          label: S.current.Alp_Favourites_Count(favourites),
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.favorite, size: 14, color: scheme.error),
              const SizedBox(width: 5),
              Text(NumberFormat.decimalPattern().format(favourites), style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
      ],
    ],
  );
}

class _CastRow extends StatefulWidget {
  const _CastRow({super.key, required this.member});

  final AnilistCastMember member;

  @override
  State<_CastRow> createState() => _CastRowState();
}

class _CastRowState extends State<_CastRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.member;
    final c = m.character;
    final actors = m.voiceActors;
    final scheme = Theme.of(context).colorScheme;
    final character = Row(
      children: [
        _Portrait(url: c.imageUrl, label: c.name, onTap: () => openAnilistCharacter(context, c.id)),
        const SizedBox(width: 10),
        Expanded(
          child: _nameAndLines(context, c.name, [anilistRoleLabel(m.role) ?? ''], favourites: c.favourites),
        ),
      ],
    );
    if (actors.length <= 1) {
      final va = actors.isEmpty ? null : actors.first;
      return InkWell(
        onTap: () => openAnilistCharacter(context, c.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Expanded(child: character),
              if (va != null)
                Expanded(
                  child: Row(
                    children: [
                      const SizedBox(width: 8),
                      Expanded(
                        child: _nameAndLines(
                          context,
                          va.name,
                          [if (va.language != null) anilistLanguageLabel(va.language!)],
                          end: true,
                        ),
                      ),
                      const SizedBox(width: 10),
                      _Portrait(url: va.imageUrl, label: va.name, onTap: () => openAnilistStaff(context, va.id)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: _open,
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Expanded(child: character),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          S.current.Res_Voice_Actors_Count(actors.length),
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                        AnimatedRotation(
                          turns: _open ? 0.5 : 0,
                          duration: const Duration(milliseconds: 200),
                          curve: const Cubic(0.23, 1, 0.32, 1),
                          child: Icon(Icons.expand_more, size: 16, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: const Cubic(0.23, 1, 0.32, 1),
          alignment: Alignment.topCenter,
          child: _open
              ? SizedBox(
                  height: 124,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: actors.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 15),
                    itemBuilder: (context, i) {
                      final va = actors[i];
                      return GestureDetector(
                        onTap: () => openAnilistStaff(context, va.id),
                        child: SizedBox(
                          width: 80,
                          child: Column(
                            children: [
                              _Portrait(
                                url: va.imageUrl,
                                label: va.name,
                                width: 60,
                                height: 60,
                                onTap: () => openAnilistStaff(context, va.id),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                va.name,
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                              ),
                              if (va.language != null)
                                Text(
                                  anilistLanguageLabel(va.language!),
                                  style: TextStyle(fontSize: 10, color: scheme.onSurface.withValues(alpha: 0.6)),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

class _CrewRow extends StatelessWidget {
  const _CrewRow({super.key, required this.member});

  final AnilistCrewMember member;

  @override
  Widget build(BuildContext context) {
    final p = member.person;
    return InkWell(
      onTap: () => openAnilistStaff(context, p.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            _Portrait(url: p.imageUrl, label: p.name, onTap: () => openAnilistStaff(context, p.id)),
            const SizedBox(width: 10),
            Expanded(child: _nameAndLines(context, p.name, [member.roles.join(', ')])),
          ],
        ),
      ),
    );
  }
}
