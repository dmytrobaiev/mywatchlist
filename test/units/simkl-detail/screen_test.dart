import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_screen.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_section_prefs.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_title_episode_sheet.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import '../simkl-media-page/fakes.dart';
import '../simkl-people/fakes.dart' show FakeMeta;

Object? detailFixture(String name) => jsonDecode(File('test/units/simkl-detail/fixtures/$name').readAsStringSync());

/// Drops every TMDB picture path so no test asks the network for one.
Object? withoutTmdbPictures(Object? json) {
  const keys = {'poster_path', 'profile_path', 'backdrop_path', 'logo_path', 'still_path', 'images', 'avatar_path'};
  if (json is Map) {
    return {
      for (final e in json.entries)
        if (!keys.contains(e.key)) e.key: withoutTmdbPictures(e.value),
    };
  }
  if (json is List) return [for (final e in json) withoutTmdbPictures(e)];
  return json;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const base = 'https://simkl.com/anime/831411/kimetsu-no-yaiba';

  FakeSimklSite site({bool pages = true}) => FakeSimklSite(
        api: {
          '/anime/831411': () => withoutPictures(jsonDecode(fixture('simkl_anime_831411.json'))),
          '/anime/episodes/831411': () => withoutPictures(jsonDecode(fixture('simkl_episodes_831411.json'))),
          '/movies/53992': () => withoutPictures(detailFixture('simkl_movie_53992.json')),
          '/anime/77': () => <Object>[],
        },
        pages: pages
            ? {
                base: () => withoutImages(fixture('simkl_title_frieren.html')),
                '$base/comments/': () => withoutImages(fixture('simkl_comments_frieren.html')),
                '$base/memos/': () => withoutImages(fixture('simkl_memos_frieren.html')),
                '$base/reviews/': () => withoutImages(fixture('simkl_reviews_frieren.html')),
              }
            : const {},
      );

  FakeMeta meta() => FakeMeta({
        '/art/simkl/831411': () => <String, Object>{},
        '/tmdb/tv/85937': () => withoutTmdbPictures(detailFixture('tmdb_tv_85937.json')),
        '/tmdb/movie/603': () => withoutTmdbPictures(detailFixture('tmdb_movie_603.json')),
      });

  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
  });

  setUp(() => SimklSectionPrefs.instance.debugReset());

  Future<void> pump(WidgetTester tester, Widget page, {String locale = 'en'}) async {
    SharedPreferences.setMockInitialValues({});
    await LanguageBloc.apply(locale);
    final prefs = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    addTearDown(prefs.close);
    tester.view.physicalSize = const Size(360, 9000); // phone width: no overflow
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final parts = locale.split('_');
    await tester.pumpWidget(BlocProvider.value(
      value: prefs,
      child: MaterialApp(
        locale: Locale(parts.first, parts.length > 1 ? parts[1] : null),
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: page,
      ),
    ));
    await tester.pumpAndSettle();
  }

  SimklDetailScreen anime(FakeSimklSite s, SimklTmdbClient client, {int id = 831411}) => SimklDetailScreen(
        simklId: id,
        title: 'Kimetsu',
        service: s.service(),
        tmdbClient: client,
        readTitleLanguage: false,
      );

  testWidgets('anime: Simkl record, scraped sections, episodes and TMDB in the MAL layout', (tester) async {
    final s = site();
    final m = meta();
    await pump(tester, anime(s, m.client()));

    expect(find.text('Kimetsu no Yaiba'), findsWidgets);
    expect(find.text('# 14'), findsOneWidget, reason: 'Simkl rank in the header');
    expect(find.byType(TabBar), findsOneWidget);
    for (final tab in ['Synopsis', 'Related', 'Seasons', 'Episodes', 'Cast', 'Stats', 'Score Stats', 'More Info']) {
      expect(find.text(tab), findsWidgets, reason: tab);
    }
    expect(find.text('Episode 1'), findsNothing, reason: 'the episode has its own title');
    expect(find.text('Cruelty'), findsOneWidget);
    expect(find.text('Sequel'), findsOneWidget);
    expect(find.text('Natsuki Hanae'), findsOneWidget, reason: 'TMDB voice cast');
    expect(find.text('Licensors'), findsOneWidget);
    expect(find.text('Tags'), findsOneWidget);
    expect(find.text('Watch order'), findsOneWidget, reason: "MAL's text link next to Related");
    expect(find.text('CapnBlaze'), findsOneWidget, reason: 'simkl.com reviews');
    expect(find.text('RecycledDoom'), findsOneWidget, reason: 'comments in Forums');

    expect(s.apiCalls.every((u) => u.host == 'api.simkl.com'), isTrue);
    expect(s.pageCalls.map((u) => u.toString()).toSet(), {base, '$base/comments/', '$base/memos/'});
    expect(m.calls.map((u) => u.path).toSet(), {'/art/simkl/831411', '/tmdb/tv/85937'});
    expect(m.calls.every((u) => u.host == 'meta.mywatchlist.goddivor.dev'), isTrue);
  });

  testWidgets('an anime episode opens the Simkl episode sheet, never the website', (tester) async {
    final s = site();
    await pump(tester, anime(s, meta().client()));
    await tester.ensureVisible(find.text('Cruelty'));
    await tester.tap(find.text('Cruelty'));
    await tester.pumpAndSettle();
    expect(find.byType(SimklTitleEpisodeSheet), findsOneWidget);
    expect(find.text('1. Cruelty'), findsOneWidget);
    expect(find.text('Open on Simkl'), findsOneWidget);
    // Its simkl.com page is asked (the fake has none: the sheet keeps the API's episode).
    expect(s.pageCalls.map((u) => u.toString()), contains('$base/episode-1/'));
  });

  testWidgets('opened again in the session: no new request', (tester) async {
    final s = site();
    final m = meta();
    final client = m.client();
    final service = s.service();
    Widget page() => SimklDetailScreen(simklId: 831411, service: service, tmdbClient: client, readTitleLanguage: false);
    await pump(tester, page());
    final api = s.apiCalls.length, pages = s.pageCalls.length, metas = m.calls.length;
    await tester.pumpWidget(const SizedBox());
    await pump(tester, page());
    expect(find.text('Natsuki Hanae'), findsOneWidget);
    expect(s.apiCalls.length, api);
    expect(s.pageCalls.length, pages);
    expect(m.calls.length, metas);
  });

  testWidgets('movie: TMDB collection, cast, where to watch, no seasons or episodes', (tester) async {
    final s = site();
    final m = meta();
    await pump(
      tester,
      SimklDetailScreen(
        simklId: 53992,
        kind: SimklKind.movie,
        service: s.service(),
        tmdbClient: m.client(),
        readTitleLanguage: false,
      ),
    );
    expect(find.text('The Matrix'), findsWidgets);
    expect(find.text('The Matrix Reloaded'), findsWidgets, reason: 'the collection');
    expect(find.text('Keanu Reeves'), findsOneWidget);
    expect(find.text('Where to watch'), findsOneWidget);
    expect(find.text('Offers by JustWatch'), findsOneWidget);
    expect(find.text('Believe the unbelievable.'), findsOneWidget, reason: 'tagline');
    expect(find.text('Seasons'), findsNothing);
    expect(find.text('Episodes'), findsNothing);
    expect(find.text('Lists'), findsWidgets);
    expect(find.text('TMDB'), findsWidgets, reason: 'score stats');
    expect(m.calls.map((u) => u.path), contains('/tmdb/movie/603'));
  });

  testWidgets('a blocked simkl.com and no TMDB answer: the Simkl record alone', (tester) async {
    final s = site(pages: false);
    final m = FakeMeta({});
    await pump(tester, anime(s, m.client()));
    expect(find.text('Kimetsu no Yaiba'), findsWidgets);
    expect(find.text('Synopsis'), findsWidgets);
    expect(find.text('Cruelty'), findsOneWidget);
    expect(find.text('Stats'), findsNothing);
    expect(find.text('Cast'), findsNothing);
    expect(find.text('Forums'), findsNothing);
    expect(find.text('Tags'), findsNothing);
  });

  testWidgets('an unknown title ends in a message', (tester) async {
    await pump(tester, anime(site(), FakeMeta({}).client(), id: 77));
    expect(find.text('Simkl has no title with this id'), findsOneWidget);
  });

  testWidgets('an unreachable API ends in an error with Retry', (tester) async {
    await pump(tester, anime(site(), FakeMeta({}).client(), id: 5));
    expect(find.text("Couldn't load this title from Simkl"), findsOneWidget);
    expect(find.text(S.current.Skpe_Retry), findsOneWidget);
  });

  testWidgets('the saved order and hidden sections apply to the open page', (tester) async {
    await pump(tester, anime(site(), meta().client()));
    expect(find.text('Cast'), findsWidgets);
    await SimklSectionPrefs.instance.save([
      for (final p in SimklSectionPrefs.defaults)
        p.type == SimklSectionType.cast ? p.copyWith(visible: false) : p,
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Cast'), findsNothing);
  });

  testWidgets('French', (tester) async {
    await pump(tester, anime(site(), meta().client(language: 'fr')), locale: 'fr_FR');
    expect(find.text('Saisons'), findsWidgets);
    expect(find.text('Suite'), findsOneWidget);
    expect(find.text('Licences'), findsOneWidget);
    expect(find.text('Seasons'), findsNothing);
  });
}
