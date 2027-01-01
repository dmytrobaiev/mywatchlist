import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/person/simkl_full_cast_screen.dart';
import 'package:mywatchlist/screens/Simkl/person/simkl_person_screen.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
  });

  FakeMeta meta() => FakeMeta({
        '/tmdb/person/17419': () => withoutPictures(fixtureJson('tmdb_person_17419.json')),
        '/tmdb/movie/64682': () => withoutPictures(fixtureJson('tmdb_movie_64682.json')),
        '/tmdb/tv/1396': () => withoutPictures(fixtureJson('tmdb_tv_1396.json')),
      });

  Future<void> pump(WidgetTester tester, Widget page, {String locale = 'en'}) async {
    SharedPreferences.setMockInitialValues({});
    await LanguageBloc.apply(locale);
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final parts = locale.split('_');
    await tester.pumpWidget(MaterialApp(
      locale: Locale(parts.first, parts.length > 1 ? parts[1] : null),
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: page,
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('person page: header, links, info, known for and biography', (tester) async {
    await pump(
      tester,
      SimklPersonScreen(
        tmdbPersonId: 17419,
        client: meta().client(),
        lookup: FakeSimklSearch({}).lookup(),
        now: () => DateTime(2026, 12, 31),
      ),
    );
    expect(find.text('Bryan Cranston'), findsWidgets);
    expect(find.text('Known for'), findsOneWidget);
    expect(find.text('March 7, 1956 · 70 years old'), findsOneWidget);
    expect(find.text('Hollywood, California, USA'), findsOneWidget);
    expect(find.byTooltip('IMDb'), findsOneWidget);
    expect(find.byTooltip('Instagram'), findsOneWidget);
    expect(find.byTooltip('Website'), findsOneWidget);
    expect(find.text('Biography'), findsOneWidget);
    expect(find.textContaining('Bryan Lee Cranston is an American actor'), findsOneWidget);
    // Talk shows are not what someone is known for.
    expect(find.text('The Late Show'), findsNothing);
    expect(find.text('Drive'), findsOneWidget);
  });

  testWidgets('person page in French', (tester) async {
    await pump(
      tester,
      SimklPersonScreen(tmdbPersonId: 17419, client: meta().client(language: 'fr-FR'), now: () => DateTime(2026, 12, 31)),
      locale: 'fr_FR',
    );
    expect(find.text('Connu pour'), findsOneWidget);
    expect(find.text('Biographie'), findsOneWidget);
    expect(find.text('Bryan Lee Cranston est un acteur américain.'), findsOneWidget);
    expect(find.text('Interprétation'), findsOneWidget);
  });

  testWidgets('filmography: list, media and department filters, grid', (tester) async {
    await pump(tester, SimklPersonScreen(tmdbPersonId: 17419, client: meta().client()));
    await tester.tap(find.text('Filmography'));
    await tester.pumpAndSettle();

    expect(find.text('Breaking Bad'), findsOneWidget);
    expect(find.text('Walter White / Heisenberg · 62 episodes'), findsOneWidget);
    expect(find.text('The Late Show'), findsOneWidget);
    expect(find.text('Drive'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, 'Movies'));
    await tester.pumpAndSettle();
    expect(find.text('Breaking Bad'), findsNothing);
    expect(find.text('Drive'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, 'Directing'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing with these filters'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, 'All'));
    await tester.pumpAndSettle();
    expect(find.text('Breaking Bad'), findsOneWidget);
    expect(find.text('Director · 3 episodes'), findsOneWidget);

    await tester.tap(find.byTooltip('Grid'));
    await tester.pumpAndSettle();
    expect(find.text('2008 · Director · 3 episodes'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('simkl_person_credits_grid'), isTrue);
  });

  testWidgets('a credit Simkl does not know says so', (tester) async {
    final search = FakeSimklSearch({})..gate = Completer<void>();
    await pump(tester, SimklPersonScreen(tmdbPersonId: 17419, client: meta().client(), lookup: search.lookup()));
    await tester.tap(find.text('Drive'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    search.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text("Simkl doesn't list this title"), findsOneWidget);
    expect(search.calls.single.queryParameters, containsPair('tmdb', '64682'));
    expect(search.calls.single.queryParameters, containsPair('type', 'movie'));
  });

  testWidgets('a lookup failure says Simkl cannot be reached', (tester) async {
    final search = FakeSimklSearch({})..status = 500;
    await pump(tester, SimklPersonScreen(tmdbPersonId: 17419, client: meta().client(), lookup: search.lookup()));
    await tester.tap(find.text('Breaking Bad'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't reach Simkl"), findsOneWidget);
  });

  testWidgets('person page error and retry', (tester) async {
    final fake = FakeMeta({});
    await pump(tester, SimklPersonScreen(tmdbPersonId: 17419, client: fake.client()));
    expect(find.text("Couldn't load this page"), findsOneWidget);
    fake.routes['/tmdb/person/17419'] = () => withoutPictures(fixtureJson('tmdb_person_17419.json'));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Known for'), findsOneWidget);
  });

  testWidgets('movie full cast: cast, then crew by department, a person opens', (tester) async {
    final fake = meta();
    await pump(tester, SimklFullCastScreen(tmdbId: 64682, isTv: false, client: fake.client()));
    expect(find.text('Cast & crew'), findsOneWidget);
    expect(find.text('Ryan Gosling'), findsOneWidget);
    expect(find.text('Driver'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, 'Crew  3'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Directing', findRichText: true), findsOneWidget);
    expect(find.textContaining('Sound', findRichText: true), findsOneWidget);
    expect(find.text('Original Music Composer, Music'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, 'Cast  3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bryan Cranston'));
    await tester.pumpAndSettle();
    expect(find.byType(SimklPersonScreen), findsOneWidget);
    expect(find.text('Known for'), findsOneWidget);
  });

  testWidgets('show full cast: characters and episode counts', (tester) async {
    await pump(tester, SimklFullCastScreen(tmdbId: 1396, isTv: true, client: meta().client()));
    expect(find.text('Walter White / Heisenberg'), findsOneWidget);
    expect(find.text('62 episodes'), findsNWidgets(2));
    expect(find.text('Bryan Cranston'), findsOneWidget);
  });

  testWidgets('full cast error state', (tester) async {
    await pump(tester, SimklFullCastScreen(tmdbId: 1, isTv: false, client: FakeMeta({}).client()));
    expect(find.text("Couldn't load this page"), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });
}
