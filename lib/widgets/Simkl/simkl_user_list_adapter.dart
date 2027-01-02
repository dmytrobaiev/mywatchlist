import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Simkl/edit/simkl_bulk_edit.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_edit_sheet.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart' show openSimklTitle;
import 'package:mywatchlist/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/list_query.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart';

/// The signed-in user's Simkl lists (categories `tv`, `anime` and `movie`) for the
/// tracker-agnostic list widgets (`UserListView`, the list and grid cards with their episode
/// badges).
///
/// Simkl answers a whole list in one request and has no manga: each list is fetched once (kept by
/// the [SimklListService] of its kind), cut by status here, and every sort, filter and search
/// runs on the device. A movie is planned, completed or dropped.
class SimklUserListAdapter extends UserListAdapter {
  SimklUserListAdapter({
    SimklListService? service,
    SimklListService Function(SimklKind kind)? serviceOf,
    String? Function()? owner,
    this.schedule,
    Future<List<SimklMedia>> Function(SimklKind kind)? scheduleOf,
    DateTime Function()? now,
    bool Function()? signedIn,
    Future<SimklBulkInput?> Function(BuildContext context, int count, Set<ListEntryStatus> statuses)?
        bulkSheet,
  })  : _signedIn = signedIn ?? (() => UserSimklV2.instance.authResponse != null),
        _bulkSheet = bulkSheet,
        _serviceOf = serviceOf ??
            (service == null
                ? SimklListService.of
                : (kind) => kind == service.kind ? service : SimklListService.of(kind)),
        _scheduleOf = scheduleOf,
        _owner = owner ?? (() => UserSimklV2.instance.username),
        _now = now ?? DateTime.now;

  final SimklListService Function(SimklKind kind) _serviceOf;

  SimklListService _service(String category) => _serviceOf(SimklKind.ofCategory(category));
  SimklListService _of(ListEntryView entry) => _service(entry.category);
  final String? Function() _owner;
  final DateTime Function() _now;
  final bool Function() _signedIn;

  /// Replaces the bulk edit sheet (tests).
  final Future<SimklBulkInput?> Function(BuildContext context, int count, Set<ListEntryStatus> statuses)?
      _bulkSheet;

  /// Simkl's anime airing calendar (the CDN file, free); null = rows without airing times. Its
  /// next episode of each title gives the row's airing line ("Ep. 8 · Sat 23:30 · in 2 d 4 h").
  /// [_scheduleOf], when given, replaces it and serves the anime and the TV calendars.
  final Future<List<SimklMedia>> Function()? schedule;
  final Future<List<SimklMedia>> Function(SimklKind kind)? _scheduleOf;

  /// The rows of each category as last joined with the calendar, reused while the list and the
  /// calendar are the same objects (every status tab and quiet reload fetches again).
  final Map<String, _Joined> _joined = {};

  @override
  AccountType get tracker => AccountType.simkl;

  @override
  String? get owner => _owner();

  /// One request carries the whole list, so a "page" is as big as the list can be.
  @override
  int get maxPageSize => 100000;

  @override
  List<ListSortOption> sortOptions(String category) => [
        for (final option in standardSortOptions(isAnime: true))
          // Simkl has no priority, members, popularity or air dates by day.
          if (const {
            ListSortKeys.updated,
            ListSortKeys.score,
            ListSortKeys.mean,
            ListSortKeys.title,
            ListSortKeys.progress,
            ListSortKeys.unseen,
            ListSortKeys.nextAiring,
            ListSortKeys.total,
            ListSortKeys.releaseStart,
          }.contains(option.key))
            option,
      ];

  /// A movie is planned, completed or dropped: its list has no "watching" or "on hold" tab.
  @override
  List<ListEntryStatus?> statusTabs(String category) => category == SimklKind.movie.category
      ? [
          for (final status in userListTabs)
            if (status == null || simklMovieStatuses.contains(status)) status,
        ]
      : userListTabs;

  /// Nothing is sorted by the server.
  @override
  String? apiSort(String category, String sortKey, SortDirection direction) => null;

  @override
  Future<ListPage> fetch({
    required String category,
    required ListEntryStatus? status,
    required int offset,
    required int limit,
    String? apiSort,
  }) async {
    // Simkl has no manga: that category is an empty list, never an error.
    if (category == 'manga') return const ListPage([], hasMore: false);
    final list = await _service(category).entries();
    final calendar = await _calendar(SimklKind.ofCategory(category));
    final now = _now();
    var joined = _joined[category];
    if (joined == null || !joined.fits(list, calendar, now)) {
      joined = _Joined(list, calendar, now, simklWithAiring(list, calendar ?? const [], now)..sort(_byUpdated));
      _joined[category] = joined;
    }
    final matching = [
      for (final e in joined.rows)
        if (status == null || e.status == status) e,
    ];
    final end = (offset + limit).clamp(0, matching.length);
    final start = offset.clamp(0, end);
    return ListPage(matching.sublist(start, end), hasMore: end < matching.length);
  }

  /// Simkl's airing calendar of [kind] (anime, and TV shows with [_scheduleOf]), or null (none
  /// given, a movie, or a failure: the rows then have no airing line).
  Future<List<SimklMedia>?> _calendar(SimklKind kind) async {
    final Future<List<SimklMedia>> Function()? load = switch (kind) {
      SimklKind.anime => _scheduleOf == null ? schedule : () => _scheduleOf(kind),
      SimklKind.tv => _scheduleOf == null ? null : () => _scheduleOf(kind),
      _ => null,
    };
    if (load == null) return null;
    try {
      return await load();
    } catch (_) {
      return null;
    }
  }

  static int _byUpdated(ListEntryView a, ListEntryView b) {
    final x = a.updatedAt;
    final y = b.updatedAt;
    if (x == null && y == null) return a.title.compareTo(b.title);
    if (x == null) return 1;
    if (y == null) return -1;
    return y.compareTo(x);
  }

  @override
  Future<Map<ListEntryStatus, int>?> statusCounts(String category) async {
    if (category == 'manga') return {for (final s in ListEntryStatus.values) s: 0};
    try {
      return await _service(category).counts();
    } catch (_) {
      return null;
    }
  }

  @override
  void open(BuildContext context, ListEntryView entry) {
    // The native Simkl page, whatever the title's other ids are.
    openSimklTitle(
      context,
      simklId: entry.id,
      kind: SimklKind.ofCategory(entry.category),
      title: entry.title,
      posterUrl: entry.imageUrl,
    );
  }

  @override
  Future<ListEditResult> edit(BuildContext context, ListEntryView entry) async =>
      switch (await showSimklEditSheet(context, entry, service: _of(entry))) {
        ListEditUpdated(entry: final saved, :final commit) => ListEditUpdated(
            simklKeepAiring(saved, entry),
            commit: commit?.then((saved) => simklKeepAiring(saved, entry)),
          ),
        final other => other,
      };

  /// Simkl rates out of 10 everywhere: "8/10" for the user, "8.2/10" for the community.
  @override
  ListScoreText? userScore(ListEntryView entry) => entry.score > 0
      ? ListScoreText(S.current.Tlh_Score_Of_Ten('${entry.score}'),
          spoken: S.current.UserList_My_Score_Value(entry.score))
      : null;

  @override
  ListScoreText? meanScore(ListEntryView entry) {
    final mean = entry.meanScore;
    if (mean == null || mean <= 0) return null;
    return ListScoreText(S.current.Tlh_Score_Of_Ten(SimklFormat.score(mean)));
  }

  @override
  bool canStep(ListEntryView entry) => entry.status != null && entry.category != 'movie';

  @override
  Future<ListEntryView> step(ListEntryView entry, int delta) async =>
      simklKeepAiring(await _of(entry).step(entry, delta), entry);

  // Selection ---------------------------------------------------------------

  /// The signed-in user's Simkl list: titles can be picked and changed or removed at once.
  @override
  bool get selectable => _signedIn();

  /// [picked] by catalogue, in their order: each catalogue is one Simkl request.
  static Map<SimklKind, List<ListEntryView>> _byKind(List<ListEntryView> picked) {
    final out = <SimklKind, List<ListEntryView>>{};
    for (final e in picked) {
      out.putIfAbsent(SimklKind.ofCategory(e.category), () => []).add(e);
    }
    return out;
  }

  /// The bulk sheet (status, score), then one `POST /sync/add-to-list` per catalogue with every
  /// picked title (and one `POST /sync/ratings/remove` to clear the scores). A title Simkl did
  /// not take is named in the message; the others stay saved.
  @override
  Future<void> bulkEdit(
    BuildContext context,
    List<ListEntryView> picked, {
    required void Function(ListEntryView old, ListEntryView saved) onSaved,
  }) async {
    if (picked.isEmpty || !selectable) return;
    final statuses = picked.every((e) => e.category == SimklKind.movie.category)
        ? simklMovieStatuses
        : ListEntryStatus.values.toSet();
    final input = await (_bulkSheet ?? showSimklBulkSheet)(context, picked.length, statuses);
    if (input == null || input.isEmpty || !context.mounted) return;
    await runSimklBulk(
      context,
      total: picked.length,
      work: (onProgress) => _runByKind(picked, onProgress, (kind, entries) async {
        final result = await _serviceOf(kind).saveMany(entries, status: input.status, score: input.score);
        final byId = {for (final e in entries) e.id: e};
        for (final saved in result.saved) {
          final old = byId[saved.id];
          if (old != null) onSaved(old, simklKeepAiring(saved, old));
        }
        return result.failed;
      }),
    );
  }

  /// Asks first, then one `POST /sync/remove-from-list` per catalogue with every picked title.
  @override
  Future<void> bulkRemove(
    BuildContext context,
    List<ListEntryView> picked, {
    required void Function(ListEntryView removed) onRemoved,
  }) async {
    if (picked.isEmpty || !selectable) return;
    if (!await confirmSimklBulkRemove(context, picked.length) || !context.mounted) return;
    await runSimklBulk(
      context,
      total: picked.length,
      work: (onProgress) => _runByKind(picked, onProgress, (kind, entries) async {
        final result = await _serviceOf(kind).removeMany(entries);
        result.saved.forEach(onRemoved);
        return result.failed;
      }),
    );
  }

  /// Runs [write] on the picked titles of each catalogue (it answers the ones that failed); a
  /// failed request fails its titles only, a dead session the titles not written yet.
  Future<SimklBulkOutcome> _runByKind(
    List<ListEntryView> picked,
    void Function(int done) onProgress,
    Future<List<ListEntryView>> Function(SimklKind kind, List<ListEntryView> entries) write,
  ) async {
    final failed = <ListEntryView>[];
    var handled = 0;
    var expired = false;
    for (final MapEntry(key: kind, value: entries) in _byKind(picked).entries) {
      if (expired) {
        failed.addAll(entries);
        continue;
      }
      try {
        failed.addAll(await write(kind, entries));
      } on SimklSessionExpired {
        expired = true;
        failed.addAll(entries);
      } catch (e) {
        if (kDebugMode) debugPrint('Simkl bulk ${kind.syncKey}: $e');
        failed.addAll(entries);
      }
      handled += entries.length;
      onProgress(handled);
    }
    return SimklBulkOutcome(picked.length - failed.length, failed, sessionExpired: expired);
  }

  @override
  bool isSessionExpired(Object error) => error is SimklSessionExpired;

  @override
  Future<void> signInAgain(BuildContext context) =>
      AppRoutes.signInAgain(context, AccountType.simkl);
}

class _Joined {
  _Joined(this.list, this.calendar, this.at, this.rows);
  final List<ListEntryView> list;
  final List<SimklMedia>? calendar;
  final DateTime at;
  final List<ListEntryView> rows;

  /// Same list and calendar, and joined less than a minute ago (an episode that aired since
  /// gives way to the next one).
  bool fits(List<ListEntryView> list, List<SimklMedia>? calendar, DateTime now) =>
      identical(list, this.list) &&
      identical(calendar, this.calendar) &&
      now.difference(at).abs() < const Duration(minutes: 1);
}

/// [list] as Simkl rows: each one keeps its own airing ([ListEntryView.ownSchedule], so a card
/// never loads LiveChart or AniList for it), and a title of [calendar] (Simkl id) airing after
/// [now] gets that next episode ([ListEntryView.nextAiringAt], and [ListEntryView.nextEpisode]
/// for an anime: a show's number counts inside its season) and is marked as airing.
List<ListEntryView> simklWithAiring(List<ListEntryView> list, List<SimklMedia> calendar, DateTime now) {
  final utcNow = now.toUtc();
  final next = <int, SimklMedia>{};
  for (final m in calendar) {
    final at = m.airDate;
    if (at == null || !at.isAfter(utcNow)) continue;
    final kept = next[m.simklId]?.airDate;
    if (kept == null || at.isBefore(kept)) next[m.simklId] = m;
  }
  return [for (final e in list) _own(e, next[e.id])];
}

/// [saved] (a write's answer, which does not carry the calendar) with the airing of [row].
ListEntryView simklKeepAiring(ListEntryView saved, ListEntryView row) {
  if (!row.ownSchedule || (saved.ownSchedule && saved.nextAiringAt == row.nextAiringAt)) {
    return saved;
  }
  return _own(
    saved,
    row.nextAiringAt == null
        ? null
        : SimklMedia(simklId: row.id, title: row.title, episode: row.nextEpisode, airDate: row.nextAiringAt),
  );
}

/// [e] as a Simkl row, airing [m] next when given.
ListEntryView _own(ListEntryView e, SimklMedia? m) {
  if (m == null && e.ownSchedule) return e;
  final at = m?.airDate?.toUtc();
  return ListEntryView(
    id: e.id,
    malId: e.malId,
    category: e.category,
    title: e.title,
    otherTitles: e.otherTitles,
    imageUrl: e.imageUrl,
    largeImageUrl: e.largeImageUrl,
    mediaType: e.mediaType,
    releaseState: at != null ? ReleaseState.releasing : e.releaseState,
    meanScore: e.meanScore,
    members: e.members,
    scoringUsers: e.scoringUsers,
    popularity: e.popularity,
    total: e.total,
    totalVolumes: e.totalVolumes,
    genres: e.genres,
    releaseStart: e.releaseStart,
    releaseEnd: e.releaseEnd,
    broadcast: e.broadcast,
    nextEpisode: at == null ? e.nextEpisode : (e.category == SimklKind.anime.category ? m!.episode : null),
    nextAiringAt: at ?? e.nextAiringAt,
    ownSchedule: true,
    status: e.status,
    score: e.score,
    progress: e.progress,
    progressVolumes: e.progressVolumes,
    repeating: e.repeating,
    priority: e.priority,
    updatedAt: e.updatedAt,
    listStartDate: e.listStartDate,
    listFinishDate: e.listFinishDate,
    tags: e.tags,
    timesRewatched: e.timesRewatched,
    repeatValue: e.repeatValue,
    comments: e.comments,
    episodeSeconds: e.episodeSeconds,
    startSeason: e.startSeason,
    startSeasonYear: e.startSeasonYear,
    ageRating: e.ageRating,
    source: e.source,
    studios: e.studios,
    authors: e.authors,
  );
}
