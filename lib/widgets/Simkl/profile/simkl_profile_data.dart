import 'package:flutter/foundation.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_stats_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_user.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_user_prof.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The numbers of one catalogue (shows, anime or movies) of the profile.
class SimklKindProfile {
  final SimklListStats stats;
  final SimklWatchStats? watch;
  final List<ListEntryView> topRated;
  final Map<ListEntryStatus, int> episodesByStatus;

  /// The whole list of the catalogue: the genre and media type breakdowns, the titles rated
  /// above the community and the history are read from it.
  final List<ListEntryView> entries;

  const SimklKindProfile(
    this.stats, {
    this.watch,
    this.topRated = const [],
    this.episodesByStatus = const {},
    this.entries = const [],
  });

  factory SimklKindProfile.of(List<ListEntryView> list, SimklWatchStats? watch) => SimklKindProfile(
        SimklListStats.from(list),
        watch: watch,
        topRated: simklTopRated(list),
        episodesByStatus: simklEpisodesByStatus(list),
        entries: list,
      );
}

/// What the Simkl profile shows: the account (name, picture, join date…) and the numbers
/// computed from the whole lists, per catalogue ([byKind]; the anime ones also in [stats]).
class SimklProfileData {
  final UserProfSimkl? account;
  final SimklListStats stats;

  /// Watch time, "now watching" cover and custom lists: each null/empty when Simkl did not
  /// answer (they never hide the rest of the profile).
  final SimklWatchStats? watch;
  final SimklNowWatching? nowWatching;
  final List<SimklCustomList> lists;

  /// The user's 9 and 10 rated titles, best first.
  final List<ListEntryView> topRated;

  /// Episodes watched per list status.
  final Map<ListEntryStatus, int> episodesByStatus;

  /// The catalogues the account has (TV shows, anime, movies); empty = anime only, in the
  /// fields above.
  final Map<SimklKind, SimklKindProfile> byKind;

  const SimklProfileData(
    this.account,
    this.stats, {
    this.watch,
    this.nowWatching,
    this.lists = const [],
    this.topRated = const [],
    this.episodesByStatus = const {},
    this.byKind = const {},
  });

  /// The numbers of [kind] ([byKind], else the anime fields).
  SimklKindProfile of(SimklKind kind) =>
      byKind[kind] ?? SimklKindProfile(stats, watch: watch, topRated: topRated, episodesByStatus: episodesByStatus);

  /// The catalogues to switch between, in Simkl's order (TV shows, anime, movies).
  List<SimklKind> get kinds => byKind.isEmpty ? const [SimklKind.anime] : [for (final k in SimklKind.values) if (byKind.containsKey(k)) k];

  /// The top rated titles of every catalogue, per catalogue.
  Map<SimklKind, List<ListEntryView>> get topRatedByKind => byKind.isEmpty
      ? {if (topRated.isNotEmpty) SimklKind.anime: topRated}
      : {
          for (final k in kinds)
            if (byKind[k]!.topRated.isNotEmpty) k: byKind[k]!.topRated,
        };

  /// The latest list activity of every catalogue, latest first (computed once per profile).
  List<ListEntryView> get history {
    if (byKind.isEmpty) return stats.recent;
    return _histories[this] ??= simklHistory([for (final p in byKind.values) ...p.entries]);
  }

  static final Expando<List<ListEntryView>> _histories = Expando();

  /// Whether the account pays for Simkl (custom lists exist for PRO and VIP only).
  bool get isPaid => account != null && simklIsPaid(account!.accountType);
}

/// The titles scored 9 or 10, highest score then latest activity first.
List<ListEntryView> simklTopRated(List<ListEntryView> list, {int limit = 20}) {
  final top = [...list.where((e) => e.score >= 9)]..sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return (b.updatedAt ?? DateTime(0)).compareTo(a.updatedAt ?? DateTime(0));
    });
  return top.take(limit).toList();
}

/// Episodes watched per list status.
Map<ListEntryStatus, int> simklEpisodesByStatus(List<ListEntryView> list) {
  final out = <ListEntryStatus, int>{};
  for (final e in list) {
    final s = e.status;
    if (s != null) out[s] = (out[s] ?? 0) + e.progress;
  }
  return out;
}

/// The entries with a date of activity, latest first, at most [limit].
List<ListEntryView> simklHistory(List<ListEntryView> list, {int limit = 100}) {
  final dated = [...list.where((e) => e.updatedAt != null)]..sort((a, b) => b.updatedAt!.compareTo(a.updatedAt!));
  return dated.take(limit).toList();
}

final Expando<List<ListEntryView>> _aboveMeans = Expando();
final Expando<Map<(SimklBreakdown, ListEntryStatus?, bool), List<SimklBreakdownItem>>> _breakdowns = Expando();

/// [simklAboveMean] of [list], computed once per list (the profile's lists do not change:
/// a reload brings new ones).
List<ListEntryView> simklAboveMeanOf(List<ListEntryView> list) => _aboveMeans[list] ??= simklAboveMean(list);

/// [simklBreakdown] of [list], computed once per list and per choice.
List<SimklBreakdownItem> simklBreakdownOf(
  List<ListEntryView> list,
  SimklBreakdown by, {
  ListEntryStatus? status,
  bool byMean = false,
}) =>
    (_breakdowns[list] ??= {})[(by, status, byMean)] ??= simklBreakdown(list, by, status: status, byMean: byMean);

/// The titles the user scored above Simkl's community score, widest gap first.
List<ListEntryView> simklAboveMean(List<ListEntryView> list, {int limit = 20}) {
  final above = [
    ...list.where((e) => e.score > 0 && (e.meanScore ?? 0) > 0 && e.score > e.meanScore!),
  ]..sort((a, b) => (b.score - b.meanScore!).compareTo(a.score - a.meanScore!));
  return above.take(limit).toList();
}

/// What a breakdown of the list groups by.
enum SimklBreakdown { genre, mediaType }

/// One row of a breakdown: how many entries, and the user's mean score of the scored ones
/// (0 when none is scored).
@immutable
class SimklBreakdownItem {
  final String name;
  final int count;
  final double mean;

  const SimklBreakdownItem(this.name, this.count, this.mean);
}

/// The entries of [list] (of [status] when given) per genre or media type, most entries first
/// (best mean first when [byMean]).
List<SimklBreakdownItem> simklBreakdown(
  List<ListEntryView> list,
  SimklBreakdown by, {
  ListEntryStatus? status,
  bool byMean = false,
}) {
  final counts = <String, int>{};
  final sums = <String, int>{};
  final scored = <String, int>{};
  for (final e in list) {
    if (status != null && e.status != status) continue;
    final names = switch (by) {
      SimklBreakdown.genre => e.genres,
      SimklBreakdown.mediaType => [if (e.mediaType case final t? when t.isNotEmpty) t],
    };
    for (final name in names.toSet()) {
      counts[name] = (counts[name] ?? 0) + 1;
      if (e.score > 0) {
        sums[name] = (sums[name] ?? 0) + e.score;
        scored[name] = (scored[name] ?? 0) + 1;
      }
    }
  }
  final items = [
    for (final MapEntry(key: name, value: count) in counts.entries)
      SimklBreakdownItem(name, count, (scored[name] ?? 0) == 0 ? 0 : sums[name]! / scored[name]!),
  ]..sort((a, b) {
      final first = byMean ? b.mean.compareTo(a.mean) : b.count.compareTo(a.count);
      if (first != 0) return first;
      final second = byMean ? b.count.compareTo(a.count) : b.mean.compareTo(a.mean);
      return second != 0 ? second : a.name.compareTo(b.name);
    });
  return items;
}

/// `3d 4h`, `5h 20m` or `45m` in the app language.
String simklDuration(int mins) {
  final s = S.current;
  if (mins >= 1440) return s.Skp_Dur_Days_Hours(mins ~/ 1440, (mins % 1440) ~/ 60);
  if (mins >= 60) return s.Skp_Dur_Hours_Mins(mins ~/ 60, mins % 60);
  return s.Skp_Dur_Mins(mins);
}

/// Loads the Simkl profile. The account call may fail without hiding the stats (the name and
/// picture stored at sign-in are used then). The three lists load together; the anime one is
/// required, a failed show or movie list only leaves its catalogue out.
Future<SimklProfileData> loadSimklProfile({
  SimklUser? user,
  SimklListService? lists,
  SimklListService Function(SimklKind kind)? listsOf,
  SimklStatsService? extras,
  bool force = false,
}) async {
  // The account (settings) and the extras come from their saved copies when young enough, from
  // Simkl on a pull to refresh ([force]).
  final accountFuture = (user ?? SimklUser()).settings(force: force).then<UserProfSimkl?>((a) => a).catchError(
    (Object e) {
      // A dead session shows on the list call below; any other failure keeps the stored name.
      return null;
    },
  );
  // [lists] alone (tests): the anime list only.
  final SimklListService? Function(SimklKind k) serviceOf =
      listsOf ?? (lists != null ? (SimklKind k) => k == SimklKind.anime ? lists : null : SimklListService.of);
  Future<List<ListEntryView>?> other(SimklKind k) async {
    final service = serviceOf(k);
    if (service == null) return null;
    try {
      return await service.entries(force: force);
    } on SimklSessionExpired {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  final shows = other(SimklKind.tv);
  final movies = other(SimklKind.movie);
  final list = await serviceOf(SimklKind.anime)!.entries(force: force);
  final otherLists = {SimklKind.tv: await shows, SimklKind.movie: await movies};
  final account = await accountFuture;
  final id = account?.accountId ?? 0;
  var watchByKind = const <SimklKind, SimklWatchStats>{};
  SimklWatchStats? watch;
  SimklNowWatching? cover;
  var custom = const <SimklCustomList>[];
  if (id > 0) {
    // Optional extras, one after the other (Simkl rate-limits): a failure only hides its block.
    final service = extras ?? SimklStatsService.instance;
    if (force) service.refresh();
    Future<T?> tryGet<T>(Future<T> Function() call) async {
      try {
        return await call();
      } catch (_) {
        return null;
      }
    }

    watchByKind = await tryGet(() => service.watchStatsByKind(id)) ?? const {};
    watch = watchByKind[SimklKind.anime];
    cover = await tryGet<SimklNowWatching?>(() => service.nowWatching(id));
    if (simklIsPaid(account!.accountType)) custom = await tryGet(() => service.customLists(id)) ?? const [];
  }
  return SimklProfileData(
    account,
    SimklListStats.from(list),
    watch: watch,
    nowWatching: cover,
    lists: custom,
    topRated: simklTopRated(list),
    episodesByStatus: simklEpisodesByStatus(list),
    byKind: otherLists.values.every((l) => l == null)
        ? const {}
        : {
            for (final k in SimklKind.values)
              if (k == SimklKind.anime)
                k: SimklKindProfile.of(list, watch)
              else if (otherLists[k] case final l?)
                k: SimklKindProfile.of(l, watchByKind[k]),
          },
  );
}

/// The profile kept for the session: going back to the Profile tab (or opening the profile
/// again) within [ttl] shows it at once and asks Simkl nothing. Pull to refresh replaces it.
/// The titles of the custom lists opened are kept the same way.
class SimklProfileMemo {
  SimklProfileMemo({this.ttl = const Duration(minutes: 30), DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static final SimklProfileMemo instance = SimklProfileMemo();

  final Duration ttl;
  final DateTime Function() _clock;
  final Map<String, (DateTime, SimklProfileData)> _profiles = {};
  final Map<int, (DateTime, List<SimklMedia>)> _lists = {};

  bool _fresh(DateTime at) => _clock().difference(at) < ttl;

  /// The profile of [key] kept less than [ttl] ago.
  SimklProfileData? profile(String key) {
    final kept = _profiles[key];
    if (kept == null) return null;
    if (_fresh(kept.$1)) return kept.$2;
    _profiles.remove(key);
    return null;
  }

  void putProfile(String key, SimklProfileData data) => _profiles[key] = (_clock(), data);

  /// Forgets the profile of [key] (a list changed since).
  void dropProfile(String key) => _profiles.remove(key);

  /// The titles of the custom list [listId] kept less than [ttl] ago.
  List<SimklMedia>? listItems(int listId) {
    final kept = _lists[listId];
    if (kept == null) return null;
    if (_fresh(kept.$1)) return kept.$2;
    _lists.remove(listId);
    return null;
  }

  void putListItems(int listId, List<SimklMedia> items) => _lists[listId] = (_clock(), items);

  /// Drops everything (pull to refresh, another account).
  void clear() {
    _profiles.clear();
    _lists.clear();
  }
}
