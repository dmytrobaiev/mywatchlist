import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_home_service.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_viewer.dart';

/// One request the fake Kitsu answered.
class KitsuHomeCall {
  final String method;
  final String path;
  final Map<String, String> query;

  /// The GraphQL document (GraphQL requests only).
  final String? document;
  final bool auth;

  const KitsuHomeCall(this.method, this.path, this.query, this.document, this.auth);

  bool get graphql => document != null;

  @override
  String toString() => graphql ? 'POST graphql (${RegExp(r'p\d+:').allMatches(document!).length} parts)' : 'GET $path';
}

Map<String, dynamic> kitsuAnimeNode(
  String id,
  String title, {
  DateTime? nextRelease,
  List<(int, DateTime)> episodes = const [],
  int total = 12,
  String status = 'CURRENT',
}) =>
    {
      '__typename': 'Anime',
      'id': id,
      'slug': 'slug-$id',
      'titles': {'canonical': title, 'romanized': title, 'translated': '$title EN', 'original': null},
      'posterImage': null,
      'averageRating': 82.4,
      'userCount': 1200,
      'status': status,
      'startDate': '2026-10-01',
      'animeSubtype': 'TV',
      'episodeCount': total,
      'nextRelease': nextRelease?.toUtc().toIso8601String(),
      'episodes': {
        'nodes': [
          for (final (n, at) in episodes) {'number': n, 'releasedAt': at.toUtc().toIso8601String()},
        ],
      },
    };

Map<String, dynamic> kitsuEntryNode(String id, Map<String, dynamic> media,
        {String status = 'CURRENT', int progress = 0, String updatedAt = '2026-12-31T10:00:00Z'}) =>
    {
      'id': id,
      'status': status,
      'progress': progress,
      'rating': null,
      'reconsumeCount': 0,
      'reconsuming': false,
      'private': false,
      'notes': null,
      'startedAt': null,
      'finishedAt': null,
      'updatedAt': updatedAt,
      'nextUnit': null,
      'media': media,
    };

Map<String, dynamic> _restAnime(int id, String title) => {
      'id': '$id',
      'type': 'anime',
      'attributes': {
        'canonicalTitle': title,
        'titles': {'en_jp': title},
        'averageRating': '80.5',
        'userCount': 900,
        'subtype': 'TV',
        'status': 'finished',
        'startDate': '2020-01-01',
        'episodeCount': 12,
      },
    };

Map<String, dynamic> _feed(String postId, String text, String user) => {
      'data': [
        {
          'id': 'g$postId',
          'type': 'activityGroups',
          'relationships': {
            'activities': {
              'data': [
                {'type': 'activities', 'id': 'a$postId'},
              ],
            },
          },
        },
      ],
      'included': [
        {
          'id': 'a$postId',
          'type': 'activities',
          'attributes': {'foreignId': 'Post:$postId', 'verb': 'post', 'time': '2026-12-31T10:00:00Z'},
        },
        {
          'id': postId,
          'type': 'posts',
          'attributes': {'content': text, 'createdAt': '2026-12-31T10:00:00Z'},
          'relationships': {
            'user': {
              'data': {'type': 'users', 'id': 'u$postId'},
            },
          },
        },
        {
          'id': 'u$postId',
          'type': 'users',
          'attributes': {'name': user},
        },
      ],
    };

/// A fake Kitsu (GraphQL and JSON:API) for the home: every request is logged, nothing leaves
/// the test. [now] places the library's episodes.
class FakeKitsuHome {
  FakeKitsuHome({required this.now, this.library});

  final DateTime now;

  /// The `currentProfile.library` answers: `current` / `planned` nodes by media type.
  Map<String, Map<String, List<Map<String, dynamic>>>>? library;

  final List<KitsuHomeCall> log = [];

  int get graphqlCalls => log.where((c) => c.graphql).length;
  int get restCalls => log.where((c) => !c.graphql).length;

  Map<String, Map<String, List<Map<String, dynamic>>>> get _library => library ??
      {
        'ANIME': {
          'current': [
            kitsuEntryNode(
              '900',
              kitsuAnimeNode('46474', 'Sousou no Frieren', total: 28, episodes: [
                (5, now.subtract(const Duration(days: 6))),
                (4, now.subtract(const Duration(days: 13))),
              ]),
              progress: 4,
            ),
          ],
          'planned': [
            kitsuEntryNode(
              '901',
              kitsuAnimeNode('50000', 'Planned Show', nextRelease: now.add(const Duration(days: 2))),
              status: 'PLANNED',
            ),
          ],
        },
        'MANGA': {'current': [], 'planned': []},
      };

  late final MockClient client = MockClient((r) async {
    final auth = r.headers['Authorization'] != null || r.headers['authorization'] != null;
    if (r.url.path.endsWith('/graphql')) {
      final document = (jsonDecode(r.body) as Map)['query'] as String;
      log.add(KitsuHomeCall('POST', r.url.path, const {}, document, auth));
      return _json({'data': _graphql(document)});
    }
    log.add(KitsuHomeCall(r.method, r.url.path, r.url.queryParameters, null, auth));
    return _json(_rest(r.url.path, r.url.queryParameters));
  });

  static http.Response _json(Object body) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});

  Map<String, dynamic> _graphql(String document) {
    final data = <String, dynamic>{};
    final parts = RegExp(r'^\s*(p\d+): ', multiLine: true).allMatches(document).toList();
    for (var i = 0; i < parts.length; i++) {
      final alias = parts[i].group(1)!;
      final text = document.substring(parts[i].end, i + 1 < parts.length ? parts[i + 1].start : document.length);
      final kind = text.contains('mediaType: MANGA') ? 'MANGA' : 'ANIME';
      if (text.startsWith('currentProfile')) {
        final lib = _library[kind]!;
        data[alias] = {
          'id': '42',
          'library': {
            if (text.contains('all(first:'))
              'all': {'nodes': [...lib['current']!, ...lib['planned']!]}
            else ...{
              'current': {'nodes': lib['current']},
              if (text.contains('planned(')) 'planned': {'nodes': lib['planned']},
            },
          },
        };
      } else if (text.startsWith('globalTrending')) {
        data[alias] = {
          'nodes': [kitsuAnimeNode(kind == 'ANIME' ? '1' : '2', kind == 'ANIME' ? 'Trending Anime' : 'Trending Manga')]
              .map((m) => kind == 'ANIME' ? m : {...m, '__typename': 'Manga', 'mangaSubtype': 'MANGA'})
              .toList(),
        };
      } else if (text.startsWith('localTrending')) {
        data[alias] = {'nodes': []};
      }
    }
    return data;
  }

  Map<String, dynamic> _rest(String path, Map<String, String> query) {
    if (path.endsWith('/category-favorites')) {
      return {
        'data': [
          {
            'id': 'f1',
            'type': 'categoryFavorites',
            'relationships': {
              'category': {
                'data': {'type': 'categories', 'id': '7'},
              },
            },
          },
        ],
        'included': [
          {
            'id': '7',
            'type': 'categories',
            'attributes': {'title': 'Fantasy', 'slug': 'fantasy'},
          },
        ],
      };
    }
    if (path.contains('/trending/')) {
      return {
        'data': [
          {'id': '31', 'type': 'anime'},
        ],
      };
    }
    if (path.endsWith('/media-reactions')) {
      return {
        'data': [
          {
            'id': 'r1',
            'type': 'mediaReactions',
            'attributes': {'reaction': 'Peak fiction', 'upVotesCount': 12},
            'relationships': {
              'user': {
                'data': {'type': 'users', 'id': 'u1'},
              },
              'anime': {
                'data': {'type': 'anime', 'id': '1'},
              },
            },
          },
        ],
        'included': [
          {'id': 'u1', 'type': 'users', 'attributes': {'name': 'Tamaya'}},
          {'id': '1', 'type': 'anime', 'attributes': {'canonicalTitle': 'Frieren'}},
        ],
      };
    }
    if (path.contains('/feeds/timeline/')) return _feed('55', 'A post of a friend', 'Friend');
    if (path.contains('/feeds/group/596')) return _feed('77', 'Kitsu news of the week', 'KNN');
    if (path.endsWith('/anime') || path.endsWith('/manga')) {
      final ids = query['filter[id]'];
      if (ids != null) {
        return {
          'data': [for (final id in ids.split(',')) _restAnime(int.parse(id), 'Category title $id')],
        };
      }
      final n = log.length;
      return {
        'data': [_restAnime(100 + n, 'Catalogue $n')],
      };
    }
    return {'data': []};
  }

  KitsuGraphql get graphql => KitsuGraphql(client: client, auth: (send, {idempotent}) async => send(client, 'tok'));

  KitsuHttp get rest => KitsuHttp(publicClient: client, auth: (send, {idempotent}) async => send(client, 'tok'));
}

/// A viewer over its own fake (its requests are counted apart): user 42, canonical titles,
/// adult titles hidden.
KitsuViewer fakeKitsuViewer({KitsuDiskCache? disk}) {
  final client = MockClient((r) async => http.Response(
        jsonEncode({
          'data': {
            'currentAccount': {
              'id': 'acc42',
              'titleLanguagePreference': 'CANONICAL',
              'ratingSystem': 'REGULAR',
              'sfwFilterPreference': 'SFW',
              'profile': {'id': '42', 'name': 'me', 'slug': 'me'},
            },
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      ));
  return KitsuViewer(
    graphql: KitsuGraphql(client: client, auth: (send, {idempotent}) async => send(client, 'tok')),
    disk: disk,
    owner: () => 'me',
  );
}

/// The home service over [api], signed in as `me` (or signed out).
KitsuHomeService fakeKitsuHomeService(
  FakeKitsuHome api, {
  bool signedIn = true,
  KitsuViewer? viewer,
  KitsuMemoryCache? cache,
}) =>
    KitsuHomeService(
      graphql: api.graphql,
      http: api.rest,
      viewer: viewer ?? fakeKitsuViewer(),
      cache: cache ?? KitsuMemoryCache(disk: KitsuDiskCache()),
      signedIn: () => signedIn,
      owner: () => 'me',
      appTitleLang: () => 'ro',
      batchWindow: const Duration(milliseconds: 20),
    );
