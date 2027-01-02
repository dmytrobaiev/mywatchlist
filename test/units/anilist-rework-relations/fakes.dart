import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_relations_service.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

Map<String, Object?> _node(
  int id, {
  String type = 'ANIME',
  String format = 'TV',
  String status = 'FINISHED',
  int? year,
  int? month,
  int? episodes,
  bool adult = false,
  String? english,
}) =>
    {
      'id': id,
      'type': type,
      'format': format,
      'status': status,
      'episodes': type == 'ANIME' ? episodes : null,
      'chapters': type == 'MANGA' ? episodes : null,
      'duration': 24,
      'isAdult': adult,
      'startDate': {'year': year, 'month': month, 'day': 1},
      'title': {'romaji': 'Romaji $id', 'english': english, 'native': null},
      'coverImage': {'large': null},
    };

/// A small franchise on AniList's shape:
///
/// - 1 `Show` (TV 2013): sequel 2, side story 10, other 11, source 100 (manga), character 200;
/// - 2 `Show 2` (TV 2017): prequel 1, sequel 3, other 12 (not followed: not the opened title);
/// - 3 `Show 3` (TV 2030, not yet released): prequel 2, alternative 13 (adult);
/// - 10 OVA (2014): parent 1; 11 music (2015): other 1; 100 manga (2009): adaptation 1.
final Map<int, Map<String, Object?>> franchise = {
  1: _node(1, year: 2013, month: 4, episodes: 25, english: 'Show'),
  2: _node(2, year: 2017, month: 4, episodes: 12, english: 'Show 2'),
  3: _node(3, year: 2030, month: 1, status: 'NOT_YET_RELEASED', english: 'Show 3'),
  10: _node(10, format: 'OVA', year: 2014, month: 6, episodes: 2),
  11: _node(11, format: 'MUSIC', year: 2015, month: 1, episodes: 1),
  12: _node(12, format: 'SPECIAL', year: 2018),
  13: _node(13, year: 2019, adult: true),
  100: _node(100, type: 'MANGA', format: 'MANGA', year: 2009, month: 9, episodes: 139),
  200: _node(200, format: 'TV', year: 2020),
};

final Map<int, List<(String, int)>> relations = {
  1: [('SEQUEL', 2), ('SIDE_STORY', 10), ('OTHER', 11), ('SOURCE', 100), ('CHARACTER', 200)],
  2: [('PREQUEL', 1), ('SEQUEL', 3), ('OTHER', 12)],
  3: [('PREQUEL', 2), ('ALTERNATIVE', 13)],
  10: [('PARENT', 1)],
  11: [('OTHER', 1)],
  12: [],
  13: [],
  100: [('ADAPTATION', 1)],
  200: [],
};

/// Fake AniList endpoint: answers `Page { media(id_in: \$ids) }` (the relations of each
/// related title too when the query goes two levels down), records the ids of every request
/// and can answer 429 from a given request on.
class FakeAnilist {
  final List<List<int>> requests = [];

  /// 1-based request number from which AniList answers 429 (null: never).
  int? rateLimitFrom;

  /// Ids AniList does not know (left out of the page).
  final Set<int> missing;

  /// Refuses the two-level query (as AniList would for a too complex one).
  final bool refuseDeep;

  FakeAnilist({this.rateLimitFrom, this.missing = const {}, this.refuseDeep = false});

  static bool isDeep(String query) => query.contains('node { id type isAdult }');

  /// The `Page` answer for [ids] from [media] and [relations] of the franchise.
  static Map<String, Object?> page(
    List<int> ids, {
    required bool deep,
    required Map<int, Map<String, Object?>> media,
    required Map<int, List<(String, int)>> relations,
    Set<int> missing = const {},
  }) {
    Map<String, Object?> edgesOf(int id, Map<String, Object?> Function(int to) node) => {
          'edges': [
            for (final (type, to) in relations[id] ?? const <(String, int)>[])
              if (media[to] != null) {'relationType': type, 'node': node(to)},
          ],
        };
    return {
      'Page': {
        'media': [
          for (final id in ids)
            if (media[id] != null && !missing.contains(id))
              {
                ...media[id]!,
                'relations': edgesOf(
                  id,
                  (to) => {
                    ...media[to]!,
                    if (deep)
                      'relations': edgesOf(
                        to,
                        (t) => {'id': t, 'type': media[t]!['type'], 'isAdult': media[t]!['isAdult']},
                      ),
                  },
                ),
              },
        ],
      },
    };
  }

  Future<http.Response?> send(String body, {required bool auth}) async {
    final decoded = jsonDecode(body) as Map;
    final query = decoded['query'] as String;
    final ids = [for (final id in ((decoded['variables'] as Map)['ids'] as List)) id as int];
    requests.add(ids);
    await Future<void>.delayed(const Duration(milliseconds: 1));
    if (rateLimitFrom != null && requests.length >= rateLimitFrom!) {
      return http.Response('{"errors":[{"message":"Too Many Requests","status":429}]}', 429,
          headers: {'retry-after': '30'});
    }
    if (refuseDeep && isDeep(query)) {
      return http.Response('{"data":null,"errors":[{"message":"Max query complexity","status":400}]}', 400,
          headers: {'content-type': 'application/json'});
    }
    final data = page(ids, deep: isDeep(query), media: franchise, relations: relations, missing: missing);
    return http.Response(jsonEncode({'data': data}), 200, headers: {'content-type': 'application/json'});
  }

  int get asked => requests.fold(0, (n, r) => n + r.length);
  Set<int> get askedIds => {for (final r in requests) ...r};
}

/// In-memory disk of the franchises.
class MemoryRelationsStore implements AnilistRelationsStore {
  final Map<String, Map<String, dynamic>> rows = {};
  int writes = 0;

  @override
  Future<Map<String, dynamic>?> read(String key, Duration maxAge) async {
    final row = rows[key];
    return row == null ? null : jsonDecode(jsonEncode(row)) as Map<String, dynamic>;
  }

  @override
  Future<void> write(String key, Map<String, dynamic> json, Duration maxAge) async {
    writes++;
    rows[key] = json;
  }
}

AnilistRelationsService relationsService(
  FakeAnilist anilist, {
  MemoryRelationsStore? store,
  int maxNodes = 120,
  int batchSize = 50,
  String lang = 'en',
  bool adult = false,
}) =>
    AnilistRelationsService(
      client: AnilistGraphql(sender: anilist.send),
      store: store ?? MemoryRelationsStore(),
      maxNodes: maxNodes,
      batchSize: batchSize,
      titleLang: () => lang,
      adult: () => adult,
    );

/// The user's AniList lists, without AniList: [entries] by category; [fail] makes every read
/// throw (no session, no network).
class FakeLists extends AnilistListService {
  FakeLists(this.entries, {this.fail = false}) : super(owner: () => 'me', titleLang: () => 'en');

  final Map<String, List<ListEntryView>> entries;
  bool fail;
  int reads = 0;
  final List<ListEntryView> puts = [];

  @override
  Future<List<ListEntryView>> all(String category, {bool force = false}) async {
    reads++;
    if (fail) throw const AnilistSessionExpired();
    return entries[category] ?? const [];
  }

  @override
  AnilistListEntry? detailOf(String category, int mediaId) {
    if (fail) return null;
    final row = (entries[category] ?? const <ListEntryView>[]).where((e) => e.id == mediaId).firstOrNull;
    if (row == null) return null;
    return AnilistListEntry(
      entryId: 9000 + mediaId,
      mediaId: mediaId,
      category: category,
      status: row.status == ListEntryStatus.completed ? 'COMPLETED' : 'CURRENT',
      progress: row.progress,
    );
  }

  @override
  AnilistListOptions? optionsOf(String category) => const AnilistListOptions();

  @override
  void put(ListEntryView entry, {bool removed = false, AnilistListEntry? detail}) => puts.add(entry);
}
