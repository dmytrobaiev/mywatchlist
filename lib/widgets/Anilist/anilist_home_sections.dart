import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_forum_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_media_page.dart' show openAnilistMediaPage;
import 'package:mywatchlist/pages/Anilist/anilist_user_page.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_disk_cache.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart' show AnilistActivity, AnilistReview;
import 'package:mywatchlist/user/Anilist/anilist_home_preferences.dart';
import 'package:mywatchlist/user/Anilist/anilist_quick_add.dart' show AnilistListStatuses;
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_chips.dart' show openAnilistBrowse;
import 'package:mywatchlist/widgets/Anilist/anilist_thread_tile.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_user_list_adapter.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_page.dart';
import 'package:mywatchlist/widgets/Anilist/cards/anilist_title_card.dart';
import 'package:mywatchlist/widgets/Anilist/home/anilist_following_preview.dart';
import 'package:mywatchlist/widgets/Anilist/home/anilist_home_async.dart';
import 'package:mywatchlist/widgets/Anilist/home/anilist_home_card.dart';
import 'package:mywatchlist/widgets/Anilist/home/anilist_home_cards.dart'
    show AnilistPeopleRow, AnilistPushedTab, AnilistRecommendationPairRow, AnilistReviewCardRow;
import 'package:mywatchlist/widgets/Anilist/home/anilist_home_week.dart';
import 'package:mywatchlist/widgets/Anilist/home/anilist_season_screen.dart' show openAnilistSeason;
import 'package:mywatchlist/widgets/Anilist/list/anilist_entry_editor.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_format.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_activity_feed.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_reviews_feed.dart' show openAnilistReviews;
import 'package:mywatchlist/widgets/Anilist/social/anilist_forum_common.dart' show AnilistSkeleton;
import 'package:mywatchlist/widgets/home/home_sections.dart' show HomeSectionCache;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The AniList catalogue query of a section (trending, seasons, top rated, popular,
/// upcoming) with its format filter, null for the other kinds. [now] places the seasons.
AnilistMediaQuery? anilistHomeQueryOf(AnilistHomeSection section, DateTime now) {
  final category = section.category;
  final AnilistMediaQuery? query = switch (section.type) {
    AnilistHomeSectionType.trending => AnilistMediaQuery(category: category, sort: 'TRENDING_DESC'),
    AnilistHomeSectionType.topRated => AnilistMediaQuery(category: category, sort: 'SCORE_DESC'),
    AnilistHomeSectionType.popular => AnilistMediaQuery(category: category, sort: 'POPULARITY_DESC'),
    AnilistHomeSectionType.upcoming =>
      AnilistMediaQuery(category: category, sort: 'POPULARITY_DESC', status: 'NOT_YET_RELEASED'),
    AnilistHomeSectionType.thisSeason || AnilistHomeSectionType.nextSeason => () {
        final (season, year) = section.season(now);
        return AnilistMediaQuery(category: 'anime', sort: 'POPULARITY_DESC', season: season, seasonYear: year);
      }(),
    _ => null,
  };
  return query == null ? null : section.filter.apply(query);
}

/// The titles of the user's list ([entries]) the "Up next" row shows: Watching (Reading)
/// entries not finished yet, updated last first, at most [limit].
List<ListEntryView> anilistUpNextOf(List<ListEntryView> entries, int limit) {
  final watching = [
    for (final e in entries)
      if (e.status == ListEntryStatus.current && (e.total <= 0 || e.progress < e.total)) e,
  ]..sort(anilistLatestFirst);
  return watching.take(limit).toList();
}

/// Most recently updated first (entries without a date last).
int anilistLatestFirst(ListEntryView a, ListEntryView b) {
  final x = a.updatedAt;
  final y = b.updatedAt;
  if (x == null) return y == null ? 0 : 1;
  return y == null ? -1 : y.compareTo(x);
}

/// The ids of the user's Watching and Planning anime ([entries]) whose next episode airs
/// before [end] (at most 100, soonest first): the titles of the week strip.
List<int> anilistWeekIdsOf(List<ListEntryView> entries, DateTime end) {
  final airing = [
    for (final e in entries)
      if ((e.status == ListEntryStatus.current || e.status == ListEntryStatus.planned) &&
          e.nextAiringAt != null &&
          e.nextAiringAt!.isBefore(end))
        e,
  ]..sort((a, b) => a.nextAiringAt!.compareTo(b.nextAiringAt!));
  return [for (final e in airing.take(100)) e.id];
}

/// The key of the "airing this week" part of the titles [ids] for the week of [start]: the
/// same in every run for the same titles, in any order (it is also the key of the copy kept
/// on the device, read back after a restart).
String anilistWeekPartKey(DateTime start, List<int> ids) =>
    'week:${start.year}-${start.month}-${start.day}:${ids.length}:${AnilistDiskCache.stableIdsHash(ids)}';

/// What the next card of an "Up next" entry says: the next episode (chapter) and, when it has
/// not aired yet, the countdown to it; [canMark] false when it cannot be marked yet.
({String label, bool canMark}) anilistUpNextBand(ListEntryView e, DateTime now) {
  final next = e.progress + 1;
  final s = S.current;
  if (!e.isAnime) return (label: s.Alh_Chapter_Short(next), canMark: true);
  final episode = s.Al_Episode_Short(next);
  final airing = e.nextEpisode;
  final at = e.nextAiringAt;
  if (airing != null && next >= airing && at != null && at.isAfter(now)) {
    final left = AnilistMediaFormat.countdown(at, now: now);
    return (label: left == null ? episode : '$episode · $left', canMark: false);
  }
  return (label: episode, canMark: true);
}

/// Opens the AniList forum tab ([initialTab] 0 = Forum, 1 = Activity) as a page of its own,
/// with an app bar and a back button.
Future<void> openAnilistForumTab(BuildContext context, String title, {int initialTab = 0}) =>
    AppRoutes.push<void>(context, AnilistForumPage(initialTab: initialTab, standalone: true));

/// Opens the activity feed of the people the user follows (Following / Global) as a page.
Future<void> openAnilistActivityFeed(BuildContext context, String title) => AppRoutes.push<void>(
      context,
      Scaffold(appBar: AppBar(title: Text(title)), body: const AnilistActivityFeed()),
    );

/// One section of the AniList home, MyAnimeList's layout: the header (opening the whole list
/// when there is one) over a row of compact cards, a week strip or a few tiles. AniList reads
/// go through [service] (batched with the sections built at the same time), the user's list
/// through [lists] (the list the List tab keeps).
class AnilistHomeSectionView extends StatelessWidget {
  final AnilistHomeSection section;
  final double cardWidth;
  final double cardHeight;
  final int refresh;
  final AnilistFeedsService service;
  final AnilistListService lists;
  final DateTime Function() clock;

  const AnilistHomeSectionView({
    super.key,
    required this.section,
    required this.cardWidth,
    required this.cardHeight,
    required this.refresh,
    required this.service,
    required this.lists,
    this.clock = DateTime.now,
  });

  _Ctx get _ctx => _Ctx(section, cardWidth, cardHeight, refresh, service, lists, clock);

  @override
  Widget build(BuildContext context) {
    final c = _ctx;
    return switch (section.type) {
      AnilistHomeSectionType.airingToday => _AiringToday(c),
      AnilistHomeSectionType.airingWeek => _Week(c),
      AnilistHomeSectionType.upNext => _UpNext(c),
      AnilistHomeSectionType.recentlyUpdated => _Recent(c),
      AnilistHomeSectionType.forYou => _ForYou(c),
      AnilistHomeSectionType.recommendations => _Recommendations(c),
      AnilistHomeSectionType.reviews => _Reviews(c),
      AnilistHomeSectionType.birthdays => _Birthdays(c),
      AnilistHomeSectionType.following => _Following(c),
      AnilistHomeSectionType.forum => _Forum(c),
      AnilistHomeSectionType.trending ||
      AnilistHomeSectionType.thisSeason ||
      AnilistHomeSectionType.nextSeason ||
      AnilistHomeSectionType.topRated ||
      AnilistHomeSectionType.popular ||
      AnilistHomeSectionType.upcoming =>
        _Catalogue(c),
    };
  }
}

/// What every section reads.
class _Ctx {
  final AnilistHomeSection section;
  final double cardWidth;
  final double cardHeight;
  final int refresh;
  final AnilistFeedsService service;
  final AnilistListService lists;
  final DateTime Function() clock;

  const _Ctx(this.section, this.cardWidth, this.cardHeight, this.refresh, this.service, this.lists, this.clock);

  String title(DateTime now) => section.displayTitle(now: now);

  Widget get skeleton => AnilistHomeRowSkeleton(cardWidth: cardWidth, cardHeight: cardHeight);

  /// The key of [key] in the shared home cache: the account, title language and adult setting
  /// are part of it.
  String cacheKey(String key) => '$anilistHomeCachePrefix${service.homeScope()}:$key';

  /// One home part parsed by [parse] (null = the part failed), kept [maxAge] in the shared home
  /// cache; the parts asked together go out in one request.
  Widget part<T extends Object>({
    required String key,
    required String Function(bool adult) build,
    required T? Function(AnilistFeed feed) parse,
    required Widget loading,
    required Widget Function(BuildContext context, T data) builder,
    bool auth = false,
    Duration maxAge = const Duration(minutes: 30),
  }) {
    return AnilistHomeAsync<T>(
      cacheKey: cacheKey(key),
      maxAge: maxAge,
      refresh: refresh,
      onCancel: () => service.releasePart(key),
      load: (force) async {
        final feed = await service.homePart(key, build, auth: auth, maxAge: maxAge, force: force);
        return parse(feed) ?? (throw feed.batch.errors[AnilistHomeParts.one] ?? StateError('No data'));
      },
      loading: loading,
      builder: builder,
    );
  }

  /// One row of the user's list ([category]) computed by [pick]. The list is read once for
  /// every section (and the status corner of every card): a list just read feeds the status
  /// cache.
  Widget list<T extends Object>({
    required String key,
    required String category,
    required T Function(List<ListEntryView> entries) pick,
    required Widget loading,
    required Widget Function(BuildContext context, T data) builder,
  }) {
    return AnilistHomeAsync<T>(
      cacheKey: key,
      refresh: refresh,
      peek: () {
        final kept = lists.keptEntries(category);
        return kept == null ? null : pick(kept);
      },
      load: (force) async => pick(await anilistHomeList(lists, category, force: force)),
      loading: loading,
      builder: builder,
    );
  }
}

/// The user's AniList list of [category] ([AnilistListService.all], shared with My List and
/// every home section); a new read feeds the status corner of every title card.
Future<List<ListEntryView>> anilistHomeList(AnilistListService lists, String category, {bool force = false}) async {
  final kept = lists.keptEntries(category);
  final entries = await lists.all(category, force: force);
  if (!identical(kept, entries)) AnilistListStatuses.replaceAll(category, entries, owner: lists.owner);
  return entries;
}

/// Header over a body, with MyAnimeList's vertical spacing.
class _Block extends StatelessWidget {
  final Widget header;
  final Widget body;

  const _Block({required this.header, required this.body});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [header, body]),
      );
}

Widget _empty(BuildContext context, {IconData icon = Icons.inbox_outlined, String? text}) =>
    AnilistHomeMessage(icon: icon, text: text ?? S.of(context).Ahx_Row_Empty);

/// AniList's charts and seasons. The header opens the whole list (the season page for seasons).
class _Catalogue extends StatelessWidget {
  final _Ctx c;

  const _Catalogue(this.c);

  @override
  Widget build(BuildContext context) {
    final now = c.clock();
    final section = c.section;
    final query = anilistHomeQueryOf(section, now)!;
    final title = c.title(now);
    final count = section.itemCount;
    final seasonal =
        section.type == AnilistHomeSectionType.thisSeason || section.type == AnilistHomeSectionType.nextSeason;
    return _Block(
      header: AnilistHomeHeader(
        title: title,
        onTap: () {
          if (seasonal && section.filter == AnilistHomeFilter.all) {
            final (season, year) = section.season(now);
            openAnilistSeason(context, season: season, year: year);
          } else {
            openAnilistBrowse(context, title, query);
          }
        },
      ),
      body: c.part<List<AnilistMedia>>(
        key: 'media:${query.key}#$count',
        maxAge: const Duration(hours: 1),
        build: (adult) => AnilistFeedsService.mediaPart(query, count, adult: adult, fields: AnilistFeedsService.cardFields),
        parse: (feed) => feed.media(AnilistHomeParts.one),
        loading: c.skeleton,
        builder: (context, items) => items.isEmpty
            ? _empty(context, icon: Icons.movie_filter_outlined)
            : AnilistTitleRow.media(items, cardWidth: c.cardWidth, cardHeight: c.cardHeight),
      ),
    );
  }
}

/// Today's episodes from AniList's airing schedule (local midnight to midnight), the titles of
/// the user's list first, then by air time. The header opens the AniList calendar.
class _AiringToday extends StatelessWidget {
  final _Ctx c;

  const _AiringToday(this.c);

  @override
  Widget build(BuildContext context) {
    final now = c.clock();
    final local = now.toLocal();
    final start = DateTime(local.year, local.month, local.day);
    final end = DateTime(start.year, start.month, start.day + 1);
    final locale = Localizations.localeOf(context).toString();
    return _Block(
      header: AnilistHomeHeader(
        title: c.title(now),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AnilistCalendarPage())),
      ),
      body: c.part<List<AnilistMedia>>(
        key: 'airing:${start.year}-${start.month}-${start.day}',
        build: (_) => AnilistFeedsService.airingPart(start, end, fields: AnilistFeedsService.cardFields),
        parse: (feed) {
          final all = feed.airing(AnilistHomeParts.one);
          if (all == null) return null;
          final mine = {
            for (final e in c.lists.keptEntries('anime') ?? const <ListEntryView>[])
              if (e.status != null) e.id,
          };
          return [...all.where((m) => mine.contains(m.id)), ...all.where((m) => !mine.contains(m.id))];
        },
        loading: c.skeleton,
        builder: (context, items) {
          if (items.isEmpty) return _empty(context, icon: Icons.event_busy_outlined, text: S.of(context).Cal_Empty_Day);
          final shown = items.take(c.section.itemCount).toList();
          return AnilistTitleRow.media(
            shown,
            cardWidth: c.cardWidth,
            cardHeight: c.cardHeight,
            band: (m) => [
              if (m.nextAiringAt != null) DateFormat.Hm(locale).format(m.nextAiringAt!.toLocal()),
              if (m.nextEpisode != null) S.current.Al_Episode_Short(m.nextEpisode!),
            ].join(' · '),
          );
        },
      ),
    );
  }
}

/// The week strip: the episodes of the user's Watching and Planning anime over the seven
/// days from today, from AniList's airing schedule of those titles only.
class _Week extends StatelessWidget {
  final _Ctx c;

  const _Week(this.c);

  String _key(DateTime start, List<int> ids) => anilistWeekPartKey(start, ids);

  Map<int, ListEntryStatus> _statuses(List<ListEntryView> entries) => {
        for (final e in entries)
          if (e.status != null) e.id: e.status!,
      };

  @override
  Widget build(BuildContext context) {
    final now = c.clock();
    final (start, end) = anilistWeekWindow(now);
    void open() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AnilistCalendarPage()));
    final title = c.title(now);
    const maxAge = Duration(minutes: 30);
    String build(List<int> ids) =>
        AnilistFeedsService.airingPart(start, end, mediaIds: ids, fields: AnilistFeedsService.cardFields);
    return AnilistHomeAsync<Map<int, List<AnilistWeekItem>>>(
      cacheKey: c.cacheKey('week:${start.year}-${start.month}-${start.day}'),
      refresh: c.refresh,
      peek: () {
        final entries = c.lists.keptEntries('anime');
        if (entries == null) return null;
        final ids = anilistWeekIdsOf(entries, end);
        if (ids.isEmpty) return const {};
        final schedule = HomeSectionCache.fresh<List<AnilistMedia>>(c.cacheKey(_key(start, ids)), maxAge);
        return schedule == null ? null : anilistGroupWeek(schedule, _statuses(entries), now: now);
      },
      load: (force) async {
        final entries = await anilistHomeList(c.lists, 'anime', force: force);
        final ids = anilistWeekIdsOf(entries, end);
        if (ids.isEmpty) return const {};
        final key = c.cacheKey(_key(start, ids));
        var schedule = force ? null : HomeSectionCache.fresh<List<AnilistMedia>>(key, maxAge);
        if (schedule == null) {
          final feed = await c.service.homePart(_key(start, ids), (_) => build(ids), maxAge: maxAge, force: force);
          schedule = feed.schedule(AnilistHomeParts.one) ?? (throw StateError('No schedule'));
          HomeSectionCache.put(key, schedule);
        }
        return anilistGroupWeek(schedule, _statuses(entries), now: now);
      },
      loading: AnilistWeekStrip(title: title, byDay: null, now: now, onOpen: open),
      builder: (context, byDay) => AnilistWeekStrip(title: title, byDay: byDay, now: now, onOpen: open),
    );
  }
}

/// The user's Watching (Reading) titles with their next episode (chapter): a tick marks it,
/// a long press opens the AniList editor; an episode that has not aired shows its countdown.
class _UpNext extends StatelessWidget {
  final _Ctx c;

  const _UpNext(this.c);

  @override
  Widget build(BuildContext context) {
    final section = c.section;
    return _Block(
      header: AnilistHomeHeader(
        title: c.title(c.clock()),
        onTap: () => AppRoutes.push<void>(
          context,
          AnilistPushedTab(title: c.title(c.clock()), child: const AnilistUserPage()),
        ),
      ),
      body: c.list<List<ListEntryView>>(
        key: 'upnext:${section.category}:${section.itemCount}',
        category: section.category,
        pick: (entries) => anilistUpNextOf(entries, section.itemCount),
        loading: c.skeleton,
        builder: (context, entries) => entries.isEmpty
            ? _empty(context, icon: Icons.play_circle_outline_rounded, text: S.of(context).Alh_Up_Next_Empty)
            : AnilistUpNextRow(
                entries: entries,
                cardWidth: c.cardWidth,
                cardHeight: c.cardHeight,
                lists: c.lists,
                clock: c.clock,
              ),
      ),
    );
  }
}

/// The "Up next" cards. Marks and edits made here are kept so the row follows without a reload.
@visibleForTesting
class AnilistUpNextRow extends StatefulWidget {
  final List<ListEntryView> entries;
  final double cardWidth;
  final double cardHeight;
  final AnilistListService lists;
  final DateTime Function() clock;

  /// Test hooks: the +1 and the editor.
  final Future<ListEntryView> Function(ListEntryView entry)? step;
  final Future<AnilistEditResult?> Function(BuildContext context, ListEntryView entry)? editor;

  const AnilistUpNextRow({
    super.key,
    required this.entries,
    required this.cardWidth,
    required this.cardHeight,
    required this.lists,
    this.clock = DateTime.now,
    this.step,
    this.editor,
  });

  @override
  State<AnilistUpNextRow> createState() => _AnilistUpNextRowState();
}

class _AnilistUpNextRowState extends State<AnilistUpNextRow> {
  final Map<int, ListEntryView> _saved = {};
  final Set<int> _removed = {};
  final Set<int> _busy = {};

  late final AnilistUserListAdapter _adapter = AnilistUserListAdapter(service: widget.lists);

  @override
  void didUpdateWidget(covariant AnilistUpNextRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.entries, widget.entries)) return;
    // A newer list answer wins over what was kept here.
    final incoming = {for (final e in widget.entries) e.id: e};
    _saved.removeWhere((id, saved) => (incoming[id]?.progress ?? -1) >= saved.progress);
    _removed.removeWhere((id) => !incoming.containsKey(id));
  }

  void _keep(ListEntryView saved) {
    _saved[saved.id] = saved;
    AnilistListStatuses.put(saved);
  }

  void _failed(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(anilistWriteError(e))));
  }

  Future<void> _mark(ListEntryView e) async {
    setState(() => _busy.add(e.id));
    try {
      final saved = await (widget.step?.call(e) ?? _adapter.step(e, 1));
      if (mounted) setState(() => _keep(saved));
    } catch (err) {
      _failed(err);
    } finally {
      if (mounted) setState(() => _busy.remove(e.id));
    }
  }

  Future<void> _edit(ListEntryView e) async {
    final result = widget.editor != null
        ? await widget.editor!(context, e)
        : await showAnilistEntryEditor(
            context,
            entry: e,
            detail: widget.lists.detailOf(e.category, e.id),
            options: widget.lists.optionsOf(e.category) ?? const AnilistListOptions(),
          );
    if (!mounted) return;
    switch (result) {
      case null:
        return;
      case AnilistEditRemoved():
        widget.lists.put(e, removed: true);
        AnilistListStatuses.remove(e.id, e.category);
        setState(() => _removed.add(e.id));
      case AnilistEditSaved(detail: final detail):
        final updated = _adapter.applyDetail(e, detail);
        setState(() => _keep(updated));
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.clock();
    final shown = [
      for (final e in widget.entries)
        if (!_removed.contains(e.id)) _saved[e.id] ?? e,
    ];
    return AnilistTitleRow(
      itemCount: shown.length,
      cardWidth: widget.cardWidth,
      cardHeight: widget.cardHeight,
      itemBuilder: (context, i) {
        final e = shown[i];
        final done = e.status != ListEntryStatus.current || (e.total > 0 && e.progress >= e.total);
        final band = anilistUpNextBand(e, now);
        final next = e.progress + 1;
        final busy = _busy.contains(e.id);
        return AnilistTitleCard.entry(
          e,
          key: ValueKey('next:${e.category}:${e.id}'),
          progress: e.total > 0 ? e.progress / e.total : null,
          band: done ? null : band.label,
          action: busy
              ? const Padding(
                  padding: EdgeInsets.all(10),
                  child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
                )
              : !done && band.canMark
                  ? IconButton.filled(
                      tooltip: e.isAnime ? S.current.Alh_Mark_Episode(next) : S.current.Alh_Mark_Chapter(next),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _mark(e),
                      icon: const Icon(Icons.check_rounded, size: 20),
                    )
                  : null,
          onTap: () => openAnilistMediaPage(context, id: e.id, title: e.title, coverUrl: e.imageUrl),
          onLongPress: () => _edit(e),
        );
      },
    );
  }
}

/// The titles of the user's list updated last. The header opens the list.
class _Recent extends StatelessWidget {
  final _Ctx c;

  const _Recent(this.c);

  @override
  Widget build(BuildContext context) {
    final section = c.section;
    final title = c.title(c.clock());
    return _Block(
      header: AnilistHomeHeader(
        title: title,
        onTap: () => AppRoutes.push<void>(context, AnilistPushedTab(title: title, child: const AnilistUserPage())),
      ),
      body: c.list<List<ListEntryView>>(
        key: 'recent:${section.category}:${section.itemCount}',
        category: section.category,
        pick: (entries) => ([...entries]..sort(anilistLatestFirst)).take(section.itemCount).toList(),
        loading: c.skeleton,
        builder: (context, entries) => entries.isEmpty
            ? _empty(context, text: S.of(context).Hw_Empty_List)
            : AnilistTitleRow(
                itemCount: entries.length,
                cardWidth: c.cardWidth,
                cardHeight: c.cardHeight,
                itemBuilder: (context, i) {
                  final e = entries[i];
                  return AnilistTitleCard.entry(
                    e,
                    key: ValueKey('recent:${e.id}'),
                    progress: e.total > 0 ? e.progress / e.total : null,
                    onTap: () => openAnilistMediaPage(context, id: e.id, title: e.title, coverUrl: e.imageUrl),
                  );
                },
              ),
      ),
    );
  }
}

/// The recommendations of the titles on the user's list that are not on it yet, best voted
/// first, each title once.
class _ForYou extends StatelessWidget {
  final _Ctx c;

  const _ForYou(this.c);

  @override
  Widget build(BuildContext context) {
    final count = c.section.itemCount;
    return _Block(
      header: AnilistHomeHeader(title: c.title(c.clock())),
      body: c.part<List<AnilistMedia>>(
        key: 'forYou',
        auth: true,
        maxAge: const Duration(hours: 1),
        build: (_) => AnilistFeedsService.recommendationsPart(
            fromMyList: true, perPage: 50, fields: AnilistFeedsService.cardFields),
        parse: (feed) => feed
            .recommendations(AnilistHomeParts.one, notOnList: true)
            ?.map((r) => r.to)
            .take(count)
            .toList(),
        loading: c.skeleton,
        builder: (context, items) => items.isEmpty
            ? _empty(context, icon: Icons.auto_awesome_outlined)
            : AnilistTitleRow.media(items, cardWidth: c.cardWidth, cardHeight: c.cardHeight),
      ),
    );
  }
}

/// Everyone's latest recommendations as pairs of covers.
class _Recommendations extends StatelessWidget {
  final _Ctx c;

  const _Recommendations(this.c);

  @override
  Widget build(BuildContext context) {
    final count = c.section.itemCount;
    return _Block(
      header: AnilistHomeHeader(title: c.title(c.clock())),
      body: c.part<List<AnilistRecommendationPair>>(
        key: 'recommendations:$count',
        maxAge: const Duration(minutes: 15),
        build: (_) => AnilistFeedsService.recommendationsPart(perPage: count, fields: AnilistFeedsService.cardFields),
        parse: (feed) => feed.recommendations(AnilistHomeParts.one),
        loading: SizedBox(height: AnilistRecommendationPairRow.height, child: c.skeleton),
        builder: (context, items) =>
            items.isEmpty ? _empty(context) : AnilistRecommendationPairRow(items: items),
      ),
    );
  }
}

/// The latest reviews of anime or manga. The header opens every review.
class _Reviews extends StatelessWidget {
  final _Ctx c;

  const _Reviews(this.c);

  @override
  Widget build(BuildContext context) {
    final section = c.section;
    final title = c.title(c.clock());
    return _Block(
      header: AnilistHomeHeader(title: title, onTap: () => openAnilistReviews(context, title: title)),
      body: c.part<List<AnilistReview>>(
        key: 'reviews:${section.category}:${section.itemCount}',
        maxAge: const Duration(minutes: 15),
        build: (_) => AnilistFeedsService.reviewsPart(section.isManga ? 'MANGA' : 'ANIME', perPage: section.itemCount),
        parse: (feed) => feed.reviews(AnilistHomeParts.one),
        loading: const AnilistSkeleton(count: 2),
        builder: (context, items) =>
            items.isEmpty ? _empty(context, icon: Icons.rate_review_outlined) : AnilistReviewCardRow(items: items),
      ),
    );
  }
}

/// The characters and staff born today, most favourited first; hidden when there are none.
class _Birthdays extends StatelessWidget {
  final _Ctx c;

  const _Birthdays(this.c);

  static const Duration _maxAge = Duration(hours: 3);

  @override
  Widget build(BuildContext context) {
    final now = c.clock().toLocal();
    final day = '${now.year}-${now.month}-${now.day}';
    final count = c.section.itemCount;
    final characters = 'birthdays:characters:$day:$count';
    final staff = 'birthdays:staff:$day:$count';
    List<AnilistPersonCard>? merge(AnilistFeed? a, AnilistFeed? b) {
      final x = a?.people(AnilistHomeParts.one, isStaff: false);
      final y = b?.people(AnilistHomeParts.one, isStaff: true);
      if (x == null && y == null) return null;
      return [...?x, ...?y];
    }

    final title = c.title(now);
    return AnilistHomeAsync<List<AnilistPersonCard>>(
      cacheKey: c.cacheKey('birthdays:$day:$count'),
      maxAge: _maxAge,
      refresh: c.refresh,
      onCancel: () => c.service
        ..releasePart(characters)
        ..releasePart(staff),
      load: (force) async {
        final answers = await Future.wait([
          c.service.homePart(characters, (_) => AnilistFeedsService.peoplePart(staff: false, birthday: true, perPage: count),
              maxAge: _maxAge, force: force),
          c.service.homePart(staff, (_) => AnilistFeedsService.peoplePart(staff: true, birthday: true, perPage: count),
              maxAge: _maxAge, force: force),
        ]);
        return merge(answers[0], answers[1]) ?? (throw StateError('No birthdays'));
      },
      loading: _Block(
        header: AnilistHomeHeader(title: title),
        body: SizedBox(height: AnilistPeopleRow.height, child: c.skeleton),
      ),
      builder: (context, people) => people.isEmpty
          ? const SizedBox.shrink()
          : _Block(header: AnilistHomeHeader(title: title), body: AnilistPeopleRow(items: people, showKind: true)),
    );
  }
}

/// What the people the user follows did lately; the header opens the activity feed.
class _Following extends StatelessWidget {
  final _Ctx c;

  const _Following(this.c);

  @override
  Widget build(BuildContext context) {
    final count = c.section.itemCount;
    final title = c.title(c.clock());
    return _Block(
      header: AnilistHomeHeader(title: title, onTap: () => openAnilistActivityFeed(context, title)),
      body: c.part<List<AnilistActivity>>(
        key: 'following:$count',
        auth: true,
        maxAge: const Duration(minutes: 10),
        build: (_) => AnilistFeedsService.followingPart(perPage: count),
        parse: (feed) => feed.activities(AnilistHomeParts.one),
        loading: AnilistSkeleton(count: count.clamp(1, 3)),
        builder: (context, items) => items.isEmpty
            ? _empty(context, icon: Icons.people_alt_outlined)
            : AnilistFollowingPreview(items: items, count: count),
      ),
    );
  }
}

/// The forum threads replied to last; the header opens the forum.
class _Forum extends StatelessWidget {
  final _Ctx c;

  const _Forum(this.c);

  @override
  Widget build(BuildContext context) {
    final count = c.section.itemCount;
    final title = c.title(c.clock());
    return _Block(
      header: AnilistHomeHeader(title: title, onTap: () => openAnilistForumTab(context, title)),
      body: c.part<List<AnilistThread>>(
        key: 'forum:$count',
        maxAge: const Duration(minutes: 10),
        build: (_) => AnilistFeedsService.threadsPart(perPage: count),
        parse: (feed) => feed.threads(AnilistHomeParts.one),
        loading: AnilistSkeleton(count: count.clamp(1, 3)),
        builder: (context, threads) => threads.isEmpty
            ? _empty(context, icon: Icons.forum_outlined)
            : Column(children: [for (final t in threads) AnilistThreadTile(thread: t)]),
      ),
    );
  }
}
