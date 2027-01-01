import 'dart:convert';
import 'dart:io';

import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_relations_service.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_transport.dart' show KitsuRateLimited;

/// One title of a fake Kitsu: its card fields and its relations (`[kind, __typename, id]`).
typedef FakeMedia = Map<String, dynamic>;

/// The recorded shape of a real franchise (Attack on Titan, anime 7442): 36 titles, 32 of them
/// in its watch order (a character title and three `other` of other seasons are not).
Map<String, FakeMedia> attackOnTitan() {
  final file = File('test/units/kitsu-rework-relations/fixtures/attack_on_titan.json');
  final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  return (json['media'] as Map<String, dynamic>).cast<String, FakeMedia>();
}

/// A small franchise: TV 1 → sequel TV 2 → sequel movie 3, OVA 4 side story of 1, the source
/// manga 10 (manga 1 is another title: Kitsu numbers the two types apart), an `other` of 1
/// (anime 5) and of 2 (anime 6, not walked), an adult OVA 7.
Map<String, FakeMedia> smallFranchise() {
  FakeMedia anime(String id, String title, String subtype, String date, List<List<String>> rel, {bool sfw = true}) => {
        '__typename': 'Anime',
        'id': id,
        'subtype': subtype,
        'status': 'FINISHED',
        'startDate': date,
        'sfw': sfw,
        'titles': {'canonical': title},
        'episodeCount': subtype == 'MOVIE' ? 1 : 12,
        'episodeLength': subtype == 'MOVIE' ? 6600 : 1440,
        'rel': rel,
      };
  return {
    'Anime:1': anime('1', 'Show', 'TV', '2010-04-01', [
      ['SEQUEL', 'Anime', '2'],
      ['SIDE_STORY', 'Anime', '4'],
      ['ADAPTATION', 'Manga', '10'],
      ['OTHER', 'Anime', '5'],
      ['SIDE_STORY', 'Anime', '7'],
      ['CHARACTER', 'Anime', '8'],
    ]),
    'Anime:2': anime('2', 'Show 2', 'TV', '2012-04-01', [
      ['PREQUEL', 'Anime', '1'],
      ['SEQUEL', 'Anime', '3'],
      ['ADAPTATION', 'Manga', '10'],
      ['OTHER', 'Anime', '6'],
    ]),
    'Anime:3': anime('3', 'Show Movie', 'MOVIE', '2014-08-01', [
      ['PREQUEL', 'Anime', '2'],
    ]),
    'Anime:4': anime('4', 'Show OVA', 'OVA', '2011-01-01', [
      ['PARENT_STORY', 'Anime', '1'],
    ]),
    'Anime:5': anime('5', 'Other Show', 'TV', '2015-01-01', [
      ['OTHER', 'Anime', '1'],
    ]),
    'Anime:6': anime('6', 'Far Show', 'TV', '2016-01-01', []),
    'Anime:7': anime('7', 'Adult OVA', 'OVA', '2011-06-01', [], sfw: false),
    'Anime:8': anime('8', 'Character Show', 'TV', '2011-06-01', []),
    'Manga:10': {
      '__typename': 'Manga',
      'id': '10',
      'subtype': 'MANGA',
      'status': 'FINISHED',
      'startDate': '2008-01-01',
      'sfw': true,
      'titles': {'canonical': 'Show Manga'},
      'chapterCount': 100,
      'rel': [
        ['ADAPTATION', 'Anime', '1'],
        ['ADAPTATION', 'Anime', '2'],
      ],
    },
    'Manga:1': {
      '__typename': 'Manga',
      'id': '1',
      'subtype': 'MANGA',
      'status': 'FINISHED',
      'startDate': '1999-01-01',
      'sfw': true,
      'titles': {'canonical': 'Unrelated Manga'},
      'chapterCount': 5,
      'rel': <List<String>>[],
    },
  };
}

/// A fake Kitsu GraphQL endpoint answering the batches of [KitsuRelationsService] from [media]
/// (the one- and two-level queries alike).
class FakeKitsu {
  FakeKitsu(this.media);

  final Map<String, FakeMedia> media;

  /// The parts of every request sent, in order.
  final List<Map<String, String>> requests = [];

  /// Requests (1-based) answered with a 429.
  Set<int> rateLimitAt = {};

  /// Titles (`Anime:1`) whose alias fails (Kitsu's partial error).
  Set<String> failing = {};

  /// Kitsu refuses the two-level query (too complex).
  bool refuseDeep = false;

  static final RegExp _root = RegExp(r'find(Anime|Manga)ById\(id: "(\d+)"\)');

  Map<String, dynamic>? _card(String key) {
    final m = media[key];
    if (m == null) return null;
    return {for (final e in m.entries) if (e.key != 'rel') e.key: e.value};
  }

  List<Map<String, dynamic>> _relations(String key, {required int levels}) {
    final rel = (media[key]?['rel'] as List?) ?? const [];
    return [
      for (final r in rel.cast<List>())
        if (levels > 1 ? media.containsKey('${r[1]}:${r[2]}') : true)
          {
            'kind': r[0],
            'destination': levels > 1
                ? {
                    ..._card('${r[1]}:${r[2]}')!,
                    if (levels > 2) 'relationships': {'nodes': _relations('${r[1]}:${r[2]}', levels: 1)},
                  }
                : {'__typename': r[1], 'id': r[2], 'sfw': media['${r[1]}:${r[2]}']?['sfw'] ?? true},
          },
    ];
  }

  Future<KitsuGraphqlBatch> call(Map<String, String> parts) async {
    requests.add(parts);
    if (rateLimitAt.contains(requests.length)) throw const KitsuRateLimited(Duration(seconds: 1));
    final deep = parts.values.any((p) => 'relationships('.allMatches(p).length >= 2);
    if (deep && refuseDeep) throw const KitsuGraphqlError(['Query has complexity of 1200, which exceeds max complexity of 1000']);
    final data = <String, dynamic>{};
    final errors = <String, KitsuGraphqlError>{};
    parts.forEach((alias, part) {
      final m = _root.firstMatch(part)!;
      final key = '${m.group(1)}:${m.group(2)}';
      if (failing.contains(key)) {
        data[alias] = null;
        errors[alias] = const KitsuGraphqlError(['Internal error']);
        return;
      }
      final card = _card(key);
      data[alias] = card == null ? null : {...card, 'relationships': {'nodes': _relations(key, levels: deep ? 3 : 2)}};
    });
    return KitsuGraphqlBatch(data, errors);
  }
}

/// The store of complete franchises, in memory.
class MemoryStore implements KitsuRelationsStore {
  final Map<String, Map<String, dynamic>> rows = {};
  final List<String> writes = [];

  @override
  Future<Map<String, dynamic>?> read(String key, Duration maxAge) async =>
      rows[key] == null ? null : jsonDecode(jsonEncode(rows[key])) as Map<String, dynamic>;

  @override
  Future<void> write(String key, Map<String, dynamic> json, Duration maxAge) async {
    writes.add(key);
    rows[key] = jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
  }
}

KitsuRelationsService relationsService(
  FakeKitsu kitsu, {
  MemoryStore? store,
  bool adult = false,
  int batchSize = 20,
  int maxNodes = 120,
  DateTime Function()? now,
}) =>
    KitsuRelationsService(
      fetch: kitsu.call,
      store: store ?? MemoryStore(),
      titleLang: () => 'ro',
      adult: () => adult,
      batchSize: batchSize,
      maxNodes: maxNodes,
      now: now,
    );

int anime(int id) => kitsuRelationUid(KitsuRelationKind.anime, id)!;
int manga(int id) => kitsuRelationUid(KitsuRelationKind.manga, id)!;
