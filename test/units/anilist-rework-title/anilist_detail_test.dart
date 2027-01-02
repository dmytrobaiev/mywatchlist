import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_screen.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_section_prefs.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/services/api/Anilist/meta/anilist_art_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

const _future = 4102444800; // 2100-01-01

Map<String, dynamic> _media({
  List<Map<String, dynamic>>? streaming,
  List<Map<String, dynamic>> aired = const [],
  String? english = "Frieren: Beyond Journey's End",
  String preferred = 'Sousou no Frieren',
}) =>
    {
      'id': 154587,
      'idMal': 52991,
      'type': 'ANIME',
      'format': 'TV',
      'status': 'RELEASING',
      'siteUrl': 'https://anilist.co/anime/154587',
      'isAdult': false,
      'isFavourite': false,
      'title': {'romaji': 'Sousou no Frieren', 'english': english, 'native': '葬送のフリーレン', 'userPreferred': preferred},
      'synonyms': ['Frieren at the Funeral'],
      'hashtag': '#フリーレン',
      'description': '<p>The adventure is over.</p>',
      'season': 'FALL',
      'seasonYear': 2023,
      'startDate': {'year': 2023, 'month': 9, 'day': 29},
      'endDate': null,
      'episodes': 28,
      'duration': 24,
      'source': 'MANGA',
      'countryOfOrigin': 'JP',
      'genres': ['Adventure', 'Fantasy'],
      'weightedScore': 91,
      'meanScore': 90,
      'popularity': 494191,
      'favourites': 56450,
      'bannerImage': null,
      'coverImage': {'extraLarge': null, 'large': null, 'color': '#bbf1a1'},
      'trailer': {'id': 'tR8YH0G67Rk', 'site': 'youtube', 'thumbnail': null},
      'nextAiringEpisode': {'episode': 8, 'airingAt': _future},
      'airingSchedule': {
        'nodes': [
          {'episode': 8, 'airingAt': _future},
          {'episode': 9, 'airingAt': _future + 604800},
        ]
      },
      'aired': {'nodes': aired},
      'rankings': [
        {'rank': 1, 'type': 'RATED', 'format': 'TV', 'year': null, 'season': null, 'allTime': true},
      ],
      'stats': {
        'scoreDistribution': [
          {'score': 90, 'amount': 70658},
          {'score': 100, 'amount': 106581},
        ],
        'statusDistribution': [
          {'status': 'CURRENT', 'amount': 74149},
          {'status': 'COMPLETED', 'amount': 305628},
        ],
      },
      'tags': [],
      'externalLinks': [
        {'site': 'Crunchyroll', 'url': 'https://www.crunchyroll.com/series/GG5H5XQX4', 'type': 'STREAMING',
          'language': null, 'color': '#F88B24', 'icon': null, 'notes': null},
      ],
      'streamingEpisodes': streaming ??
          [
            {'title': 'Episode 7 - Like a Fairy Tale', 'thumbnail': null, 'url': 'https://example.org/7', 'site': 'Crunchyroll'},
            {'title': 'Episode 1 - The Journey\'s End', 'thumbnail': null, 'url': 'https://example.org/1', 'site': 'Crunchyroll'},
          ],
      'studios': {'edges': [{'isMain': true, 'node': {'id': 11, 'name': 'MADHOUSE'}}]},
      'staff': {'edges': []},
      'characters': {
        'edges': [
          {
            'role': 'MAIN',
            'node': {'id': 176754, 'name': {'userPreferred': 'Frieren'}, 'image': {'medium': null}},
            'voiceActors': [
              {'id': 119331, 'name': {'userPreferred': 'Atsumi Tanezaki'}, 'image': {'medium': null}, 'languageV2': 'Japanese'},
            ],
          },
        ]
      },
      'relations': {'edges': []},
      'recommendations': {'nodes': []},
      'reviews': {'nodes': []},
      'trends': {'nodes': []},
      'mediaListEntry': null,
    };

class _Fake {
  final reads = <String>[];
  final variables = <Map<String, dynamic>>[];
  Map<String, dynamic> media = _media();

  http.Response _ok(Object data) => http.Response(jsonEncode({'data': data}), 200,
      headers: const {'content-type': 'application/json; charset=utf-8'});

  late final AnilistGraphql client = AnilistGraphql(
    sender: (body, {required auth}) async {
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final q = decoded['query'] as String;
      reads.add(q);
      variables.add((decoded['variables'] as Map?)?.cast<String, dynamic>() ?? const {});
      if (q.contains('media: Media(')) {
        return _ok({
          'media': media,
          'threads': {'pageInfo': {'hasNextPage': false}, 'threads': []},
        });
      }
      if (q.contains('activities(')) {
        return _ok({'Page': {'pageInfo': {'hasNextPage': false}, 'activities': []}});
      }
      if (q.contains('characters(page')) {
        return _ok({
          'Media': {
            'characters': {
              'pageInfo': {'hasNextPage': false},
              'edges': [
                {
                  'role': 'MAIN',
                  'node': {'id': 176754, 'name': {'userPreferred': 'Frieren'}, 'image': {'medium': null}},
                  'voiceActors': [
                    {'id': 95011, 'name': {'userPreferred': 'Mallorie Rodak'}, 'image': {'medium': null}, 'languageV2': 'English'},
                  ],
                },
              ],
            }
          }
        });
      }
      throw StateError('Unexpected read: $q');
    },
  );

  AnilistMediaDetailService service() => AnilistMediaDetailService(client: client, signedIn: false);
}

AnilistArtClient _art({Map<String, Object?>? body, List<Uri>? asked}) => AnilistArtClient(
      language: () => 'fr',
      fetch: (uri) async {
        asked?.add(uri);
        if (body == null) return http.Response('', 503);
        return http.Response(jsonEncode(body), 200);
      },
    );

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale('en'),
      home: home,
    );

void main() {
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting('en');
    await S.load(const Locale('en'));
  });

  group('art client', () {
    test('reads only the logos, in the app language, once per session', () async {
      final asked = <Uri>[];
      final client = _art(asked: asked, body: {
        'logos': [
          {'url': 'https://image.tmdb.org/t/p/original/ja.svg', 'language': 'jpn'},
          {'url': 'https://image.tmdb.org/t/p/original/en.png', 'language': 'en'},
        ],
        'background': 'https://example.org/banner.jpg',
      });
      final art = await client.logos(154587);
      await client.logos(154587);
      expect(asked, hasLength(1));
      expect(asked.single.path, '/art/anilist/154587');
      expect(asked.single.queryParameters['lang'], 'fr');
      expect(art.logoFor('ja'), 'https://image.tmdb.org/t/p/original/ja.png');
      expect(art.logoFor('en'), 'https://image.tmdb.org/t/p/original/en.png');
      expect(client.peek(154587), same(art));
    });

    test('a failure gives no logo and is asked again', () async {
      final asked = <Uri>[];
      final client = _art(asked: asked);
      expect((await client.logos(1)).isEmpty, isTrue);
      await client.logos(1);
      expect(asked, hasLength(2));
      expect(client.peek(1), isNull);
    });

    test('a single logo field is read too', () {
      final art = AnilistLogoArt.fromJson({'logo': 'https://example.org/logo.png'});
      expect(art.logoFor('en'), 'https://example.org/logo.png');
    });
  });

  group('data', () {
    test('the query reads the aired schedule and five threads in one request', () async {
      final fake = _Fake();
      final d = (await fake.service().detail(154587))!;
      expect(fake.reads, hasLength(1));
      expect(fake.reads.single, contains('aired: airingSchedule(notYetAired: false'));
      expect(fake.reads.single, contains('Page(perPage: 5)'));
      expect(d.upcoming.map((u) => u.episode), [8, 9]);
    });

    test('episodes merge the streaming episodes with the schedule, by number', () {
      final d = AnilistMediaDetail.fromJson(_media(aired: [
        {'episode': 1, 'airingAt': 1695999600},
        {'episode': 2, 'airingAt': 1695999600},
      ]));
      final eps = anilistEpisodes(d);
      expect(eps.map((e) => e.number), [1, 2, 7, 8, 9]);
      expect(eps.first.title, "The Journey's End");
      expect(eps.first.airingAt, isNotNull);
      expect(eps.first.site, 'Crunchyroll');
      expect(eps[1].url, isNull);
      expect(eps[2].title, 'Like a Fairy Tale');
      expect(eps[3].airedAt(DateTime(2026)), isFalse);
      expect(identical(anilistEpisodes(d), eps), isTrue);
    });

    test('episode names drop AniList\'s prefix', () {
      expect(anilistEpisodeName('Episode 12 - The Hero'), 'The Hero');
      expect(anilistEpisodeName('Ep. 3: Start'), 'Start');
      expect(anilistEpisodeName('Episode 4'), isNull);
      expect(anilistEpisodeName('Recap'), 'Recap');
    });

    test('the title switch opens on the user preferred title', () {
      final d = AnilistMediaDetail.fromJson(_media(preferred: "Frieren: Beyond Journey's End"));
      final data = AnilistDetailData(id: 1, detail: d);
      expect(data.titleLangs, AnilistTitleLang.values);
      expect(data.initialLang, AnilistTitleLang.english);
      expect(data.titleIn(AnilistTitleLang.native), '葬送のフリーレン');
      final noEnglish = AnilistDetailData(id: 1, detail: AnilistMediaDetail.fromJson(_media(english: null)));
      expect(noEnglish.titleLangs, [AnilistTitleLang.romaji, AnilistTitleLang.native]);
      expect(noEnglish.initialLang, AnilistTitleLang.romaji);
    });

    test('logos: English for romaji and English, the native title\'s language otherwise', () {
      final data = AnilistDetailData(
        id: 1,
        detail: AnilistMediaDetail.fromJson(_media()),
        art: const AnilistLogoArt([AnilistLogo('en.png', 'en'), AnilistLogo('ja.png', 'ja')]),
      );
      expect(data.logoFor(AnilistTitleLang.romaji), 'en.png');
      expect(data.logoFor(AnilistTitleLang.native), 'ja.png');
    });

    test('a large answer is parsed off the UI isolate with the same result', () async {
      final big = _media(streaming: [
        for (var i = 1; i <= 450; i++)
          {'title': 'Episode $i - Part $i', 'thumbnail': null, 'url': 'https://example.org/$i', 'site': 'Crunchyroll'},
      ]);
      expect(AnilistMediaDetailService.rowsOf(big), greaterThanOrEqualTo(AnilistMediaDetailService.isolateParseRows));
      final d = await AnilistMediaDetailService.parse(big);
      expect(d.streamingEpisodes, hasLength(450));
      expect(d.title, 'Sousou no Frieren');
    });

    test('section prefs keep the order and add the sections added since', () {
      final decoded = AnilistSectionPrefs.decode(jsonEncode([
        {'type': 'tags', 'visible': false},
        {'type': 'synopsis'},
        {'type': 'gone'},
      ]));
      expect(decoded.firstWhere((p) => p.type == AnilistSectionType.tags).visible, isFalse);
      final types = [for (final p in decoded) p.type];
      expect(types.indexOf(AnilistSectionType.tags), lessThan(types.indexOf(AnilistSectionType.synopsis)));
      expect(decoded.map((p) => p.type).toSet(), AnilistSectionType.values.toSet());
      expect(AnilistSectionPrefs.visibleOf(decoded), isNot(contains(AnilistSectionType.tags)));
    });
  });

  group('screen', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      AnilistSectionPrefs.instance.debugReset();
    });

    Future<_Fake> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fake = _Fake();
      await tester.pumpWidget(_app(AnilistDetailScreen(
        id: 154587,
        service: fake.service(),
        social: AnilistSocialService(client: fake.client, signedIn: false),
        art: _art(),
        clock: () => DateTime(2026, 10, 29),
      )));
      await tester.pumpAndSettle();
      return fake;
    }

    testWidgets('shows the MAL layout: tabs of the sections, no MyAnimeList link', (tester) async {
      await pump(tester);
      for (final tab in ['Synopsis', 'Media', 'Episodes', 'Characters', 'Stats', 'Score Stats', 'More Info']) {
        expect(find.widgetWithText(Tab, tab), findsOneWidget, reason: tab);
      }
      expect(find.text('Where to watch'), findsOneWidget);
      expect(find.text('Crunchyroll'), findsWidgets);
      expect(find.text('MADHOUSE'), findsWidgets);
      expect(find.text('52991'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('Open on AniList'), findsOneWidget);
      expect(find.textContaining('MyAnimeList'), findsOneWidget); // the id row of More info only
    });

    testWidgets('an episode opens the native sheet with the streaming link', (tester) async {
      await pump(tester);
      final card = find.text('Like a Fairy Tale');
      await tester.ensureVisible(card.first);
      await tester.tap(card.first);
      await tester.pumpAndSettle();
      expect(find.text('7. Like a Fairy Tale'), findsOneWidget);
      expect(find.text('Watch on Crunchyroll'), findsOneWidget);
      expect(find.text('Open on AniList'), findsOneWidget);
      await tester.tap(find.byTooltip('Next episode'));
      await tester.pumpAndSettle();
      expect(find.text('Episode 8'), findsWidgets);
    });

    testWidgets('the Characters section has no voice actor language picker', (tester) async {
      await pump(tester);
      expect(find.text('Atsumi Tanezaki'), findsOneWidget);
      expect(find.byTooltip('Voice actors'), findsNothing);
      expect(find.byIcon(Icons.record_voice_over_outlined), findsNothing);
    });

    testWidgets('a hidden section leaves the page and its tab', (tester) async {
      await pump(tester);
      expect(find.widgetWithText(Tab, 'Stats'), findsOneWidget);
      await AnilistSectionPrefs.instance.save([
        for (final p in AnilistSectionPrefs.defaults) p.type == AnilistSectionType.stats ? p.copyWith(visible: false) : p,
      ]);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(Tab, 'Stats'), findsNothing);
    });
  });
}
