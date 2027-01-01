import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/header/simkl_detail_header.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_host.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_sections.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_section_prefs.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_titles_sections.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart' show SimklNextToWatch;
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

Object? fixtureJson(String path) => jsonDecode(File(path).readAsStringSync());

/// A host that only records what the sections ask.
class FakeHost implements SimklDetailHost {
  @override
  SimklDetailService get service => throw UnimplementedError();
  @override
  SimklTmdbClient get tmdbClient => throw UnimplementedError();
  @override
  DateTime now() => DateTime.utc(2026, 10, 28, 12);
  @override
  bool get marking => false;
  @override
  bool get checkingIn => false;
  @override
  int get forumsGeneration => 0;
  @override
  SimklNextToWatch? nextToWatch(int simklId) => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LanguageBloc.apply('en');
  });

  final host = FakeHost();
  final anime = SimklTitle.fromJson(fixtureJson('test/units/simkl-media-page/fixtures/simkl_anime_831411.json'),
      kind: SimklKind.anime)!;
  final movie = SimklTitle.fromJson(fixtureJson('test/units/simkl-detail/fixtures/simkl_movie_53992.json'),
      kind: SimklKind.movie)!;
  final matrix = SimklTmdbTitle.fromJson(fixtureJson('test/units/simkl-detail/fixtures/tmdb_movie_603.json'), isTv: false)!;
  final kimetsu =
      SimklTmdbTitle.fromJson(fixtureJson('test/units/simkl-detail/fixtures/tmdb_tv_85937.json'), isTv: true)!;
  final episodes = SimklEpisode.listFrom(fixtureJson('test/units/simkl-media-page/fixtures/simkl_episodes_831411.json'));

  List<SimklSectionType> shown(SimklDetailData data) =>
      [for (final s in SimklDetailSections.build(data, host, order: SimklSectionType.values)) s.type];

  test('nothing before the record', () {
    expect(shown(const SimklDetailData(simklId: 1)), isEmpty);
  });

  test('a movie with TMDB: collection, cast, crew, pictures, lists; no seasons nor episodes', () {
    final data = SimklDetailData(
      simklId: 53992,
      kind: SimklKind.movie,
      title: movie,
      tmdb: matrix,
      state: SimklDetailLoadState.loaded,
      pageLoading: false,
    );
    expect(data.tmdbTarget, const SimklTmdbTarget(603, isTv: false));
    expect(shown(data), [
      SimklSectionType.synopsis,
      SimklSectionType.media,
      SimklSectionType.related,
      SimklSectionType.reviews,
      SimklSectionType.recommendations,
      SimklSectionType.lists,
      SimklSectionType.cast,
      SimklSectionType.crew,
      SimklSectionType.pictures,
      SimklSectionType.scoreStats,
      SimklSectionType.moreInfo,
    ]);
    expect(simklRelatedSource(data), SimklRelatedSource.collection);
  });

  test('a movie without a TMDB id: Simkl only, no empty TMDB shells', () {
    final noTmdb = SimklTitle.fromJson(
      {...(fixtureJson('test/units/simkl-detail/fixtures/simkl_movie_53992.json') as Map), 'ids': {'simkl': 53992}},
      kind: SimklKind.movie,
    )!;
    final data = SimklDetailData(simklId: 53992, kind: SimklKind.movie, title: noTmdb, pageLoading: false);
    expect(data.tmdbTarget, isNull);
    final types = shown(data);
    for (final t in [
      SimklSectionType.cast,
      SimklSectionType.lists,
      SimklSectionType.seasons,
      SimklSectionType.episodes,
      SimklSectionType.related,
      SimklSectionType.forums,
      SimklSectionType.stats,
    ]) {
      expect(types, isNot(contains(t)), reason: t.name);
    }
    expect(types, containsAll([SimklSectionType.synopsis, SimklSectionType.moreInfo, SimklSectionType.scoreStats]));
    expect(types, contains(SimklSectionType.crew), reason: "Simkl's director");
  });

  test('an anime with TMDB: Simkl relations, seasons, episodes, voice cast', () {
    final data = SimklDetailData(
      simklId: 831411,
      kind: SimklKind.anime,
      title: anime,
      tmdb: kimetsu,
      episodes: episodes,
      pageLoading: false,
    );
    expect(data.tmdbTarget, const SimklTmdbTarget(85937, isTv: true));
    final types = shown(data);
    expect(types, containsAll([
      SimklSectionType.related,
      SimklSectionType.seasons,
      SimklSectionType.episodes,
      SimklSectionType.cast,
      SimklSectionType.pictures,
    ]));
    expect(simklRelatedSource(data), SimklRelatedSource.relations);
    expect(data.titleLangs, isNotEmpty, reason: 'romaji, English and the original title');
  });

  test('the user order and hidden sections are followed', () {
    final data = SimklDetailData(simklId: 831411, title: anime, tmdb: kimetsu, episodes: episodes, pageLoading: false);
    final order = [SimklSectionType.cast, SimklSectionType.synopsis];
    expect(
      [for (final s in SimklDetailSections.build(data, host, order: order)) s.type],
      order,
    );
  });

  test('header: type, facts and the TMDB fallbacks', () {
    final data = SimklDetailData(simklId: 831411, title: anime, tmdb: kimetsu, episodes: episodes, pageLoading: false);
    expect(simklHeaderType(data), 'TV ${S.current.Dh_Episodes('55')}');
    final facts = {for (final (label, value) in simklHeaderFacts(data, host.now())) label: value};
    expect(facts[S.current.Smp_Certification], 'TV-MA');
    expect(facts[S.current.Smp_Runtime], S.current.Smp_Minutes(25));
    expect(facts.length, lessThanOrEqualTo(5));
    final movieData = SimklDetailData(simklId: 53992, kind: SimklKind.movie, title: movie, tmdb: matrix);
    expect(simklHeaderType(movieData), S.current.Skm_Movie);
    expect({for (final (l, _) in simklHeaderFacts(movieData, host.now())) l}, contains(S.current.Skm_Released));
    expect(movieData.bannerUrl, isNotNull, reason: 'TMDB backdrop or Simkl fanart');
  });

  test('every section has a translated label', () {
    for (final t in SimklSectionType.values) {
      expect(simklSectionLabel(t), isNotEmpty);
    }
    expect(simklSectionLabel(SimklSectionType.seasons), S.current.Skd_Tab_Seasons);
  });

  group('section order preference', () {
    test('round trip', () {
      final prefs = [
        const SimklSectionPref(SimklSectionType.cast),
        const SimklSectionPref(SimklSectionType.synopsis, visible: false),
        for (final t in SimklSectionType.values)
          if (t != SimklSectionType.cast && t != SimklSectionType.synopsis) SimklSectionPref(t),
      ];
      expect(SimklSectionPrefs.decode(SimklSectionPrefs.encode(prefs)), prefs);
      expect(SimklSectionPrefs.visibleOf(prefs).first, SimklSectionType.cast);
      expect(SimklSectionPrefs.visibleOf(prefs), isNot(contains(SimklSectionType.synopsis)));
    });

    test('unknown names are dropped and missing sections come back at their default place', () {
      final decoded = SimklSectionPrefs.decode(jsonEncode([
        {'type': 'clubs', 'visible': true},
        {'type': 'moreInfo', 'visible': true},
        {'type': 'synopsis', 'visible': false},
      ]));
      expect(decoded.length, SimklSectionType.values.length);
      expect(decoded.map((p) => p.type).toSet(), SimklSectionType.values.toSet());
      expect(decoded.firstWhere((p) => p.type == SimklSectionType.synopsis).visible, isFalse);
    });

    test('saved and read back from the preferences', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = SimklSectionPrefs.instance..debugReset();
      final order = [...SimklSectionPrefs.defaults.reversed];
      await prefs.save(order);
      expect(prefs.visibleOrder.first, SimklSectionType.moreInfo);
      final raw = (await SharedPreferences.getInstance()).getString(SimklSectionPrefs.prefKey);
      prefs.debugReset();
      expect(prefs.visibleOrder.first, SimklSectionType.synopsis);
      SharedPreferences.setMockInitialValues({SimklSectionPrefs.prefKey: raw!});
      await prefs.load();
      expect(prefs.visibleOrder.first, SimklSectionType.moreInfo);
      prefs.debugReset();
    });
  });
}
