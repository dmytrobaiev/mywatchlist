import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart' show HomePageTileSize;
import 'package:mywatchlist/user/Simkl/simkl_home_preferences.dart';
import 'package:mywatchlist/user/Simkl/simkl_home_preferences_cubit.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => LanguageBloc.apply('en'));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SimklHomePreferencesCubit.resetInstance();
  });

  group('defaults', () {
    test('the default order mixes the three catalogues', () {
      final sections = SimklHomePreferences().sections;
      expect(sections.first.type, SimklHomeSectionType.airing);
      expect(sections.first.kind, SimklHomeKind.all);
      expect(sections[1].type, SimklHomeSectionType.week);
      expect(sections[2].type, SimklHomeSectionType.continueWatching);
      expect(sections.map((s) => s.type).toSet(), SimklHomeSectionType.values.toSet());
      final kinds = sections.map((s) => s.kind).toSet();
      expect(kinds, containsAll([SimklHomeKind.tv, SimklHomeKind.anime, SimklHomeKind.movie]));
      expect(sections.every((s) => s.enabled), isTrue);
      expect(sections.every((s) => s.type.kinds.contains(s.kind)), isTrue);
      expect(SimklHomePreferences().tileSize, HomePageTileSize.l);
    });

    test('titles name the catalogue', () {
      expect(const SimklHomeSection(type: SimklHomeSectionType.trending, kind: SimklHomeKind.movie).displayTitle,
          'Trending movies');
      expect(const SimklHomeSection(type: SimklHomeSectionType.best, kind: SimklHomeKind.tv).displayTitle,
          'Best TV shows');
      expect(
        const SimklHomeSection(type: SimklHomeSectionType.trending, kind: SimklHomeKind.tv, customTitle: 'Mine')
            .displayTitle,
        'Mine',
      );
    });

    test('Simkl has no movie premieres, upcoming or best list', () {
      for (final t in [SimklHomeSectionType.premieres, SimklHomeSectionType.soon, SimklHomeSectionType.best]) {
        expect(t.kinds, isNot(contains(SimklHomeKind.movie)), reason: t.name);
      }
      expect(SimklHomeSectionType.continueWatching.kinds, isNot(contains(SimklHomeKind.movie)));
    });
  });

  group('JSON', () {
    test('round trip', () {
      final prefs = SimklHomePreferences(
        sections: const [
          SimklHomeSection(type: SimklHomeSectionType.best, kind: SimklHomeKind.anime, itemCount: 20),
          SimklHomeSection(type: SimklHomeSectionType.planned, kind: SimklHomeKind.all, enabled: false, customTitle: 'X'),
        ],
        tileSize: HomePageTileSize.s,
      );
      expect(SimklHomePreferences.fromJson(jsonDecode(jsonEncode(prefs.toJson()))), prefs);
    });

    test('tolerant: unknown sections skipped, bad kind and count fixed, empty = defaults', () {
      final prefs = SimklHomePreferences.fromJson({
        'sections': [
          {'type': 'news', 'kind': 'tv'},
          {'type': 'best', 'kind': 'movie', 'itemCount': 500},
          'junk',
        ],
        'tileSize': 'huge',
        'layout': SimklHomePreferences.layoutVersion,
      });
      expect(prefs.sections, hasLength(1));
      expect(prefs.sections.single.kind, SimklHomeKind.tv);
      expect(prefs.sections.single.itemCount, kSimklHomeMaxItems);
      expect(prefs.tileSize, HomePageTileSize.l);
      expect(SimklHomePreferences.fromJson({'sections': []}), SimklHomePreferences());
      expect(SimklHomePreferences.fromJson(null), SimklHomePreferences());
    });
  });

  test('reorder follows onReorder indexes', () {
    final prefs = SimklHomePreferences();
    final moved = prefs.reorder(0, 3);
    expect(moved.sections[2], prefs.sections[0]);
    expect(moved.sections[0], prefs.sections[1]);
    final back = moved.reorder(2, 0);
    expect(back, prefs);
  });

  group('cubit', () {
    test('saves under its own key and reads it back', () async {
      final cubit = SimklHomePreferencesCubit.instance;
      await cubit.ensureLoaded();
      expect(cubit.state.loaded, isTrue);
      final changed = cubit.state.preferences.reorder(0, 2).copyWith(tileSize: HomePageTileSize.xl);
      await cubit.update(changed);

      final stored = (await SharedPreferences.getInstance()).getString(SimklHomePreferences.storageKey);
      expect(stored, isNotNull);
      expect((await SharedPreferences.getInstance()).getKeys().where((k) => k.startsWith('mal_home')), isEmpty,
          reason: 'MyAnimeList\'s home layout is never written');

      SimklHomePreferencesCubit.resetInstance();
      final again = SimklHomePreferencesCubit.instance;
      await again.ensureLoaded();
      expect(again.state.preferences, changed);
    });

    test('ignores MyAnimeList\'s saved layout', () async {
      SharedPreferences.setMockInitialValues({
        'mal_home_preferences': jsonEncode({'sections': [], 'tileSize': 0}),
        'mal_home_preferences:simkl': jsonEncode({'sections': [], 'tileSize': 0}),
      });
      final cubit = SimklHomePreferencesCubit();
      await cubit.ensureLoaded();
      expect(cubit.state.preferences, SimklHomePreferences());
    });

    test('reset goes back to the defaults', () async {
      final cubit = SimklHomePreferencesCubit();
      await cubit.update(SimklHomePreferences(sections: const [
        SimklHomeSection(type: SimklHomeSectionType.soon, kind: SimklHomeKind.tv),
      ]));
      await cubit.reset();
      expect(cubit.state.preferences, SimklHomePreferences());
      final again = SimklHomePreferencesCubit();
      await again.ensureLoaded();
      expect(again.state.preferences, SimklHomePreferences());
    });
  });
}
