import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Simkl watch order, graph and related grid use Simkl and TMDB only: no MAL, Jikan,
/// Tenrai, AniList or Kitsu code, and none of MAL's relation screens. Only the generic pieces
/// are shared: the timeline painters, the graph data, labels and image export.
void main() {
  const allowed = {
    'package:mywatchlist/widgets/relations/relations_painters.dart',
    'package:mywatchlist/widgets/graph/anime_graph_data.dart',
    'package:mywatchlist/widgets/graph/graph_labels.dart',
    'package:mywatchlist/widgets/graph/graph_share.dart',
  };
  final forbidden = RegExp(
    r"""import\s+'package:mywatchlist/(screens/MAL/|widgets/MAL/|widgets/relations/|widgets/graph/|services/api/(MAL|Jikan|Tenrai|Anilist|Kitsu|relations)/|user/list_cache/|services/api/mwl_api\.dart|pages/(Anilist|Kitsu|MAL)/)[^']*'""",
  );

  final files = [
    ...Directory('lib/screens/Simkl/relations').listSync(recursive: true),
    ...Directory('lib/widgets/Simkl/relations').listSync(recursive: true),
    File('lib/services/api/SimKl/simkl_relations_service.dart'),
    File('lib/services/api/SimKl/simkl_relations_model.dart'),
  ].whereType<File>().where((f) => f.path.endsWith('.dart')).toList();

  test('the files exist', () => expect(files.length, greaterThanOrEqualTo(8)));

  for (final f in files) {
    test('no MAL / Jikan / AniList import in ${f.path}', () {
      final bad = [
        for (final m in forbidden.allMatches(f.readAsStringSync()))
          if (!allowed.any((a) => m.group(0)!.contains(a))) m.group(0),
      ];
      expect(bad, isEmpty);
    });
  }
}
