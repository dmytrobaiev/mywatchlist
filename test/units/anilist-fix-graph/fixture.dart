import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_relations_service.dart';

/// AniList's real answers for the franchise of "Otome Game no Hametsu Flag shika Nai Akuyaku
/// Reijou ni Tensei shiteshimatta…" (TV 2020, AniList 104647): the `Media(id:)` of every title
/// the walk asks, with its relations (fetched once from graphql.anilist.co, covers removed).
Map<int, Map<String, dynamic>> hamefuraMedia() {
  final raw = jsonDecode(File('test/units/anilist-fix-graph/fixtures/hamefura_104647.json').readAsStringSync())
      as Map<String, dynamic>;
  return {
    for (final e in (raw['media'] as Map<String, dynamic>).entries) int.parse(e.key): e.value as Map<String, dynamic>,
  };
}

const int hamefuraTv = 104647;

/// Answers `Page { media(id_in: \$ids) }` from [media] (two levels of relations when the
/// query asks for them: the relations of a related title are those of its own fixture
/// answer, when the fixture has it); never the network.
class FixtureAnilist {
  FixtureAnilist(this.media);

  final Map<int, Map<String, dynamic>> media;
  final List<List<int>> requests = [];

  Future<http.Response?> send(String body, {required bool auth}) async {
    final decoded = jsonDecode(body) as Map;
    final deep = (decoded['query'] as String).contains('node { id type isAdult }');
    final ids = [for (final id in ((decoded['variables'] as Map)['ids'] as List)) id as int];
    requests.add(ids);
    Map<String, dynamic> withLevelTwo(Map<String, dynamic> m) {
      final edges = (m['relations'] as Map?)?['edges'] as List? ?? const [];
      return {
        ...m,
        'relations': {
          'edges': [
            for (final e in edges.cast<Map<String, dynamic>>())
              {
                ...e,
                'node': {
                  ...e['node'] as Map<String, dynamic>,
                  if (media[(e['node'] as Map)['id']] case final own?)
                    'relations': {
                      'edges': [
                        for (final f in ((own['relations'] as Map?)?['edges'] as List? ?? const []).cast<Map>())
                          {
                            'relationType': f['relationType'],
                            'node': {
                              'id': (f['node'] as Map)['id'],
                              'type': (f['node'] as Map)['type'],
                              'isAdult': (f['node'] as Map)['isAdult'],
                            },
                          },
                      ],
                    },
                },
              },
          ],
        },
      };
    }

    final page = [
      for (final id in ids)
        if (media[id] case final m?) deep ? withLevelTwo(m) : m,
    ];
    return http.Response(jsonEncode({'data': {'Page': {'media': page}}}), 200,
        headers: {'content-type': 'application/json'});
  }
}

/// A relations service on [FixtureAnilist], with no disk.
AnilistRelationsService fixtureService(FixtureAnilist anilist) => AnilistRelationsService(
      client: AnilistGraphql(sender: anilist.send),
      store: _NoStore(),
      titleLang: () => 'romaji',
      adult: () => false,
      rootOf: (_) => null,
    );

class _NoStore implements AnilistRelationsStore {
  @override
  Future<Map<String, dynamic>?> read(String key, Duration maxAge) async => null;

  @override
  Future<void> write(String key, Map<String, dynamic> json, Duration maxAge) async {}
}
