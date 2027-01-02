import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_explore_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_search_service.dart';

/// One fake Kitsu (JSON:API and GraphQL) that answers with [handler] and counts its requests.
class FakeKitsuApi {
  FakeKitsuApi(this.handler, {KitsuMemoryCache? cache}) : cache = cache ?? KitsuMemoryCache(disk: KitsuDiskCache()) {
    final client = MockClient((request) async {
      requests.add(request);
      return handler(request);
    });
    kitsuHttp = KitsuHttp(publicClient: client, auth: (send, {idempotent}) async => send(client, 'token'));
    graphql = KitsuGraphql(client: client, auth: (send, {idempotent}) => send(client, 'token'));
    catalog = KitsuCatalog(http: kitsuHttp, graphql: graphql);
    service = KitsuSearchService(catalog: catalog, graphql: graphql, cache: this.cache);
    feed = KitsuExploreFeed(graphql: graphql, cache: this.cache, owner: () => 'taro');
  }

  final Future<http.Response> Function(http.Request request) handler;
  final KitsuMemoryCache cache;
  final List<http.Request> requests = [];
  late final KitsuHttp kitsuHttp;
  late final KitsuGraphql graphql;
  late final KitsuCatalog catalog;
  late final KitsuSearchService service;
  late final KitsuExploreFeed feed;

  List<http.Request> get graphqlRequests => [for (final r in requests) if (r.url.path.endsWith('/graphql')) r];
}

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, dynamic> anime(int id, String title, {num rating = 82.5, int users = 1000}) => {
      'id': '$id',
      'type': 'anime',
      'attributes': {
        'canonicalTitle': title,
        'titles': {'en': title, 'en_jp': title},
        'posterImage': {'small': 'https://img/s$id.jpg', 'large': 'https://img/l$id.jpg'},
        'averageRating': '$rating',
        'userCount': users,
        'subtype': 'TV',
        'status': 'finished',
        'episodeCount': 12,
        'startDate': '2024-04-06',
      },
    };

Map<String, dynamic> page(List<Map<String, dynamic>> data, {bool next = false}) => {
      'data': data,
      'meta': {'count': data.length},
      'links': {if (next) 'next': 'https://kitsu.app/api/edge/anime?page[offset]=20'},
    };
