import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/main.dart' show appNavigatorKey;
import 'package:mywatchlist/ui/features/library/views/anilist/anilist_notifications_page.dart' show openAnilistNotifications;
import 'package:mywatchlist/ui/features/social/views/mal_web/notifications_screen.dart' show openMalHubPayload;
import 'package:mywatchlist/data/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/data/services/api/Anilist/anilist_notifications_service.dart';
import 'package:mywatchlist/data/services/api/Kitsu/kitsu_library.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart' show Anime;
import 'package:mywatchlist/data/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/data/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/data/services/api/SimKl/simkl_cdn.dart';
import 'package:mywatchlist/data/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/data/cache/session_memo.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/data/services/user/user_mal_v2.dart';
import 'package:mywatchlist/ui/features/social/widgets/anilist/notifications/anilist_notification_tile.dart'
    show describeAnilistNotification;
import 'package:mywatchlist/ui/features/calendar/widgets/airing_schedule.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mywatchlist/data/services/notifications/mal_hub_poller.dart';
import 'package:mywatchlist/data/services/notifications/notification_backend.dart';
import 'package:mywatchlist/data/services/notifications/notification_models.dart';
import 'package:mywatchlist/data/services/notifications/notification_planner.dart';
import 'package:mywatchlist/data/services/notifications/simkl_release_planner.dart';

export 'package:mywatchlist/data/services/notifications/notification_backend.dart' show NotificationPermissions;
export 'package:mywatchlist/data/services/notifications/notification_models.dart';

/// Loads the airing anime of the user's lists (watching and plan to watch).
typedef CandidateLoader = Future<List<AiringCandidate>> Function();

/// Downloads a cover and returns its local path, or null.
typedef CoverFetcher = Future<String?> Function(String url, int malId);

/// Airing times, loaded on demand.
/// Deletes the stored covers of every anime not in [keep] (MAL ids).
typedef CoverPruner = Future<void> Function(Set<int> keep);

/// Airing times of the season plus the next real episode of [malIds] (the user's
/// candidates) that the season does not list.
typedef EpisodeSource = Future<List<AiringEpisode>> Function(List<int> malIds);

/// The Simkl show episodes and movie releases to notify when [feed] is Simkl (empty
/// otherwise, or when Simkl does not answer).
typedef SimklReleaseLoader = Future<List<PlannedNotification>> Function(
    AccountType feed, NotificationPreferences prefs, DateTime now);

/// What the last scheduling run did, for the settings page.
@immutable
class NotificationSummary {
  const NotificationSummary({
    this.running = false,
    this.scheduled = 0,
    this.next,
    this.updatedAt,
    this.failed = false,
    this.needsMal = false,
  });

  final bool running;

  /// Notifications handed to Android by the last run.
  final int scheduled;

  /// The earliest scheduled notification.
  final DateTime? next;
  final DateTime? updatedAt;

  /// The last run could not read the lists or the schedule (the previous alarms stay).
  final bool failed;

  /// No connected account feeds the reminders (MyAnimeList is the fallback and is not
  /// connected either): the lists the notifications read are not available.
  final bool needsMal;

  NotificationSummary copyWith({bool? running}) => NotificationSummary(
        running: running ?? this.running,
        scheduled: scheduled,
        next: next,
        updatedAt: updatedAt,
        failed: failed,
        needsMal: needsMal,
      );

  @override
  bool operator ==(Object other) =>
      other is NotificationSummary &&
      other.running == running &&
      other.scheduled == scheduled &&
      other.next == next &&
      other.updatedAt == updatedAt &&
      other.failed == failed &&
      other.needsMal == needsMal;

  @override
  int get hashCode => Object.hash(running, scheduled, next, updatedAt, failed, needsMal);
}

/// Airing notifications: which episodes of the watching and plan-to-watch lists to remind,
/// scheduled with the system alarm so they fire while the app is closed.
///
/// The plugin keeps and restores the alarms itself (boot and app update receivers in the
/// manifest); the app refreshes them at most once a day when it starts, and right away when
/// the notification preferences change.
class NotificationService {
  NotificationService({
    NotificationBackend? backend,
    CandidateLoader? loadCandidates,
    EpisodeSource? loadEpisodes,
    SimklReleaseLoader? loadSimklReleases,
    CoverFetcher? fetchCover,
    CoverPruner? pruneCovers,
    NotificationTexts? texts,
    NotificationPreferences Function()? readPrefs,
    DateTime Function()? clock,
    Listenable? trackerChanges,
    AccountType Function()? readFeedTracker,
    bool Function(AccountType tracker)? isSignedIn,
    Listenable? listChanges,
    Map<int, String> Function(AccountType tracker)? readListStatuses,
    this.refreshEvery = const Duration(days: 1),
    this.debounce = const Duration(seconds: 2),
    this.pollMalHub = false,
    void Function(String payload)? openHubPayload,
    void Function(String payload)? openAnilistPayload,
  })  : _backend = backend ?? PluginNotificationBackend(),
        _loadCandidates = loadCandidates ?? _loadMalCandidates,
        _loadEpisodes = loadEpisodes ?? _loadScheduleEpisodes,
        _loadSimklReleases = loadSimklReleases ?? _simklReleases,
        _fetchCover = fetchCover ?? _downloadCover,
        _pruneCovers = pruneCovers ?? _deleteCoversExcept,
        _texts = texts ?? const _SNotificationTexts(),
        _readPrefs = readPrefs ?? (() => Preferences.current.notifications),
        _clock = clock ?? DateTime.now,
        _trackerChanges = trackerChanges,
        _readFeedTracker = readFeedTracker ?? _userFeedTracker,
        _isSignedIn = isSignedIn ?? UserManager.instance.isAuthenticated,
        _listChanges = listChanges,
        _readListStatuses = readListStatuses ?? _cachedStatuses,
        _openHubPayload = openHubPayload ?? openMalHubPayload,
        _openAnilistPayload = openAnilistPayload ?? openAnilistInboxPayload;

  /// The app's service; it also polls MAL's notification hub ([MalHubPoller]).
  static NotificationService instance = NotificationService(pollMalHub: true);

  /// Start [MalHubPoller.instance] from [init] (the app's instance only, not tests').
  final bool pollMalHub;

  /// Opens a tapped MAL hub notification (`malhub:` payloads, see [MalHubPayload]); the
  /// other payloads, private messages included, go to [onOpen].
  final void Function(String payload) _openHubPayload;

  /// Opens a tapped AniList notification ([AnilistBackgroundNotifier.payload]): the inbox.
  final void Function(String payload) _openAnilistPayload;

  /// Last scheduling run (shared pref, milliseconds since epoch).
  static const String lastRunKey = 'notifications_last_run_v1';

  /// The account whose lists the last run planned from (shared pref, the tracker's name).
  static const String feedKey = 'notifications_feed_tracker_v1';

  /// Pause between a preference change and the reschedule it triggers.
  final Duration debounce;

  /// Minimum time between two automatic runs.
  final Duration refreshEvery;

  final NotificationBackend _backend;
  final CandidateLoader _loadCandidates;
  final EpisodeSource _loadEpisodes;
  final SimklReleaseLoader _loadSimklReleases;
  final CoverFetcher _fetchCover;
  final CoverPruner _pruneCovers;
  final NotificationTexts _texts;
  final NotificationPreferences Function() _readPrefs;
  final DateTime Function() _clock;
  final Listenable? _trackerChanges;
  final AccountType Function() _readFeedTracker;
  final bool Function(AccountType tracker) _isSignedIn;
  final Listenable? _listChanges;
  final Map<int, String> Function(AccountType tracker) _readListStatuses;

  final ValueNotifier<NotificationSummary> summary =
      ValueNotifier(const NotificationSummary());

  /// Opens a tapped notification (set by the app once its navigator exists).
  void Function(String payload)? onOpen;

  bool _initialized = false;
  String? _launchPayload;
  String? _pendingTap;
  Future<void>? _running;
  bool _runAgain = false;
  bool _runAgainForced = false;
  Timer? _debounceTimer;
  StreamSubscription<AppPreferences>? _prefsSub;
  Listenable? _boundTrackers;
  AccountType? _lastFeedTracker;
  bool? _lastFeedSignedIn;
  Listenable? _boundList;
  String? _listFingerprint;

  bool get isInitialized => _initialized;

  /// True where scheduled notifications exist (Android).
  bool get isSupported => _backend.isSupported;

  /// Called once by `main` before `runApp`. Must stay cheap and must never throw: a
  /// notification failure cannot block the app start.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    bindTracker(_trackerChanges ?? UserManager.instance);
    bindList(_listChanges ?? ListStatusCache.instance);
    try {
      await _backend.init(_handleTap);
      final launch = await _backend.launchPayload();
      if (MalHubPayload.isHub(launch) || AnilistBackgroundNotifier.isPayload(launch)) {
        // Not a route of the home shell: opened once the navigator exists (flushPendingTap).
        _pendingTap = launch;
      } else {
        _launchPayload = launch;
      }
    } catch (e) {
      debugPrint('Notifications init: $e');
    }
    if (pollMalHub) unawaited(MalHubPoller.instance.start());
  }

  /// The payload of the notification that launched the app, once: a Phoenix restart or a
  /// rebuilt root must not open it a second time.
  String? takeLaunchPayload() {
    final payload = _launchPayload;
    _launchPayload = null;
    return payload;
  }

  /// A MAL hub payload opened by [_openHubPayload]; a private message's payload (thread,
  /// inbox) is an app route instead and goes to [onOpen] (`AppRoutes.openFromNotification`).
  static bool _isHubOnly(String payload) =>
      MalHubPayload.isHub(payload) && MalHubPayload.messageLink(payload) == null;

  /// A payload this service opens itself (MAL hub, AniList inbox), not an app route.
  static bool _isOwn(String payload) =>
      _isHubOnly(payload) || AnilistBackgroundNotifier.isPayload(payload);

  void _openOwn(String payload) {
    if (AnilistBackgroundNotifier.isPayload(payload)) {
      _openAnilistPayload(payload);
    } else {
      _openHubPayload(payload);
    }
  }

  void _handleTap(String? payload) {
    if (payload == null || payload.isEmpty) return;
    if (_isOwn(payload)) {
      if (onOpen == null) {
        _pendingTap = payload;
      } else {
        _openOwn(payload);
      }
      return;
    }
    final open = onOpen;
    if (open == null) {
      _pendingTap = payload;
      return;
    }
    open(payload);
  }

  /// Delivers a tap that arrived before [onOpen] was set.
  void flushPendingTap() {
    final payload = _pendingTap;
    final open = onOpen;
    if (payload == null || open == null) return;
    _pendingTap = null;
    if (_isOwn(payload)) {
      _openOwn(payload);
      return;
    }
    open(payload);
  }

  /// Follows the preference store: any change of the notification group reschedules
  /// (debounced) or cancels everything when turned off.
  void bindPreferences(Stream<AppPreferences> changes) {
    _prefsSub?.cancel();
    AppPreferences? last;
    _prefsSub = changes.listen((state) {
      final before = last?.notifications;
      last = state;
      if (before == null || before == state.notifications) return;
      requestReschedule();
    });
  }

  /// Follows the active tracker: when the account that feeds the reminders changes (the user
  /// switches tracker, or connects / disconnects the one in use), the lists of the new account
  /// replace the old ones (debounced forced run). [source] notifies on every account change;
  /// `UserManager`, which `AccountBloc` keeps in step with the selected account, in the app.
  void bindTracker(Listenable source) {
    _boundTrackers?.removeListener(_onTrackerChanged);
    _boundTrackers = source;
    _lastFeedTracker = _readFeedTracker();
    _lastFeedSignedIn = _isSignedIn(_lastFeedTracker!);
    source.addListener(_onTrackerChanged);
  }

  void _onTrackerChanged() {
    final feed = _readFeedTracker();
    final signedIn = _isSignedIn(feed);
    final wasSignedIn = _lastFeedSignedIn;
    _lastFeedSignedIn = signedIn;
    if (feed == _lastFeedTracker) {
      // Signed out of the account the alarms came from: they must not fire any more.
      if (wasSignedIn == true && !signedIn && _readPrefs().enabled) requestReschedule();
      return;
    }
    _lastFeedTracker = feed;
    if (!_readPrefs().enabled) return;
    unawaited(_rescheduleIfFeedDiffers(feed));
  }

  /// Follows the user's list (the shared status cache, written by every list load and
  /// edit): an anime that enters or leaves the watching / plan-to-watch lists (added,
  /// dropped, completed, removed, another account) gets its alarms planned or cancelled at
  /// once, not at the next daily refresh. Score and progress changes do not count.
  void bindList(Listenable source) {
    _boundList?.removeListener(_onListChanged);
    _boundList = source;
    _listFingerprint = _fingerprint();
    source.addListener(_onListChanged);
  }

  /// The anime of the lists that can be notified (watching, plan to watch), in a stable
  /// order; the cache stores every tracker's statuses with MAL's names.
  String _fingerprint() {
    final statuses = _readListStatuses(_readFeedTracker());
    final ids = [
      for (final e in statuses.entries)
        if (e.value == 'watching' || e.value == 'plan_to_watch') e.key,
    ]..sort();
    return [for (final id in ids) '$id:${statuses[id]}'].join(',');
  }

  void _onListChanged() {
    final next = _fingerprint();
    final previous = _listFingerprint;
    _listFingerprint = next;
    // The first load of the cache is not a change: the startup refresh covers it.
    if (previous == null || previous.isEmpty || previous == next) return;
    if (!_readPrefs().enabled) return;
    requestReschedule();
  }

  static Map<int, String> _cachedStatuses(AccountType tracker) =>
      ListStatusCache.instance.statusesOf(tracker: tracker);

  /// The alarms in place were planned from another account than [feed]. Startup loads the
  /// saved tracker after `init`, which looks like a switch: the account of the last run
  /// tells the two apart, and a never-run schedule is left to the startup refresh.
  Future<void> _rescheduleIfFeedDiffers(AccountType feed) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(feedKey);
      if (saved == null || saved == feed.name) return;
    } catch (_) {
      // Unreadable store: reschedule, a spare run is harmless.
    }
    requestReschedule();
  }

  /// Schedules a forced run shortly, merging bursts of changes.
  void requestReschedule() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () => scheduleAll(force: true));
  }

  /// Startup refresh: runs when notifications are on and the last run is old enough.
  Future<void> refreshIfDue() => scheduleAll();

  Future<NotificationPermissions> permissions() async {
    try {
      return await _backend.permissions();
    } catch (e) {
      debugPrint('Notifications permissions: $e');
      return const NotificationPermissions();
    }
  }

  /// Asks Android for the permissions (the system dialog / settings screen).
  Future<NotificationPermissions> requestPermissions() async {
    try {
      return await _backend.requestPermissions();
    } catch (e) {
      debugPrint('Notifications request: $e');
      return const NotificationPermissions();
    }
  }

  /// Cancels everything and schedules again from the current lists and schedule.
  /// [force] skips the once-a-day limit. Calls made while a run is going share it and queue
  /// one more run, so the last preference change always wins. Never throws.
  Future<void> scheduleAll({bool force = false}) {
    final running = _running;
    if (running != null) {
      _runAgain = true;
      _runAgainForced = _runAgainForced || force;
      return running;
    }
    return _running = _run(force).whenComplete(() {
      _running = null;
      if (_runAgain) {
        final forced = _runAgainForced;
        _runAgain = false;
        _runAgainForced = false;
        scheduleAll(force: forced);
      }
    });
  }

  Future<void> _run(bool force) async {
    if (!isSupported) return;
    try {
      final prefs = _readPrefs();
      if (!prefs.enabled) {
        await _backend.cancelAll();
        unawaited(_prune(const {}));
        summary.value = const NotificationSummary();
        return;
      }
      final now = _clock();
      if (!force && !await _isDue(now)) {
        if (summary.value.updatedAt == null) await _refreshPending();
        return;
      }
      summary.value = summary.value.copyWith(running: true);
      final allowed = await _backend.permissions();
      if (!allowed.notifications) {
        summary.value = const NotificationSummary();
        return;
      }

      final List<AiringCandidate> candidates;
      final List<AiringEpisode> episodes;
      final feed = _readFeedTracker();
      try {
        candidates = await _loadCandidates();
        episodes = await _loadEpisodes([
          for (final c in candidates)
            if ((c.status == 'watching' || c.status == 'plan_to_watch') &&
                c.airingStatus != 'finished_airing')
              c.malId,
        ]);
      } on _NeedsMal {
        // No account to read the lists from (signed out): the alarms planned from the old
        // lists must not keep firing.
        await _backend.cancelAll();
        unawaited(_prune(const {}));
        summary.value = const NotificationSummary(needsMal: true);
        return;
      } catch (e) {
        debugPrint('Notifications: lists unavailable ($e)');
        summary.value = NotificationSummary(
          scheduled: summary.value.scheduled,
          next: summary.value.next,
          updatedAt: summary.value.updatedAt,
          failed: true,
        );
        return;
      }

      // Simkl's shows and movies come from Simkl's own calendars, next to the anime.
      var simkl = const <PlannedNotification>[];
      try {
        simkl = await _loadSimklReleases(feed, prefs, now);
      } catch (e) {
        debugPrint('Notifications: Simkl shows and movies unavailable ($e)');
      }
      final all = [
        ...NotificationPlanner.plan(
          candidates: candidates,
          schedule: episodes,
          prefs: prefs,
          texts: _texts,
          now: now,
        ),
        ...simkl,
      ]..sort((a, b) => a.at.compareTo(b.at));
      final planned = all.length > NotificationPlanner.maxNotifications
          ? all.sublist(0, NotificationPlanner.maxNotifications)
          : all;
      final covers = await _covers(planned);
      await _backend.cancelAll();
      var count = 0;
      for (final n in planned) {
        try {
          await _backend.schedule(n, _lookOf(n, covers[n.coverId], prefs.largeImage));
          count++;
        } catch (e) {
          debugPrint('Notifications: could not schedule ${n.id} ($e)');
        }
      }
      await _saveLastRun(now, feed);
      unawaited(_prune({for (final n in planned) if (n.coverId != null) n.coverId!}));
      summary.value = NotificationSummary(
        scheduled: count,
        next: planned.isEmpty ? null : planned.first.at,
        updatedAt: now,
      );
    } catch (e) {
      debugPrint('Notifications: $e');
      summary.value = summary.value.copyWith(running: false);
    }
  }

  /// Keeps only the covers of the planned anime: a cover is stored for each notified anime,
  /// and one that left the lists must not stay on the phone. Never throws.
  Future<void> _prune(Set<int> keep) async {
    try {
      await _pruneCovers(keep);
    } catch (e) {
      debugPrint('Notifications: covers not pruned ($e)');
    }
  }

  Future<void> _refreshPending() async {
    try {
      summary.value = NotificationSummary(scheduled: await _backend.pendingCount());
    } catch (_) {}
  }

  Future<bool> _isDue(DateTime now) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt(lastRunKey);
      if (last == null) return true;
      return now.difference(DateTime.fromMillisecondsSinceEpoch(last)) >= refreshEvery;
    } catch (_) {
      return true;
    }
  }

  Future<void> _saveLastRun(DateTime now, AccountType feed) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(lastRunKey, now.millisecondsSinceEpoch);
      await prefs.setString(feedKey, feed.name);
    } catch (_) {}
  }

  NotificationLook _lookOf(PlannedNotification n, String? cover, bool bigPicture) {
    final watching = n.kind == NotificationKind.watching;
    return NotificationLook(
      channelName: watching ? _texts.watchingChannel : _texts.planToWatchChannel,
      channelDescription:
          watching ? _texts.watchingChannelDescription : _texts.planToWatchChannelDescription,
      imagePath: cover,
      bigPicture: bigPicture,
    );
  }

  /// Covers of the planned anime, four downloads at a time; an anime without a cover just
  /// gets a plain notification.
  Future<Map<int?, String?>> _covers(List<PlannedNotification> planned) async {
    final urls = <int, String>{};
    for (final n in planned) {
      final id = n.coverId;
      if (id != null && n.imageUrl != null && n.imageUrl!.isNotEmpty) urls[id] = n.imageUrl!;
    }
    final result = <int?, String?>{};
    final queue = urls.entries.toList();
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final entry = queue.removeLast();
        try {
          result[entry.key] = await _fetchCover(entry.value, entry.key);
        } catch (_) {}
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) worker()]);
    return result;
  }

  /// Removes every scheduled notification and schedules them again.
  Future<void> clearAndReschedule() => scheduleAll(force: true);

  /// Shows a notification in two seconds (the settings "test" button). [candidate] is the
  /// anime it opens; the default is a well known series so the tap can be checked anywhere.
  Future<bool> sendTest({AiringCandidate? candidate, Duration delay = const Duration(seconds: 2)}) async {
    if (!isSupported) return false;
    try {
      final allowed = await _backend.permissions();
      if (!allowed.notifications) return false;
      final anime = candidate ?? _sampleCandidate;
      final prefs = _readPrefs();
      final at = _clock().toUtc().add(delay);
      final n = PlannedNotification(
        id: testId,
        kind: NotificationKind.watching,
        at: at,
        title: _texts.episodeTitle(anime.title, 1),
        body: _texts.testBody,
        payload: animePayload(anime.malId),
        malId: anime.malId,
        episode: 1,
        imageUrl: anime.imageUrl,
      );
      String? cover;
      if (anime.imageUrl != null) {
        cover = await _fetchCover(anime.imageUrl!, anime.malId).catchError((_) => null);
      }
      await _backend.schedule(n, _lookOf(n, cover, prefs.largeImage));
      return true;
    } catch (e) {
      debugPrint('Notifications test: $e');
      return false;
    }
  }

  /// Id of the test notification (a real one is `malId * 8 + slot`, never 1).
  static const int testId = 1;

  static const AiringCandidate _sampleCandidate = AiringCandidate(
    malId: 21,
    title: 'One Piece',
    status: 'watching',
    imageUrl: 'https://cdn.myanimelist.net/images/anime/1244/138851l.jpg',
  );

  /// Cancels all scheduled notifications and resets the summary.
  Future<void> cancelAll() async {
    _debounceTimer?.cancel();
    await _backend.cancelAll();
    summary.value = const NotificationSummary();
  }

  void dispose() {
    _debounceTimer?.cancel();
    _prefsSub?.cancel();
    _boundTrackers?.removeListener(_onTrackerChanged);
    _boundTrackers = null;
    _boundList?.removeListener(_onListChanged);
    _boundList = null;
  }

  // ---- defaults ----

  static Future<List<AiringEpisode>> _loadScheduleEpisodes(List<int> malIds) async {
    await AiringSchedule.instance.cover(malIds);
    return AiringSchedule.instance.allEpisodes;
  }

  /// Whose lists feed the notifications: the active tracker when it is AniList, Kitsu or
  /// Simkl and connected, else MyAnimeList.
  static AccountType candidateTracker(
      AccountType active, bool Function(AccountType tracker) isAuthenticated) {
    switch (active) {
      case AccountType.anilist:
      case AccountType.kitsu:
      case AccountType.simkl:
        return isAuthenticated(active) ? active : AccountType.myanimelist;
      case AccountType.myanimelist:
      case AccountType.none:
        return AccountType.myanimelist;
    }
  }

  static AccountType _userFeedTracker() =>
      candidateTracker(UserManager.instance.currentTracker, UserManager.instance.isAuthenticated);

  /// Trackers whose lists feed the reminders (#351): every connected one whose switch is on.
  @visibleForTesting
  static List<AccountType> feedingTrackers(
          bool Function(AccountType tracker) isAuthenticated, NotificationPreferences prefs) =>
      [
        for (final t in const [AccountType.myanimelist, AccountType.anilist, AccountType.kitsu, AccountType.simkl])
          if (isAuthenticated(t) && prefs.airingFrom(t.name)) t,
      ];

  /// One reminder per anime across the trackers: a title on several lists keeps its Watching
  /// entry (it notifies new episodes), else the first one read.
  @visibleForTesting
  static List<AiringCandidate> mergeCandidates(Iterable<List<AiringCandidate>> lists) {
    final byId = <int, AiringCandidate>{};
    for (final list in lists) {
      for (final c in list) {
        final seen = byId[c.malId];
        if (seen == null || (seen.status != 'watching' && c.status == 'watching')) byId[c.malId] = c;
      }
    }
    return byId.values.toList();
  }

  /// The watching and plan-to-watch lists of every connected tracker whose reminders are on
  /// (owner rule: notifications come from every connected tracker, each with its own switch).
  /// AniList, Kitsu and Simkl map their entries to MAL ids (the schedule is keyed by them). A
  /// tracker that fails is skipped; with none connected (or all off) the alarms are cleared.
  /// The watching and plan-to-watch titles of [tracker]'s lists, keyed by MAL id (also the
  /// home screen widgets' source, #501).
  static Future<List<AiringCandidate>> listCandidates(AccountType tracker) => switch (tracker) {
        AccountType.anilist => AnilistListService.instance.airingCandidates(),
        AccountType.kitsu => KitsuLibrary.instance.airingCandidates(),
        AccountType.simkl => SimklListService.instance.airingCandidates(),
        _ => _malCandidates(),
      };

  static Future<List<AiringCandidate>> _loadMalCandidates() async {
    final trackers = feedingTrackers(UserManager.instance.isAuthenticated, Preferences.notifications);
    if (trackers.isEmpty) throw const _NeedsMal();
    Future<List<AiringCandidate>> of(AccountType t) async {
      try {
        return await listCandidates(t);
      } catch (e) {
        debugPrint('Notifications: $t lists unavailable ($e)');
        if (trackers.length == 1) rethrow;
        return const <AiringCandidate>[];
      }
    }

    return mergeCandidates(await Future.wait(trackers.map(of)));
  }

  /// MAL's Watching and Plan to Watch lists, kept for the session: the notifications and the
  /// home widgets share one read, and a list change only asks MAL again when a title is new.
  static final SessionMemo<MalAiringLists> _malMemo =
      SessionMemo(keepFor: const Duration(minutes: 30), maxEntries: 2);

  static Future<List<AiringCandidate>> _malCandidates() async {
    final cache = ListStatusCache.instance;
    await cache.ensureLoaded();
    final key = UserMalV2.instance.username ?? '';
    final kept = await _malMemo.get(key, _fetchMalLists);
    if (followListCache(kept, cache.statusesOf(), ignore: _notOnMal) case final known?) {
      return known;
    }
    final fresh = await _malMemo.get(key, _fetchMalLists, force: true);
    final statuses = cache.statusesOf();
    // Ids the cache still calls Watching / Plan to Watch after a fresh read are stale there:
    // they must not make every later refresh ask MAL again.
    _notOnMal
      ..clear()
      ..addAll(missingFrom(fresh, statuses));
    return followListCache(fresh, statuses, ignore: _notOnMal) ?? fresh.candidates;
  }

  static final Set<int> _notOnMal = {};

  static const _followed = {'watching', 'plan_to_watch'};

  /// Watching / Plan to Watch ids of [statuses] that [kept]'s lists do not hold.
  @visibleForTesting
  static Iterable<int> missingFrom(MalAiringLists kept, Map<int, String> statuses) => [
        for (final e in statuses.entries)
          if (_followed.contains(e.value) && !kept.listed.contains(e.key)) e.key,
      ];

  /// [kept] with the statuses the app knows now ([statuses], id to MAL status): a title moved
  /// out of Watching / Plan to Watch is left out, a move between the two is followed. Null when
  /// a Watching or Plan to Watch title is missing from [kept]'s lists: MAL must be asked again.
  @visibleForTesting
  static List<AiringCandidate>? followListCache(MalAiringLists kept, Map<int, String> statuses,
      {Set<int> ignore = const {}}) {
    if (missingFrom(kept, statuses).any((id) => !ignore.contains(id))) return null;
    return [
      for (final c in kept.candidates)
        if (statuses[c.malId] case final s?)
          if (_followed.contains(s)) c.withStatus(s) else ...const <AiringCandidate>[]
        else
          c,
    ];
  }

  static Future<MalAiringLists> _fetchMalLists() async {
    const fields = ['status', 'num_episodes', 'broadcast', 'main_picture'];
    final api = MalApi();
    // Every page: a Plan to Watch list can hold more than MAL's 1000 rows per page.
    Future<List<Anime>> all(AnimeListStatus status) async {
      final rows = <Anime>[];
      for (var offset = 0;; offset += 1000) {
        final page =
            await api.getUserAnimeListResult(status: status, limit: 1000, offset: offset, fields: fields);
        rows.addAll(page.data);
        if (!page.hasNextPage || page.data.length < 1000) return rows;
      }
    }

    final lists = await Future.wait([all(AnimeListStatus.watching), all(AnimeListStatus.planToWatch)]);
    return (
      listed: {for (final list in lists) for (final a in list) a.id},
      candidates: [
        for (var i = 0; i < lists.length; i++)
          for (final a in lists[i])
            if (a.status != 'finished_airing')
              AiringCandidate(
                malId: a.id,
                title: a.title,
                status: i == 0 ? 'watching' : 'plan_to_watch',
                imageUrl: a.imageUrl.isEmpty ? null : a.imageUrl,
                numEpisodes: a.numEpisodes,
                airingStatus: a.status,
                broadcastDay: a.broadcast?.dayOfTheWeek,
                broadcastTime: a.broadcast?.startTime,
              ),
      ],
    );
  }

  /// Simkl's Watching and Plan to watch shows on Simkl's TV calendar, and its Plan to watch
  /// movies on the release calendar, when Simkl is connected and its reminders are on (#351:
  /// whichever account is active).
  static Future<List<PlannedNotification>> _simklReleases(
      AccountType feed, NotificationPreferences prefs, DateTime now) async {
    if (!UserManager.instance.isAuthenticated(AccountType.simkl) || !prefs.airingFrom(AccountType.simkl.name)) {
      return const [];
    }
    Future<List<T>> orEmpty<T>(Future<List<T>> f) async {
      try {
        return await f;
      } catch (_) {
        return <T>[];
      }
    }
    final (shows, showCalendar, movies, movieCalendar) = await (
      orEmpty(SimklListService.of(SimklKind.tv).entries()),
      orEmpty(SimklCdn.instance.calendar(kind: SimklKind.tv)),
      orEmpty(SimklListService.of(SimklKind.movie).entries()),
      orEmpty(SimklCdn.instance.calendar(kind: SimklKind.movie)),
    ).wait;
    return SimklReleasePlanner.plan(
      shows: shows,
      showCalendar: showCalendar,
      movies: movies,
      movieCalendar: movieCalendar,
      prefs: prefs,
      texts: SimklReleaseTexts(
        episodeTitle: (title, code) => S.current.Skn_Episode_Title(title, code),
        movieTitle: (title) => S.current.Skn_Movie_Title(title),
        watchingBody: S.current.Notif_Body_Watching,
        planShowBody: S.current.Skn_Body_Plan_Show,
        planMovieBody: S.current.Skn_Body_Plan_Movie,
      ),
      now: now,
    );
  }

  static Future<Directory> _coverDir() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/notification_covers');

  /// Deletes the covers of the anime not in [keep], and the folder the older versions kept
  /// in the cache.
  static Future<void> _deleteCoversExcept(Set<int> keep) async {
    final dir = await _coverDir();
    if (await dir.exists()) {
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        final id = int.tryParse(name.split('.').first);
        if (id == null || !keep.contains(id)) await entity.delete();
      }
    }
    final legacy = Directory('${(await getTemporaryDirectory()).path}/notification_covers');
    if (await legacy.exists()) await legacy.delete(recursive: true);
  }

  static Future<String?> _downloadCover(String url, int malId) async {
    try {
      // Not the cache folder: Android may empty it before the alarm fires, and the
      // notification is then shown without its cover.
      final dir = await _coverDir();
      await dir.create(recursive: true);
      final file = File('${dir.path}/$malId.jpg');
      if (await file.exists() && await file.length() > 0) return file.path;
      final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
      await file.writeAsBytes(response.bodyBytes);
      return file.path;
    } catch (_) {
      return null;
    }
  }
}

class _NeedsMal implements Exception {
  const _NeedsMal();
}

/// The strings of the notifications, read from `S` when a run starts (current language).
class _SNotificationTexts implements NotificationTexts {
  const _SNotificationTexts();

  @override
  String episodeTitle(String anime, int episode) => S.current.Notif_Episode_Title(episode, anime);

  @override

  @override
  String get watchingBody => S.current.Notif_Body_Watching;

  @override
  String get planToWatchBody => S.current.Notif_Body_Plan;

  @override
  String get watchingChannel => S.current.Notif_Channel_Watching;

  @override
  String get watchingChannelDescription => S.current.Notif_Channel_Watching_Desc;

  @override
  String get planToWatchChannel => S.current.Notif_Channel_Plan;

  @override
  String get planToWatchChannelDescription => S.current.Notif_Channel_Plan_Desc;

  @override
  String get testBody => S.current.Notif_Test_Body;
}

// ---------------------------------------------------------------------------------------------
// AniList notifications in the background
// ---------------------------------------------------------------------------------------------

/// Opens the AniList inbox from a tapped system notification, once the app navigator exists
/// (a cold start builds it a little after the tap is known). Never throws.
Future<void> openAnilistInboxPayload(String payload) async {
  BuildContext? context;
  for (var i = 0; i < 34; i++) {
    final c = appNavigatorKey.currentContext;
    if (c != null && c.mounted) {
      context = c;
      break;
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
  if (context == null || !context.mounted) return;
  try {
    await openAnilistNotifications(context);
    unawaited(AnilistUnreadCount.instance.refresh(force: true));
  } catch (e) {
    debugPrint('AniList inbox: $e');
  }
}

/// The system notification of the AniList inbox, text already translated.
@immutable
class AnilistSystemNotification {
  const AnilistSystemNotification({required this.title, required this.lines, required this.payload});

  final String title;

  /// One sentence per new notification, newest first (at most six).
  final List<String> lines;
  final String payload;
}

/// The part of the notification plugin the AniList round uses (a fake in tests).
abstract class AnilistSystemNotifier {
  bool get isSupported;

  /// The system lets the app show notifications.
  Future<bool> allowed();

  /// Shows (or replaces) the one AniList notification.
  Future<void> show(AnilistSystemNotification notification);

  /// Removes it (everything was read).
  Future<void> cancel();
}

/// [AnilistSystemNotifier] on `flutter_local_notifications` (Android), in its own channel.
class PluginAnilistNotifier implements AnilistSystemNotifier {
  PluginAnilistNotifier([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  static const String channelId = 'anilist_notifications';

  /// Far from the airing reminders (`malId * 8 + slot`) and the MAL hub ids.
  static const int notificationId = 0x3FFFFFE0;

  @override
  bool get isSupported => !kIsWeb && Platform.isAndroid;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<bool> allowed() async {
    if (!isSupported) return false;
    return await _android?.areNotificationsEnabled() ?? false;
  }

  @override
  Future<void> show(AnilistSystemNotification n) async {
    if (!isSupported) return;
    final s = S.current;
    await _plugin.show(
      id: notificationId,
      title: n.title,
      body: n.lines.isEmpty ? null : n.lines.first,
      payload: n.payload,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          s.Ahx_Channel,
          channelDescription: s.Ahx_Channel_Desc,
          icon: PluginNotificationBackend.smallIcon,
          category: AndroidNotificationCategory.social,
          styleInformation: InboxStyleInformation(n.lines, contentTitle: n.title),
        ),
      ),
    );
  }

  @override
  Future<void> cancel() async {
    if (!isSupported) return;
    await _plugin.cancel(id: notificationId);
  }
}

/// "N new AniList notifications" while the app is closed (AniList G4): each background round
/// reads the first page of the inbox (without marking it read) and, when unread
/// notifications newer than the last round exist, shows one system notification listing
/// them; its tap opens the inbox. Needs the master switch of the notification settings, an
/// AniList account and its own switch ([push], on by default).
class AnilistBackgroundNotifier {
  AnilistBackgroundNotifier({
    AnilistNotificationsService? service,
    AnilistSystemNotifier? notifier,
    NotificationPreferences Function()? readPrefs,
    Future<SharedPreferences> Function()? storage,
    bool Function()? signedIn,
    DateTime Function()? clock,
    this.firstRunWindow = const Duration(days: 3),
  })  : _service = service,
        _notifier = notifier ?? PluginAnilistNotifier(),
        _readPrefs = readPrefs ?? (() => Preferences.current.notifications),
        _storage = storage ?? SharedPreferences.getInstance,
        _signedIn = signedIn ?? (() => UserManager.instance.isAuthenticated(AccountType.anilist)),
        _clock = clock ?? DateTime.now;

  static AnilistBackgroundNotifier instance = AnilistBackgroundNotifier();

  /// Payload of the system notification (opens the AniList inbox).
  static const String payload = 'anilist:notifications';

  static bool isPayload(String? value) => value == payload;

  /// Shared prefs: the switch, and the newest notification id already handled.
  static const String pushKey = 'anilist_push_v1';
  static const String seenKey = 'anilist_notif_seen_v1';

  /// On the first round, only the unread notifications of this window are announced.
  final Duration firstRunWindow;

  final AnilistNotificationsService? _service;
  final AnilistSystemNotifier _notifier;
  final NotificationPreferences Function() _readPrefs;
  final Future<SharedPreferences> Function() _storage;
  final bool Function() _signedIn;
  final DateTime Function() _clock;

  AnilistNotificationsService get _svc => _service ?? AnilistNotificationsService.instance;

  /// The settings switch.
  final ValueNotifier<bool> push = ValueNotifier<bool>(true);

  /// Whether the background job is useful for AniList now.
  bool get wanted => _readPrefs().enabled && _signedIn() && push.value;

  Future<void> loadSwitch(SharedPreferences prefs) async {
    push.value = prefs.getBool(pushKey) ?? true;
  }

  Future<void> setPush(bool value) async {
    push.value = value;
    try {
      await (await _storage()).setBool(pushKey, value);
    } catch (_) {}
  }

  /// One round. Returns how many notifications were announced. Never throws.
  Future<int> poll() async {
    try {
      if (!_notifier.isSupported || !wanted) return 0;
      final prefs = await _storage();
      try {
        await prefs.reload();
      } catch (_) {}
      final page = await _svc.page();
      final unread = page.items.take(page.unread).toList();
      final newest = page.items.isEmpty ? null : page.items.map((n) => n.id).reduce((a, b) => a > b ? a : b);
      final seen = prefs.getInt(seenKey);
      if (newest != null && (seen == null || newest > seen)) await prefs.setInt(seenKey, newest);
      if (page.unread == 0) {
        await _notifier.cancel();
        return 0;
      }
      final now = _clock();
      final fresh = [
        for (final n in unread)
          if (seen == null
              ? (n.createdAt == null || now.difference(n.createdAt!) <= firstRunWindow)
              : n.id > seen)
            n,
      ];
      if (fresh.isEmpty || !await _notifier.allowed()) return 0;
      final s = S.current;
      await _notifier.show(AnilistSystemNotification(
        title: s.Ahx_Push_Title(page.unread),
        lines: [
          for (final n in unread.take(6))
            () {
              final d = describeAnilistNotification(n, s);
              return [d.lead, d.text].where((t) => t.isNotEmpty).join(' ');
            }(),
        ],
        payload: payload,
      ));
      return fresh.length;
    } catch (e) {
      debugPrint('AniList background notifications: $e');
      return 0;
    }
  }
}
