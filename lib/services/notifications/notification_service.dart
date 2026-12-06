import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/main.dart' show appNavigatorKey;
import 'package:mywatchlist/pages/Anilist/anilist_notifications_page.dart' show openAnilistNotifications;
import 'package:mywatchlist/screens/mal_web/notifications_screen.dart' show openMalHubPayload;
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_notifications_service.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart';
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/Anilist/notifications/anilist_notification_tile.dart'
    show describeAnilistNotification;
import 'package:mywatchlist/widgets/calendar/airing_schedule.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mal_hub_poller.dart';
import 'notification_backend.dart';
import 'notification_gate.dart';
import 'notification_models.dart';
import 'notification_payload.dart';
import 'notification_planner.dart';

export 'notification_backend.dart' show NotificationPermissions;
export 'notification_models.dart';

/// Loads the airing anime of the user's lists (watching and plan to watch).
typedef CandidateLoader = Future<List<AiringCandidate>> Function();

/// Loads airing anime candidates from all connected trackers whose airing switch is on.
typedef MultiTrackerCandidateLoader = Future<List<TrackerAiringCandidate>> Function(
  NotificationPreferences prefs,
);

/// Downloads a cover and returns its local path, or null.
typedef CoverFetcher = Future<String?> Function(String url, int malId);

/// Deletes the stored covers of every anime not in [keep] (ids).
typedef CoverPruner = Future<void> Function(Set<int> keep);

typedef EpisodeSource = Future<List<AiringEpisode>> Function();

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

  /// No connected account feeds the reminders: the lists the notifications read are not
  /// available.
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
/// scheduled with the system alarm across every connected tracker so they fire while the app
/// is closed.
///
/// The plugin keeps and restores the alarms itself (boot and app update receivers in the
/// manifest); the app refreshes them at most once a day when it starts, and right away when
/// the notification preferences or list statuses change.
class NotificationService {
  NotificationService({
    NotificationBackend? backend,
    NotificationGate? gate,
    CandidateLoader? loadCandidates,
    MultiTrackerCandidateLoader? loadMultiTrackerCandidates,
    EpisodeSource? loadEpisodes,
    CoverFetcher? fetchCover,
    CoverPruner? pruneCovers,
    NotificationTexts? texts,
    NotificationPreferences Function()? readPrefs,
    DateTime Function()? clock,
    Listenable? trackerChanges,
    AccountType Function()? readFeedTracker,
    AccountType Function()? readActiveTracker,
    bool Function(AccountType tracker)? isSignedIn,
    Listenable? listChanges,
    Map<int, String> Function(AccountType tracker)? readListStatuses,
    this.refreshEvery = const Duration(days: 1),
    this.debounce = const Duration(seconds: 2),
    this.pollMalHub = false,
    void Function(String payload)? openHubPayload,
    void Function(String payload)? openAnilistPayload,
  })  : _backend = backend ?? PluginNotificationBackend(),
        _gate = gate,
        _useLegacySingleTracker = loadCandidates != null,
        _hasCustomFeedTracker = readFeedTracker != null,
        _hasCustomOpenAnilistPayload = openAnilistPayload != null,
        _hasCustomTexts = texts != null,
        _loadCandidates = loadCandidates ?? _loadMalCandidates,
        _loadMultiTrackerCandidates = loadMultiTrackerCandidates,
        _loadEpisodes = loadEpisodes ?? _loadScheduleEpisodes,
        _fetchCover = fetchCover ?? _downloadCover,
        _pruneCovers = pruneCovers ?? _deleteCoversExcept,
        _texts = texts ?? const _SNotificationTexts(),
        _readPrefs = readPrefs ?? (() => Preferences.current.notifications),
        _clock = clock ?? DateTime.now,
        _trackerChanges = trackerChanges,
        _readFeedTracker = readFeedTracker ?? _userFeedTracker,
        _readActiveTracker = readActiveTracker ?? (() => UserManager.instance.currentTracker),
        _isSignedIn = isSignedIn ?? UserManager.instance.isAuthenticated,
        _listChanges = listChanges,
        _readListStatuses = readListStatuses ?? _cachedStatuses,
        _openHubPayload = openHubPayload ?? openMalHubPayload,
        _openAnilistPayload = openAnilistPayload ?? openAnilistInboxPayload;

  /// The app's service; it also polls MAL's notification hub ([MalHubPoller]) and AniList's
  /// inbox ([AnilistBackgroundNotifier]).
  static NotificationService instance = NotificationService(pollMalHub: true);

  /// Start foreground pollers ([MalHubPoller.instance] and
  /// [AnilistBackgroundNotifier.instance]) from [init] (the app's instance only, not tests').
  final bool pollMalHub;

  final void Function(String payload) _openHubPayload;
  final void Function(String payload) _openAnilistPayload;

  /// Last scheduling run (shared pref, milliseconds since epoch).
  static const String lastRunKey = 'notifications_last_run_v1';

  /// Legacy pref kept for backwards compatibility with older single-tracker tests.
  static const String feedKey = 'notifications_feed_tracker_v1';

  /// Pause between a preference change and the reschedule it triggers.
  final Duration debounce;

  /// Minimum time between two automatic runs.
  final Duration refreshEvery;

  final NotificationBackend _backend;
  NotificationGate? _gate;
  final bool _useLegacySingleTracker;
  final bool _hasCustomFeedTracker;
  final bool _hasCustomOpenAnilistPayload;
  final bool _hasCustomTexts;
  final CandidateLoader _loadCandidates;
  final MultiTrackerCandidateLoader? _loadMultiTrackerCandidates;
  final EpisodeSource _loadEpisodes;
  final CoverFetcher _fetchCover;
  final CoverPruner _pruneCovers;
  final NotificationTexts _texts;
  final NotificationPreferences Function() _readPrefs;
  final DateTime Function() _clock;
  final Listenable? _trackerChanges;
  final AccountType Function() _readFeedTracker;
  final AccountType Function() _readActiveTracker;
  final bool Function(AccountType tracker) _isSignedIn;
  final Listenable? _listChanges;
  final Map<int, String> Function(AccountType tracker) _readListStatuses;

  final ValueNotifier<NotificationSummary> summary =
      ValueNotifier(const NotificationSummary());

  /// Opens a tapped notification (set by the app once its navigator exists).
  void Function(String payload)? onOpen;

  bool _initialized = false;
  bool _disposed = false;
  String? _launchPayload;
  String? _pendingTap;
  Future<void>? _running;
  bool _runAgain = false;
  bool _runAgainForced = false;
  Timer? _debounceTimer;
  StreamSubscription<AppPreferences>? _prefsSub;
  Listenable? _boundTrackers;
  AccountType? _lastFeedTracker;
  final Map<AccountType, bool> _signedInByTracker = {};
  Listenable? _boundList;
  String? _listFingerprint;
  bool _listBaselineReady = false;
  ValueListenable<bool>? _boundGate;

  static const List<AccountType> _allTrackers = [
    AccountType.myanimelist,
    AccountType.anilist,
    AccountType.kitsu,
    AccountType.simkl,
  ];

  bool get isInitialized => _initialized;

  /// True where scheduled notifications exist (Android).
  bool get isSupported => _backend.isSupported;

  void _setSummary(NotificationSummary value) {
    if (!_disposed) summary.value = value;
  }

  /// Called once by `main` before `runApp`. Must stay cheap and must never throw: a
  /// notification failure cannot block the app start.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    bindTracker(_trackerChanges ?? UserManager.instance);
    bindList(_listChanges ?? ListStatusCache.instance);
    if (_gate != null) {
      _bindGate(_gate!);
    } else if (pollMalHub) {
      try {
        final shared = await NotificationGate.shared();
        _gate = shared;
        _bindGate(shared);
      } catch (_) {}
    }
    try {
      await _backend.init(_handleTap);
      final launch = await _backend.launchPayload();
      if (MalHubPayload.isHub(launch) ||
          (_hasCustomOpenAnilistPayload && AnilistBackgroundNotifier.isPayload(launch))) {
        // Not a route of the home shell: opened once the navigator exists (flushPendingTap).
        _pendingTap = launch;
      } else {
        _launchPayload = launch;
      }
    } catch (e) {
      debugPrint('Notifications init: $e');
    }
    if (pollMalHub) {
      unawaited(MalHubPoller.instance.start());
      unawaited(AnilistBackgroundNotifier.instance.startForeground());
    }
  }

  void _bindGate(NotificationGate gate) {
    _boundGate?.removeListener(_onGateChanged);
    _boundGate = gate.switchListenable;
    _boundGate?.addListener(_onGateChanged);
  }

  void _onGateChanged() {
    requestReschedule();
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

  /// A payload this service opens itself instead of handing to [onOpen]
  /// (`AppRoutes.openFromNotification`). When no custom AniList callback is injected,
  /// `anilist:notifications` routes through [onOpen] so `AppRoutes.openFromNotification`
  /// switches the active account to AniList first.
  bool _isOwn(String? payload) {
    if (payload == null || payload.isEmpty) return false;
    if (_isHubOnly(payload)) return true;
    return _hasCustomOpenAnilistPayload && AnilistBackgroundNotifier.isPayload(payload);
  }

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

  /// Follows connected accounts: signing in or out of any tracker whose airing switch is on
  /// triggers a debounced reschedule so alarms stay in sync with connected trackers.
  void bindTracker(Listenable source) {
    _boundTrackers?.removeListener(_onTrackerChanged);
    _boundTrackers = source;
    _lastFeedTracker = _readFeedTracker();
    _signedInByTracker.clear();
    for (final t in _allTrackers) {
      _signedInByTracker[t] = _isSignedIn(t);
    }
    source.addListener(_onTrackerChanged);
  }

  void _onTrackerChanged() {
    final prefs = _readPrefs();
    var authChanged = false;
    for (final t in _allTrackers) {
      final nowSignedIn = _isSignedIn(t);
      final wasSignedIn = _signedInByTracker[t];
      _signedInByTracker[t] = nowSignedIn;
      // F-31b: reschedule on BOTH sign-in (!wasSignedIn && nowSignedIn) and sign-out!
      if (wasSignedIn != null && wasSignedIn != nowSignedIn && prefs.airingFor(t)) {
        authChanged = true;
      }
    }
    if (authChanged) {
      requestReschedule();
      return;
    }

    // Legacy single-tracker switch hook only when a test injects `readFeedTracker`.
    if (_hasCustomFeedTracker) {
      final feed = _readFeedTracker();
      if (feed == _lastFeedTracker) return;
      _lastFeedTracker = feed;
      if (!prefs.anyAiringEnabled) return;
      unawaited(_rescheduleIfFeedDiffers(feed));
    }
  }

  /// Follows the user's lists across connected trackers: an anime that enters or leaves the
  /// watching / plan-to-watch lists gets its alarms planned or cancelled right away.
  void bindList(Listenable source) {
    _boundList?.removeListener(_onListChanged);
    _boundList = source;
    _listFingerprint = _fingerprint();
    _listBaselineReady = _listFingerprint!.isNotEmpty;
    source.addListener(_onListChanged);
  }

  String _fingerprintFor(AccountType tracker) {
    final statuses = _readListStatuses(tracker);
    final ids = [
      for (final e in statuses.entries)
        if (e.value == 'watching' || e.value == 'plan_to_watch') e.key,
    ]..sort();
    return [for (final id in ids) '$id:${statuses[id]}'].join(',');
  }

  /// Watching / plan-to-watch anime ids across all connected trackers in a stable order.
  String _fingerprint() {
    if (_hasCustomFeedTracker) {
      return _fingerprintFor(_readFeedTracker());
    }
    final parts = <String>[];
    for (final t in _allTrackers) {
      if (!_isSignedIn(t)) continue;
      final fp = _fingerprintFor(t);
      if (fp.isNotEmpty) parts.add('${t.name}=[$fp]');
    }
    return parts.join(';');
  }

  void _onListChanged() {
    final next = _fingerprint();
    final previous = _listFingerprint;
    _listFingerprint = next;
    // Ignore the very first empty->non-empty cache hydration before any baseline exists
    // (startup refresh covers it); once initialized, empty -> non-empty (F-31b: adding the
    // first anime to an empty list) MUST reschedule.
    if (!_listBaselineReady) {
      _listBaselineReady = true;
      return;
    }
    if (previous == next) return;
    if (!_readPrefs().anyAiringEnabled) return;
    requestReschedule();
  }

  static Map<int, String> _cachedStatuses(AccountType tracker) =>
      ListStatusCache.instance.statusesOf(tracker: tracker);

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
    if (_disposed) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () => unawaited(scheduleAll(force: true)));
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
    if (_disposed) return Future<void>.value();
    final running = _running;
    if (running != null) {
      _runAgain = true;
      _runAgainForced = _runAgainForced || force;
      return running;
    }
    return _running = _run(force).whenComplete(() {
      _running = null;
      if (!_disposed && _runAgain) {
        final forced = _runAgainForced;
        _runAgain = false;
        _runAgainForced = false;
        unawaited(scheduleAll(force: forced));
      }
    });
  }

  Future<bool> _isGateSwitchOn() async {
    final g = _gate;
    if (g != null) return g.switchOn;
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(NotificationGate.switchKey) ?? NotificationGate.defaultSwitch;
    } catch (_) {
      return NotificationGate.defaultSwitch;
    }
  }

  Future<void> _run(bool force) async {
    if (!isSupported || _disposed) return;
    try {
      final prefs = _readPrefs();
      final gateOn = await _isGateSwitchOn();
      if (!gateOn || !prefs.anyAiringEnabled) {
        await _backend.cancelAll();
        unawaited(_prune(const {}));
        _setSummary(const NotificationSummary());
        return;
      }
      final now = _clock();
      if (!force && !await _isDue(now)) {
        if (summary.value.updatedAt == null) await _refreshPending();
        _listBaselineReady = true;
        return;
      }
      _setSummary(summary.value.copyWith(running: true));
      final allowed = await _backend.permissions();
      if (!allowed.notifications) {
        _setSummary(const NotificationSummary());
        return;
      }

      final List<PlannedNotification> planned;
      final feed = _readFeedTracker();
      try {
        if (_useLegacySingleTracker) {
          final candidates = await _loadCandidates();
          final episodes = await _loadEpisodes();
          planned = NotificationPlanner.plan(
            candidates: candidates,
            schedule: episodes,
            prefs: prefs,
            texts: _texts,
            now: now,
          );
        } else {
          final candidates = await (_loadMultiTrackerCandidates ?? _loadAllTrackerCandidates)(prefs);
          final needsLiveChart = candidates.any(
            (c) => c.directEpisodes.isEmpty && c.malId != null && c.malId! > 0,
          );
          List<AiringEpisode> episodes = const [];
          if (needsLiveChart) {
            try {
              episodes = await _loadEpisodes();
            } catch (e) {
              // If no candidate has direct episodes, propagate failure so existing alarms stay.
              if (candidates.every((c) => c.directEpisodes.isEmpty)) rethrow;
              debugPrint('Notifications: LiveChart unavailable ($e), keeping native schedules');
            }
          }
          planned = NotificationPlanner.planMultiTracker(
            candidates: candidates,
            schedule: episodes,
            prefs: prefs,
            texts: _texts,
            now: now,
            activeTracker: _readActiveTracker(),
          );
        }
      } on _NeedsMal {
        // No connected account to read the lists from (signed out): cancel stale alarms.
        await _backend.cancelAll();
        unawaited(_prune(const {}));
        _setSummary(const NotificationSummary(needsMal: true));
        return;
      } catch (e) {
        debugPrint('Notifications: lists unavailable ($e)');
        _setSummary(NotificationSummary(
          scheduled: summary.value.scheduled,
          next: summary.value.next,
          updatedAt: summary.value.updatedAt,
          failed: true,
        ));
        return;
      }

      final covers = await _covers(planned);
      await _backend.cancelAll();
      var count = 0;
      for (final n in planned) {
        try {
          await _backend.schedule(n, _lookOf(n, covers[n.malId], prefs.largeImage));
          count++;
        } catch (e) {
          debugPrint('Notifications: could not schedule ${n.id} ($e)');
        }
      }
      await _saveLastRun(now, feed);
      _listBaselineReady = true;
      unawaited(_prune({for (final n in planned) if (n.malId != null) n.malId!}));
      _setSummary(NotificationSummary(
        scheduled: count,
        next: planned.isEmpty ? null : planned.first.at,
        updatedAt: now,
      ));
    } catch (e) {
      debugPrint('Notifications: $e');
      _setSummary(summary.value.copyWith(running: false));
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
      _setSummary(NotificationSummary(scheduled: await _backend.pendingCount()));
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
    final parsed = NotificationPayload.parse(n.payload);
    final tracker = parsed?.tracker ?? AccountType.myanimelist;
    final purpose = watching
        ? NotificationPurpose.airingWatching
        : NotificationPurpose.airingPlanToWatch;
    final channel = TrackerChannel.find(tracker, purpose);
    final useTrackerChannelCopy =
        channel != null && (!_hasCustomTexts || tracker != AccountType.myanimelist);
    return NotificationLook(
      channelId: channel?.id ?? n.kind.channelId,
      channelName: useTrackerChannelCopy
          ? channel.name
          : (watching ? _texts.watchingChannel : _texts.planToWatchChannel),
      channelDescription: useTrackerChannelCopy
          ? channel.description
          : (watching ? _texts.watchingChannelDescription : _texts.planToWatchChannelDescription),
      imagePath: cover,
      bigPicture: bigPicture,
    );
  }

  /// Covers of the planned anime, four downloads at a time; an anime without a cover just
  /// gets a plain notification.
  Future<Map<int?, String?>> _covers(List<PlannedNotification> planned) async {
    final urls = <int, String>{};
    for (final n in planned) {
      final id = n.malId;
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

  /// Cancels every scheduled and shown notification.
  Future<void> cancelAll() => _backend.cancelAll();

  /// Removes every scheduled notification and schedules them again.
  Future<void> clearAndReschedule() => scheduleAll(force: true);

  /// Shows a notification in two seconds (the settings "test" button). [candidate] is the
  /// anime it opens; when [tracker] is supplied, emits a tracker-tagged [NotificationPayload]
  /// on that tracker's [TrackerChannel].
  Future<bool> sendTest({
    AiringCandidate? candidate,
    AccountType? tracker,
    Duration delay = const Duration(seconds: 2),
  }) async {
    if (!isSupported) return false;
    try {
      final allowed = await _backend.permissions();
      if (!allowed.notifications) return false;
      final anime = candidate ?? _sampleCandidate;
      final prefs = _readPrefs();
      final at = _clock().toUtc().add(delay);
      final payload = tracker != null && tracker != AccountType.none
          ? NotificationPayload.anime(tracker, anime.malId).encode()
          : animePayload(anime.malId);
      final n = PlannedNotification(
        id: testId,
        kind: NotificationKind.watching,
        at: at,
        title: _texts.episodeTitle(anime.title, 1),
        body: _texts.testBody,
        payload: payload,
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

  /// Id of the test notification (a real one is never 1).
  static const int testId = 1;

  static const AiringCandidate _sampleCandidate = AiringCandidate(
    malId: 21,
    title: 'One Piece',
    status: 'watching',
    imageUrl: 'https://cdn.myanimelist.net/images/anime/1244/138851l.jpg',
  );

  /// Releases timers, listeners, and the [summary] notifier (F-31c).
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    unawaited(_prefsSub?.cancel());
    _prefsSub = null;
    _boundTrackers?.removeListener(_onTrackerChanged);
    _boundTrackers = null;
    _boundList?.removeListener(_onListChanged);
    _boundList = null;
    _boundGate?.removeListener(_onGateChanged);
    _boundGate = null;
    summary.dispose();
  }

  // ---- defaults ----

  static Future<List<AiringEpisode>> _loadScheduleEpisodes() async {
    await AiringSchedule.instance.ensureLoaded();
    return AiringSchedule.instance.episodes;
  }

  /// Legacy helper kept for backwards compatibility with existing callers/tests.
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

  /// Loads airing candidates from EVERY connected tracker whose airing switch is on,
  /// isolating per-tracker failures so one offline tracker never cancels another tracker's
  /// reminders.
  Future<List<TrackerAiringCandidate>> _loadAllTrackerCandidates(
    NotificationPreferences prefs,
  ) async {
    final enabledConnected = [
      for (final t in _allTrackers)
        if (_isSignedIn(t) && prefs.airingFor(t)) t,
    ];
    if (enabledConnected.isEmpty) throw const _NeedsMal();

    final out = <TrackerAiringCandidate>[];
    var succeeded = 0;
    Object? lastError;

    Future<void> collect(Future<List<TrackerAiringCandidate>> Function() load) async {
      try {
        out.addAll(await load());
        succeeded++;
      } catch (e) {
        lastError = e;
        debugPrint('Notifications tracker load failed: $e');
      }
    }

    await Future.wait([
      for (final tracker in enabledConnected)
        switch (tracker) {
          AccountType.myanimelist => collect(_loadMalTrackerCandidates),
          AccountType.anilist => collect(AnilistListService.instance.trackerAiringCandidates),
          AccountType.kitsu => collect(_loadKitsuTrackerCandidates),
          AccountType.simkl => collect(SimklListService.instance.trackerAiringCandidates),
          AccountType.none => Future<void>.value(),
        },
    ]);

    if (succeeded == 0 && lastError != null) throw lastError!;
    return out;
  }

  static Future<List<TrackerAiringCandidate>> _loadMalTrackerCandidates() async {
    const fields = ['status', 'num_episodes', 'broadcast', 'main_picture'];
    final api = MalApi();
    final lists = await Future.wait([
      api.getUserAnimeList(status: AnimeListStatus.watching, fields: fields),
      api.getUserAnimeList(status: AnimeListStatus.planToWatch, fields: fields),
    ]);
    return [
      for (var i = 0; i < lists.length; i++)
        for (final a in lists[i])
          if (a.status != 'finished_airing')
            TrackerAiringCandidate(
              tracker: AccountType.myanimelist,
              trackerId: a.id,
              malId: a.id,
              title: a.title,
              status: i == 0 ? 'watching' : 'plan_to_watch',
              imageUrl: a.imageUrl.isEmpty ? null : a.imageUrl,
              numEpisodes: a.numEpisodes,
              airingStatus: a.status,
              broadcastDay: a.broadcast?.dayOfTheWeek,
              broadcastTime: a.broadcast?.startTime,
            ),
    ];
  }

  static Future<List<TrackerAiringCandidate>> _loadKitsuTrackerCandidates() async {
    final entries = await KitsuLibrary.instance.calendarEntries(enrichWithLiveChart: false);
    final out = <TrackerAiringCandidate>[];
    for (final e in entries) {
      final id = int.tryParse(e.mediaId);
      if (id == null || id <= 0) continue;
      if (e.releaseStatus?.toUpperCase() == 'FINISHED') continue;
      final status = e.status == ListEntryStatus.current ? 'watching' : 'plan_to_watch';
      final direct = <DirectAiringEpisode>[
        if (e.nextRelease != null)
          DirectAiringEpisode(
            episode: e.nextEpisodeNumber ?? 1,
            airingAt: e.nextRelease!.toUtc(),
          ),
      ];
      out.add(TrackerAiringCandidate(
        tracker: AccountType.kitsu,
        trackerId: id,
        malId: e.malId,
        title: e.title,
        status: status,
        imageUrl: e.posterUrl,
        numEpisodes: e.episodeCount,
        airingStatus: switch (e.releaseStatus?.toUpperCase()) {
          'CURRENT' => 'currently_airing',
          'UPCOMING' => 'not_yet_aired',
          _ => null,
        },
        directEpisodes: direct,
      ));
    }
    return out;
  }

  /// Legacy single-tracker candidate loader (kept when callers inject `loadCandidates`).
  static Future<List<AiringCandidate>> _loadMalCandidates() async {
    switch (_userFeedTracker()) {
      case AccountType.anilist:
        return AnilistListService.instance.airingCandidates();
      case AccountType.kitsu:
        return KitsuLibrary.instance.airingCandidates();
      case AccountType.simkl:
        return SimklListService.instance.airingCandidates();
      case AccountType.myanimelist:
      case AccountType.none:
        break;
    }
    if (!UserManager.instance.isAuthenticated(AccountType.myanimelist)) throw const _NeedsMal();
    const fields = ['status', 'num_episodes', 'broadcast', 'main_picture'];
    final api = MalApi();
    final lists = await Future.wait([
      api.getUserAnimeList(status: AnimeListStatus.watching, fields: fields),
      api.getUserAnimeList(status: AnimeListStatus.planToWatch, fields: fields),
    ]);
    return [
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
    ];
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
  String newEpisodeTitle(String anime) => S.current.Notif_New_Episode_Title(anime);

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
// AniList notifications in the background and foreground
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

/// [AnilistSystemNotifier] on `flutter_local_notifications` (Android), in its own
/// [TrackerChannel].
class PluginAnilistNotifier implements AnilistSystemNotifier {
  PluginAnilistNotifier([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  static const String channelId = 'anilist_notifications';

  /// Far from the airing reminders and the MAL hub/PM ids.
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
    final channel = TrackerChannel.find(AccountType.anilist, NotificationPurpose.inbox);
    await _plugin.show(
      id: notificationId,
      title: n.title,
      body: n.lines.isEmpty ? null : n.lines.first,
      payload: n.payload,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel?.id ?? channelId,
          channel?.name ?? S.current.Ahx_Channel,
          channelDescription: channel?.description ?? S.current.Ahx_Channel_Desc,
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

/// "N new AniList notifications" in the background and while the app is open: each round
/// reads the first page of the inbox (without marking it read) and, when unread
/// notifications newer than the last round exist, shows one system notification listing
/// them; its tap opens the AniList inbox (switching to AniList first).
///
/// Gated by [NotificationGate] (the global allow switch), an AniList account, and its own
/// switch ([push], on by default) — independent of airing reminders.
class AnilistBackgroundNotifier {
  AnilistBackgroundNotifier({
    AnilistNotificationsService? service,
    AnilistSystemNotifier? notifier,
    NotificationGate? gate,
    NotificationPreferences Function()? readPrefs,
    Future<SharedPreferences> Function()? storage,
    bool Function()? signedIn,
    DateTime Function()? clock,
    this.firstRunWindow = const Duration(days: 3),
    this.foregroundInterval = const Duration(minutes: 20),
  })  : _service = service,
        _notifier = notifier ?? PluginAnilistNotifier(),
        _gate = gate,
        _legacyReadPrefs = readPrefs,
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

  /// Foreground polling interval while the app is open.
  final Duration foregroundInterval;

  final AnilistNotificationsService? _service;
  final AnilistSystemNotifier _notifier;
  NotificationGate? _gate;
  final NotificationPreferences Function()? _legacyReadPrefs;
  final Future<SharedPreferences> Function() _storage;
  final bool Function() _signedIn;
  final DateTime Function() _clock;

  AnilistNotificationsService get _svc => _service ?? AnilistNotificationsService.instance;

  /// The settings switch.
  final ValueNotifier<bool> push = ValueNotifier<bool>(true);

  bool _gateSwitchOn = NotificationGate.defaultSwitch;
  Timer? _foregroundTimer;
  bool _disposed = false;

  /// Whether polling is wanted for AniList now (independent of airing switches when
  /// [NotificationGate] is used).
  bool get wanted {
    if (!_signedIn() || !push.value) return false;
    final gate = _gate;
    if (gate != null) return gate.switchOn;
    final legacy = _legacyReadPrefs;
    if (legacy != null) return legacy().enabled;
    return _gateSwitchOn;
  }

  Future<void> loadSwitch(SharedPreferences prefs) async {
    push.value = prefs.getBool(pushKey) ?? true;
    _gateSwitchOn = prefs.getBool(NotificationGate.switchKey) ?? NotificationGate.defaultSwitch;
  }

  Future<void> setPush(bool value) async {
    push.value = value;
    try {
      await (await _storage()).setBool(pushKey, value);
    } catch (_) {}
  }

  /// Starts periodic foreground polling so AniList inbox notifications arrive while the app
  /// is open, even if the active tracker is MAL, Kitsu, or Simkl.
  Future<void> startForeground({Duration initialDelay = const Duration(seconds: 15)}) async {
    if (_disposed || !_notifier.isSupported) return;
    try {
      final prefs = await _storage();
      await loadSwitch(prefs);
      _gate ??= await NotificationGate.shared();
    } catch (_) {}
    _foregroundTimer?.cancel();
    _foregroundTimer = Timer(initialDelay, () {
      if (_disposed) return;
      unawaited(poll());
      _foregroundTimer = Timer.periodic(foregroundInterval, (_) {
        if (!_disposed) unawaited(poll());
      });
    });
  }

  void stopForeground() {
    _foregroundTimer?.cancel();
    _foregroundTimer = null;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    stopForeground();
    push.dispose();
  }

  /// One round. Returns how many notifications were announced. Never throws.
  Future<int> poll() async {
    try {
      if (!_notifier.isSupported || !wanted) return 0;
      final prefs = await _storage();
      try {
        await prefs.reload();
      } catch (_) {}
      if (_gate == null) {
        _gateSwitchOn = prefs.getBool(NotificationGate.switchKey) ?? NotificationGate.defaultSwitch;
        if (!wanted) return 0;
      }
      final page = await _svc.page();
      final unread = page.items.take(page.unread).toList();
      final newest =
          page.items.isEmpty ? null : page.items.map((n) => n.id).reduce((a, b) => a > b ? a : b);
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
