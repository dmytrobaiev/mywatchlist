import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_media_section.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_title.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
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

  const region = SimklTmdbWatchRegion(
    link: 'https://www.themoviedb.org/tv/1/watch?locale=FR',
    stream: [
      SimklTmdbProvider(8, 'Netflix', logoPath: '/netflix.jpg'),
      SimklTmdbProvider(283, 'crunchyroll'),
    ],
    buy: [SimklTmdbProvider(2, 'Apple TV', logoPath: '/apple.jpg')],
  );

  for (final brightness in Brightness.values) {
    testWidgets('logo tiles with names, grouped, JustWatch credit ($brightness)', (tester) async {
      final opened = <String>[];
      await pumpPage(
        tester,
        SimklWhereToWatch(region: region, onOpen: (url, {external = false}) => opened.add(url)),
        brightness: brightness,
      );
      expect(find.text(S.current.Skd_Stream), findsOneWidget);
      expect(find.text(S.current.Skd_Buy), findsOneWidget);
      expect(find.text(S.current.Skd_Rent), findsNothing);
      expect(find.byType(SimklProviderTile), findsNWidgets(3));
      for (final name in ['Netflix', 'crunchyroll', 'Apple TV']) {
        expect(find.descendant(of: find.byType(SimklProviderTile), matching: find.text(name)), findsOneWidget);
      }
      expect(find.byType(AppImage), findsNWidgets(2));
      // No logo: the letter tile.
      expect(find.text('C'), findsOneWidget);
      expect(find.byType(ListView), findsNWidgets(2));
      expect(find.text(S.current.Skd_JustWatch), findsOneWidget);

      await tester.tap(find.text('crunchyroll'));
      expect(opened, [region.link]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('without the offers page a tile does nothing', (tester) async {
    final opened = <String>[];
    await pumpPage(
      tester,
      SimklWhereToWatch(
        region: const SimklTmdbWatchRegion(free: [SimklTmdbProvider(1, 'Pluto TV')]),
        onOpen: (url, {external = false}) => opened.add(url),
      ),
    );
    await tester.tap(find.text('Pluto TV'));
    expect(opened, isEmpty);
    expect(find.text(S.current.Skd_All_Offers), findsNothing);
  });
}
