import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_title_episode_sheet.dart';
import 'package:mywatchlist/services/api/SimKl/scrapper/simkl_page_parser.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import '../simkl-media-page/fakes.dart' show withoutImages;
import 'parser_test.dart' show fixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
  });

  Future<void> open(WidgetTester tester, List<SimklEpisode> episodes, int index, SimklEpisodePageLoad load,
      {bool Function(SimklEpisode)? watched}) async {
    SharedPreferences.setMockInitialValues({});
    await LanguageBloc.apply('en');
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showSimklTitleEpisodeSheet(context,
              episodes: episodes,
              index: index,
              load: load,
              pageUrl: (e) => 'https://simkl.com/anime/1/x/episode-${e.number}/',
              watched: watched,
              now: () => DateTime.utc(2027, 1, 1)),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  final frieren = [
    SimklEpisode(title: 'Episode 4', number: 4, date: DateTime.utc(2023, 9, 29), description: 'Four.'),
    SimklEpisode(title: 'Episode 5', number: 5, date: DateTime.utc(2023, 10, 6)),
  ];

  testWidgets("the page completes the API's episode: real title, other titles, info, synopsis, reactions",
      (tester) async {
    final asked = <int?>[];
    final page = parseSimklEpisodePage(withoutImages(fixture('simkl_episode_frieren_5.html')));
    await open(tester, frieren, 1, (e) async {
      asked.add(e.number);
      return e.number == 5 ? page : null;
    }, watched: (e) => e.number == 5);

    expect(find.text('5. Phantoms of the Dead'), findsOneWidget);
    expect(find.text('Shisha no Gen`ei · 死者の幻影 · Mirages'), findsOneWidget);
    expect(find.textContaining('PG-13 · Nippon TV'), findsOneWidget);
    expect(find.textContaining('25 min'), findsOneWidget);
    expect(find.textContaining('Frieren and Fern investigate ghost sightings'), findsOneWidget);
    expect(find.text('Reactions'), findsOneWidget);
    expect(find.text('Upvote'), findsOneWidget);
    expect(find.text('Watched'), findsOneWidget);
    expect(find.text('Open on Simkl'), findsOneWidget);
    expect(asked, [5]);

    // The switcher walks the episodes; each one asks for its own page once.
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();
    expect(find.text('4. Episode 4'), findsOneWidget);
    expect(find.text('Four.'), findsOneWidget);
    expect(find.text('Reactions'), findsNothing);
    await tester.tap(find.byIcon(Icons.chevron_right_rounded));
    await tester.pumpAndSettle();
    expect(find.text('5. Phantoms of the Dead'), findsOneWidget);
    expect(asked, [5, 4]);
  });

  testWidgets('a page that fails keeps the API episode on screen', (tester) async {
    await open(tester, frieren, 0, (e) async => throw Exception('offline'));
    expect(find.text('4. Episode 4'), findsOneWidget);
    expect(find.text('Four.'), findsOneWidget);
    expect(find.text('Open on Simkl'), findsOneWidget);
  });
}
