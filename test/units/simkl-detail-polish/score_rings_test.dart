import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_community_sections.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_sections.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_title.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    forbidNetwork();
    SharedPreferences.setMockInitialValues({});
    await LanguageBloc.apply('en');
  });

  SimklDetailData data({bool imdb = true, bool tmdb = true}) => SimklDetailData(
        simklId: 1,
        title: SimklTitle(
          simklId: 1,
          title: 'Show',
          simklRating: const SimklRating(8.4, 1200),
          imdbRating: imdb ? const SimklRating(7.9, 250000) : null,
        ),
        tmdb: tmdb ? const SimklTmdbTitle(id: 2, isTv: true, title: 'Show', voteAverage: 8.123, voteCount: 900) : null,
        state: SimklDetailLoadState.loaded,
        pageLoading: false,
      );

  test('only the services with a score', () {
    expect([for (final s in simklScoreSources(data())) s.service],
        [SimklScoreService.simkl, SimklScoreService.imdb, SimklScoreService.tmdb]);
    expect([for (final s in simklScoreSources(data(imdb: false, tmdb: false))) s.service], [SimklScoreService.simkl]);
    final section = simklScoreStatsSection(data(), FakeHost())!;
    expect(section.type, SimklSectionType.scoreStats);
    expect(section.child, isA<SimklScoreRings>());
  });

  for (final brightness in Brightness.values) {
    testWidgets('three rings side by side with logos, scores and votes ($brightness)', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pumpPage(tester, SimklScoreRings(sources: simklScoreSources(data())), brightness: brightness);
      final rings = find.byType(SimklScoreRing);
      expect(rings, findsNWidgets(3));
      final y = {for (final e in rings.evaluate()) tester.getTopLeft(find.byWidget(e.widget)).dy};
      expect(y, hasLength(1), reason: 'one row');
      expect(find.text('8.4'), findsOneWidget);
      expect(find.text('7.9'), findsOneWidget);
      expect(find.text('8.12'), findsOneWidget);
      expect(find.text(SimklFormat.votes(1200)), findsOneWidget);
      expect(find.text('Simkl'), findsOneWidget);
      expect(find.byType(SimklScoreLogo), findsNWidgets(3));
      final painters = [
        for (final p in tester.widgetList<CustomPaint>(find.byType(CustomPaint)))
          if (p.painter is SimklRingPainter) p.painter! as SimklRingPainter,
      ];
      expect(painters, hasLength(3));
      expect(painters[0].value, closeTo(0.84, 1e-9));
      expect(painters[1].colors, [const Color(0xFFF5C518)]);
      expect(painters[2].colors.length, greaterThan(1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a text badge when a logo cannot be read', (tester) async {
    await pumpPage(tester, const Row(children: [SimklScoreBadge.imdb(), SimklScoreBadge.tmdb()]));
    expect(find.text('IMDb'), findsOneWidget);
    expect(find.text('TMDB'), findsOneWidget);
  });

  test('the ring repaints when its value changes', () {
    const a = SimklRingPainter(value: .5, colors: [Colors.red], track: Colors.grey, stroke: 6);
    expect(a.shouldRepaint(const SimklRingPainter(value: .5, colors: [Colors.red], track: Colors.grey, stroke: 6)),
        isFalse);
    expect(a.shouldRepaint(const SimklRingPainter(value: .6, colors: [Colors.red], track: Colors.grey, stroke: 6)),
        isTrue);
  });
}
