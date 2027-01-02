import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart' show AnilistListOptions;
import 'package:mywatchlist/services/api/Anilist/anilist_settings_service.dart'
    show AnilistStaffNameLanguage, AnilistTitleLanguage;
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/user/user_anilist_v2.dart';

/// What the app reads of the signed-in AniList account outside the settings page, from one
/// `Viewer` read ([AnilistViewer.selection]).
@immutable
class AnilistViewerData {
  /// The `Viewer` object as AniList sent it (the [AnilistViewer.selection] fields).
  final Map<String, dynamic> raw;

  const AnilistViewerData(this.raw);

  Map<String, dynamic> get _options => _map(raw['options']);

  static Map<String, dynamic> _map(Object? v) => v is Map<String, dynamic> ? v : const {};

  int? get id => (raw['id'] as num?)?.toInt();

  String get name => raw['name'] as String? ?? '';

  /// The large avatar, else the medium one.
  String? get avatar {
    final a = raw['avatar'];
    if (a is! Map) return null;
    for (final size in const ['large', 'medium']) {
      final url = a[size];
      if (url is String && url.isNotEmpty) return url;
    }
    return null;
  }

  int get unreadNotificationCount => (raw['unreadNotificationCount'] as num?)?.toInt() ?? 0;

  bool get displayAdultContent => _options['displayAdultContent'] == true;

  AnilistTitleLanguage get titleLanguage => AnilistTitleLanguage.parse(_options['titleLanguage']);

  AnilistStaffNameLanguage get staffNameLanguage =>
      AnilistStaffNameLanguage.parse(_options['staffNameLanguage']);

  bool get airingNotifications => _options['airingNotifications'] != false;

  /// Offset such as `-05:00`, empty when none is set.
  String get timezone => _options['timezone'] as String? ?? '';

  /// `mediaListOptions` as AniList sent it (null when it was not read).
  Map<String, dynamic>? get mediaListOptions {
    final m = raw['mediaListOptions'];
    return m is Map<String, dynamic> ? m : null;
  }

  /// The list options of the anime ([isAnime]) or manga list.
  AnilistListOptions listOptions({required bool isAnime}) =>
      AnilistListOptions.fromJson(mediaListOptions, isAnime: isAnime);
}

/// The one shared `Viewer` read of the AniList app: the bell's unread count, the adult
/// option, the viewer's id and name and the list options all come from the same request.
///
/// - Calls made while a read is on the way share it.
/// - The answer is kept for the session; each caller says how old it may be ([maxAge] for
///   the options, [unreadMaxAge] for the unread count, any age for the id and name).
/// - [invalidate] after a settings or list options change (`UpdateUser`,
///   `DeleteCustomList`); [clear] on sign-out and account switch ([SessionScopedCaches]).
class AnilistViewer {
  AnilistViewer({
    AnilistGraphql? client,
    DateTime Function()? clock,
    String? Function()? owner,
  })  : _client = client,
        _clock = clock ?? DateTime.now,
        _owner = owner ?? (() => UserAnilistV2.instance.username);

  /// The read every AniList page uses; tests replace it.
  static AnilistViewer instance = AnilistViewer().._register();

  static void _clearInstance() => instance.clear();

  void _register() => SessionScopedCaches.register(AccountType.anilist, _clearInstance);

  /// How old the options and list options may be by default.
  static const Duration maxAge = Duration(hours: 1);

  /// How old the unread count may be (the bell asks at most once a minute).
  static const Duration unreadMaxAge = Duration(minutes: 1);

  /// The fields of each list (`animeList`, `mangaList`) of `mediaListOptions`.
  static const String listFields =
      'advancedScoring advancedScoringEnabled customLists sectionOrder splitCompletedSectionByFormat';

  /// The `Viewer` fields read, once, for every caller.
  static const String selection = 'id name avatar { large medium } unreadNotificationCount '
      'options { titleLanguage staffNameLanguage displayAdultContent airingNotifications timezone } '
      'mediaListOptions { scoreFormat rowOrder animeList { $listFields } mangaList { $listFields } }';

  final AnilistGraphql? _client;
  final DateTime Function() _clock;
  final String? Function() _owner;
  AnilistGraphql get _gql => _client ?? AnilistGraphql.instance;

  AnilistViewerData? _data;
  DateTime? _at;
  String? _dataOwner;
  Future<AnilistViewerData>? _loading;

  /// Bumped by [clear] and [invalidate]: a read started before does not keep its answer.
  int _epoch = 0;

  /// Requests sent (tests).
  @visibleForTesting
  int requests = 0;

  /// The kept answer when it is at most [maxAge] old (any age when null) and belongs to the
  /// signed-in account; null otherwise. Sends nothing.
  AnilistViewerData? current({Duration? maxAge}) {
    final data = _data;
    final at = _at;
    if (data == null || at == null || _dataOwner != _owner()) return null;
    if (maxAge != null && _clock().difference(at) >= maxAge) return null;
    return data;
  }

  /// The viewer, from the kept answer when it is at most [maxAge] old (any age when null),
  /// else from one request shared by every caller waiting. [force] always reads.
  /// Throws like [AnilistGraphql.query].
  Future<AnilistViewerData> get({Duration? maxAge = AnilistViewer.maxAge, bool force = false}) {
    if (!force) {
      final kept = current(maxAge: maxAge);
      if (kept != null) return Future.value(kept);
    }
    final running = _loading;
    if (running != null) return running;
    final future = _loading = _read();
    future.whenComplete(() {
      if (identical(_loading, future)) _loading = null;
    }).ignore();
    return future;
  }

  Future<AnilistViewerData> _read() async {
    final epoch = _epoch;
    final owner = _owner();
    requests++;
    final data = await _gql.query('query { Viewer { $selection } }', auth: true);
    final viewer = data['Viewer'];
    if (viewer is! Map<String, dynamic>) throw const AnilistError(404, 'No viewer');
    final read = AnilistViewerData(viewer);
    if (epoch == _epoch) _keep(read, owner);
    return read;
  }

  void _keep(AnilistViewerData data, String? owner) {
    _data = data;
    _at = _clock();
    _dataOwner = owner;
  }

  /// Keeps [viewer], a `Viewer` object read with [selection] by another request (one that
  /// asked it alongside other fields).
  void put(Map<String, dynamic> viewer) {
    _epoch++;
    _keep(AnilistViewerData(viewer), _owner());
  }

  /// The unread count another read just saw (the inbox page, the read mark): the kept answer
  /// follows it, without a request.
  void noteUnread(int count) {
    final data = current();
    if (data == null) return;
    _data = AnilistViewerData({...data.raw, 'unreadNotificationCount': count});
  }

  /// The settings or list options changed: the next read asks AniList again.
  void invalidate() {
    _epoch++;
    _data = null;
    _at = null;
    // A read on the way may be of the previous account: the next caller asks again.
    _loading = null;
  }

  /// Forgets everything (sign-out, account switch).
  void clear() {
    invalidate();
    _dataOwner = null;
  }
}
