import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/screens/Anilist/relations/anilist_relation_graph_screen.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_relations_service.dart';
import 'package:mywatchlist/widgets/graph/anime_graph_data.dart';

import '../../helpers/no_network.dart';
import 'fixture.dart';

void main() {
  setUpAll(forbidNetwork);

  late AnilistFranchiseGraph franchise;
  setUp(() async {
    franchise = (await fixtureService(FixtureAnilist(hamefuraMedia())).load(hamefuraTv))!;
  });

  test('the franchise holds the ten titles AniList relates', () {
    expect(franchise.nodes.length, 10);
    // The raw relations go both ways and every season points to the novel and the manga.
    expect(franchise.edges.length, greaterThan(15));
  });

  test('the graph has the ten titles, each edge between two of them', () {
    final data = anilistGraphData(franchise, rootId: hamefuraTv);
    expect(data.nodes.length, 10);
    for (final e in data.edges) {
      expect(data.nodes.containsKey(e.source), isTrue, reason: 'edge from ${e.source}');
      expect(data.nodes.containsKey(e.target), isTrue, reason: 'edge to ${e.target}');
      expect(e.source, isNot(e.target));
    }
    for (final order in GraphOrder.values) {
      for (final e in data.orderedEdges(order)) {
        expect(data.nodes.containsKey(e.source) && data.nodes.containsKey(e.target), isTrue);
      }
    }
  });

  test('one edge per related pair: no reverse prequel, the novel and the manga drawn once', () {
    final data = anilistGraphData(franchise, rootId: hamefuraTv);
    final pairs = <(int, int)>{};
    for (final e in data.edges) {
      final pair = e.source < e.target ? (e.source, e.target) : (e.target, e.source);
      expect(pairs.add(pair), isTrue, reason: 'two edges between ${pair.$1} and ${pair.$2}');
    }
    const novel = 100559, manga = 100560;
    expect(data.edges.where((e) => e.source == novel || e.target == novel), hasLength(1));
    expect(data.edges.where((e) => e.source == manga || e.target == manga), hasLength(1));
    // MAL's walk: a tree grown from the opened title.
    expect(data.edges.length, data.nodes.length - 1);
    expect(
        {for (final e in data.edges) (e.source, e.target, e.relation)},
        {
          (hamefuraTv, novel, GraphRelation.other), // source
          (hamefuraTv, manga, GraphRelation.alternativeVersion),
          (hamefuraTv, 116922, GraphRelation.other),
          (hamefuraTv, 118940, GraphRelation.spinOff),
          (hamefuraTv, 119960, GraphRelation.other),
          (hamefuraTv, 120209, GraphRelation.sequel),
          (116922, 148002, GraphRelation.sequel),
          (120209, 139359, GraphRelation.sequel),
          (120209, 136829, GraphRelation.sideStory),
        });
  });

  test('opened from the second season, the graph grows from it', () {
    final data = anilistGraphData(franchise, rootId: 120209);
    // The first season's `other` shorts are reached only from the first season, as on MAL.
    expect(data.nodes.keys, isNot(contains(119960)));
    for (final e in data.edges) {
      expect(data.nodes.containsKey(e.source) && data.nodes.containsKey(e.target), isTrue);
    }
    expect(data.edges.where((e) => e.source == 120209 && e.target == hamefuraTv).single.relation,
        GraphRelation.prequel);
    final pairs = {for (final e in data.edges) e.source < e.target ? (e.source, e.target) : (e.target, e.source)};
    expect(pairs.length, data.edges.length);
  });
}
