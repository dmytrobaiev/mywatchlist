import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/detail/header/header_background.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_screen.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_section_prefs.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import '../simkl-media-page/fakes.dart';
import '../simkl-people/fakes.dart' show FakeMeta;

Object? _detailFixture(String name) => jsonDecode(File('test/units/simkl-detail/fixtures/$name').readAsStringSync());

Object? _withoutTmdbPictures(Object? json) {
  const keys = {'poster_path', 'profile_path', 'backdrop_path', 'logo_path', 'still_path', 'images', 'avatar_path'};
  if (json is Map) {
    return {
      for (final e in json.entries)
        if (!keys.contains(e.key)) e.key: _withoutTmdbPictures(e.value),
    };
  }
  if (json is List) return [for (final e in json) _withoutTmdbPictures(e)];
  return json;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
  });

  setUp(() => SimklSectionPrefs.instance.debugReset());

  Future<void> pump(WidgetTester tester, Widget page, {bool settle = true}) async {
    SharedPreferences.setMockInitialValues({});
    await LanguageBloc.apply('en');
    final prefs = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    addTearDown(prefs.close);
    tester.view.physicalSize = const Size(360, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(BlocProvider.value(
      value: prefs,
      child: MaterialApp(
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
    if (settle) await tester.pumpAndSettle();
  }

  Object? record({String? animeType}) {
    final json = withoutPictures(jsonDecode(fixture('simkl_anime_831411.json'))) as Map;
    return animeType == null ? json : {...json, 'anime_type': animeType};
  }

  testWidgets('D9: an anime movie asks for no episodes', (tester) async {
    final site = FakeSimklSite(api: {
      '/anime/831411': () => record(animeType: 'movie'),
      '/anime/episodes/831411': () => withoutPictures(jsonDecode(fixture('simkl_episodes_831411.json'))),
    });
    await pump(
      tester,
      SimklDetailScreen(simklId: 831411, service: site.service(), tmdbClient: FakeMeta({}).client(), readTitleLanguage: false),
    );
    expect(find.text('Kimetsu no Yaiba'), findsWidgets);
    expect(site.apiCalls.map((u) => u.path), isNot(contains('/anime/episodes/831411')));
  });

  testWidgets('D8: pull to refresh asks TMDB and the art again', (tester) async {
    final site = FakeSimklSite(api: {
      '/anime/831411': () => record(),
      '/anime/episodes/831411': () => withoutPictures(jsonDecode(fixture('simkl_episodes_831411.json'))),
    });
    final meta = FakeMeta({
      '/art/simkl/831411': () => <String, Object>{},
      '/tmdb/tv/85937': () => _withoutTmdbPictures(_detailFixture('tmdb_tv_85937.json')),
    });
    await pump(
      tester,
      SimklDetailScreen(simklId: 831411, service: site.service(), tmdbClient: meta.client(), readTitleLanguage: false),
    );
    int count(String path) => meta.calls.where((u) => u.path == path).length;
    expect(count('/tmdb/tv/85937'), 1);
    expect(count('/art/simkl/831411'), 1);
    final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
    final done = refresh.onRefresh();
    await tester.pumpAndSettle();
    await done;
    await tester.pumpAndSettle();
    expect(count('/tmdb/tv/85937'), 2);
    expect(count('/art/simkl/831411'), 2);
    expect(find.text('Natsuki Hanae'), findsOneWidget);
  });

  testWidgets('D6: no cover behind the header while the record may still bring a TMDB backdrop', (tester) async {
    final gate = Completer<void>();
    final apiCalls = <Uri>[];
    final client = SimklClient(
      auth: (send, {idempotent}) async => null,
      publicGet: (uri, headers) async {
        apiCalls.add(uri);
        await gate.future;
        final answer = uri.path == '/anime/831411' ? record() : null;
        if (answer == null) return http.Response('{"error":"not_found"}', 404);
        return http.Response.bytes(utf8.encode(jsonEncode(answer)), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      },
      clientId: () => 'cid',
      appVersion: () async => '1.0.0',
    );
    final site = FakeSimklSite();
    final service = SimklDetailService(client: client, web: site.web, runner: inlineRunner);
    final meta = FakeMeta({'/art/simkl/831411': () => <String, Object>{}});
    await pump(
      tester,
      SimklDetailScreen(
        simklId: 831411,
        posterUrl: 'https://example.org/cover.jpg',
        service: service,
        tmdbClient: meta.client(),
        readTitleLanguage: false,
      ),
      settle: false,
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(meta.calls.map((u) => u.path), contains('/art/simkl/831411'), reason: 'the art answered first');
    expect(tester.widget<DetailHeaderBackground>(find.byType(DetailHeaderBackground)).url, isNull);
    gate.complete();
    await tester.pumpAndSettle();
  });
}
