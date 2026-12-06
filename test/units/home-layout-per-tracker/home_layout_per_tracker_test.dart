import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType, HomePageTileSize;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/mal_home_settings.dart';
import 'package:mywatchlist/user/MAL/mal_home_page_preferences.dart';
import 'package:mywatchlist/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/preferences/tracker_scope.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_home_sections.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_rows.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_home_plan.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

Widget _wrapApp(
  Widget child, {
  required HomePreferencesBloc bloc,
  Locale locale = const Locale('en'),
}) {
  return BlocProvider<HomePreferencesBloc>.value(
    value: bloc,
    child: MaterialApp(
      locale: locale,
      supportedLocales: S.delegate.supportedLocales,
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: child,
    ),
  );
}

Future<void> _pumpApp(
  WidgetTester tester,
  Widget child, {
  required HomePreferencesBloc bloc,
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(_wrapApp(child, bloc: bloc, locale: locale));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  forbidNetwork();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await UserManager.instance.setCurrentTracker(AccountType.none);
    await LanguageBloc.apply('en');
  });

  tearDown(() async {
    await UserManager.instance.setCurrentTracker(AccountType.none);
    await LanguageBloc.apply('en');
  });

  group('supportedHomeSectionsFor', () {
    test('MyAnimeList and none support every section type in picker order', () {
      expect(
        supportedHomeSectionsFor(AccountType.myanimelist),
        kSectionPickerOrder,
      );
      expect(
        supportedHomeSectionsFor(AccountType.none),
        kSectionPickerOrder,
      );
      expect(
        supportedHomeSectionsFor(AccountType.myanimelist).toSet(),
        SectionType.values.toSet(),
      );
    });

    test('AniList matches anilistShowsSection exactly', () {
      final expected = {
        for (final t in SectionType.values)
          if (anilistShowsSection(HomeSectionPreference(type: t))) t,
      };
      final actual = supportedHomeSectionsFor(AccountType.anilist);
      expect(actual.toSet(), expected);
      expect(actual.length, expected.length);
      expect(actual, isNot(contains(SectionType.friendsActivity)));
      expect(actual, isNot(contains(SectionType.news)));
      expect(actual, isNot(contains(SectionType.features)));
      expect(actual, isNot(contains(SectionType.topDoujin)));
      expect(actual, contains(SectionType.forum));
      expect(actual, contains(SectionType.userList));
    });

    test('Kitsu matches kitsuSectionSupported exactly', () {
      final expected = {
        for (final t in SectionType.values)
          if (kitsuSectionSupported(HomeSectionPreference(type: t))) t,
      };
      final actual = supportedHomeSectionsFor(AccountType.kitsu);
      expect(actual.toSet(), expected);
      expect(actual.length, expected.length);
      expect(actual, isNot(contains(SectionType.friendsActivity)));
      expect(actual, isNot(contains(SectionType.forum)));
      expect(actual, isNot(contains(SectionType.features)));
      expect(actual, isNot(contains(SectionType.suggested)));
      expect(actual, contains(SectionType.news));
      expect(actual, contains(SectionType.userList));
    });

    test('Simkl matches simklHomePlan handled sections exactly', () {
      final handled = <SectionType>{};
      for (final t in SectionType.values) {
        if (t == SectionType.userList) {
          handled.add(t);
          continue;
        }
        final plan = simklHomePlan([HomeSectionPreference(type: t)]);
        if (plan.any((b) => b.feed != null)) {
          handled.add(t);
        }
      }
      final actual = supportedHomeSectionsFor(AccountType.simkl);
      expect(actual.toSet(), handled);
      expect(actual.length, handled.length);
      expect(actual, isNot(contains(SectionType.friendsActivity)));
      expect(actual, isNot(contains(SectionType.forum)));
      expect(actual, isNot(contains(SectionType.news)));
      expect(actual, isNot(contains(SectionType.features)));
      expect(actual, isNot(contains(SectionType.topManga)));
      expect(actual, contains(SectionType.seasonNow));
      expect(actual, contains(SectionType.userList));
    });
  });

  group('MalHomePreferences per-tracker storage', () {
    test('uses TrackerScope home_preferences_v2:<tracker> keys', () {
      for (final tracker in TrackerScope.trackers) {
        expect(
          MalHomePreferences.storageKeyFor(tracker),
          TrackerScope.key('home_preferences_v2', tracker),
        );
      }
      expect(
        MalHomePreferences.storageKeyFor(AccountType.none),
        'home_preferences_v2:myanimelist',
      );
    });

    test('editing AniList layout leaves MAL unchanged and vice versa', () async {
      final malInitial = MalHomePreferences(
        sections: [
          HomeSectionPreference(type: SectionType.news, itemCount: 10),
          HomeSectionPreference(type: SectionType.friendsActivity, itemCount: 15),
          HomeSectionPreference(type: SectionType.seasonNow, itemCount: 15),
          HomeSectionPreference(type: SectionType.topScore, itemCount: 20),
        ],
        tileSize: HomePageTileSize.m,
      );
      await malInitial.save(tracker: AccountType.myanimelist);

      // Edit AniList: toggle, reorder, change tileSize, add/remove sections.
      final anilistEdited = MalHomePreferences(
        sections: [
          HomeSectionPreference(type: SectionType.topPopular, enabled: false, itemCount: 25),
          HomeSectionPreference(type: SectionType.forum, itemCount: 10),
          HomeSectionPreference(type: SectionType.userList, userCategory: 'manga'),
        ],
        tileSize: HomePageTileSize.xl,
      );
      await anilistEdited.save(tracker: AccountType.anilist);

      // MAL must be completely untouched.
      final malLoaded = await MalHomePreferences.load(tracker: AccountType.myanimelist);
      expect(malLoaded.tileSize, HomePageTileSize.m);
      expect(
        malLoaded.sections.map((s) => s.type),
        [
          SectionType.news,
          SectionType.friendsActivity,
          SectionType.seasonNow,
          SectionType.topScore,
        ],
      );
      expect(malLoaded.sections.every((s) => s.enabled), isTrue);

      // AniList keeps its own edits.
      final anilistLoaded = await MalHomePreferences.load(tracker: AccountType.anilist);
      expect(anilistLoaded.tileSize, HomePageTileSize.xl);
      expect(
        anilistLoaded.sections.map((s) => s.type),
        [SectionType.topPopular, SectionType.forum, SectionType.userList],
      );
      expect(anilistLoaded.sections[0].enabled, isFalse);

      // Now edit MAL and verify AniList is untouched.
      malLoaded.tileSize = HomePageTileSize.xs;
      malLoaded.sections[0].enabled = false;
      await malLoaded.save(tracker: AccountType.myanimelist);

      final anilistAfterMalEdit = await MalHomePreferences.load(tracker: AccountType.anilist);
      expect(anilistAfterMalEdit.tileSize, HomePageTileSize.xl);
      expect(
        anilistAfterMalEdit.sections.map((s) => s.type),
        [SectionType.topPopular, SectionType.forum, SectionType.userList],
      );
    });

    test('resetToDefault resets only the targeted tracker', () async {
      final customMal = MalHomePreferences(
        sections: [HomeSectionPreference(type: SectionType.topManga, itemCount: 25)],
        tileSize: HomePageTileSize.xs,
      );
      final customAnilist = MalHomePreferences(
        sections: [HomeSectionPreference(type: SectionType.forum, itemCount: 10)],
        tileSize: HomePageTileSize.xl,
      );
      await customMal.save(tracker: AccountType.myanimelist);
      await customAnilist.save(tracker: AccountType.anilist);

      final resetAnilist = await MalHomePreferences.resetToDefault(tracker: AccountType.anilist);
      expect(resetAnilist.tileSize, HomePageTileSize.l);
      expect(
        resetAnilist.sections.map((s) => s.type),
        MalHomePreferences.defaultsFor(AccountType.anilist).sections.map((s) => s.type),
      );

      final malAfter = await MalHomePreferences.load(tracker: AccountType.myanimelist);
      expect(malAfter.tileSize, HomePageTileSize.xs);
      expect(malAfter.sections.map((s) => s.type), [SectionType.topManga]);
    });

    test('load() and save() default to UserManager.instance.currentTracker', () async {
      await UserManager.instance.setCurrentTracker(AccountType.kitsu);
      final kitsuPrefs = MalHomePreferences(
        sections: [
          HomeSectionPreference(type: SectionType.news, itemCount: 10),
          HomeSectionPreference(type: SectionType.topDoujin, itemCount: 15),
        ],
        tileSize: HomePageTileSize.s,
      );
      await kitsuPrefs.save();

      final loadedKitsu = await MalHomePreferences.load();
      expect(loadedKitsu.tileSize, HomePageTileSize.s);
      expect(loadedKitsu.sections.map((s) => s.type), [SectionType.news, SectionType.topDoujin]);

      // MAL still has its defaults (untouched).
      final loadedMal = await MalHomePreferences.load(tracker: AccountType.myanimelist);
      expect(loadedMal.tileSize, HomePageTileSize.l);
      expect(loadedMal.sections.first.type, SectionType.news);
      expect(loadedMal.sections[1].type, SectionType.friendsActivity);
    });
  });

  group('One-time legacy migration', () {
    test('migrates legacy mal_home_preferences into all trackers without data loss', () async {
      final legacy = MalHomePreferences(
        sections: [
          HomeSectionPreference(type: SectionType.topScore, itemCount: 20),
          HomeSectionPreference(type: SectionType.seasonNow, enabled: false, itemCount: 10),
        ],
        tileSize: HomePageTileSize.s,
      );
      SharedPreferences.setMockInitialValues({
        MalHomePreferences.legacyPrefsKey: jsonEncode(legacy.toJson()),
      });

      // First load is for AniList.
      final anilist = await MalHomePreferences.load(tracker: AccountType.anilist);
      expect(anilist.tileSize, HomePageTileSize.s);
      expect(anilist.sections.map((s) => s.type), [SectionType.topScore, SectionType.seasonNow]);
      expect(anilist.sections[1].enabled, isFalse);

      // All 4 trackers now have v2 keys seeded from legacy.
      final prefs = await SharedPreferences.getInstance();
      for (final tracker in TrackerScope.trackers) {
        expect(
          prefs.containsKey(TrackerScope.key('home_preferences_v2', tracker)),
          isTrue,
          reason: tracker.name,
        );
      }

      // Modifying AniList must not affect MAL, Kitsu, or Simkl.
      anilist.tileSize = HomePageTileSize.xl;
      await anilist.save(tracker: AccountType.anilist);

      final kitsu = await MalHomePreferences.load(tracker: AccountType.kitsu);
      expect(kitsu.tileSize, HomePageTileSize.s);
      expect(kitsu.sections.map((s) => s.type), [SectionType.topScore, SectionType.seasonNow]);

      final simkl = await MalHomePreferences.load(tracker: AccountType.simkl);
      expect(simkl.tileSize, HomePageTileSize.s);

      // MAL gets its migrated legacy layout plus one-time friendsActivity insertion.
      final mal = await MalHomePreferences.load(tracker: AccountType.myanimelist);
      expect(mal.tileSize, HomePageTileSize.s);
      expect(
        mal.sections.map((s) => s.type),
        [SectionType.friendsActivity, SectionType.topScore, SectionType.seasonNow],
      );

      // Resetting AniList after migration does not re-import legacy.
      await MalHomePreferences.resetToDefault(tracker: AccountType.anilist);
      final anilistAfterReset = await MalHomePreferences.load(tracker: AccountType.anilist);
      expect(anilistAfterReset.tileSize, HomePageTileSize.l);
    });

    test('migration preserves pre-existing v2 keys and handles corrupt legacy JSON', () async {
      final existingAnilist = MalHomePreferences(
        sections: [HomeSectionPreference(type: SectionType.forum, itemCount: 10)],
        tileSize: HomePageTileSize.xl,
      );
      final legacy = MalHomePreferences(
        sections: [HomeSectionPreference(type: SectionType.topScore, itemCount: 20)],
        tileSize: HomePageTileSize.xs,
      );
      SharedPreferences.setMockInitialValues({
        MalHomePreferences.legacyPrefsKey: jsonEncode(legacy.toJson()),
        'home_preferences_v2:anilist': jsonEncode(existingAnilist.toJson()),
      });

      final anilist = await MalHomePreferences.load(tracker: AccountType.anilist);
      expect(anilist.tileSize, HomePageTileSize.xl);
      expect(anilist.sections.map((s) => s.type), [SectionType.forum]);

      final kitsu = await MalHomePreferences.load(tracker: AccountType.kitsu);
      expect(kitsu.tileSize, HomePageTileSize.xs);
      expect(kitsu.sections.map((s) => s.type), [SectionType.topScore]);

      // Corrupt legacy blob falls back to defaults without throwing.
      SharedPreferences.setMockInitialValues({
        MalHomePreferences.legacyPrefsKey: '{not valid json',
      });
      final fallback = await MalHomePreferences.load(tracker: AccountType.simkl);
      expect(fallback.tileSize, HomePageTileSize.l);
      expect(
        fallback.sections.map((s) => s.type),
        MalHomePreferences.defaultsFor(AccountType.simkl).sections.map((s) => s.type),
      );
    });
  });

  group('HomePreferencesBloc', () {
    test('reloads saved layout when UserManager.instance.currentTracker changes', () async {
      final malPrefs = MalHomePreferences(
        sections: [HomeSectionPreference(type: SectionType.news, itemCount: 10)],
        tileSize: HomePageTileSize.s,
      );
      final anilistPrefs = MalHomePreferences(
        sections: [HomeSectionPreference(type: SectionType.topManhwa, itemCount: 20)],
        tileSize: HomePageTileSize.xl,
      );
      await malPrefs.save(tracker: AccountType.myanimelist);
      await anilistPrefs.save(tracker: AccountType.anilist);

      await UserManager.instance.setCurrentTracker(AccountType.myanimelist);
      final bloc = HomePreferencesBloc();
      addTearDown(bloc.close);

      bloc.add(LoadHomePreferencesEvent());
      await expectLater(
        bloc.stream,
        emitsThrough(
          isA<HomePreferencesState>()
              .having((s) => s.isLoading, 'isLoading', isFalse)
              .having((s) => s.tracker, 'tracker', AccountType.myanimelist)
              .having((s) => s.preferences.tileSize, 'tileSize', HomePageTileSize.s),
        ),
      );

      // Switch active tracker to AniList via UserManager.
      final switchedToAnilist = bloc.stream.firstWhere(
        (s) => !s.isLoading && s.tracker == AccountType.anilist,
      );
      await UserManager.instance.setCurrentTracker(AccountType.anilist);
      final anilistState = await switchedToAnilist;
      expect(anilistState.preferences.tileSize, HomePageTileSize.xl);
      expect(anilistState.preferences.sections.map((s) => s.type), [SectionType.topManhwa]);

      // Switch back to MAL via UserManager.
      final switchedBackToMal = bloc.stream.firstWhere(
        (s) => !s.isLoading && s.tracker == AccountType.myanimelist,
      );
      await UserManager.instance.setCurrentTracker(AccountType.myanimelist);
      final malState = await switchedBackToMal;
      expect(malState.preferences.tileSize, HomePageTileSize.s);
      expect(malState.preferences.sections.map((s) => s.type), [SectionType.news]);
    });

    test('rapid tracker switching drops stale async loads via epoch check', () async {
      final anilistCompleter = Completer<MalHomePreferences>();
      final kitsuCompleter = Completer<MalHomePreferences>();

      final bloc = HomePreferencesBloc(
        loader: (tracker) {
          if (tracker == AccountType.anilist) return anilistCompleter.future;
          if (tracker == AccountType.kitsu) return kitsuCompleter.future;
          return Future.value(MalHomePreferences.defaultsFor(tracker));
        },
      );
      addTearDown(bloc.close);

      final emitted = <HomePreferencesState>[];
      final sub = bloc.stream.listen(emitted.add);
      addTearDown(sub.cancel);

      // Rapidly switch AniList -> Kitsu before AniList finishes loading.
      bloc.add(SwitchHomeTrackerEvent(AccountType.anilist));
      bloc.add(SwitchHomeTrackerEvent(AccountType.kitsu));
      await Future<void>.delayed(Duration.zero);

      // Kitsu completes first.
      kitsuCompleter.complete(
        MalHomePreferences(
          sections: [HomeSectionPreference(type: SectionType.topDoujin)],
          tileSize: HomePageTileSize.xs,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.tracker, AccountType.kitsu);
      expect(bloc.state.isLoading, isFalse);
      expect(bloc.state.preferences.tileSize, HomePageTileSize.xs);

      // Stale AniList completes AFTER Kitsu: must be ignored!
      anilistCompleter.complete(
        MalHomePreferences(
          sections: [HomeSectionPreference(type: SectionType.forum)],
          tileSize: HomePageTileSize.xl,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.tracker, AccountType.kitsu);
      expect(bloc.state.preferences.tileSize, HomePageTileSize.xs);
      expect(bloc.state.preferences.sections.map((s) => s.type), [SectionType.topDoujin]);
      expect(
        emitted.where((s) => !s.isLoading && s.tracker == AccountType.anilist),
        isEmpty,
      );
    });

    test('close() detaches UserManager listener cleanly', () async {
      final bloc = HomePreferencesBloc();
      await bloc.close();

      // Switching trackers after close must not throw.
      await UserManager.instance.setCurrentTracker(AccountType.simkl);
      await UserManager.instance.setCurrentTracker(AccountType.anilist);
      expect(bloc.isClosed, isTrue);
    });
  });

  group('HomeSettingsPage widget tests', () {
    testWidgets('names the active tracker in English and French', (tester) async {
      await UserManager.instance.setCurrentTracker(AccountType.anilist);
      final bloc = HomePreferencesBloc();
      addTearDown(bloc.close);

      await _pumpApp(tester, const HomeSettingsPage(), bloc: bloc);
      expect(find.text('Home layout — AniList'), findsOneWidget);
      expect(
        find.text('Changes here apply only to your AniList home screen.'),
        findsOneWidget,
      );

      // Switch locale to French and verify no untranslated English strings remain in header/banner.
      await LanguageBloc.apply('fr_FR');
      await _pumpApp(
        tester,
        const HomeSettingsPage(),
        bloc: bloc,
        locale: const Locale('fr', 'FR'),
      );
      expect(find.text('Accueil — AniList'), findsOneWidget);
      expect(
        find.text('Ces réglages ne s’appliquent qu’à votre accueil AniList.'),
        findsOneWidget,
      );
      expect(find.text('Home layout — AniList'), findsNothing);
    });

    testWidgets('offers only sections the active tracker can fill in Add Section dialog',
        (tester) async {
      Future<Set<SectionType>> openPickerTypesFor(AccountType tracker) async {
        await UserManager.instance.setCurrentTracker(tracker);
        final bloc = HomePreferencesBloc();
        addTearDown(bloc.close);

        await _pumpApp(tester, const HomeSettingsPage(), bloc: bloc);
        await tester.tap(find.text(S.current.Hw_Set_Add));
        await tester.pumpAndSettle();

        final dropdown = tester.widget<DropdownButton<SectionType>>(
          find.byType(DropdownButton<SectionType>),
        );
        final types = {
          for (final item in dropdown.items ?? const <DropdownMenuItem<SectionType>>[])
            if (item.value != null) item.value!,
        };

        // Close dialog before next tracker check.
        Navigator.of(tester.element(find.byType(DropdownButton<SectionType>))).pop();
        await tester.pumpAndSettle();
        return types;
      }

      final malTypes = await openPickerTypesFor(AccountType.myanimelist);
      expect(malTypes, contains(SectionType.friendsActivity));
      expect(malTypes, contains(SectionType.forum));
      expect(malTypes, contains(SectionType.news));
      expect(malTypes, contains(SectionType.features));

      final anilistTypes = await openPickerTypesFor(AccountType.anilist);
      expect(anilistTypes, isNot(contains(SectionType.friendsActivity)));
      expect(anilistTypes, isNot(contains(SectionType.news)));
      expect(anilistTypes, isNot(contains(SectionType.features)));
      expect(anilistTypes, contains(SectionType.forum));

      final kitsuTypes = await openPickerTypesFor(AccountType.kitsu);
      expect(kitsuTypes, isNot(contains(SectionType.friendsActivity)));
      expect(kitsuTypes, isNot(contains(SectionType.forum)));
      expect(kitsuTypes, isNot(contains(SectionType.features)));
      expect(kitsuTypes, isNot(contains(SectionType.suggested)));
      expect(kitsuTypes, contains(SectionType.news));

      final simklTypes = await openPickerTypesFor(AccountType.simkl);
      expect(simklTypes, isNot(contains(SectionType.friendsActivity)));
      expect(simklTypes, isNot(contains(SectionType.forum)));
      expect(simklTypes, isNot(contains(SectionType.news)));
      expect(simklTypes, isNot(contains(SectionType.features)));
      expect(simklTypes, isNot(contains(SectionType.topManga)));
      expect(simklTypes, contains(SectionType.seasonNow));
      expect(simklTypes, contains(SectionType.userList));
    });

    testWidgets(
        'hides unsupported migrated sections while preserving them on edit and isolating MAL',
        (tester) async {
      // Seed MAL and AniList with a migrated layout that still contains MAL-only news + friendsActivity.
      final migrated = MalHomePreferences(
        sections: [
          HomeSectionPreference(type: SectionType.news, itemCount: 10),
          HomeSectionPreference(type: SectionType.friendsActivity, itemCount: 15),
          HomeSectionPreference(type: SectionType.seasonNow, itemCount: 15),
          HomeSectionPreference(type: SectionType.suggested, itemCount: 15),
          HomeSectionPreference(type: SectionType.topScore, itemCount: 15),
        ],
        tileSize: HomePageTileSize.l,
      );
      await migrated.save(tracker: AccountType.myanimelist);
      await migrated.save(tracker: AccountType.anilist);

      await UserManager.instance.setCurrentTracker(AccountType.anilist);
      final bloc = HomePreferencesBloc();
      addTearDown(bloc.close);
      bloc.add(LoadHomePreferencesEvent());
      await bloc.stream.firstWhere((s) => !s.isLoading);

      await _pumpApp(tester, const HomeSettingsPage(), bloc: bloc);

      // Unsupported MAL-only sections are NOT shown on AniList's settings screen.
      expect(find.text('News'), findsNothing);
      expect(find.text('Friends activity'), findsNothing);
      expect(find.text('Suggested For You'), findsOneWidget);
      expect(find.text('Top Anime by Score'), findsOneWidget);

      // Toggle "Suggested For You" off on AniList.
      final suggestedCard = find.ancestor(
        of: find.text('Suggested For You'),
        matching: find.byType(Card),
      );
      await tester.tap(
        find.descendant(of: suggestedCard, matching: find.byType(Switch)),
      );
      await tester.pumpAndSettle();

      // Reorder visible sections: move index 2 (topScore) to index 0 (before seasonNow).
      final reorderList = tester.widget<SliverReorderableList>(
        find.byType(SliverReorderableList),
      );
      expect(reorderList.itemCount, 3);
      reorderList.onReorderItem!(2, 0);
      await tester.pumpAndSettle();

      // AniList saved sections: unsupported news & friendsActivity preserved, supported reordered & toggled.
      final savedAnilist = await MalHomePreferences.load(tracker: AccountType.anilist);
      expect(
        savedAnilist.sections.map((s) => s.type),
        [
          SectionType.news,
          SectionType.friendsActivity,
          SectionType.topScore,
          SectionType.seasonNow,
          SectionType.suggested,
        ],
      );
      expect(
        savedAnilist.sections.firstWhere((s) => s.type == SectionType.suggested).enabled,
        isFalse,
      );

      // MAL's saved layout is completely untouched.
      final savedMal = await MalHomePreferences.load(tracker: AccountType.myanimelist);
      expect(
        savedMal.sections.map((s) => s.type),
        [
          SectionType.news,
          SectionType.friendsActivity,
          SectionType.seasonNow,
          SectionType.suggested,
          SectionType.topScore,
        ],
      );
      expect(
        savedMal.sections.firstWhere((s) => s.type == SectionType.suggested).enabled,
        isTrue,
      );
    });

    testWidgets('Reset to Default in HomeSettingsPage resets only the active tracker',
        (tester) async {
      final customMal = MalHomePreferences(
        sections: [
          HomeSectionPreference(type: SectionType.topManga, itemCount: 25),
        ],
        tileSize: HomePageTileSize.xs,
      );
      final customSimkl = MalHomePreferences(
        sections: [
          HomeSectionPreference(type: SectionType.topScore, itemCount: 20),
          HomeSectionPreference(type: SectionType.userList, itemCount: 10),
        ],
        tileSize: HomePageTileSize.xl,
      );
      await customMal.save(tracker: AccountType.myanimelist);
      await customSimkl.save(tracker: AccountType.simkl);

      await UserManager.instance.setCurrentTracker(AccountType.simkl);
      final bloc = HomePreferencesBloc();
      addTearDown(bloc.close);
      bloc.add(LoadHomePreferencesEvent());
      await bloc.stream.firstWhere((s) => !s.isLoading);

      await _pumpApp(tester, const HomeSettingsPage(), bloc: bloc);
      expect(find.text('Home layout — Simkl'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.restore));
      await tester.pumpAndSettle();
      expect(find.text('Reset Simkl home layout?'), findsOneWidget);

      await tester.tap(find.text(S.current.Hw_Set_Reset_Action));
      await tester.pumpAndSettle();

      final simklAfter = await MalHomePreferences.load(tracker: AccountType.simkl);
      expect(simklAfter.tileSize, HomePageTileSize.l);
      expect(
        simklAfter.sections.map((s) => s.type),
        MalHomePreferences.defaultsFor(AccountType.simkl).sections.map((s) => s.type),
      );

      final malAfter = await MalHomePreferences.load(tracker: AccountType.myanimelist);
      expect(malAfter.tileSize, HomePageTileSize.xs);
      expect(malAfter.sections.map((s) => s.type), [SectionType.topManga]);
    });
  });
}
