import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart'
    show AccountType, DisplayType, TabType, TitleLang;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/anime_manga_settings.dart';
import 'package:mywatchlist/screens/settings/dub_settings.dart';
import 'package:mywatchlist/screens/settings/list_prefs_settings.dart';
import 'package:mywatchlist/screens/settings/prefs/sidebar_editor.dart';
import 'package:mywatchlist/screens/settings/settings_page.dart';
import 'package:mywatchlist/screens/settings/user_prefs_settings.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/preferences/tracker_scope.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

class _SlowWriteStore extends PreferencesStore {
  Completer<void>? gate;
  int writeStarted = 0;

  _SlowWriteStore(super.prefs);

  @override
  Future<void> writeFor(
    AccountType tracker,
    AppPreferences next, {
    AppPreferences? previous,
  }) async {
    writeStarted++;
    final pending = gate;
    if (pending != null) {
      await pending.future;
    }
    return super.writeFor(tracker, next, previous: previous);
  }
}

Future<PreferencesStore> _store([Map<String, Object> initial = const {}]) async {
  SharedPreferences.setMockInitialValues(initial);
  return PreferencesStore(await SharedPreferences.getInstance());
}

Future<PreferencesBloc> _pumpPage(
  WidgetTester tester,
  Widget page, {
  AccountType tracker = AccountType.anilist,
  Locale locale = const Locale('en'),
  PreferencesBloc? bloc,
}) async {
  tester.view.physicalSize = const Size(900, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await UserManager.instance.setCurrentTracker(tracker);
  await S.load(locale);

  final activeBloc = bloc ?? PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
  if (bloc == null) addTearDown(activeBloc.close);

  await tester.pumpWidget(
    BlocProvider<PreferencesBloc>.value(
      value: activeBloc,
      child: MaterialApp(
        locale: locale,
        supportedLocales: S.delegate.supportedLocales,
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return activeBloc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  forbidNetwork();

  setUp(() async {
    Preferences.reset();
    SharedPreferences.setMockInitialValues({});
    await UserManager.instance.setCurrentTracker(AccountType.none);
    await LanguageBloc.apply('en');
  });

  tearDown(() async {
    Preferences.reset();
    await UserManager.instance.setCurrentTracker(AccountType.none);
    await LanguageBloc.apply('en');
  });

  group('PreferencesBloc per-tracker isolation', () {
    test('editing tracker-scoped fields on AniList leaves MAL untouched and vice versa', () async {
      final store = await _store();
      await UserManager.instance.setCurrentTracker(AccountType.anilist);
      final bloc = PreferencesBloc(store: store);
      addTearDown(bloc.close);

      final customAnimeTabs = ContentPreferences.defaultAnimeTabs
          .map((t) => t.tabType == TabType.Synopsis ? t.copyWith(visible: false) : t)
          .toList();
      final customSidebar = defaultSidebarItems
          .map((s) => s.item == SidebarItem.friends ? s.copyWith(visible: false) : s)
          .toList();

      bloc.add(GeneralPreferencesChanged((p) => p.copyWith(
            nsfw: true,
            preferredTitle: TitleLang.ja,
            startupPage: StartupPage.userList,
            defaultDisplayType: DisplayType.grid,
            showDubStatus: true,
            dubLanguage: 'french',
            sidebarItems: customSidebar,
          )));
      bloc.add(ContentPreferencesChanged((p) => p.copyWith(
            hideScore: true,
            showCountdownOnDetail: false,
            animeTabs: customAnimeTabs,
          )));
      bloc.add(ListPreferencesChanged((p) => p.copyWith(
            defaultCategory: ListCategory.manga,
            defaultAnimeTab: 'completed',
            defaultMangaTab: 'reading',
          )));
      await bloc.stream.firstWhere((s) => s.list.defaultAnimeTab == 'completed');

      // AniList state & mirror reflect all changes.
      expect(bloc.activeTracker, AccountType.anilist);
      expect(Preferences.general.nsfw, isTrue);
      expect(Preferences.general.preferredTitle, TitleLang.ja);
      expect(Preferences.general.startupPage, StartupPage.userList);
      expect(Preferences.general.defaultDisplayType, DisplayType.grid);
      expect(Preferences.general.showDubStatus, isTrue);
      expect(Preferences.general.dubLanguage, 'french');
      expect(Preferences.content.hideScore, isTrue);
      expect(Preferences.content.animeTabs.first.visible, isFalse);
      expect(Preferences.list.defaultCategory, ListCategory.manga);
      expect(Preferences.list.defaultAnimeTab, 'completed');

      // Switch to MAL: all tracker-scoped settings are still at MAL defaults.
      await UserManager.instance.setCurrentTracker(AccountType.myanimelist);
      await Future<void>.delayed(Duration.zero);
      expect(bloc.activeTracker, AccountType.myanimelist);
      expect(bloc.state.general.nsfw, isFalse);
      expect(bloc.state.general.preferredTitle, TitleLang.ro);
      expect(bloc.state.general.startupPage, StartupPage.home);
      expect(bloc.state.general.defaultDisplayType, DisplayType.list_vert);
      expect(bloc.state.general.showDubStatus, isFalse);
      expect(bloc.state.general.dubLanguage, 'english');
      expect(bloc.state.content.hideScore, isFalse);
      expect(bloc.state.content.animeTabs.first.visible, isTrue);
      expect(bloc.state.list.defaultCategory, ListCategory.none);
      expect(bloc.state.list.defaultAnimeTab, ListPreferences.noDefaultTab);
      expect(Preferences.current, bloc.state);

      // Edit MAL independently.
      bloc.add(GeneralPreferencesChanged((p) => p.copyWith(
            preferredTitle: TitleLang.en,
            startupPage: StartupPage.explore,
          )));
      bloc.add(ListPreferencesChanged((p) => p.copyWith(defaultAnimeTab: 'watching')));
      await bloc.stream.firstWhere((s) => s.list.defaultAnimeTab == 'watching');

      // Switch back to AniList: AniList still has its own values.
      await UserManager.instance.setCurrentTracker(AccountType.anilist);
      await Future<void>.delayed(Duration.zero);
      expect(bloc.activeTracker, AccountType.anilist);
      expect(Preferences.general.nsfw, isTrue);
      expect(Preferences.general.preferredTitle, TitleLang.ja);
      expect(Preferences.general.startupPage, StartupPage.userList);
      expect(Preferences.content.hideScore, isTrue);
      expect(Preferences.content.animeTabs.first.visible, isFalse);
      expect(Preferences.list.defaultAnimeTab, 'completed');
      expect(
        Preferences.general.sidebarItems
            .firstWhere((i) => i.item == SidebarItem.friends)
            .visible,
        isFalse,
      );

      // And MAL retained its own edits.
      expect(store.readFor(AccountType.myanimelist).general.preferredTitle, TitleLang.en);
      expect(store.readFor(AccountType.myanimelist).general.startupPage, StartupPage.explore);
      expect(store.readFor(AccountType.myanimelist).list.defaultAnimeTab, 'watching');
    });

    test('switching UserManager.currentTracker updates bloc state and Preferences.current immediately',
        () async {
      final store = await _store();
      await store.writeFor(
        AccountType.myanimelist,
        const AppPreferences(
          general: GeneralPreferences(preferredTitle: TitleLang.en, nsfw: true),
          list: ListPreferences(defaultAnimeTab: 'watching'),
        ),
      );
      await store.writeFor(
        AccountType.kitsu,
        const AppPreferences(
          general: GeneralPreferences(preferredTitle: TitleLang.ja, nsfw: false),
          list: ListPreferences(defaultAnimeTab: 'completed'),
        ),
      );

      await UserManager.instance.setCurrentTracker(AccountType.myanimelist);
      final bloc = PreferencesBloc(store: store);
      addTearDown(bloc.close);

      expect(bloc.state.general.preferredTitle, TitleLang.en);
      expect(Preferences.general.nsfw, isTrue);
      expect(Preferences.list.defaultAnimeTab, 'watching');

      final switchedToKitsu = bloc.stream.first;
      await UserManager.instance.setCurrentTracker(AccountType.kitsu);
      await switchedToKitsu;
      expect(bloc.activeTracker, AccountType.kitsu);
      expect(bloc.state.general.preferredTitle, TitleLang.ja);
      expect(bloc.state.general.nsfw, isFalse);
      expect(Preferences.current, bloc.state);
      expect(Preferences.list.defaultAnimeTab, 'completed');

      // Explicit SwitchPreferencesTracker event also switches cleanly.
      bloc.add(const SwitchPreferencesTracker(AccountType.myanimelist));
      await bloc.stream.firstWhere((s) => s.general.preferredTitle == TitleLang.en);
      expect(bloc.activeTracker, AccountType.myanimelist);
      expect(Preferences.general.preferredTitle, TitleLang.en);
    });

    test('app-scoped settings stay shared across all trackers', () async {
      final store = await _store();
      await UserManager.instance.setCurrentTracker(AccountType.anilist);
      final bloc = PreferencesBloc(store: store);
      addTearDown(bloc.close);

      bloc.add(GeneralPreferencesChanged((p) => p.copyWith(
            keepPagesInMemory: true,
            statsBreakdownChart: true,
            statsChartColors: const [0xFF112233, -1, -1, -1, -1],
            nsfw: true,
          )));
      bloc.add(ContentPreferencesChanged((p) => p.copyWith(
            timezone: TimezonePref.jst,
            hideScore: true,
          )));
      await bloc.stream.firstWhere((s) => s.content.timezone == TimezonePref.jst);

      for (final tracker in [
        AccountType.myanimelist,
        AccountType.kitsu,
        AccountType.simkl,
      ]) {
        await UserManager.instance.setCurrentTracker(tracker);
        await Future<void>.delayed(Duration.zero);
        expect(bloc.state.general.keepPagesInMemory, isTrue, reason: tracker.name);
        expect(bloc.state.general.statsBreakdownChart, isTrue, reason: tracker.name);
        expect(bloc.state.general.statsChartColors.first, 0xFF112233, reason: tracker.name);
        expect(bloc.state.content.timezone, TimezonePref.jst, reason: tracker.name);
        // Tracker-scoped fields did NOT leak.
        expect(bloc.state.general.nsfw, isFalse, reason: tracker.name);
        expect(bloc.state.content.hideScore, isFalse, reason: tracker.name);
      }

      // Updating timezone on Simkl updates it for AniList without clobbering AniList's hideScore.
      bloc.add(ContentPreferencesChanged((p) => p.copyWith(timezone: TimezonePref.utc)));
      await bloc.stream.firstWhere((s) => s.content.timezone == TimezonePref.utc);

      await UserManager.instance.setCurrentTracker(AccountType.anilist);
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.content.timezone, TimezonePref.utc);
      expect(bloc.state.content.hideScore, isTrue);
      expect(bloc.state.general.nsfw, isTrue);
    });

    test('stale async write during a rapid tracker switch never overwrites the new tracker state',
        () async {
      SharedPreferences.setMockInitialValues({});
      final shared = await SharedPreferences.getInstance();
      final slowStore = _SlowWriteStore(shared);

      await UserManager.instance.setCurrentTracker(AccountType.myanimelist);
      final bloc = PreferencesBloc(store: slowStore);
      addTearDown(bloc.close);

      final emitted = <AppPreferences>[];
      final sub = bloc.stream.listen(emitted.add);
      addTearDown(sub.cancel);

      final gate = Completer<void>();
      slowStore.gate = gate;

      // Start a write on MAL that stays suspended in flight.
      bloc.add(GeneralPreferencesChanged((p) => p.copyWith(nsfw: true)));
      await Future<void>.delayed(Duration.zero);
      expect(slowStore.writeStarted, 1);

      // Rapidly switch trackers while MAL's write is still in flight.
      await UserManager.instance.setCurrentTracker(AccountType.anilist);
      await UserManager.instance.setCurrentTracker(AccountType.kitsu);

      // Now finish MAL's write.
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Final state must belong to Kitsu (nsfw: false), and MAL's write must NOT have been
      // emitted as an active state after switching away.
      expect(bloc.activeTracker, AccountType.kitsu);
      expect(bloc.state.general.nsfw, isFalse);
      expect(Preferences.general.nsfw, isFalse);
      expect(emitted.any((s) => s.general.nsfw), isFalse);
      // MAL's storage did receive its persisted value.
      expect(slowStore.readFor(AccountType.myanimelist).general.nsfw, isTrue);
      expect(slowStore.readFor(AccountType.kitsu).general.nsfw, isFalse);
    });

    test('closing PreferencesBloc removes its UserManager listener', () async {
      final store = await _store();
      await UserManager.instance.setCurrentTracker(AccountType.myanimelist);
      final bloc = PreferencesBloc(store: store);
      await bloc.close();

      expect(Preferences.bloc, isNull);
      // Switching trackers after close must not throw ("Cannot add new events after calling close").
      await UserManager.instance.setCurrentTracker(AccountType.anilist);
      await UserManager.instance.setCurrentTracker(AccountType.kitsu);
    });
  });

  group('Migration and explicit readFor', () {
    test('one-time migration copies v1 global blobs into all 4 trackers without data loss',
        () async {
      final customAnimeTabs = ContentPreferences.defaultAnimeTabs
          .map((t) => t.tabType == TabType.News ? t.copyWith(visible: false) : t)
          .toList();
      final store = await _store({
        PreferencesStore.keyGeneral: jsonEncode(const GeneralPreferences(
          nsfw: true,
          preferredTitle: TitleLang.ja,
          startupPage: StartupPage.explore,
          keepPagesInMemory: true,
          showDubStatus: true,
        ).toJson()),
        PreferencesStore.keyContent: jsonEncode(ContentPreferences(
          hideScore: true,
          timezone: TimezonePref.jst,
          animeTabs: customAnimeTabs,
        ).toJson()),
        PreferencesStore.keyList: jsonEncode(const ListPreferences(
          defaultCategory: ListCategory.manga,
          defaultAnimeTab: 'completed',
          defaultMangaTab: 'reading',
        ).toJson()),
      });

      await store.migrateLegacy();

      expect(store.prefs.getBool(TrackerScope.migrationDoneKey), isTrue);

      for (final tracker in TrackerScope.trackers) {
        final generalKey = TrackerScope.key(PreferencesStore.keyGeneral, tracker);
        final contentKey = TrackerScope.key(PreferencesStore.keyContent, tracker);
        final listKey = TrackerScope.key(PreferencesStore.keyList, tracker);

        expect(store.prefs.containsKey(generalKey), isTrue, reason: generalKey);
        expect(store.prefs.containsKey(contentKey), isTrue, reason: contentKey);
        expect(store.prefs.containsKey(listKey), isTrue, reason: listKey);

        // Per-tracker blobs must contain ONLY tracker-scoped fields (no app-scoped fields).
        final rawGeneral = jsonDecode(store.prefs.getString(generalKey)!) as Map<String, dynamic>;
        final rawContent = jsonDecode(store.prefs.getString(contentKey)!) as Map<String, dynamic>;
        expect(rawGeneral.containsKey('keepPagesInMemory'), isFalse);
        expect(rawContent.containsKey('timezone'), isFalse);

        final prefs = store.readFor(tracker);
        expect(prefs.general.nsfw, isTrue, reason: tracker.name);
        expect(prefs.general.preferredTitle, TitleLang.ja, reason: tracker.name);
        expect(prefs.general.startupPage, StartupPage.explore, reason: tracker.name);
        expect(prefs.general.keepPagesInMemory, isTrue, reason: tracker.name);
        expect(prefs.general.showDubStatus, isTrue, reason: tracker.name);
        expect(prefs.content.hideScore, isTrue, reason: tracker.name);
        expect(prefs.content.timezone, TimezonePref.jst, reason: tracker.name);
        expect(prefs.content.visibleTabs(manga: false), isNot(contains(TabType.News)));
        expect(prefs.list.defaultCategory, ListCategory.manga, reason: tracker.name);
        expect(prefs.list.defaultAnimeTab, 'completed', reason: tracker.name);
        expect(prefs.list.defaultMangaTab, 'reading', reason: tracker.name);
      }

      // Editing AniList after migration does not change MAL's migrated copy.
      await store.writeFor(
        AccountType.anilist,
        store.readFor(AccountType.anilist).copyWith(
              general: store.readFor(AccountType.anilist).general.copyWith(nsfw: false),
            ),
      );
      expect(store.readFor(AccountType.anilist).general.nsfw, isFalse);
      expect(store.readFor(AccountType.myanimelist).general.nsfw, isTrue);

      // Re-running migration is idempotent (even after clearing Kitsu's copy).
      await store.clearFor(AccountType.kitsu);
      await store.migrateToTrackerScope();
      expect(
        store.prefs.containsKey(TrackerScope.key(PreferencesStore.keyGeneral, AccountType.kitsu)),
        isFalse,
      );
    });

    test('migration preserves any existing per-tracker copy already saved', () async {
      final store = await _store({
        PreferencesStore.keyGeneral: jsonEncode({'preferredTitle': 'ja', 'nsfw': true}),
        TrackerScope.key(PreferencesStore.keyGeneral, AccountType.anilist):
            jsonEncode({'preferredTitle': 'en', 'nsfw': false}),
      });

      await store.migrateToTrackerScope();

      expect(store.readFor(AccountType.anilist).general.preferredTitle, TitleLang.en);
      expect(store.readFor(AccountType.anilist).general.nsfw, isFalse);
      expect(store.readFor(AccountType.myanimelist).general.preferredTitle, TitleLang.ja);
      expect(store.readFor(AccountType.myanimelist).general.nsfw, isTrue);
    });

    test('PreferencesStore.readFor(tracker) returns explicit tracker settings without a bloc',
        () async {
      final store = await _store();
      await store.writeFor(
        AccountType.myanimelist,
        const AppPreferences(
          general: GeneralPreferences(nsfw: true, preferredTitle: TitleLang.en),
          content: ContentPreferences(timezone: TimezonePref.utc, hideScore: true),
        ),
      );
      await store.writeFor(
        AccountType.simkl,
        const AppPreferences(
          general: GeneralPreferences(nsfw: false, preferredTitle: TitleLang.ja),
          content: ContentPreferences(timezone: TimezonePref.utc, hideScore: false),
        ),
      );

      // Even while UserManager is on AniList and no PreferencesBloc exists,
      // background workers calling PreferencesStore.readFor(tracker) get each tracker's own copy.
      await UserManager.instance.setCurrentTracker(AccountType.anilist);
      expect(Preferences.bloc, isNull);

      final freshStore = PreferencesStore(await SharedPreferences.getInstance());
      final mal = freshStore.readFor(AccountType.myanimelist);
      final simkl = freshStore.readFor(AccountType.simkl);

      expect(mal.general.nsfw, isTrue);
      expect(mal.general.preferredTitle, TitleLang.en);
      expect(mal.content.hideScore, isTrue);
      expect(mal.content.timezone, TimezonePref.utc);

      expect(simkl.general.nsfw, isFalse);
      expect(simkl.general.preferredTitle, TitleLang.ja);
      expect(simkl.content.hideScore, isFalse);
      expect(simkl.content.timezone, TimezonePref.utc);
    });
  });

  group('Settings screens tracker scope UI (EN + FR)', () {
    testWidgets('UserPrefSettingsPage shows active tracker scope (EN + FR) and isolates edits',
        (tester) async {
      final bloc = await _pumpPage(
        tester,
        const UserPrefSettingsPage(),
        tracker: AccountType.anilist,
        locale: const Locale('en'),
      );

      expect(find.text('Settings for AniList'), findsOneWidget);
      expect(find.text('MyAnimeList only: no effect on AniList.'), findsWidgets);
      expect(find.text('Show tag suggestions'), findsOneWidget);

      await tester.tap(find.text('Adult content'));
      await tester.pumpAndSettle();
      expect(bloc.store.readFor(AccountType.anilist).general.nsfw, isTrue);
      expect(bloc.store.readFor(AccountType.myanimelist).general.nsfw, isFalse);

      // French localization checks.
      await _pumpPage(
        tester,
        const UserPrefSettingsPage(),
        tracker: AccountType.anilist,
        locale: const Locale('fr', 'FR'),
        bloc: bloc,
      );
      expect(find.text('Réglages pour AniList'), findsOneWidget);
      expect(find.text('Suggestions de balises'), findsOneWidget);
      expect(find.text('Show tag suggestions'), findsNothing);
      expect(find.text('Settings for AniList'), findsNothing);
    });

    testWidgets('ListPreferenceSettingsPage shows active tracker scope (EN + FR)', (tester) async {
      await _pumpPage(
        tester,
        const ListPreferenceSettingsPage(),
        tracker: AccountType.kitsu,
        locale: const Locale('en'),
      );
      expect(find.text('Settings for Kitsu'), findsOneWidget);

      await _pumpPage(
        tester,
        const ListPreferenceSettingsPage(),
        tracker: AccountType.kitsu,
        locale: const Locale('fr', 'FR'),
      );
      expect(find.text('Réglages pour Kitsu'), findsOneWidget);
    });

    testWidgets('AnimeMangaSettingsPage and DetailTabsEditor show active tracker scope (EN + FR)',
        (tester) async {
      await _pumpPage(
        tester,
        const AnimeMangaSettingsPage(),
        tracker: AccountType.simkl,
        locale: const Locale('en'),
      );
      expect(find.text('Settings for Simkl'), findsOneWidget);
      expect(find.text('Simkl'), findsNothing);
      expect(find.text('App-wide · Shared across all trackers.'), findsOneWidget);

      await _pumpPage(
        tester,
        const AnimeMangaSettingsPage(),
        tracker: AccountType.simkl,
        locale: const Locale('fr', 'FR'),
      );
      expect(find.text('Réglages pour Simkl'), findsOneWidget);
      expect(find.text('Global · Partagé entre tous les services.'), findsOneWidget);
    });

    testWidgets('DubSettingsPage and SidebarEditorPage show active tracker scope (EN + FR)',
        (tester) async {
      await _pumpPage(
        tester,
        const DubSettingsPage(),
        tracker: AccountType.myanimelist,
        locale: const Locale('en'),
      );
      expect(find.text('Settings for MyAnimeList'), findsOneWidget);

      await _pumpPage(
        tester,
        const DubSettingsPage(),
        tracker: AccountType.myanimelist,
        locale: const Locale('fr', 'FR'),
      );
      expect(find.text('Réglages pour MyAnimeList'), findsOneWidget);

      await _pumpPage(
        tester,
        const SidebarEditorPage(),
        tracker: AccountType.anilist,
        locale: const Locale('en'),
      );
      expect(find.text('Settings for AniList'), findsOneWidget);

      await _pumpPage(
        tester,
        const SidebarEditorPage(),
        tracker: AccountType.anilist,
        locale: const Locale('fr', 'FR'),
      );
      expect(find.text('Réglages pour AniList'), findsOneWidget);
    });

    testWidgets('SettingsPage distinguishes tracker-scoped vs app-wide settings and updates live',
        (tester) async {
      await _pumpPage(
        tester,
        const SettingsPage(),
        tracker: AccountType.anilist,
        locale: const Locale('en'),
      );
      expect(find.text('Settings for AniList'), findsOneWidget);
      expect(find.text('Saved separately for AniList'), findsOneWidget);
      expect(find.text('App-wide'), findsNothing);
      expect(find.text('AniList'), findsNothing);

      // Switching tracker updates the settings hub header live.
      await UserManager.instance.setCurrentTracker(AccountType.kitsu);
      await tester.pumpAndSettle();
      expect(find.text('Settings for Kitsu'), findsOneWidget);
      expect(find.text('Saved separately for Kitsu'), findsOneWidget);
      expect(find.text('Kitsu'), findsNothing);

      // French translations on SettingsPage.
      await _pumpPage(
        tester,
        const SettingsPage(),
        tracker: AccountType.kitsu,
        locale: const Locale('fr', 'FR'),
      );
      expect(find.text('Réglages pour Kitsu'), findsOneWidget);
      expect(find.text('Enregistré séparément pour Kitsu'), findsOneWidget);
      expect(find.text('Global'), findsNothing);
    });
  });
}
