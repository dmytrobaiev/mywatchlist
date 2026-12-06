import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/main.dart' show MalBackgroundPolling, MalHubScheduler, MalMessagesWatcher;
import 'package:mywatchlist/screens/settings/notifications_settings.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_notifications_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart' show AnilistSocialUser;
import 'package:mywatchlist/services/api/MAL/web/mal_notifications_api.dart';
import 'package:mywatchlist/services/api/MAL/web/mal_web_client.dart' show MalWebSessionExpired;
import 'package:mywatchlist/services/api/MAL/web/mal_web_store.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/auth/mal_web_session.dart';
import 'package:mywatchlist/services/notifications/mal_hub.dart';
import 'package:mywatchlist/services/notifications/mal_hub_poller.dart';
import 'package:mywatchlist/services/notifications/notification_gate.dart';
import 'package:mywatchlist/services/notifications/notification_payload.dart';
import 'package:mywatchlist/services/notifications/notification_planner.dart';
import 'package:mywatchlist/services/notifications/notification_service.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user.dart' show AuthStatus;
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/calendar/airing_schedule.dart' show AiringEpisode;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import '../notifications/fakes.dart';

class _FakeCookies implements WebViewCookies {
  @override
  Future<String?> read(String url) async => 'MALSESSIONID=abc123; is_logged_in=1';

  @override
  Future<void> clear(String url) async {}
}

class _PokeNotifier extends ChangeNotifier {
  void poke() => notifyListeners();
}

class _FakeScheduler implements MalHubScheduler {
  @override
  bool isSupported = true;
  int registers = 0;
  int cancels = 0;

  @override
  Future<void> register() async => registers++;

  @override
  Future<void> cancel() async => cancels++;
}

class _FakeAnilistNotifier implements AnilistSystemNotifier {
  @override
  bool isSupported = true;
  bool allow = true;
  final List<AnilistSystemNotification> shown = [];
  int cancels = 0;

  @override
  Future<bool> allowed() async => allow;

  @override
  Future<void> show(AnilistSystemNotification notification) async => shown.add(notification);

  @override
  Future<void> cancel() async => cancels++;
}

class _FakeAnilistNotificationsService extends AnilistNotificationsService {
  _FakeAnilistNotificationsService(this._batch);

  final AnilistNotificationBatch _batch;

  @override
  Future<AnilistNotificationBatch> page({
    AnilistNotificationGroup group = AnilistNotificationGroup.all,
    int page = 1,
  }) async =>
      _batch;
}

class _FakeMalNotificationsApi extends MalNotificationsApi {
  bool throwExpiredOnFetch = false;

  @override
  Future<MalNotificationFeed> fetch() async {
    if (throwExpiredOnFetch) throw const MalWebSessionExpired();
    return MalNotificationFeed(
      items: [
        MalNotificationItem(
          id: 'fr-1',
          rawId: '1',
          kind: MalNotificationKind.friendRequest,
          typeIdentifier: 'friend_request',
          isRead: false,
          createdAt: DateTime.utc(2026, 11, 1),
          actorName: 'Alice',
          url: 'https://myanimelist.net/profile/Alice',
        ),
      ],
    );
  }

  @override
  Future<bool> acceptFriendRequests(Iterable<MalNotificationItem> items) async => true;

  @override
  Future<bool> denyFriendRequests(Iterable<MalNotificationItem> items) async => true;
}

void main() {
  forbidNetwork();

  final now = DateTime.utc(2026, 11, 1, 12);

  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('fr_FR');
    await S.load(const Locale('en'));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    NotificationGate.debugShared = null;
  });

  group('F-31a: Multi-tracker airing planner, payloads & channels', () {
    test('plans alarms for every connected tracker with native payloads and TrackerChannels',
        () async {
      final prefs = await SharedPreferences.getInstance();
      final backend = FakeBackend();
      final gate = NotificationGate(prefs, backend: backend);
      final notifPrefs = NotificationPreferences(subscribedAt: now);

      final service = NotificationService(
        backend: backend,
        gate: gate,
        readPrefs: () => notifPrefs,
        clock: () => now,
        readActiveTracker: () => AccountType.anilist,
        loadMultiTrackerCandidates: (_) async => [
          TrackerAiringCandidate(
            tracker: AccountType.myanimelist,
            trackerId: 101,
            malId: 101,
            title: 'MAL Only Show',
            status: 'watching',
            airingStatus: 'currently_airing',
            directEpisodes: [
              DirectAiringEpisode(episode: 4, airingAt: now.add(const Duration(hours: 3))),
            ],
          ),
          TrackerAiringCandidate(
            tracker: AccountType.anilist,
            trackerId: 20200,
            title: 'AniList Native Show',
            status: 'watching',
            airingStatus: 'currently_airing',
            directEpisodes: [
              DirectAiringEpisode(episode: 2, airingAt: now.add(const Duration(hours: 4))),
            ],
          ),
          TrackerAiringCandidate(
            tracker: AccountType.kitsu,
            trackerId: 30300,
            title: 'Kitsu Library Show',
            status: 'plan_to_watch',
            airingStatus: 'currently_airing',
            directEpisodes: [
              DirectAiringEpisode(episode: 1, airingAt: now.add(const Duration(hours: 5))),
            ],
          ),
          TrackerAiringCandidate(
            tracker: AccountType.simkl,
            trackerId: 40400,
            title: 'Simkl Calendar Show',
            status: 'watching',
            airingStatus: 'currently_airing',
            directEpisodes: [
              DirectAiringEpisode(episode: 7, airingAt: now.add(const Duration(hours: 6))),
            ],
          ),
        ],
        loadEpisodes: () async => const [],
        fetchCover: (_, __) async => null,
      );
      addTearDown(service.dispose);

      await service.scheduleAll(force: true);

      final payloads = backend.scheduled.map((n) => n.payload).toSet();
      expect(payloads, contains('myanimelist:anime:101'));
      expect(payloads, contains('anilist:anime:20200'));
      expect(payloads, contains('kitsu:anime:30300'));
      expect(payloads, contains('simkl:anime:40400'));

      // Each tracker uses its own frozen TrackerChannel id.
      final channelByTracker = <AccountType, String?>{};
      for (var i = 0; i < backend.scheduled.length; i++) {
        final parsed = NotificationPayload.parse(backend.scheduled[i].payload)!;
        channelByTracker[parsed.tracker] = backend.looks[i].channelId;
      }
      expect(channelByTracker[AccountType.myanimelist], 'airing_watching');
      expect(channelByTracker[AccountType.anilist], 'anilist_airing_watching');
      expect(channelByTracker[AccountType.kitsu], 'kitsu_airing_plan_to_watch');
      expect(channelByTracker[AccountType.simkl], 'simkl_airing_watching');

      // All scheduled alarm ids are unique across trackers.
      expect(backend.scheduled.map((n) => n.id).toSet().length, backend.scheduled.length);
    });

    test('deduplicates same anime (by malId) across trackers, preferring the active tracker', () {
      final prefs = NotificationPreferences(subscribedAt: now);
      final planned = NotificationPlanner.planMultiTracker(
        activeTracker: AccountType.anilist,
        now: now,
        prefs: prefs,
        texts: const FakeTexts(),
        schedule: const [],
        candidates: [
          TrackerAiringCandidate(
            tracker: AccountType.myanimelist,
            trackerId: 5114,
            malId: 5114,
            title: 'Shared Show',
            status: 'watching',
            airingStatus: 'currently_airing',
            directEpisodes: [
              DirectAiringEpisode(episode: 5, airingAt: now.add(const Duration(hours: 2))),
            ],
          ),
          const TrackerAiringCandidate(
            tracker: AccountType.anilist,
            trackerId: 99999,
            malId: 5114,
            title: 'Shared Show',
            status: 'watching',
            airingStatus: 'currently_airing',
          ),
        ],
      );

      // Deduplicated to one anime (ep 5 + 1 projected week = 2 notifications), opening AniList!
      expect(planned, hasLength(2));
      expect(planned.every((n) => n.payload == 'anilist:anime:99999'), isTrue);
    });

    test('per-tracker airing switches enable/disable trackers independently', () {
      final prefs = const NotificationPreferences()
          .withAiringFor(AccountType.anilist, true)
          .withAiringFor(AccountType.myanimelist, false);
      expect(prefs.anyAiringEnabled, isTrue);
      expect(prefs.airingFor(AccountType.anilist), isTrue);
      expect(prefs.airingFor(AccountType.myanimelist), isFalse);
      expect(prefs.airingFor(AccountType.kitsu), isFalse);

      final planned = NotificationPlanner.planMultiTracker(
        now: now,
        prefs: prefs,
        texts: const FakeTexts(),
        schedule: [AiringEpisode(malId: 10, episode: 1, airingAt: now.add(const Duration(hours: 2)))],
        candidates: [
          const TrackerAiringCandidate(
            tracker: AccountType.myanimelist,
            trackerId: 10,
            malId: 10,
            title: 'MAL Disabled',
            status: 'watching',
          ),
          TrackerAiringCandidate(
            tracker: AccountType.anilist,
            trackerId: 777,
            title: 'AniList Enabled',
            status: 'watching',
            directEpisodes: [
              DirectAiringEpisode(episode: 3, airingAt: now.add(const Duration(hours: 4))),
            ],
          ),
        ],
      );

      expect(planned.map((n) => n.payload).toSet(), {'anilist:anime:777'});
    });

    test('global NotificationGate switch off cancels all airing alarms', () async {
      final prefs = await SharedPreferences.getInstance();
      final backend = FakeBackend();
      final gate = NotificationGate(prefs, backend: backend);
      await gate.setAllowed(false, requestPermission: false);

      final service = NotificationService(
        backend: backend,
        gate: gate,
        readPrefs: () => NotificationPreferences(subscribedAt: now),
        clock: () => now,
        loadMultiTrackerCandidates: (_) async => [
          TrackerAiringCandidate(
            tracker: AccountType.anilist,
            trackerId: 42,
            title: 'Blocked By Gate',
            status: 'watching',
            directEpisodes: [
              DirectAiringEpisode(episode: 1, airingAt: now.add(const Duration(hours: 2))),
            ],
          ),
        ],
        loadEpisodes: () async => const [],
        fetchCover: (_, __) async => null,
      );
      addTearDown(service.dispose);

      await service.scheduleAll(force: true);
      expect(backend.cancelAllCalls, 1);
      expect(backend.scheduled, isEmpty);
    });

    test('AnilistListService & SimklListService build native candidates without requiring malId', () {
      final airAt = now.add(const Duration(hours: 8));
      final anilist = AnilistListService.trackerAiringCandidatesOf([
        ListEntryView(
          id: 151807,
          category: 'anime',
          title: 'Solo Leveling',
          status: ListEntryStatus.current,
          releaseState: ReleaseState.releasing,
          nextEpisode: 9,
          nextAiringAt: airAt,
        ),
      ]);
      expect(anilist, hasLength(1));
      expect(anilist.single.tracker, AccountType.anilist);
      expect(anilist.single.trackerId, 151807);
      expect(anilist.single.malId, isNull);
      expect(anilist.single.directEpisodes.single.episode, 9);

      final simkl = SimklListService.trackerAiringCandidatesOf(
        [
          const ListEntryView(
            id: 210055,
            category: 'anime',
            title: 'Simkl Only Show',
            status: ListEntryStatus.current,
            releaseState: ReleaseState.releasing,
          ),
        ],
        [
          SimklMedia(
            simklId: 210055,
            title: 'Simkl Only Show',
            episode: 6,
            airDate: airAt,
          ),
        ],
      );
      expect(simkl, hasLength(1));
      expect(simkl.single.tracker, AccountType.simkl);
      expect(simkl.single.trackerId, 210055);
      expect(simkl.single.malId, isNull);
      expect(simkl.single.directEpisodes.single.episode, 6);
    });
  });

  group('F-31b: Sign-in and empty-to-non-empty list transitions reschedule', () {
    test('signing into MAL (false -> true) triggers reschedule', () async {
      final accounts = _PokeNotifier();
      final backend = FakeBackend();
      var malSignedIn = false;

      final service = NotificationService(
        backend: backend,
        readPrefs: () => NotificationPreferences(subscribedAt: now),
        clock: () => now,
        debounce: const Duration(milliseconds: 10),
        trackerChanges: accounts,
        isSignedIn: (t) => t == AccountType.myanimelist && malSignedIn,
        loadMultiTrackerCandidates: (_) async => const [],
        loadEpisodes: () async => const [],
        fetchCover: (_, __) async => null,
      );
      addTearDown(service.dispose);

      await service.init();
      expect(backend.cancelAllCalls, 0);

      malSignedIn = true;
      accounts.poke();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(backend.cancelAllCalls, 1, reason: 'sign-in transition must reschedule');
    });

    test('adding first anime to an empty list after baseline reschedules', () async {
      final list = _PokeNotifier();
      final backend = FakeBackend();
      var statuses = <int, String>{};

      final service = NotificationService(
        backend: backend,
        readPrefs: () => NotificationPreferences(subscribedAt: now),
        clock: () => now,
        debounce: const Duration(milliseconds: 10),
        listChanges: list,
        isSignedIn: (t) => t == AccountType.myanimelist,
        readListStatuses: (_) => statuses,
        loadMultiTrackerCandidates: (_) async => const [],
        loadEpisodes: () async => const [],
        fetchCover: (_, __) async => null,
      );
      addTearDown(service.dispose);

      await service.init();
      // First run establishes baseline (empty list).
      await service.scheduleAll(force: true);
      expect(backend.cancelAllCalls, 1);

      // Now add the first anime to the empty list: previous.isEmpty && next.isNotEmpty.
      statuses = {5114: 'watching'};
      list.poke();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(backend.cancelAllCalls, 2, reason: 'empty -> non-empty list must reschedule');
    });
  });

  group('F-31c: MalHub persistence, negative broadcast guard, dispose cleanup', () {
    test('nextBroadcast rejects negative hours and negative minutes', () {
      expect(NotificationPlanner.nextBroadcast('monday', '-1:30', now), isNull);
      expect(NotificationPlanner.nextBroadcast('monday', '12:-5', now), isNull);
      expect(NotificationPlanner.nextBroadcast('monday', '-2:-10', now), isNull);
      expect(NotificationPlanner.nextBroadcast('monday', '23:30', now), isNotNull);
    });

    test('MalHub persists _saveItems() on answerFriendRequest and MalWebSessionExpired', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final dir = Directory.systemTemp.createTempSync('mwl_hub_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = MalWebStore(directory: () async => dir, saveDelay: Duration.zero);
      await store.load('tester');

      final api = _FakeMalNotificationsApi();
      final session = MalWebSession(cookies: _FakeCookies(), platformSupported: true);
      expect(await session.captureFromWebView(username: 'tester'), isTrue);
      final hub = MalNotificationsHub(
        api: api,
        session: session,
        store: store,
        malSignedIn: () => true,
        malUsername: () => 'tester',
      );

      final feed = await hub.refresh();
      await store.flush();
      expect(feed?.items, hasLength(1));
      expect(store.read('hub_items'), hasLength(1));

      // Decline friend request -> removes item and persists updated cache.
      final declined = await hub.answerFriendRequest(feed!.items.single, accept: false);
      await store.flush();
      expect(declined, isTrue);
      expect(store.read('hub_items'), isEmpty);

      // Reload an item then trigger MalWebSessionExpired -> clears & persists cache.
      await hub.refresh();
      await store.flush();
      expect(store.read('hub_items'), hasLength(1));

      api.throwExpiredOnFetch = true;
      await hub.refresh();
      await store.flush();
      expect(hub.status, MalHubStatus.expired);
      expect(store.read('hub_items'), isEmpty);
    });

    test('NotificationService.dispose() cleans up summary notifier without throwing on repeat', () {
      final service = NotificationService(
        backend: FakeBackend(),
        loadMultiTrackerCandidates: (_) async => const [],
        loadEpisodes: () async => const [],
      );
      service.dispose();
      // Calling dispose twice is safe; attempting to add a listener throws FlutterError (disposed).
      service.dispose();
      expect(() => service.summary.addListener(() {}), throwsFlutterError);
    });
  });

  group('Background job registration & AniList inbox independent of airing master', () {
    test('MalBackgroundPolling registers when PM or AniList inbox is on even with airing off',
        () async {
      final scheduler = _FakeScheduler();
      final prefs = await SharedPreferences.getInstance();
      final gate = NotificationGate(prefs, backend: FakeBackend());

      expect(
        MalBackgroundPolling.evaluateWanted(
          gateOn: true,
          prefs: const NotificationPreferences(), // airing OFF
          isSignedIn: (t) => t == AccountType.myanimelist,
          malHub: false,
          malFriends: false,
          malMessages: true, // PM ON
          anilistPush: false,
        ),
        isTrue,
      );
      expect(
        MalBackgroundPolling.evaluateWanted(
          gateOn: true,
          prefs: const NotificationPreferences(), // airing OFF
          isSignedIn: (t) => t == AccountType.anilist,
          malHub: false,
          malFriends: false,
          malMessages: false,
          anilistPush: true, // AniList inbox ON
        ),
        isTrue,
      );
      expect(
        MalBackgroundPolling.evaluateWanted(
          gateOn: false, // Global gate OFF
          prefs: NotificationPreferences(subscribedAt: now),
          isSignedIn: (_) => true,
          malHub: true,
          malFriends: true,
          malMessages: true,
          anilistPush: true,
        ),
        isFalse,
      );

      final polling = MalBackgroundPolling(
        scheduler: scheduler,
        gate: gate,
        readPrefs: () => const NotificationPreferences().withAiringFor(AccountType.simkl, true),
        isSignedIn: (t) => t == AccountType.simkl,
      );
      await polling.sync();
      expect(scheduler.registers, 1);
      expect(polling.isRegistered, isTrue);

      await gate.setAllowed(false, requestPermission: false);
      await polling.sync();
      expect(scheduler.cancels, 1);
      expect(polling.isRegistered, isFalse);
    });

    test('AnilistBackgroundNotifier polls with NotificationGate ON even when airing master is OFF',
        () async {
      final prefs = await SharedPreferences.getInstance();
      final fakeNotifier = _FakeAnilistNotifier();
      final gate = NotificationGate(prefs, backend: FakeBackend());
      final round = AnilistBackgroundNotifier(
        service: _FakeAnilistNotificationsService(
          AnilistNotificationBatch(
            items: [
              AnilistNotification(
                id: 500,
                kind: AnilistNotificationKind.following,
                createdAt: now.subtract(const Duration(minutes: 5)),
                user: const AnilistSocialUser(id: 1, name: 'Kira'),
              ),
            ],
            unread: 1,
            hasNext: false,
          ),
        ),
        notifier: fakeNotifier,
        gate: gate,
        signedIn: () => true,
        clock: () => now,
      );
      addTearDown(round.dispose);

      expect(round.wanted, isTrue);
      expect(await round.poll(), 1);
      expect(fakeNotifier.shown, hasLength(1));
      expect(fakeNotifier.shown.single.payload, 'anilist:notifications');

      await gate.setAllowed(false, requestPermission: false);
      expect(round.wanted, isFalse);
    });
  });

  group('NotificationSettingsPage per-tracker groups & session banner', () {
    setUp(() {
      // Save and restore auth statuses cleanly via tearDown.
      final um = UserManager.instance;
      final oldMal = um.mal.status;
      final oldAni = um.anilist.status;
      final oldKitsu = um.kitsu.status;
      final oldSimkl = um.simkl.status;
      final oldSessionState = MalMessagesWatcher.instance.sessionState.value;
      addTearDown(() {
        um.mal.status = oldMal;
        um.anilist.status = oldAni;
        um.kitsu.status = oldKitsu;
        um.simkl.status = oldSimkl;
        MalMessagesWatcher.instance.sessionState.value = oldSessionState;
      });
    });

    testWidgets('shows one group per connected tracker and MAL PM session expired banner',
        (tester) async {
      tester.view.physicalSize = const Size(900, 3600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final um = UserManager.instance;
      um.mal.status = AuthStatus.AUTHENTICATED;
      um.anilist.status = AuthStatus.AUTHENTICATED;
      um.kitsu.status = AuthStatus.AUTHENTICATED;
      um.simkl.status = AuthStatus.AUTHENTICATED;
      MalMessagesWatcher.instance.sessionState.value = MalPmSessionState.expired;

      final prefs = await SharedPreferences.getInstance();
      final backend = FakeBackend();
      final gate = NotificationGate(prefs, backend: backend);
      final bloc = PreferencesBloc(store: PreferencesStore(prefs));
      addTearDown(bloc.close);
      final service = NotificationService(
        backend: backend,
        gate: gate,
        readPrefs: () => bloc.state.notifications,
        loadMultiTrackerCandidates: (_) async => const [],
        loadEpisodes: () async => const [],
        fetchCover: (_, __) async => null,
      );
      addTearDown(service.dispose);

      await S.load(const Locale('en'));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: um,
          child: BlocProvider.value(
            value: bloc,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: const [
                S.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: S.delegate.supportedLocales,
              home: NotificationSettingsPage(service: service, gate: gate),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Global Allow notifications card + all 4 connected tracker sections.
      expect(find.text('Allow notifications'), findsOneWidget);
      expect(find.text('MyAnimeList'), findsOneWidget);
      expect(find.text('AniList'), findsOneWidget);
      expect(find.text('Kitsu'), findsOneWidget);
      expect(find.text('Simkl'), findsOneWidget);
      // 4 per-tracker airing switches (one per connected tracker).
      expect(find.text('Airing episode reminders'), findsNWidgets(4));
      // MAL PM web session expired banner with Reconnect action.
      expect(find.text(S.current.Pmn_Session_Expired), findsOneWidget);
      expect(find.text(S.current.Pmn_Reconnect), findsOneWidget);

      // Even with airing master OFF, MAL PM & AniList inbox switches are enabled!
      expect(bloc.state.notifications.enabled, isFalse);
      final pmTile = tester.widget<SwitchListTile>(
        find.ancestor(
          of: find.text(S.current.Mhw_Switch_Messages),
          matching: find.byType(SwitchListTile),
        ),
      );
      expect(pmTile.onChanged, isNotNull);
      final alTile = tester.widget<SwitchListTile>(
        find.ancestor(
          of: find.text(S.current.Ahx_Switch_Push),
          matching: find.byType(SwitchListTile),
        ),
      );
      expect(alTile.onChanged, isNotNull);
    });
  });
}
