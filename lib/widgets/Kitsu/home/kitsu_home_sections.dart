import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_browse_screen.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_forum_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_post_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_user_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuMediaQuery;
import 'package:mywatchlist/services/api/Kitsu/kitsu_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuFeedPost, KitsuMediaKind, KitsuReaction;
import 'package:mywatchlist/services/api/Kitsu/kitsu_home_service.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_my_library.dart';
import 'package:mywatchlist/user/Kitsu/kitsu_home_preferences.dart';
import 'package:mywatchlist/user/Kitsu/kitsu_list_statuses.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/calendar/kitsu_calendar_page.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_feed_list.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_post_tile.dart' show KitsuFeedPostTile;
import 'package:mywatchlist/widgets/Kitsu/home/kitsu_home_common.dart';
import 'package:mywatchlist/widgets/Kitsu/home/kitsu_home_week.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_rows.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_entry_sheet.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_rating.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The card of a home title: Kitsu's card with its status / "+" corner; a tap opens the Kitsu
/// title page.
KitsuTitleCard kitsuHomeCard(BuildContext context, KitsuHomeTitle t, {String? band, Key? key}) => KitsuTitleCard(
      key: key ?? ValueKey('${t.category}:${t.id}'),
      title: KitsuCardTitle(
        id: t.intId,
        category: t.category,
        title: t.title,
        posterUrl: t.posterUrl,
        subtype: t.subtype,
        total: t.total,
      ),
      score: t.score,
      popularity: t.members,
      band: band,
      onTap: () => openKitsuTitle(context, kind: t.kind, id: t.id, slug: t.slug, title: t.title, posterUrl: t.posterUrl),
    );

/// The titles of [library] the "Continue watching" row shows: current entries not finished
/// yet, updated last first, at most [limit].
List<KitsuHomeEntry> kitsuUpNextOf(KitsuHomeLibrary library, int limit) {
  final watching = [
    for (final e in library.current)
      if (e.status == ListEntryStatus.current && (e.total <= 0 || e.progress < e.total)) e,
  ]..sort(kitsuLatestFirst);
  return watching.take(limit).toList();
}

/// Most recently updated first (entries without a date last).
int kitsuLatestFirst(KitsuHomeEntry a, KitsuHomeEntry b) {
  final x = a.updatedAt;
  final y = b.updatedAt;
  if (x == null) return y == null ? 0 : 1;
  return y == null ? -1 : y.compareTo(x);
}

/// What the card of a "Continue watching" entry says: the next episode (chapter) and, when
/// Kitsu dates it in the future, its air time; [canMark] false when it has not aired yet.
({String label, bool canMark}) kitsuUpNextBand(KitsuHomeEntry e, DateTime now, {String? locale}) {
  final next = e.progress + 1;
  final s = S.current;
  if (!e.media.isAnime) return (label: s.Kit_Chapter_Short(next), canMark: true);
  final episode = s.Kit_Episode_Short(next);
  final at = e.media.nextRelease;
  final aired = [
    for (final ep in e.media.latest)
      if (ep.releasedAt != null && !ep.releasedAt!.isAfter(now)) ep.number,
  ];
  final lastAired = aired.isEmpty ? null : aired.reduce((a, b) => a > b ? a : b);
  if (at != null && at.isAfter(now) && lastAired != null && next > lastAired) {
    final when = DateFormat('E HH:mm', locale).format(at.toLocal());
    return (label: '$episode · $when', canMark: false);
  }
  return (label: episode, canMark: true);
}

/// The one read a section of the home makes ([now] places the seasons and the day), for the
/// tests that count what the home costs: the sections below make the same reads. "Continue
/// watching" (anime) and "Airing this week" share the same library answer.
@visibleForTesting
KitsuHomeRead<Object> kitsuHomeReadOf(KitsuHomeSection section, KitsuHomeService service, DateTime now) {
  final kind = section.isManga ? KitsuMediaKind.manga : KitsuMediaKind.anime;
  final count = section.itemCount;
  return switch (section.type) {
    KitsuHomeSectionType.upNext => service.library(kind),
    KitsuHomeSectionType.airingWeek => service.library(KitsuMediaKind.anime),
    KitsuHomeSectionType.trending => service.trending(kind, count),
    KitsuHomeSectionType.followingTrending => service.followingTrending(kind, count),
    KitsuHomeSectionType.favouriteCategories => service.favouriteCategories(kind, count, now),
    KitsuHomeSectionType.reactions => service.reactions(count),
    KitsuHomeSectionType.recentlyUpdated => service.recent(kind, count),
    KitsuHomeSectionType.following => service.following(count),
    KitsuHomeSectionType.news => service.news(count),
    KitsuHomeSectionType.thisSeason ||
    KitsuHomeSectionType.nextSeason ||
    KitsuHomeSectionType.topRated ||
    KitsuHomeSectionType.popular ||
    KitsuHomeSectionType.upcoming ||
    KitsuHomeSectionType.airing =>
      service.catalogue(section.query(now)!, count),
  };
}

/// One section of the Kitsu home: the header (opening the whole list
/// when there is one) over a row of title cards, a week strip or a few posts. Every read goes
/// through [service] (GraphQL parts batched with the sections built at the same time).
class KitsuHomeSectionView extends StatelessWidget {
  final KitsuHomeSection section;
  final double cardWidth;
  final double cardHeight;
  final int refresh;
  final KitsuHomeService service;
  final DateTime Function() clock;

  /// Test hook: the library writes of "Continue watching".
  final KitsuMyLibrary? library;

  const KitsuHomeSectionView({
    super.key,
    required this.section,
    required this.cardWidth,
    required this.cardHeight,
    required this.refresh,
    required this.service,
    this.clock = DateTime.now,
    this.library,
  });

  @override
  Widget build(BuildContext context) {
    final c = _Ctx(section, cardWidth, cardHeight, refresh, service, clock, library);
    return switch (section.type) {
      KitsuHomeSectionType.upNext => _UpNext(c),
      KitsuHomeSectionType.airingWeek => _Week(c),
      KitsuHomeSectionType.trending || KitsuHomeSectionType.followingTrending => _Trending(c),
      KitsuHomeSectionType.favouriteCategories => _FavouriteCategories(c),
      KitsuHomeSectionType.reactions => _Reactions(c),
      KitsuHomeSectionType.recentlyUpdated => _Recent(c),
      KitsuHomeSectionType.following => _Following(c),
      KitsuHomeSectionType.news => _News(c),
      KitsuHomeSectionType.thisSeason ||
      KitsuHomeSectionType.nextSeason ||
      KitsuHomeSectionType.topRated ||
      KitsuHomeSectionType.popular ||
      KitsuHomeSectionType.upcoming ||
      KitsuHomeSectionType.airing =>
        _Catalogue(c),
    };
  }
}

/// What every section reads.
class _Ctx {
  final KitsuHomeSection section;
  final double cardWidth;
  final double cardHeight;
  final int refresh;
  final KitsuHomeService service;
  final DateTime Function() clock;
  final KitsuMyLibrary? library;

  const _Ctx(this.section, this.cardWidth, this.cardHeight, this.refresh, this.service, this.clock, this.library);

  String title() => section.displayTitle(now: clock());

  KitsuMediaKind get kind => section.isManga ? KitsuMediaKind.manga : KitsuMediaKind.anime;

  Widget get skeleton => KitsuHomeRowSkeleton(cardWidth: cardWidth, cardHeight: cardHeight);

  Widget titles(BuildContext context, List<KitsuHomeTitle> items) => KitsuTitleRow(
        itemCount: items.length,
        cardWidth: cardWidth,
        cardHeight: cardHeight,
        itemBuilder: (context, i) => kitsuHomeCard(context, items[i]),
      );
}

Widget _empty(BuildContext context, {IconData icon = Icons.inbox_outlined, String? text}) =>
    KitsuHomeMessage(icon: icon, text: text ?? S.of(context).Kc_Empty);

/// Opens the user's Kitsu library as a page of its own.
void _openLibrary(BuildContext context, String title) => AppRoutes.push<void>(
      context,
      Scaffold(appBar: AppBar(title: Text(title)), body: const KitsuUserPage()),
    );

/// Kitsu's charts and seasons (JSON:API `/anime` or `/manga` with its filters and sort). The
/// header opens the whole list.
class _Catalogue extends StatelessWidget {
  final _Ctx c;

  const _Catalogue(this.c);

  @override
  Widget build(BuildContext context) {
    final query = c.section.query(c.clock())!;
    final title = c.title();
    return KitsuHomeBlock(
      header: KitsuHomeHeader(
        title: title,
        onTap: () => AppRoutes.push<void>(context, KitsuBrowseScreen(title: title, query: query)),
      ),
      body: KitsuHomeAsync<List<KitsuHomeTitle>>(
        read: c.service.catalogue(query, c.section.itemCount),
        refresh: c.refresh,
        loading: c.skeleton,
        builder: (context, items) =>
            items.isEmpty ? _empty(context, icon: Icons.movie_filter_outlined) : c.titles(context, items),
      ),
    );
  }
}

/// Kitsu's trending titles, or what the people the user follows are trending on (hidden when
/// they trend on nothing).
class _Trending extends StatelessWidget {
  final _Ctx c;

  const _Trending(this.c);

  @override
  Widget build(BuildContext context) {
    final section = c.section;
    final title = c.title();
    if (section.type == KitsuHomeSectionType.followingTrending) {
      return KitsuHomeAsync<List<KitsuHomeTitle>>(
        read: c.service.followingTrending(c.kind, section.itemCount),
        refresh: c.refresh,
        hideOnError: true,
        loading: KitsuHomeBlock(header: KitsuHomeHeader(title: title), body: c.skeleton),
        builder: (context, items) => items.isEmpty
            ? const SizedBox.shrink()
            : KitsuHomeBlock(header: KitsuHomeHeader(title: title), body: c.titles(context, items)),
      );
    }
    // Kitsu's trending list has no further pages: no "View all".
    return KitsuHomeBlock(
      header: KitsuHomeHeader(title: title),
      body: KitsuHomeAsync<List<KitsuHomeTitle>>(
        read: c.service.trending(c.kind, section.itemCount),
        refresh: c.refresh,
        loading: c.skeleton,
        builder: (context, items) =>
            items.isEmpty ? _empty(context, icon: Icons.trending_up) : c.titles(context, items),
      ),
    );
  }
}

/// The user's current titles with their next episode (chapter): a tick marks it, a long press
/// opens the Kitsu edit sheet; an episode Kitsu dates in the future shows its air time.
class _UpNext extends StatelessWidget {
  final _Ctx c;

  const _UpNext(this.c);

  @override
  Widget build(BuildContext context) {
    final section = c.section;
    final title = c.title();
    return KitsuHomeBlock(
      header: KitsuHomeHeader(title: title, onTap: () => _openLibrary(context, title)),
      body: KitsuHomeAsync<KitsuHomeLibrary>(
        read: c.service.library(c.kind),
        refresh: c.refresh,
        loading: c.skeleton,
        builder: (context, library) {
          final entries = kitsuUpNextOf(library, section.itemCount);
          return entries.isEmpty
              ? _empty(context, icon: Icons.play_circle_outline_rounded, text: S.of(context).Kit_Up_Next_Empty)
              : KitsuUpNextRow(
                  entries: entries,
                  cardWidth: c.cardWidth,
                  cardHeight: c.cardHeight,
                  service: c.service,
                  library: c.library,
                  clock: c.clock,
                );
        },
      ),
    );
  }
}

/// The "Continue watching" cards. Marks and edits made here are kept so the row follows without
/// a reload; the last episode completes the title and asks for the rating.
class KitsuUpNextRow extends StatefulWidget {
  final List<KitsuHomeEntry> entries;
  final double cardWidth;
  final double cardHeight;
  final KitsuHomeService service;
  final DateTime Function() clock;

  /// The library writes; [KitsuMyLibrary.instance] by default.
  final KitsuMyLibrary? library;

  const KitsuUpNextRow({
    super.key,
    required this.entries,
    required this.cardWidth,
    required this.cardHeight,
    required this.service,
    this.library,
    this.clock = DateTime.now,
  });

  @override
  State<KitsuUpNextRow> createState() => _KitsuUpNextRowState();
}

class _KitsuUpNextRowState extends State<KitsuUpNextRow> {
  final Map<String, KitsuHomeEntry> _saved = {};
  final Set<String> _removed = {};
  final Set<String> _busy = {};

  KitsuMyLibrary get _library => widget.library ?? KitsuMyLibrary.instance;

  @override
  void didUpdateWidget(covariant KitsuUpNextRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.entries, widget.entries)) return;
    // A newer library answer wins over what was kept here.
    final incoming = {for (final e in widget.entries) e.entryId: e};
    _saved.removeWhere((id, saved) => (incoming[id]?.progress ?? -1) >= saved.progress);
    _removed.removeWhere((id) => !incoming.containsKey(id));
  }

  void _keep(KitsuHomeEntry saved) {
    _saved[saved.entryId] = saved;
    if (saved.status != ListEntryStatus.current) _removed.add(saved.entryId);
    KitsuListStatuses.put(
      saved.media.intId,
      category: saved.media.category,
      status: saved.status,
      progress: saved.progress,
    );
    widget.service.keepEntry(saved);
  }

  void _failed() {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(S.current.Kr_Save_Failed)));
  }

  Future<void> _mark(KitsuHomeEntry e) async {
    if (_busy.contains(e.entryId)) return;
    final next = e.progress + 1;
    final last = e.total > 0 && next >= e.total;
    setState(() => _busy.add(e.entryId));
    KitsuMyEntry? saved;
    try {
      saved = await _library.update(e.entryId, progress: next, status: last ? ListEntryStatus.completed : null);
    } catch (_) {
      saved = null;
    }
    if (!mounted) return;
    setState(() {
      _busy.remove(e.entryId);
      if (saved != null) _keep(e.withEntry(saved));
    });
    if (saved == null) return _failed();
    if (!last) return;
    final picked = await showKitsuRatingSheet(context, title: S.current.Kr_Completed_Rate);
    if (picked == null || picked <= 0) return;
    try {
      await _library.update(e.entryId, rating: picked);
    } catch (_) {
      _failed();
    }
  }

  Future<void> _edit(KitsuHomeEntry e) async {
    final result = await showKitsuEntrySheet(
      context,
      kind: e.media.kind,
      mediaId: e.media.id,
      title: e.media.title,
      total: e.total,
      initial: e.entry,
      service: _library,
    );
    if (!mounted) return;
    switch (result) {
      case null:
        return;
      case KitsuEntryRemoved():
        KitsuListStatuses.put(e.media.intId, category: e.media.category, status: null);
        setState(() => _removed.add(e.entryId));
      case KitsuEntrySaved(entry: final entry):
        setState(() => _keep(e.withEntry(entry)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.clock();
    final locale = Localizations.localeOf(context).toString();
    final shown = [
      for (final e in widget.entries)
        if (!_removed.contains(e.entryId)) _saved[e.entryId] ?? e,
    ];
    return KitsuTitleRow(
      itemCount: shown.length,
      cardWidth: widget.cardWidth,
      cardHeight: widget.cardHeight,
      itemBuilder: (context, i) {
        final e = shown[i];
        final media = e.media;
        final band = kitsuUpNextBand(e, now, locale: locale);
        final next = e.progress + 1;
        final busy = _busy.contains(e.entryId);
        return KitsuTitleCard(
          key: ValueKey('next:${media.category}:${media.id}'),
          title: KitsuCardTitle(
            id: media.intId,
            category: media.category,
            title: media.title,
            posterUrl: media.posterUrl,
            subtype: media.subtype,
            total: media.total,
          ),
          score: media.score,
          popularity: media.members,
          listStatus: e.status,
          progress: e.total > 0 ? (e.progress / e.total).clamp(0.0, 1.0) : null,
          band: band.label,
          action: busy
              ? const Padding(
                  padding: EdgeInsets.all(10),
                  child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
                )
              : band.canMark
                  ? IconButton.filled(
                      tooltip: media.isAnime ? S.current.Kit_Mark_Episode(next) : S.current.Kit_Mark_Chapter(next),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _mark(e),
                      icon: const Icon(Icons.check_rounded, size: 20),
                    )
                  : null,
          onTap: () => openKitsuTitle(context,
              kind: media.kind, id: media.id, slug: media.slug, title: media.title, posterUrl: media.posterUrl),
          onLongPress: () => _edit(e),
        );
      },
    );
  }
}

/// The week strip: the episodes of the user's current and planned anime over the seven days
/// from today; hidden when nothing airs. Reads the same library answer as "Continue watching".
class _Week extends StatelessWidget {
  final _Ctx c;

  const _Week(this.c);

  @override
  Widget build(BuildContext context) {
    final now = c.clock();
    final title = c.title();
    void open() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const KitsuCalendarPage()));
    return KitsuHomeAsync<KitsuHomeLibrary>(
      read: c.service.library(KitsuMediaKind.anime),
      refresh: c.refresh,
      hideOnError: true,
      loading: KitsuWeekStrip(title: title, byDay: null, now: now, onOpen: open),
      builder: (context, library) {
        final byDay = kitsuGroupWeek(library, now: now);
        if (byDay.isEmpty) return const SizedBox.shrink();
        return KitsuWeekStrip(title: title, byDay: byDay, now: now, onOpen: open);
      },
    );
  }
}

/// "Trending in <category>" for two of the user's favourite categories; nothing when there are
/// none.
class _FavouriteCategories extends StatelessWidget {
  final _Ctx c;

  const _FavouriteCategories(this.c);

  @override
  Widget build(BuildContext context) {
    final anime = !c.section.isManga;
    return KitsuHomeAsync<List<KitsuHomeCategoryRow>>(
      read: c.service.favouriteCategories(c.kind, c.section.itemCount, c.clock()),
      refresh: c.refresh,
      hideOnError: true,
      loading: const SizedBox.shrink(),
      builder: (context, rows) => Column(
        children: [
          for (final row in rows)
            if (row.items.isNotEmpty)
              KitsuHomeBlock(
                key: ValueKey('fav-category:${row.category.id}'),
                header: KitsuHomeHeader(
                  title: S.current.Kitsu_Trending_In(row.category.title),
                  onTap: () => AppRoutes.push<void>(
                    context,
                    KitsuBrowseScreen(
                      title: row.category.title,
                      trendingCategoryId: row.category.id,
                      query: KitsuMediaQuery(
                          isAnime: anime, filters: {'categories': row.category.slug}, sort: 'popularityRank'),
                    ),
                  ),
                ),
                body: c.titles(context, row.items),
              ),
        ],
      ),
    );
  }
}

/// The titles of the user's library updated last. The header opens the library.
class _Recent extends StatelessWidget {
  final _Ctx c;

  const _Recent(this.c);

  @override
  Widget build(BuildContext context) {
    final title = c.title();
    return KitsuHomeBlock(
      header: KitsuHomeHeader(title: title, onTap: () => _openLibrary(context, title)),
      body: KitsuHomeAsync<List<KitsuHomeEntry>>(
        read: c.service.recent(c.kind, c.section.itemCount),
        refresh: c.refresh,
        loading: c.skeleton,
        builder: (context, entries) => entries.isEmpty
            ? _empty(context, text: S.of(context).Hw_Empty_List)
            : KitsuTitleRow(
                itemCount: entries.length,
                cardWidth: c.cardWidth,
                cardHeight: c.cardHeight,
                itemBuilder: (context, i) {
                  final e = entries[i];
                  final card = kitsuHomeCard(context, e.media, key: ValueKey('recent:${e.media.id}'));
                  return KitsuTitleCard(
                    key: card.key,
                    title: card.title,
                    score: card.score,
                    popularity: card.popularity,
                    listStatus: e.status,
                    progress: e.total > 0 ? (e.progress / e.total).clamp(0.0, 1.0) : null,
                    onTap: card.onTap,
                  );
                },
              ),
      ),
    );
  }
}

/// The site's latest reactions (Kitsu's short reviews).
class _Reactions extends StatelessWidget {
  final _Ctx c;

  const _Reactions(this.c);

  @override
  Widget build(BuildContext context) {
    return KitsuHomeBlock(
      header: KitsuHomeHeader(title: c.title()),
      body: KitsuHomeAsync<List<KitsuReaction>>(
        read: c.service.reactions(c.section.itemCount),
        refresh: c.refresh,
        loading: const KitsuHomeBoxSkeleton(height: KitsuReactionCards.height),
        builder: (context, items) => items.isEmpty
            ? _empty(context, icon: Icons.chat_bubble_outline_rounded, text: S.of(context).Kitsu_Reactions_Empty)
            : SizedBox(
                height: KitsuReactionCards.height,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, i) => KitsuHomeReactionCard(reaction: items[i]),
                ),
              ),
      ),
    );
  }
}

/// The latest posts of the people the user follows; the header opens the feed page.
class _Following extends StatelessWidget {
  final _Ctx c;

  const _Following(this.c);

  @override
  Widget build(BuildContext context) {
    final title = c.title();
    return KitsuHomeBlock(
      header: KitsuHomeHeader(
        title: title,
        onTap: () => AppRoutes.push<void>(context, const KitsuForumPage()),
      ),
      body: KitsuHomeAsync<List<KitsuFeedPost>>(
        read: c.service.following(c.section.itemCount),
        refresh: c.refresh,
        loading: const KitsuHomeBoxSkeleton(height: 120),
        builder: (context, posts) => posts.isEmpty
            ? _empty(context, icon: Icons.people_alt_outlined, text: S.of(context).Kitsu_Posts_Empty)
            : Column(
                children: [
                  for (final p in posts)
                    KitsuFeedPostTile(
                      key: ValueKey('following:${p.id}'),
                      post: p,
                      service: KitsuFeedService.instance,
                      onTap: () => AppRoutes.push<void>(context, KitsuPostPage(postId: p.id)),
                    ),
                ],
              ),
      ),
    );
  }
}

/// The latest posts of the Kitsu News Network group as cards; nothing when the group answers
/// nothing. The header opens the whole news feed.
class _News extends StatelessWidget {
  final _Ctx c;

  const _News(this.c);

  @override
  Widget build(BuildContext context) {
    final title = c.title();
    Widget block(Widget body) => KitsuHomeBlock(
          header: KitsuHomeHeader(title: title, onTap: () => AppRoutes.push<void>(context, KitsuNewsScreen(title: title))),
          body: body,
        );
    return KitsuHomeAsync<List<KitsuFeedPost>>(
      read: c.service.news(c.section.itemCount),
      refresh: c.refresh,
      hideOnError: true,
      loading: block(const KitsuHomeBoxSkeleton(height: KitsuNewsCards.height)),
      builder: (context, posts) => posts.isEmpty
          ? const SizedBox.shrink()
          : block(SizedBox(
              height: KitsuNewsCards.height,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: posts.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, i) => KitsuNewsCard(
                  post: posts[i],
                  onTap: () => AppRoutes.push<void>(context, KitsuPostPage(postId: posts[i].id)),
                ),
              ),
            )),
    );
  }
}

/// The whole Kitsu news feed (group 596) behind the news section's header.
class KitsuNewsScreen extends StatefulWidget {
  final String title;
  const KitsuNewsScreen({super.key, required this.title});

  @override
  State<KitsuNewsScreen> createState() => _KitsuNewsScreenState();
}

class _KitsuNewsScreenState extends State<KitsuNewsScreen> {
  late final KitsuFeedController _news = KitsuFeed().news();

  @override
  void dispose() {
    _news.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: KitsuFeedList(
        controller: _news,
        onOpenPost: (KitsuFeedPost post) => AppRoutes.push<void>(context, KitsuPostPage(postId: post.id)),
      ),
    );
  }
}
