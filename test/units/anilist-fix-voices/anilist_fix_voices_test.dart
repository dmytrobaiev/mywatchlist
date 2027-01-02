import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_character_page.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_screen.dart';
import 'package:mywatchlist/screens/Anilist/person/anilist_full_cast_screen.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_people_service.dart' show AnilistPeopleService;
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/services/api/Anilist/meta/anilist_art_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

// The voice-actor language filter is gone: the title page shows the Japanese voice actor (as
// MAL does), the full cast and the character page every language AniList has. Every AniList
// answer here is a fake of the real shape (Frieren, 2027-01-01: `voiceActors(sort:)` without
// `language` returns every language, each with `languageV2`).

http.Response _ok(Object data) => http.Response(jsonEncode({'data': data}), 200,
    headers: const {'content-type': 'application/json; charset=utf-8'});

Map<String, dynamic> _person(int id, String name, [String? language]) => {
      'id': id,
      'name': {'userPreferred': name, 'full': name, 'native': null},
      'image': {'medium': null},
      'favourites': id,
      if (language != null) 'languageV2': language,
    };

/// Frieren's voice actors as AniList orders them without a language (`RELEVANCE, ID`): not
/// Japanese first.
final List<Map<String, dynamic>> _frierenVoices = [
  _person(95011, 'Mallorie Rodak', 'English'),
  _person(119331, 'Atsumi Tanezaki', 'Japanese'),
  _person(300, 'Kaycie Chase', 'French'),
];

Map<String, dynamic> _media() => {
      'id': 1,
      'idMal': null,
      'type': 'ANIME',
      'format': 'TV',
      'status': 'FINISHED',
      'siteUrl': 'https://anilist.co/anime/1',
      'isAdult': false,
      'isFavourite': false,
      'title': {'romaji': 'Frieren', 'english': null, 'native': null, 'userPreferred': 'Frieren'},
      'startDate': {'year': 2023, 'month': 9, 'day': 29},
      'episodes': 28,
      'duration': 24,
      'genres': ['Drama'],
      'popularity': 10,
      'favourites': 1,
      'coverImage': {'extraLarge': null, 'large': null, 'color': null},
      'nextAiringEpisode': null,
      'airingSchedule': {'nodes': []},
      'aired': {'pageInfo': {'hasNextPage': false}, 'nodes': []},
      'streamingEpisodes': [],
      'characters': {
        'pageInfo': {'hasNextPage': false},
        'edges': [
          {'role': 'MAIN', 'node': _person(1, 'Frieren'), 'voiceActors': [_person(119331, 'Atsumi Tanezaki', 'Japanese')]},
        ],
      },
      'staff': {'pageInfo': {'hasNextPage': false}, 'edges': []},
      'relations': {'edges': []},
      'recommendations': {'pageInfo': {'hasNextPage': false}, 'nodes': []},
      'reviews': {'nodes': []},
      'trends': {'nodes': []},
      'mediaListEntry': null,
    };

class _Fake {
  final List<String> reads = [];
  final List<Map<String, dynamic>> vars = [];

  List<int> castReads() => [for (var i = 0; i < reads.length; i++) if (reads[i].contains('characters(page')) i];

  late final AnilistGraphql client = AnilistGraphql(sender: (body, {required auth}) async {
    final d = jsonDecode(body) as Map<String, dynamic>;
    final q = d['query'] as String;
    reads.add(q);
    vars.add((d['variables'] as Map?)?.cast<String, dynamic>() ?? const {});
    if (q.contains('media: Media(')) {
      return _ok({'media': _media(), 'threads': {'pageInfo': {'hasNextPage': false}, 'threads': []}});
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
              {'role': 'MAIN', 'node': _person(1, 'Frieren'), 'voiceActors': _frierenVoices},
              {'role': 'MAIN', 'node': _person(2, 'Fern'), 'voiceActors': [_person(400, 'Kana Ichinose', 'Japanese')]},
            ],
          },
        },
      });
    }
    if (q.contains('Character(id:')) {
      final appearances = {
        'pageInfo': {'hasNextPage': false},
        'edges': [
          {
            'characterRole': 'MAIN',
            'node': {
              'id': 1,
              'type': 'ANIME',
              'format': 'TV',
              'status': 'FINISHED',
              'seasonYear': 2023,
              'startDate': {'year': 2023},
              'title': {'userPreferred': 'Frieren'},
              'coverImage': {'large': null},
              'mediaListEntry': null,
            },
            'voiceActors': _frierenVoices,
          },
        ],
      };
      return _ok({
        'Character': {
          'id': 1,
          'name': {'userPreferred': 'Frieren', 'full': 'Frieren', 'native': null, 'alternative': [], 'alternativeSpoiler': []},
          'image': {'large': null},
          'description': null,
          'gender': null,
          'age': null,
          'bloodType': null,
          'dateOfBirth': {'year': null, 'month': null, 'day': null},
          'favourites': 10,
          'isFavourite': false,
          if (q.contains('anime: media(')) ...{'anime': appearances, 'manga': {'pageInfo': {'hasNextPage': false}, 'edges': []}},
          if (!q.contains('anime: media(')) 'media': appearances,
        },
      });
    }
    throw StateError('Unexpected read: $q');
  });

  AnilistMediaDetailService service() => AnilistMediaDetailService(
      client: client, signedIn: false, userScope: () => 'anon', adultScope: () => false, titleLang: () => 'romaji');
}

AnilistArtClient _art() => AnilistArtClient(
      language: () => 'en',
      fetch: (uri) async => http.Response(jsonEncode({'logos': []}), 200),
    );

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale('en'),
      home: home,
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting('en');
    await S.load(const Locale('en'));
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the title page has no voice actor language button and shows the Japanese actor', (tester) async {
    tester.view.physicalSize = const Size(800, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = _Fake();
    await tester.pumpWidget(_app(AnilistDetailScreen(
      id: 1,
      service: fake.service(),
      social: AnilistSocialService(client: fake.client, signedIn: false),
      art: _art(),
      clock: () => DateTime(2026, 10, 29),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Atsumi Tanezaki'), findsOneWidget);
    expect(find.byIcon(Icons.record_voice_over_outlined), findsNothing);
    expect(find.byTooltip('Voice actors'), findsNothing);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    // The title page read asks the Japanese actor only (the cheapest), and nothing else.
    expect(fake.reads.first, contains('voiceActors(language: JAPANESE'));
    expect(fake.castReads(), isEmpty);
  });

  group('full cast', () {
    Future<void> open(WidgetTester tester, AnilistMediaDetailService service) async {
      await tester.pumpWidget(_app(AnilistFullCastScreen(
        key: UniqueKey(),
        mediaId: 1,
        service: service,
        // The title page's rows: the Japanese actor only, not the full cast.
        firstCast: AnilistPeoplePage([
          const AnilistCastEdge(
            character: AnilistMediaPerson(id: 1, name: 'Frieren'),
            role: 'MAIN',
            voiceActors: [AnilistMediaPerson(id: 119331, name: 'Atsumi Tanezaki', language: 'Japanese')],
          ),
        ], hasNext: false),
      )));
      await _settle(tester);
    }

    testWidgets('reads every language without a filter and lists them Japanese first', (tester) async {
      final fake = _Fake();
      await open(tester, fake.service());
      final cast = fake.castReads();
      expect(cast, hasLength(1));
      expect(fake.reads[cast.single], isNot(contains('StaffLanguage')));
      expect(fake.reads[cast.single], isNot(contains('language:')));
      expect(fake.vars[cast.single].containsKey('language'), isFalse);
      expect((fake.vars[cast.single]['page'], fake.vars[cast.single]['perPage']), (1, 25));

      expect(find.byIcon(Icons.record_voice_over_outlined), findsNothing);
      expect(find.text('Fern'), findsOneWidget);
      expect(find.text('Kana Ichinose'), findsOneWidget);
      // Frieren has three voice actors: the fold-out opens them, each with its language.
      await tester.tap(find.text('3 voice actors'));
      await tester.pumpAndSettle();
      for (final name in ['Atsumi Tanezaki', 'Mallorie Rodak', 'Kaycie Chase']) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      for (final language in ['English', 'French']) {
        expect(find.text(language), findsOneWidget, reason: language);
      }
      expect(find.text('Japanese'), findsNWidgets(2)); // Frieren's and Fern's actors
      final japaneseX = tester.getTopLeft(find.text('Atsumi Tanezaki')).dx;
      expect(japaneseX, lessThan(tester.getTopLeft(find.text('Mallorie Rodak')).dx));
      expect(tester.getTopLeft(find.text('Mallorie Rodak')).dx, lessThan(tester.getTopLeft(find.text('Kaycie Chase')).dx));
    });

    testWidgets('reopening the full cast sends no request', (tester) async {
      final fake = _Fake();
      final service = fake.service();
      await open(tester, service);
      final sent = fake.reads.length;
      expect(sent, 1);
      await tester.pumpWidget(const SizedBox());
      await open(tester, service);
      expect(fake.reads, hasLength(sent));
      expect(find.text('Fern'), findsOneWidget);
      expect(find.text('3 voice actors'), findsOneWidget);
    });
  });

  testWidgets('the character page lists every voice actor with its language, no picker', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = _Fake();
    await tester.pumpWidget(_app(AnilistCharacterPage(
      characterId: 1,
      service: AnilistPeopleService(client: fake.client, signedIn: false),
    )));
    await _settle(tester);
    expect(fake.reads.single, isNot(contains('StaffLanguage')));
    expect(fake.reads.single, isNot(contains('language:')));
    await tester.tap(find.text('Details'));
    await _settle(tester);
    expect(find.text('Voice actors'), findsOneWidget);
    expect(find.byIcon(Icons.record_voice_over_outlined), findsNothing);
    for (final language in ['Japanese', 'English', 'French']) {
      expect(find.text(language), findsWidgets, reason: language);
    }
    final first = tester.getTopLeft(find.text('Atsumi Tanezaki').first).dx;
    expect(first, lessThan(tester.getTopLeft(find.text('Mallorie Rodak').first).dx));
  });
}
