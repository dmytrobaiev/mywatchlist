import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart' show SimklMediaImages;
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_store.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';

int? _int(Object? v) => v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);
String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

/// Watch time of the user in one catalogue (`GET /users/{id}/stats`), all in minutes.
@immutable
class SimklWatchStats {
  /// Time spent watching anime.
  final int totalMins;

  /// Time left on the episodes still to watch of the Watching list.
  final int leftMins;
  final int leftEpisodes;

  /// Anime watched in the last seven days.
  final int lastWeekMins;

  const SimklWatchStats({this.totalMins = 0, this.leftMins = 0, this.leftEpisodes = 0, this.lastWeekMins = 0});

  bool get isEmpty => totalMins == 0 && leftMins == 0 && lastWeekMins == 0;

  /// The block of [kind] of the stats answer (`tv`, `anime`, `movies`); null when [data] is
  /// not the stats answer.
  static SimklWatchStats? fromJson(Object? data, [SimklKind kind = SimklKind.anime]) {
    if (data is! Map) return null;
    final key = kind.api;
    final anime = data[key] is Map ? data[key] as Map : const {};
    var leftMins = 0;
    var leftEpisodes = 0;
    for (final value in anime.values) {
      if (value is! Map) continue;
      leftMins += _int(value['left_to_watch_mins']) ?? 0;
      leftEpisodes += _int(value['left_to_watch_episodes']) ?? 0;
    }
    final week = data['watched_last_week'] is Map ? data['watched_last_week'] as Map : const {};
    return SimklWatchStats(
      totalMins: _int(anime['total_mins']) ?? 0,
      leftMins: leftMins,
      leftEpisodes: leftEpisodes,
      lastWeekMins: _int(week['${key}_mins']) ?? 0,
    );
  }

  /// Every catalogue of the stats answer.
  static Map<SimklKind, SimklWatchStats> allFrom(Object? data) => {
        for (final k in SimklKind.values)
          if (fromJson(data, k) case final w?) k: w,
      };
}

/// The title the user is watching now (`GET /users/recently-watched-background/{id}`).
@immutable
class SimklNowWatching {
  final int? simklId;

  /// The catalogue of the title when the answer says it (`type` or `url`), anime otherwise.
  final SimklKind kind;
  final String title;
  final String coverUrl;
  final String? posterUrl;

  const SimklNowWatching({
    this.simklId,
    this.kind = SimklKind.anime,
    required this.title,
    required this.coverUrl,
    this.posterUrl,
  });

  /// Null when the answer has no picture to show.
  static SimklNowWatching? fromJson(Object? data) {
    if (data is! Map) return null;
    final cover = SimklMediaImages.fanart(data['fanart']);
    if (cover == null) return null;
    return SimklNowWatching(
      simklId: _int(data['id']),
      kind: SimklMedia.kindOf(data) ?? SimklKind.anime,
      title: _text(data['title']) ?? '',
      coverUrl: cover,
      posterUrl: SimklImages.poster(data['poster']),
    );
  }
}

/// One custom list of a PRO/VIP account.
@immutable
class SimklCustomList {
  final int id;
  final String name;
  final int count;

  const SimklCustomList({required this.id, required this.name, this.count = 0});

  static SimklCustomList? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = _int(raw['id'] ?? raw['list_id']);
    final name = _text(raw['name']) ?? _text(raw['title']);
    if (id == null || name == null) return null;
    return SimklCustomList(
      id: id,
      name: name,
      count: _int(raw['items_count'] ?? raw['count'] ?? raw['total']) ?? 0,
    );
  }

  /// Empty for a free account (`premium_only`) or an unknown shape.
  static List<SimklCustomList> listFrom(Object? data) {
    final list = data is List ? data : (data is Map ? data['lists'] : null);
    if (list is! List) return const [];
    return [for (final raw in list) if (fromJson(raw) case final l?) l];
  }
}

/// The profile extras of Simkl: watch time, the "now watching" cover and the custom lists.
/// Each call counts against Simkl's limits (the stats one is "the most expensive"), so the
/// profile asks them on open and on pull to refresh only. Their answers are saved in the app's
/// database for [savedFor] (the profile's own age), per account: a restart reads them from
/// there. After [refresh] (pull to refresh) the saved answers are not read again this run.
class SimklStatsService {
  SimklStatsService({SimklClient? client, String? Function()? owner, DateTime Function()? now})
      : _client = client ?? SimklClient.instance,
        _owner = owner ?? (() => UserSimklV2.instance.username),
        _now = now ?? DateTime.now;

  static SimklStatsService instance = SimklStatsService();

  /// How long a saved answer is read again instead of asked.
  static const Duration savedFor = Duration(minutes: 30);

  final SimklClient _client;
  final String? Function() _owner;
  final DateTime Function() _now;
  bool _refreshed = false;

  /// The next answers come from Simkl (pull to refresh), and are saved again.
  void refresh() => _refreshed = true;

  /// `GET path`, through the saved copy of the signed-in account.
  Future<Object?> _get(String path) async {
    final who = SimklStore.available ? _owner() : null;
    final key = who == null ? null : '${SimklStore.userPrefix(who)}profile:$path';
    if (key != null && !_refreshed) {
      final saved = await SimklStore.readJson(key, maxAge: savedFor, now: _now());
      if (saved is Map && saved.containsKey('data')) return saved['data'];
    }
    final data = await _client.getAuth(path);
    if (key != null && _owner() == who) {
      unawaited(SimklStore.writeJson(key, {'data': data}, maxAge: savedFor, now: _now()));
    }
    return data;
  }

  /// `GET /users/{id}/stats` (anime); null when the answer is not usable.
  Future<SimklWatchStats?> watchStats(int accountId) async =>
      SimklWatchStats.fromJson(await _get('/users/$accountId/stats'));

  /// `GET /users/{id}/stats`, every catalogue (one call).
  Future<Map<SimklKind, SimklWatchStats>> watchStatsByKind(int accountId) async =>
      SimklWatchStats.allFrom(await _get('/users/$accountId/stats'));

  /// `GET /users/recently-watched-background/{id}`; null when nothing was watched.
  Future<SimklNowWatching?> nowWatching(int accountId) async =>
      SimklNowWatching.fromJson(await _get('/users/recently-watched-background/$accountId'));

  /// `GET /lists/user/{id}` (PRO and VIP only; a free account gets `premium_only`).
  Future<List<SimklCustomList>> customLists(int accountId) async =>
      SimklCustomList.listFrom(await _get('/lists/user/$accountId'));

  /// `GET /lists/{id}`: the titles of one custom list.
  Future<List<SimklMedia>> listItems(int listId) async {
    final data = await _client.getAuth('/lists/$listId');
    final items = data is Map ? (data['items'] ?? data['anime'] ?? data['shows']) : data;
    return SimklMedia.listFrom(items);
  }
}

/// Whether [accountType] (`account.type` of `/users/settings`) is a paid Simkl plan.
bool simklIsPaid(String accountType) {
  final t = accountType.toLowerCase();
  return t == 'pro' || t == 'vip';
}
