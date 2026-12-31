import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/domain/models/constants.dart' show TitleLang;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/header/detail_header.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/header/header_background.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/api/meta/meta_api.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';

import '../../helpers/no_network.dart';

const _art = MetaArt(
  logos: [
    MetaLogo('EN-TMDB', 'en'),
    MetaLogo('JA-TMDB', 'ja'),
    MetaLogo('EN-TVDB', 'en'),
  ],
  background: 'BANNER',
);

DetailData _data(MetaArt? art) => DetailData(
      id: 21,
      category: 'anime',
      content: MalAnime(id: 21, title: 'One Piece', mean: 8.7),
      art: art,
      state: DetailLoadState.loaded,
    );

Future<void> _pump(WidgetTester tester, DetailData data, {TitleLang lang = TitleLang.en}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(brightness: Brightness.dark),
    home: Scaffold(
      body: SizedBox(
        height: DetailHeader.extentFor(data) + 30,
        child: DetailHeader(
          data: data,
          title: 'One Piece',
          titleLang: lang,
          onTitleLangChanged: (_) {},
        ),
      ),
    ),
  ));
}

Finder _image(String url) => find.byWidgetPredicate((w) => w is AppImage && w.url == url);

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });
  setUp(Preferences.reset);
  tearDown(() {
    MetaApi.clearCache();
    MetaApi.client = http.Client.new;
  });

  group('MetaArt', () {
    test('reads the API answer, TheTVDB language codes included', () {
      final art = MetaArt.fromJson({
        'logos': [
          {'url': 'A', 'language': 'eng', 'source': 'thetvdb'},
          {'url': 'B', 'language': 'jpn'},
          {'url': ''},
          'junk',
        ],
        'background': 'BG',
      });
      expect(art.logos.map((l) => '${l.url}:${l.language}'), ['A:en', 'B:ja']);
      expect(art.background, 'BG');
      expect(MetaArt.fromJson(null).logos, isEmpty);
    });

    test('TMDB SVG logos are read as PNG (Flutter cannot draw SVG)', () {
      final art = MetaArt.fromJson({
        'logos': [
          {'url': 'https://image.tmdb.org/t/p/w500/a.svg', 'language': 'en'},
          {'url': 'https://artworks.thetvdb.com/b.svg', 'language': 'eng'},
        ],
      });
      expect(art.logos.map((l) => l.url),
          ['https://image.tmdb.org/t/p/w500/a.png', 'https://artworks.thetvdb.com/b.svg']);
    });

    test('one logo: the language, else English, else none', () {
      expect(_art.logoFor('ja'), 'JA-TMDB');
      expect(_art.logoFor('en'), 'EN-TMDB', reason: 'the best one first');
      expect(const MetaArt(logos: [MetaLogo('EN', 'en')]).logoFor('ja'), 'EN');
      expect(const MetaArt(logos: [MetaLogo('JA', 'ja')]).logoFor('en'), isNull);
      expect(MetaArt.empty.logoFor('en'), isNull);
      // Demons' Crest (MAL 63045): a Japanese logo and an untagged "Devils' Crest" one.
      const crest = MetaArt(logos: [MetaLogo('JA', 'ja'), MetaLogo('LATIN', null)]);
      expect(crest.logoFor('en'), 'LATIN', reason: 'untagged rather than no logo');
      expect(crest.logoFor('ja'), 'JA', reason: 'the language first');
      expect(const MetaArt(logos: [MetaLogo('NONE', null), MetaLogo('EN', 'en')]).logoFor('en'), 'EN',
          reason: 'a tagged logo before an untagged one');
    });

    test('the client asks /art once per session', () async {
      final asked = <Uri>[];
      MetaApi.client = () => MockClient((r) async {
            asked.add(r.url);
            return http.Response.bytes(
                utf8.encode(jsonEncode({
                  'logos': [{'url': 'L', 'language': 'en'}],
                  'background': 'B',
                })),
                200);
          });
      final art = await MetaApi.malArt(21);
      await MetaApi.malArt(21);
      expect(asked.single.toString(), 'https://meta.mywatchlist.goddivor.dev/art/mal/21');
      expect(art.logoFor('en'), 'L');
    });
  });

  group('header', () {
    testWidgets('shows the logo of the title language over the banner', (tester) async {
      await _pump(tester, _data(_art), lang: TitleLang.ja);
      expect(_image('JA-TMDB'), findsOneWidget);
      final bg = tester.widget<DetailHeaderBackground>(find.byType(DetailHeaderBackground));
      expect(bg.url, 'BANNER');
      expect(bg.banner, isTrue);
      expect(bg.fallbackUrl, _data(_art).coverUrl, reason: 'the cover when the banner fails');
      expect(find.bySemanticsLabel('One Piece'), findsWidgets);
    });

    testWidgets('romaji takes the English logo; a tap shows the text, a second the logo',
        (tester) async {
      await _pump(tester, _data(_art), lang: TitleLang.ro);
      expect(_image('EN-TMDB'), findsOneWidget);
      await tester.tap(_image('EN-TMDB'));
      await tester.pump();
      expect(_image('EN-TMDB'), findsNothing);
      expect(find.text('One Piece'), findsOneWidget);
      await tester.tap(find.text('One Piece'));
      await tester.pump();
      expect(_image('EN-TMDB'), findsOneWidget);
    });

    testWidgets('a long press on the logo still copies the title', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
          (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      await _pump(tester, _data(_art));
      await tester.longPress(_image('EN-TMDB'));
      await tester.pump();
      expect(copied, 'One Piece');
    });

    testWidgets('without art: the text title and the cover behind it', (tester) async {
      final data = _data(null);
      await _pump(tester, data);
      expect(find.text('One Piece'), findsOneWidget);
      final bg = tester.widget<DetailHeaderBackground>(find.byType(DetailHeaderBackground));
      expect(bg.url, data.coverUrl);
      expect(bg.banner, isFalse);
    });

    testWidgets('a light page draws a halo under the logo, a dark one does not', (tester) async {
      Future<int> count(ThemeData theme) async {
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SizedBox(
              height: DetailHeader.extentFor(_data(_art)) + 30,
              child: DetailHeader(
                data: _data(_art),
                title: 'One Piece',
                titleLang: TitleLang.en,
                onTitleLangChanged: (_) {},
              ),
            ),
          ),
        ));
        await tester.pump(const Duration(seconds: 1)); // the theme change animates
        return tester.widgetList(_image('EN-TMDB')).length;
      }

      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);
      expect(await count(ThemeData(brightness: Brightness.light)), 2);
      expect(await count(ThemeData(brightness: Brightness.dark)), 1);
    });

    test('the header keeps its height whether a logo comes or not', () {
      expect(DetailHeader.extentFor(_data(_art)), DetailHeader.extentFor(_data(null)));
    });
  });
}
