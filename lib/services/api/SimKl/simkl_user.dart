import 'dart:async';

import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_store.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_user_prof.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';

/// The signed-in user's Simkl calls. Every request runs through [SimklClient]
/// (`UserSimklV2.sendAuthenticated`): no Bearer header is built here, a 401 means sign in again
/// (`SimklSessionExpired`).
class SimklUser {
  SimklUser({SimklClient? client, String? Function()? owner, DateTime Function()? now})
      : _client = client ?? SimklClient.instance,
        _owner = owner ?? (() => UserSimklV2.instance.username),
        _now = now ?? DateTime.now;

  final SimklClient _client;
  final String? Function() _owner;
  final DateTime Function() _now;

  /// How long the saved settings are read again instead of asked (Simkl asks not to poll them).
  static const Duration settingsSavedFor = Duration(minutes: 30);

  /// The answer of the last [getUserInfo], as Simkl sent it (what [settings] saves).
  Map<String, dynamic>? _lastSettings;

  /// `GET /users/settings`, always asked (the sign in reads the new account with it).
  Future<UserProfSimkl> getUserInfo() async {
    final data = await _client.getAuth('/users/settings');
    if (data is! Map<String, dynamic>) throw const FormatException('Simkl settings');
    _lastSettings = data;
    return UserProfSimkl.fromJson(data);
  }

  /// The signed-in account's settings: the copy saved less than [settingsSavedFor] ago in the
  /// app's database, else [getUserInfo], saved. [force] asks Simkl.
  Future<UserProfSimkl> settings({bool force = false}) async {
    final who = SimklStore.available ? _owner() : null;
    final key = who == null ? null : '${SimklStore.userPrefix(who)}settings';
    if (key != null && !force) {
      final saved = await SimklStore.readJson(key, maxAge: settingsSavedFor, now: _now());
      if (saved is Map<String, dynamic>) return UserProfSimkl.fromJson(saved);
    }
    _lastSettings = null;
    final info = await getUserInfo();
    final raw = _lastSettings;
    if (key != null && raw != null && _owner() == who) {
      unawaited(SimklStore.writeJson(key, raw, maxAge: settingsSavedFor, now: _now()));
    }
    return info;
  }

  Map<String, dynamic> _map(Object? data) =>
      data is Map<String, dynamic> ? data : <String, dynamic>{};

  /// `GET /sync/all-items/{type}`.
  Future<Map<String, dynamic>> syncAllItems({String type = 'anime'}) async =>
      _map(await _client.getAuth('/sync/all-items/$type'));

  /// `POST /sync/add-to-list`; [body] is `{"anime": [...], "shows": [...], "movies": [...]}`.
  Future<Map<String, dynamic>> addToList(Map<String, dynamic> body) async =>
      _map(await _client.postAuth('/sync/add-to-list', body));

  /// `POST /sync/remove-from-list`.
  Future<Map<String, dynamic>> removeFromList(Map<String, dynamic> body) async =>
      _map(await _client.postAuth('/sync/remove-from-list', body));

  /// `GET /sync/watchlist/{type}`.
  Future<Map<String, dynamic>> getWatchlist({String type = 'anime'}) async =>
      _map(await _client.getAuth('/sync/watchlist/$type'));

  /// `GET /sync/history/{type}`.
  Future<Map<String, dynamic>> getWatchHistory({String type = 'anime'}) async =>
      _map(await _client.getAuth('/sync/history/$type'));
}
