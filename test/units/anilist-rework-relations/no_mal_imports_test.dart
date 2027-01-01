import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The AniList watch order and graph use AniList only: no MAL, Jikan, Tenrai, Simkl or Kitsu
/// code, and none of MAL's relation screens. Only the generic pieces are shared: the timeline
/// painters, the graph data, labels and image export.
void main() {
  const allowed = {
    'package:mywatchlist/widgets/relations/relations_painters.dart',
    'package:mywatchlist/widgets/graph/anime_graph_data.dart',
    'package:mywatchlist/widgets/graph/graph_labels.dart',
    'package:mywatchlist/widgets/graph/graph_share.dart',
  };
  final forbidden = RegExp(
    r"""import\s+'package:mywatchlist/(screens/(MAL|Simkl|Kitsu)/|widgets/(MAL|Simkl|Kitsu)/|widgets/relations/|widgets/graph/|services/api/(MAL|Jikan|Tenrai|SimKl|Kitsu|relations)/|user/(MAL|Simkl|Kitsu)/|user/list_cache/|user/user_(mal|simkl|kitsu)[^']*|services/api/mwl_api\.dart|pages/(Simkl|Kitsu|MAL)/)[^']*'""",
  );

  final files = [
    ...Directory('lib/screens/Anilist/relations').listSync(recursive: true),
    ...Directory('lib/widgets/Anilist/relations').listSync(recursive: true),
    File('lib/services/api/Anilist/anilist_relations_service.dart'),
    File('lib/services/api/Anilist/anilist_relations_model.dart'),
  ].whereType<File>().where((f) => f.path.endsWith('.dart')).toList();

  test('the files exist', () => expect(files.length, greaterThanOrEqualTo(8)));

  for (final f in files) {
    test('no MAL / Simkl / Kitsu import in ${f.path}', () {
      final source = f.readAsStringSync();
      final bad = [
        for (final m in forbidden.allMatches(source))
          if (!allowed.any((a) => m.group(0)!.contains(a))) m.group(0),
      ];
      expect(bad, isEmpty);
      expect(source.contains('myanimelist.net'), isFalse);
      expect(source.contains('api.simkl'), isFalse);
    });
  }
}
