import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuAccountPrefs, KitsuRatingSystem;
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';

/// What the app reads of the signed-in Kitsu account, from one `currentAccount` read
/// ([KitsuViewer.selection]): the profile (id, name, slug, avatar, cover) and the display
/// settings (title language, rating system, adult filter).
@immutable
class KitsuViewerData {
  /// The `currentAccount` object as Kitsu sent it (the [KitsuViewer.selection] fields).
  final Map<String, dynamic> raw;

  const KitsuViewerData(this.raw);

  static Map<String, dynamic> _map(Object? v) => v is Map<String, dynamic> ? v : const {};

  static String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

  Map<String, dynamic> get _profile => _map(raw['profile']);

  static String? _url(Object? image) => _text(_map(_map(image)['original'])['url']);

  /// Kitsu id of the user (the profile id, the `userId` of JSON:API filters); null when Kitsu
  /// sent no profile.
  String? get id => _text('${_profile['id'] ?? ''}');

  String get name => _text(_profile['name']) ?? '';

  /// The user's address on kitsu.app (`/users/<slug>`); null when the account has none.
  String? get slug => _text(_profile['slug']);

  String? get avatarUrl => _url(_profile['avatarImage']);

  String? get coverUrl => _url(_profile['bannerImage']);

  /// `titleLanguagePreference` as Kitsu sent it (`CANONICAL`, `ROMANIZED`, `LOCALIZED`).
  String? get titleLanguagePreference => _text(raw['titleLanguagePreference']);

  KitsuRatingSystem? get ratingSystem => KitsuRatingSystem.parse(raw['ratingSystem']);

  /// The account hides adult titles (`sfwFilterPreference` is `SFW`).
  bool get sfwFilter => '${raw['sfwFilterPreference']}'.toUpperCase() == 'SFW';

  /// The display settings as the catalogue uses them.
  KitsuAccountPrefs get prefs => KitsuAccountPrefs.fromJson(raw);
}

/// The one shared account read of the Kitsu app: the user's id (every library filter), name,
/// avatar, cover and display settings come from the same request.
///
/// - Calls made while a read is on the way share it.
/// - The answer is kept for the session and on the device ([KitsuDiskCache], key scoped by the
///   signed-in username): a restart reads no account while it is younger than the age asked.
///   Each caller says how old it may be ([maxAge] for the settings, any age for the id).
/// - [invalidate] after a settings change; [clear] on account switch ([SessionScopedCaches],
///   the device copy stays) and on sign-out (`UserKitsuV2.clear`, with the device rows).
class KitsuViewer {
  KitsuViewer({
    KitsuGraphql? graphql,
    KitsuDiskCache? disk,
    DateTime Function()? clock,
    String? Function()? owner,
  })  : _graphql = graphql,
        _disk = disk,
        _clock = clock ?? DateTime.now,
        _owner = owner ?? (() => UserKitsuV2.instance.username);

  /// The read every Kitsu page uses; tests replace it.
  static KitsuViewer instance = KitsuViewer().._register();

  static void _clearInstance() => instance.clear();

  void _register() => SessionScopedCaches.register(AccountType.kitsu, _clearInstance);

  /// How old the settings may be by default.
  static const Duration maxAge = Duration(hours: 1);

  /// How long the device copy is kept as the answer of [id] (any age) and of [get].
  static const Duration diskAge = Duration(days: 7);

  static const String _image = 'original { url }';

  /// The `currentAccount` fields read, once, for every caller.
  static const String selection = 'id titleLanguagePreference ratingSystem sfwFilterPreference '
      'profile { id name slug avatarImage { $_image } bannerImage { $_image } }';

  static const String document = 'query Viewer { currentAccount { $selection } }';

  final KitsuGraphql? _graphql;
  final KitsuDiskCache? _disk;
  final DateTime Function() _clock;
  final String? Function() _owner;
  KitsuGraphql get _gql => _graphql ?? KitsuGraphql.instance;
  KitsuDiskCache get _store => _disk ?? KitsuDiskCache.instance;

  KitsuViewerData? _data;
  DateTime? _at;
  String? _dataOwner;
  Future<KitsuViewerData>? _loading;

  /// Bumped by [clear] and [invalidate]: a read started before does not keep its answer.
  int _epoch = 0;

  /// Requests sent (tests).
  @visibleForTesting
  int requests = 0;

  String get _key => 'viewer:${_owner() ?? ''}';

  /// The kept answer when it is at most [maxAge] old (any age when null) and belongs to the
  /// signed-in account; null otherwise. Sends nothing.
  KitsuViewerData? current({Duration? maxAge}) {
    final data = _data;
    final at = _at;
    if (data == null || at == null || _dataOwner != _owner()) return null;
    if (maxAge != null && _clock().difference(at) >= maxAge) return null;
    return data;
  }

  /// The account, from the kept answer when it is at most [maxAge] old (any age when null),
  /// else from the device copy of that age, else from one request shared by every caller
  /// waiting. [force] always reads Kitsu. Throws [KitsuSessionExpired] signed out, else like
  /// [KitsuGraphql.execute].
  Future<KitsuViewerData> get({Duration? maxAge = KitsuViewer.maxAge, bool force = false}) {
    if (!force) {
      final kept = current(maxAge: maxAge);
      if (kept != null) return Future.value(kept);
    }
    return _loading ??= _read(maxAge: maxAge, force: force).whenComplete(() => _loading = null);
  }

  /// Kitsu id of the signed-in user (any age: it never changes for an account).
  Future<String> id() async {
    final id = (await get(maxAge: null)).id;
    if (id == null) throw const KitsuSessionExpired();
    return id;
  }

  Future<KitsuViewerData> _read({required Duration? maxAge, required bool force}) async {
    final epoch = _epoch;
    final owner = _owner();
    final key = _key;
    if (!force) {
      final hit = await _store.read(key, maxAge: maxAge ?? diskAge);
      final json = hit?.json;
      if (hit != null && json is Map<String, dynamic>) {
        final data = KitsuViewerData(json);
        if (epoch == _epoch) _keep(data, owner, hit.at);
        return data;
      }
    }
    final since = KitsuDiskCache.epoch;
    requests++;
    final response = await _gql.execute(document, auth: true);
    final node = response.data['currentAccount'];
    if (node is! Map<String, dynamic>) throw const KitsuSessionExpired();
    final data = KitsuViewerData(node);
    if (epoch == _epoch) {
      final at = _clock();
      _keep(data, owner, at);
      unawaited(_store.write(key, node, maxAge: diskAge, at: at, since: since));
    }
    return data;
  }

  void _keep(KitsuViewerData data, String? owner, DateTime at) {
    _data = data;
    _at = at;
    _dataOwner = owner;
  }

  /// Keeps [account], a `currentAccount` object read with [selection] by another request (one
  /// that asked it alongside other fields).
  void put(Map<String, dynamic> account) {
    _epoch++;
    final at = _clock();
    _keep(KitsuViewerData(account), _owner(), at);
    unawaited(_store.write(_key, account, maxAge: diskAge, at: at));
  }

  /// The settings changed: the next read asks Kitsu again.
  void invalidate() {
    _epoch++;
    _data = null;
    _at = null;
    unawaited(_store.available ? _store.forget(_key) : Future.value());
  }

  /// Forgets the memory copy (account switch, sign-out). The device copy is the disk cache's:
  /// kept on a switch, wiped with every Kitsu row on sign-out.
  void clear() {
    _epoch++;
    _data = null;
    _at = null;
    _dataOwner = null;
  }
}
