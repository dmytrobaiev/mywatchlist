import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/simkl_calendar_screen.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart' show SimklSessionExpired;
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart' show SimklEpisode;
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart' show SimklDiscoverService;
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/user/Simkl/simkl_home_preferences.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar.dart';
import 'package:mywatchlist/widgets/Simkl/home/simkl_home_card.dart';
import 'package:mywatchlist/widgets/Simkl/home/simkl_home_tmdb.dart';
import 'package:mywatchlist/widgets/Simkl/home/simkl_home_week.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_feeds.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart' show openSimklMedia;
import 'package:mywatchlist/widgets/Simkl/simkl_states.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart' show HomeAsync, HomeMessage, HomeSectionCache;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Prefix of the keys of the user's rows in [HomeSectionCache] (cleared after a mark).
const String simklContinueCacheKey = 'simkl_continue_watching_';

/// The Simkl catalogue list behind a catalogue section, null for the others.
SimklFeed? simklHomeFeedOf(SimklHomeSectionType type) => switch (type) {
      SimklHomeSectionType.trending => SimklFeed.trending,
      SimklHomeSectionType.premieres => SimklFeed.premieres,
      SimklHomeSectionType.soon => SimklFeed.soon,
      SimklHomeSectionType.best => SimklFeed.best,
      _ => null,
    };

/// The catalogues a section reads: "All" is shows and anime for the schedule and the episodes
/// to watch (movies have no episode), every list for the planned titles.
List<SimklKind> simklHomeCataloguesOf(SimklHomeSection section) => switch ((section.type, section.kind)) {
      (SimklHomeSectionType.airing || SimklHomeSectionType.continueWatching, SimklHomeKind.all) => const [
          SimklKind.tv,
          SimklKind.anime,
        ],
      _ => section.kind.catalogues,
    };

/// One section of the Simkl home, MyAnimeList's layout: the header (opening the whole list when
/// there is one) over a row of compact cards. The user's sections show only when signed in; the
/// TMDB lists are drawn by [SimklHomeTmdbSection].
class SimklHomeSectionView extends StatelessWidget {
  final SimklHomeSection section;
  final double cardWidth;
  final double cardHeight;
  final int refresh;

  const SimklHomeSectionView({
    super.key,
    required this.section,
    required this.cardWidth,
    required this.cardHeight,
    required this.refresh,
  });

  @override
  Widget build(BuildContext context) {
    if (section.type.personal) {
      return ListenableBuilder(
        listenable: UserSimklV2.instance,
        builder: (context, _) => simklSignedIn ? _personal() : const SizedBox.shrink(),
      );
    }
    if (section.type == SimklHomeSectionType.tmdb) {
      return SimklHomeTmdbSection(section: section, cardWidth: cardWidth, cardHeight: cardHeight, refresh: refresh);
    }
    if (section.type == SimklHomeSectionType.week) {
      return SimklHomeWeekSection(section: section, refresh: refresh);
    }
    if (section.type == SimklHomeSectionType.airing) {
      return _AiringSection(section: section, cardWidth: cardWidth, cardHeight: cardHeight, refresh: refresh);
    }
    return _FeedSection(section: section, cardWidth: cardWidth, cardHeight: cardHeight, refresh: refresh);
  }

  Widget _personal() => section.type == SimklHomeSectionType.planned
      ? _PlannedSection(section: section, cardWidth: cardWidth, cardHeight: cardHeight, refresh: refresh)
      : _ContinueSection(section: section, cardWidth: cardWidth, cardHeight: cardHeight, refresh: refresh);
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

/// A Simkl chart (trending, premieres, upcoming, best) of one catalogue. Its answer is shared
/// with the whole list its header opens.
class _FeedSection extends StatelessWidget {
  final SimklHomeSection section;
  final double cardWidth;
  final double cardHeight;
  final int refresh;

  const _FeedSection({required this.section, required this.cardWidth, required this.cardHeight, required this.refresh});

  @override
  Widget build(BuildContext context) {
    final feed = simklHomeFeedOf(section.type)!;
    final kind = section.kind.single ?? SimklKind.tv;
    return _Block(
      header: SimklHomeHeader(
        title: section.displayTitle,
        onSimkl: feed == SimklFeed.trending || feed == SimklFeed.best,
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => SimklFeedPage(feed: feed, kind: kind),
        )),
      ),
      body: HomeAsync<List<SimklMedia>>(
        cacheKey: feed.cacheKeyOf(kind),
        maxAge: const Duration(minutes: 30),
        refresh: refresh,
        load: () => feed.load(SimklDiscoverService.instance, kind),
        loading: SimklHomeRowSkeleton(cardWidth: cardWidth, cardHeight: cardHeight),
        builder: (context, items) {
          if (items.isEmpty) return HomeMessage(icon: Icons.movie_filter_outlined, text: S.of(context).Sk_Feed_Empty);
          return SimklHomeRow.media(
            items.take(section.itemCount).toList(),
            cardWidth: cardWidth,
            cardHeight: cardHeight,
            onTap: (media) => openSimklMedia(context, media),
          );
        },
      ),
    );
  }
}

class _AiringData {
  final List<SimklAiring> rows;

  const _AiringData(this.rows);
}

/// Today's episodes (movies: today's releases) of the section's catalogues from Simkl's
/// calendar, the user's titles first, then by air time. The header opens Simkl's calendar.
class _AiringSection extends StatelessWidget {
  final SimklHomeSection section;
  final double cardWidth;
  final double cardHeight;
  final int refresh;

  const _AiringSection({required this.section, required this.cardWidth, required this.cardHeight, required this.refresh});

  static Future<_AiringData> _load(List<SimklKind> kinds) async {
    final list = simklListByIdOf(kinds);
    final answers = await Future.wait([
      for (final k in kinds)
        SimklFeed.airing.load(SimklDiscoverService.instance, k).then<List<SimklMedia>?>(
              (v) => v,
              onError: (Object _) => null,
            ),
    ]);
    if (answers.every((a) => a == null)) throw StateError('Simkl calendar unreachable');
    final byId = await list;
    final all = [
      for (final a in answers)
        for (final m in a ?? const <SimklMedia>[]) SimklAiring(m, byId[m.simklId]),
    ]..sort((a, b) {
        final x = a.media.airDate;
        final y = b.media.airDate;
        if (x == null || y == null) return x == null ? (y == null ? 0 : 1) : -1;
        return x.compareTo(y);
      });
    return _AiringData([...all.where((a) => a.entry != null), ...all.where((a) => a.entry == null)]);
  }

  String? _band(SimklAiring a) {
    final m = a.media;
    final at = m.airDate;
    final episode = m.episode == null
        ? null
        : m.season != null
            ? 'S${m.season}E${m.episode}'
            : S.current.Sk_Episode_Short(m.episode!);
    final parts = [
      if (at != null && m.kind != SimklKind.movie) SimklFormat.clock(at),
      if (episode != null) episode,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final kinds = simklHomeCataloguesOf(section);
    final single = section.kind.single;
    return _Block(
      header: SimklHomeHeader(
        title: section.displayTitle,
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => single == null ? const SimklCalendarScreen() : SimklCalendarPage(kind: single),
        )),
      ),
      body: HomeAsync<_AiringData>(
        cacheKey: simklDayKey(simklTitledKey('simkl_home_airing_${section.kind.name}')),
        maxAge: const Duration(minutes: 30),
        refresh: refresh,
        load: () => _load(kinds),
        loading: SimklHomeRowSkeleton(cardWidth: cardWidth, cardHeight: cardHeight),
        builder: (context, data) {
          if (data.rows.isEmpty) {
            return HomeMessage(icon: Icons.event_busy_outlined, text: S.of(context).Sk_Feed_Empty);
          }
          final shown = data.rows.take(section.itemCount).toList();
          return SimklHomeRow(
            itemCount: shown.length,
            cardWidth: cardWidth,
            cardHeight: cardHeight,
            itemBuilder: (context, i) {
              final a = shown[i];
              return SimklHomeCard.media(
                a.media,
                key: ValueKey('${a.media.kind.name}:${a.media.simklId}:${a.media.episode}'),
                band: _band(a),
                onTap: () => openSimklMedia(context, a.media),
              );
            },
          );
        },
      ),
    );
  }
}

/// The user's "Plan to watch" titles of the section's catalogues, latest first.
class _PlannedSection extends StatelessWidget {
  final SimklHomeSection section;
  final double cardWidth;
  final double cardHeight;
  final int refresh;

  const _PlannedSection({required this.section, required this.cardWidth, required this.cardHeight, required this.refresh});

  static Future<List<SimklMedia>> _load(List<SimklKind> kinds, int limit) async {
    final lists = await Future.wait([for (final k in kinds) SimklListService.of(k).entries()]);
    final planned = <(ListEntryView, SimklKind)>[
      for (var i = 0; i < kinds.length; i++)
        for (final e in lists[i])
          if (e.status == ListEntryStatus.planned) (e, kinds[i]),
    ]..sort((a, b) => _latestFirst(a.$1, b.$1));
    return [
      for (final (e, kind) in planned.take(limit))
        SimklMedia(simklId: e.id, kind: kind, malId: e.malId, title: e.title, posterUrl: e.imageUrl, rating: e.meanScore),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final kinds = simklHomeCataloguesOf(section);
    return _Block(
      header: SimklHomeHeader(title: section.displayTitle),
      body: HomeAsync<List<SimklMedia>>(
        cacheKey: '${simklContinueCacheKey}planned_${section.kind.name}_${section.itemCount}',
        maxAge: const Duration(minutes: 3),
        refresh: refresh,
        load: () => _load(kinds, section.itemCount),
        loading: SimklHomeRowSkeleton(cardWidth: cardWidth, cardHeight: cardHeight),
        builder: (context, items) {
          if (items.isEmpty) {
            return HomeMessage(
              icon: Icons.bookmark_border_rounded,
              text: section.kind == SimklHomeKind.movie ? S.of(context).Skm_No_Planned_Movies : S.of(context).Skh_Planned_Empty,
            );
          }
          return SimklHomeRow.media(
            items,
            cardWidth: cardWidth,
            cardHeight: cardHeight,
            onTap: (media) => openSimklMedia(context, media),
          );
        },
      ),
    );
  }
}

int _latestFirst(ListEntryView a, ListEntryView b) {
  final x = a.updatedAt;
  final y = b.updatedAt;
  if (x == null) return y == null ? 0 : 1;
  return y == null ? -1 : y.compareTo(x);
}

/// The user's rows: "Continue watching" (paused sessions from scrobblers, only when there are
/// some) and "Up next" (the next episode of every title being watched, with a one-tap mark, or
/// its countdown when it has not aired yet), over the section's catalogues.
class _ContinueSection extends StatelessWidget {
  final SimklHomeSection section;
  final double cardWidth;
  final double cardHeight;
  final int refresh;

  const _ContinueSection({required this.section, required this.cardWidth, required this.cardHeight, required this.refresh});

  @override
  Widget build(BuildContext context) {
    final kinds = simklHomeCataloguesOf(section);
    final limit = section.itemCount;
    return HomeAsync<_UserRows>(
      cacheKey: '$simklContinueCacheKey${section.kind.name}_$limit',
      maxAge: const Duration(minutes: 3),
      refresh: refresh,
      load: () async => _UserRows.merge(await Future.wait([for (final k in kinds) _load(k, limit)]), limit),
      loading: _Block(
        header: SimklHomeHeader(title: section.displayTitle),
        body: SimklHomeRowSkeleton(cardWidth: cardWidth, cardHeight: cardHeight),
      ),
      builder: (context, rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (rows.sessions.isNotEmpty)
            _Block(
              header: SimklHomeHeader(title: S.of(context).Sk_Continue_Watching),
              body: SimklHomeRow(
                itemCount: rows.sessions.length,
                cardWidth: cardWidth,
                cardHeight: cardHeight,
                itemBuilder: (context, i) {
                  final item = rows.sessions[i];
                  return SimklHomeCard(
                    key: ValueKey('session:${item.media.simklId}'),
                    title: item.media.title,
                    posterUrl: item.media.posterUrl,
                    band: item.media.episode == null ? null : S.current.Sk_Episode_Short(item.media.episode!),
                    progress: item.resume,
                    onTap: () => openSimklMedia(context, item.media),
                  );
                },
              ),
            ),
          _Block(
            header: SimklHomeHeader(title: section.displayTitle),
            body: rows.upNext.isEmpty
                ? HomeMessage(icon: Icons.play_circle_outline_rounded, text: S.of(context).Sk_Continue_Empty)
                : _UpNextRow(rows: rows, cardWidth: cardWidth, cardHeight: cardHeight),
          ),
        ],
      ),
    );
  }

  /// Paused sessions (latest first) and the titles being watched (most recent first), with the
  /// next airing of each from Simkl's calendar. Sessions and calendar are optional: a failure
  /// leaves the rows without them.
  static Future<_UserRows> _load(SimklKind kind, int limit) async {
    final service = SimklListService.of(kind);
    // The list, the paused sessions and the calendar do not depend on each other.
    final answers = await Future.wait<Object>([
      service.entries(),
      service.playback().then<List<SimklPlayback>>((v) => v, onError: (Object e) {
        if (e is SimklSessionExpired) throw e;
        return const <SimklPlayback>[];
      }),
      SimklDiscoverService.instance
          .calendar(kind: kind)
          .then<List<SimklMedia>>((v) => v, onError: (Object _) => const <SimklMedia>[]),
    ]);
    final all = answers[0] as List<ListEntryView>;
    final sessions = answers[1] as List<SimklPlayback>;
    final calendar = answers[2] as List<SimklMedia>;
    final byId = {for (final e in all) e.id: e};
    final items = <_ContinueItem>[];
    final seen = <int>{};
    for (final p in sessions) {
      if (!seen.add(p.simklId)) continue;
      final known = byId[p.simklId];
      items.add(_ContinueItem(
        SimklMedia(
          simklId: p.simklId,
          kind: kind,
          malId: p.malId ?? known?.malId,
          title: p.title,
          posterUrl: p.posterUrl ?? known?.imageUrl,
          episode: p.episode,
        ),
        p.progress > 0 ? p.progress / 100 : null,
        p.pausedAt,
      ));
    }
    final watching = [
      for (final e in all)
        if (e.status == ListEntryStatus.current && (e.total <= 0 || e.progress < e.total)) e,
    ]..sort(_latestFirst);
    final now = DateTime.now().toUtc();
    final airing = <int, SimklMedia>{};
    for (final m in calendar) {
      final at = m.airDate;
      if (at == null || !at.isAfter(now) || !byId.containsKey(m.simklId)) continue;
      airing.putIfAbsent(m.simklId, () => m);
    }
    final shown = watching.take(limit).toList();
    final codes = kind == SimklKind.tv
        ? await simklUpNextEpisodes(
            shown,
            nextToWatch: service.nextToWatch,
            episodes: (id) => SimklDetailService.instance.episodes(id, kind: kind),
          )
        : const <int, SimklEpisode>{};
    return _UserRows(
      items.take(limit).toList(),
      shown,
      {for (final e in shown) e.id: kind},
      airing,
      codes,
    );
  }
}

/// Shows: the next episode of each title of [shown] that Simkl's own "next to watch" (from the
/// list pull) does not name, from its episode list (public, cached by Simkl). A list that fails
/// leaves the title out (the card then shows the plain number).
@visibleForTesting
Future<Map<int, SimklEpisode>> simklUpNextEpisodes(
  List<ListEntryView> shown, {
  required SimklNextToWatch? Function(int simklId) nextToWatch,
  required Future<List<SimklEpisode>> Function(int simklId) episodes,
}) async {
  final codes = <int, SimklEpisode>{};
  await Future.wait([
    for (final e in shown)
      if (nextToWatch(e.id)?.season == null)
        episodes(e.id).then((list) {
          final next = simklEpisodeAfter(list, e.progress);
          if (next != null) codes[e.id] = next;
        }, onError: (Object _) {}),
  ]);
  return codes;
}

/// The regular episode that follows [progress] watched ones in Simkl's watch order, null past
/// the end.
SimklEpisode? simklEpisodeAfter(List<SimklEpisode> list, int progress) {
  final regular = regularEpisodes(list);
  return progress >= 0 && progress < regular.length ? regular[progress] : null;
}

/// Whether a mark made on the home ([saved]) still holds once the row gets [incoming] (the
/// entry of a new list answer, null when the title left the row). Only an answer older than the
/// mark (a load started before it) keeps it; anything else is newer data and wins, so a tick
/// never writes an episode from a stale entry.
@visibleForTesting
bool simklKeepsLocalMark(ListEntryView saved, ListEntryView? incoming) {
  if (incoming == null || incoming.progress >= saved.progress) return false;
  final at = saved.updatedAt;
  final seen = incoming.updatedAt;
  return at != null && (seen == null || !seen.isAfter(at));
}

/// The "Up next" row alone, for tests: [kinds] gives the catalogue of each entry.
@visibleForTesting
Widget simklUpNextRowForTest(
  List<ListEntryView> upNext, {
  required Map<int, SimklKind> kinds,
  Map<int, SimklMedia> airing = const {},
  Map<int, SimklEpisode> nextEpisodes = const {},
}) =>
    _UpNextRow(
      rows: _UserRows(const [], upNext, kinds, airing, nextEpisodes),
      cardWidth: 120,
      cardHeight: 200,
    );

class _UserRows {
  final List<_ContinueItem> sessions;
  final List<ListEntryView> upNext;

  /// The catalogue of each title of [upNext], by Simkl id.
  final Map<int, SimklKind> kinds;

  /// Next airing (episode and UTC time) of the titles of the list, by Simkl id.
  final Map<int, SimklMedia> airing;

  /// Shows: the next episode of each title, by Simkl id.
  final Map<int, SimklEpisode> nextEpisodes;

  const _UserRows(this.sessions, this.upNext, this.kinds, this.airing, [this.nextEpisodes = const {}]);

  /// The rows of several catalogues as one: latest first, at most [limit] in each row.
  static _UserRows merge(List<_UserRows> parts, int limit) {
    if (parts.length == 1) return parts.single;
    final sessions = [for (final p in parts) ...p.sessions]..sort((a, b) {
        final x = a.pausedAt;
        final y = b.pausedAt;
        if (x == null) return y == null ? 0 : 1;
        return y == null ? -1 : y.compareTo(x);
      });
    final upNext = [for (final p in parts) ...p.upNext]..sort(_latestFirst);
    return _UserRows(
      sessions.take(limit).toList(),
      upNext.take(limit).toList(),
      {for (final p in parts) ...p.kinds},
      {for (final p in parts) ...p.airing},
      {for (final p in parts) ...p.nextEpisodes},
    );
  }
}

/// One "Continue watching" card: the title and, for a paused session, how far it got (0-1).
class _ContinueItem {
  final SimklMedia media;
  final double? resume;
  final DateTime? pausedAt;

  const _ContinueItem(this.media, this.resume, this.pausedAt);
}

/// The next episode of each watched title: "Ep. N" (shows "S2E9") in the card's band and a tick
/// that marks it watched, or the countdown to its air time. Marks are kept here so the row
/// follows without a reload.
class _UpNextRow extends StatefulWidget {
  final _UserRows rows;
  final double cardWidth;
  final double cardHeight;

  const _UpNextRow({required this.rows, required this.cardWidth, required this.cardHeight});

  @override
  State<_UpNextRow> createState() => _UpNextRowState();
}

class _UpNextRowState extends State<_UpNextRow> {
  /// Marks made here, by Simkl id, until a newer list answer replaces them.
  final Map<int, ListEntryView> _saved = {};

  /// Shows: the episode that follows a mark made here, from the show's episode list.
  final Map<int, SimklEpisode> _nextAfterMark = {};
  final Set<int> _busy = {};

  SimklKind _kindOf(int id) => widget.rows.kinds[id] ?? SimklKind.anime;

  @override
  void didUpdateWidget(covariant _UpNextRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.rows, widget.rows)) return;
    final incoming = {for (final e in widget.rows.upNext) e.id: e};
    _saved.removeWhere((id, saved) => !simklKeepsLocalMark(saved, incoming[id]));
    _nextAfterMark.removeWhere((id, _) => !_saved.containsKey(id));
  }

  Future<void> _mark(ListEntryView e) async {
    setState(() => _busy.add(e.id));
    try {
      final kind = _kindOf(e.id);
      final saved = await SimklListService.of(kind).step(e, 1);
      HomeSectionCache.clearPrefix(simklContinueCacheKey);
      SimklEpisode? next;
      if (kind == SimklKind.tv) {
        // The mark read the show's episodes: they are cached, and name the one after it.
        try {
          next = simklEpisodeAfter(await SimklDetailService.instance.episodes(e.id, kind: kind), saved.progress);
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _saved[e.id] = saved;
          if (next != null) {
            _nextAfterMark[e.id] = next;
          } else {
            _nextAfterMark.remove(e.id);
          }
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(S.current.Sk_Edit_Failed)));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(e.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final entries = widget.rows.upNext;
    return SimklHomeRow(
      itemCount: entries.length,
      cardWidth: widget.cardWidth,
      cardHeight: widget.cardHeight,
      itemBuilder: (context, i) {
        final saved = _saved[entries[i].id];
        final e = saved ?? entries[i];
        final kind = _kindOf(e.id);
        final next = e.progress + 1;
        final done = e.total > 0 && next > e.total;
        final air = widget.rows.airing[e.id];
        final tv = kind == SimklKind.tv;
        // Shows count episodes per season: Simkl's own "next to watch" names the episode (the
        // episode list when it does not, or after a mark made here), and only a calendar entry
        // for that very episode makes it upcoming.
        final fromList = tv && saved == null ? SimklListService.of(kind).nextToWatch(e.id) : null;
        final ep = !tv
            ? null
            : saved == null
                ? widget.rows.nextEpisodes[e.id]
                : _nextAfterMark[e.id];
        final info = fromList?.season != null
            ? fromList
            : ep?.season != null && ep?.number != null
                ? SimklNextToWatch(season: ep!.season, episode: ep.number!, title: ep.title, date: ep.date)
                : null;
        final upcoming = (air != null &&
                air.episode != null &&
                air.airDate!.isAfter(now) &&
                (kind == SimklKind.tv
                    ? info != null && info.season == air.season && info.episode == air.episode
                    : air.episode! <= next)) ||
            // A show's next episode that has not aired yet cannot be marked.
            (info?.date?.isAfter(now) ?? false);
        final episodeLabel =
            info?.season != null ? 'S${info!.season}E${info.episode}' : S.current.Sk_Episode_Short(next);
        final media = SimklMedia(simklId: e.id, kind: kind, malId: e.malId, title: e.title, posterUrl: e.imageUrl);
        final busy = _busy.contains(e.id);
        final canMark = !done && !upcoming;
        return SimklHomeCard(
          key: ValueKey('next:${e.id}'),
          title: e.title,
          posterUrl: e.imageUrl,
          progress: e.total > 0 ? e.progress / e.total : null,
          band: done
              ? S.current.Smp_Completed
              : upcoming
                  ? '$episodeLabel · ${SimklFormat.countdown((air?.airDate ?? info?.date)!, now) ?? ''}'
                  : episodeLabel,
          action: busy
              ? const Padding(
                  padding: EdgeInsets.all(10),
                  child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
                )
              : canMark
                  ? IconButton.filled(
                      tooltip: info?.season != null
                          ? S.current.Skm_Mark_Episode_Watched(episodeLabel)
                          : S.current.Skr_Mark_Watched(next),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _mark(e),
                      icon: const Icon(Icons.check_rounded, size: 20),
                    )
                  : null,
          onTap: () => openSimklMedia(context, media),
        );
      },
    );
  }
}
