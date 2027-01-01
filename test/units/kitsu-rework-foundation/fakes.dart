import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_viewer.dart';

/// A [KitsuViewer] over a fake GraphQL answer: the signed-in user is [id] (`null` answers a
/// signed-out `currentAccount`). Its requests are not recorded by the caller's fake, so request
/// counts of the code under test stay what they were.
KitsuViewer kitsuTestViewer(
  String? id, {
  String name = 'me',
  String? ratingSystem,
  String? titleLanguage,
  String? Function()? owner,
}) {
  final client = MockClient((r) async => http.Response(
        jsonEncode({
          'data': {
            'currentAccount': id == null
                ? null
                : {
                    'id': 'a$id',
                    if (titleLanguage != null) 'titleLanguagePreference': titleLanguage,
                    if (ratingSystem != null) 'ratingSystem': ratingSystem,
                    'sfwFilterPreference': 'NSFW_SOMETIMES',
                    'profile': {'id': id, 'name': name, 'slug': name},
                  },
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      ));
  return KitsuViewer(
    graphql: KitsuGraphql(client: client, auth: (send, {idempotent}) => send(client, 'token')),
    owner: owner ?? () => 'me',
  );
}
