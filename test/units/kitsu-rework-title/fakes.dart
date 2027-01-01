import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media_detail.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../kitsu-rework-foundation/fakes.dart';

/// Saved from anonymous read-only calls to kitsu.app on 2027-01-01 (the title page's own
/// GraphQL document). Nothing here reaches Kitsu.
Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/units/kitsu-rework-title/fixtures/$name.json').readAsStringSync()) as Map<String, dynamic>;

const _pictureKeys = {'posterImage', 'bannerImage', 'avatarImage', 'thumbnail', 'image'};

/// Drops every picture so a widget test never asks the network for one.
Object? withoutPictures(Object? json) {
  if (json is Map) {
    return <String, dynamic>{
      for (final e in json.entries)
        if (!_pictureKeys.contains(e.key)) '${e.key}': withoutPictures(e.value),
    };
  }
  if (json is List) return [for (final e in json) withoutPictures(e)];
  return json;
}

/// The Frieren anime answer with a cast, a staff member and a quote added (Kitsu has none yet
/// for it), [edit] changing the root object.
Map<String, dynamic> animeAnswer({void Function(Map<String, dynamic> root)? edit, String root = 'findAnimeBySlug'}) {
  final json = withoutPictures(fixture('title_anime')) as Map<String, dynamic>;
  final data = json['data'] as Map<String, dynamic>;
  final node = data.remove('findAnimeBySlug') as Map<String, dynamic>;
  node['characters'] = {
    'totalCount': 1,
    'pageInfo': {'hasNextPage': false, 'endCursor': null},
    'nodes': [
      {
        'role': 'MAIN',
        'character': {'id': '1', 'slug': 'frieren', 'names': {'canonical': 'Frieren'}},
      }
    ],
  };
  node['staff'] = {
    'totalCount': 1,
    'pageInfo': {'hasNextPage': false, 'endCursor': null},
    'nodes': [
      {'role': 'Director', 'person': {'id': '5', 'slug': 'keiichiro-saito', 'name': 'Keiichiro Saito'}}
    ],
  };
  node['quotes'] = {
    'totalCount': 1,
    'nodes': [
      {
        'id': 'q1',
        'lines': {
          'nodes': [
            {'content': 'Magic is about imagination.', 'character': {'names': {'canonical': 'Frieren'}}}
          ]
        },
      }
    ],
  };
  edit?.call(node);
  data[root] = node;
  return json;
}

Map<String, dynamic> mangaAnswer() => withoutPictures(fixture('title_manga')) as Map<String, dynamic>;

/// The JSON:API characters of a title (`/anime/46474/characters?include=character,voices.person`):
/// Frieren with her Japanese and English voices. Kitsu's GraphQL has no voices for characters.
Map<String, dynamic> castDocument() => {
      'data': [
        {
          'id': '500',
          'type': 'mediaCharacters',
          'attributes': {'role': 'main'},
          'relationships': {
            'character': {
              'data': {'type': 'characters', 'id': '1'}
            },
            'voices': {
              'data': [
                {'type': 'characterVoices', 'id': '71'},
                {'type': 'characterVoices', 'id': '70'},
              ]
            },
          },
        }
      ],
      'included': [
        {
          'id': '1',
          'type': 'characters',
          'attributes': {'canonicalName': 'Frieren', 'slug': 'frieren'},
        },
        {
          'id': '70',
          'type': 'characterVoices',
          'attributes': {'locale': 'ja_jp'},
          'relationships': {
            'person': {
              'data': {'type': 'people', 'id': '9'}
            }
          },
        },
        {
          'id': '71',
          'type': 'characterVoices',
          'attributes': {'locale': 'en'},
          'relationships': {
            'person': {
              'data': {'type': 'people', 'id': '10'}
            }
          },
        },
        {
          'id': '9',
          'type': 'people',
          'attributes': {'name': 'Atsumi Tanezaki'},
        },
        {
          'id': '10',
          'type': 'people',
          'attributes': {'name': 'Mallorie Rodak'},
        },
      ],
      'meta': {'count': 1},
    };

/// The JSON:API rating histogram of a title.
Map<String, dynamic> ratingsDocument() => {
      'data': {
        'id': '46474',
        'type': 'anime',
        'attributes': {
          'ratingFrequencies': {'2': '10', '10': '20', '16': '300', '20': '900'},
        },
      },
    };

/// A fake Kitsu: GraphQL answered by a substring of the body, JSON:API by a substring of the
/// URL; every request is recorded.
class FakeKitsu {
  FakeKitsu({Map<String, Object? Function(http.Request)>? graphql, Map<String, Object? Function(http.Request)>? rest})
      : gqlRoutes = graphql ?? {},
        restRoutes = rest ?? {};

  final Map<String, Object? Function(http.Request)> gqlRoutes;
  final Map<String, Object? Function(http.Request)> restRoutes;
  final List<http.Request> requests = [];

  late final MockClient client = MockClient((request) async {
    requests.add(request);
    final post = request.method == 'POST';
    final haystack = post ? request.body : request.url.toString();
    for (final entry in (post ? gqlRoutes : restRoutes).entries) {
      if (haystack.contains(entry.key)) {
        final body = entry.value(request);
        if (body == null) return http.Response('{}', 503);
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
    }
    return http.Response('{}', 404);
  });

  Future<http.Response?> _send(Future<http.Response> Function(http.Client, String) send, {bool? idempotent}) =>
      send(client, 'tok');

  late final KitsuHttp kitsu = KitsuHttp(publicClient: client, auth: _send);
  late final KitsuGraphql gql = KitsuGraphql(client: client, rest: kitsu, auth: _send);
  late final KitsuLibrary library = KitsuLibrary(http: kitsu, owner: () => 'me', viewer: kitsuTestViewer('42'));
  late final KitsuMyLibrary my = KitsuMyLibrary(graphql: gql, http: kitsu, library: library);

  /// A service with its own memory (over [disk] when given): nothing is shared between tests.
  KitsuMediaDetailService service({KitsuDiskCache? disk}) =>
      KitsuMediaDetailService(graphql: gql, cache: KitsuMemoryCache(disk: disk ?? KitsuDiskCache()));

  int get count => requests.length;
  int get graphqlCount => requests.where((r) => r.method == 'POST').length;
  int get restCount => requests.where((r) => r.method == 'GET').length;

  /// The GraphQL bodies sent.
  List<String> get bodies => [for (final r in requests) if (r.method == 'POST') r.body];
}

/// Pumps [page] in the app's localizations and preferences; [height] is the window's.
Future<void> pumpPage(WidgetTester tester, Widget page,
    {String locale = 'en', double width = 412, double height = 915}) async {
  SharedPreferences.setMockInitialValues({});
  await LanguageBloc.apply(locale);
  final prefs = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
  addTearDown(prefs.close);
  tester.view.physicalSize = Size(width, height);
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
