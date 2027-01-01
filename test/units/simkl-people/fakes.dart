import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_lookup.dart';

String fixture(String name) => File('test/units/simkl-people/fixtures/$name').readAsStringSync();

Object? fixtureJson(String name) => jsonDecode(fixture(name));

/// Drops every picture path so a widget test never asks the network for one.
Object? withoutPictures(Object? json) {
  if (json is Map) {
    return {
      for (final e in json.entries)
        if (!const {'poster_path', 'profile_path', 'images'}.contains(e.key)) e.key: withoutPictures(e.value),
    };
  }
  if (json is List) return [for (final e in json) withoutPictures(e)];
  return json;
}

http.Response jsonResponse(Object? body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// Fake metadata API: answers by path, records every request.
class FakeMeta {
  final Map<String, Object? Function()> routes;
  final List<Uri> calls = [];

  FakeMeta(this.routes);

  SimklTmdbClient client({String language = 'en'}) => SimklTmdbClient(
        language: () => language,
        parse: SimklTmdbClient.inline,
        fetch: (uri) async {
          calls.add(uri);
          final answer = routes[uri.path];
          if (answer == null) return http.Response('{"error":"not found"}', 404);
          return jsonResponse(answer());
        },
      );
}

/// Fake Simkl `/search/id`: answers by `tmdb` id, records every request.
class FakeSimklSearch {
  final Map<String, Object? Function()> answers;
  final List<Uri> calls = [];
  int status = 200;

  /// When set, every answer waits for it.
  Completer<void>? gate;

  FakeSimklSearch(this.answers);

  late final SimklClient client = SimklClient(
    auth: (send, {idempotent}) async => null,
    publicGet: (uri, headers) async {
      calls.add(uri);
      await gate?.future;
      if (status != 200) return http.Response('{}', status);
      final answer = answers['${uri.queryParameters['type']}:${uri.queryParameters['tmdb']}'];
      return jsonResponse(answer == null ? <Object>[] : answer());
    },
    clientId: () => 'cid',
    appVersion: () async => '1.0.0',
  );

  SimklTmdbLookup lookup() => SimklTmdbLookup(client: client, signedIn: () => false);
}
