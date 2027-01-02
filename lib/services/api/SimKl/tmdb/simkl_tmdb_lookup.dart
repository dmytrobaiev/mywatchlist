import 'dart:async';

import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/user/base_user.dart' show AuthStatus;
import 'package:mywatchlist/user/user_simkl_v2.dart';

/// Finds the Simkl title of a TMDB id: `GET /search/id?tmdb={id}&type=show|movie`
/// (https://api.simkl.org, "Search by ID"). Simkl answers a list of `{type, title, poster, year,
/// ids: {simkl, slug}}`; `type` is `tv`, `anime` or `movie`, so a TMDB show can open as a Simkl
/// anime. An empty list means Simkl does not know the title.
///
/// Answers (found or not) are kept for the session; a request already running is shared.
/// Network and HTTP failures are thrown, so the caller can tell "unknown" from "unreachable".
class SimklTmdbLookup {
  SimklTmdbLookup({SimklClient? client, bool Function()? signedIn})
      : _client = client,
        _signedIn = signedIn ?? _hasSession;

  static SimklTmdbLookup instance = SimklTmdbLookup();

  final SimklClient? _client;
  final bool Function() _signedIn;
  final Map<String, SimklMedia?> _done = {};
  final Map<String, Future<SimklMedia?>> _running = {};

  SimklClient get _api => _client ?? SimklClient.instance;

  static bool _hasSession() => UserSimklV2.instance.status == AuthStatus.AUTHENTICATED;

  /// The Simkl title of the TMDB movie or show [tmdbId]; null when Simkl does not list it.
  Future<SimklMedia?> find(int tmdbId, {required bool isTv}) {
    final key = '${isTv ? 'tv' : 'movie'}:$tmdbId';
    if (_done.containsKey(key)) return Future.value(_done[key]);
    final running = _running[key];
    if (running != null) return running;
    final future = _search(tmdbId, isTv).then((media) {
      _done[key] = media;
      return media;
    }).whenComplete(() {
      _running.remove(key); // a block: returning the removed future would wait on itself
    });
    _running[key] = future;
    return future;
  }

  void clear() => _done.clear();

  Future<SimklMedia?> _search(int tmdbId, bool isTv) async {
    final query = {'tmdb': '$tmdbId', 'type': isTv ? 'show' : 'movie'};
    Object? data;
    var asked = false;
    if (_signedIn()) {
      try {
        data = await _api.getAuth('/search/id', query: query);
        asked = true;
      } on SimklSessionExpired {
        // A dead session: the public call still answers.
      }
    }
    if (!asked) data = await _api.getPublic('/search/id', query: query);
    final fallbackKind = isTv ? SimklKind.tv : SimklKind.movie;
    final items = SimklMedia.listFrom(data is Map ? [data] : data, fallbackKind);
    if (items.isEmpty) return null;
    // A show is a Simkl show or anime, a movie a Simkl movie (or an anime film).
    for (final m in items) {
      if ((m.kind == SimklKind.movie) == !isTv) return m;
    }
    return items.first;
  }
}
