import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Kitsu watch order and graph use Kitsu only: no MAL, Jikan, AniList or Simkl code. Only
/// the generic pieces are shared: the timeline painters, the graph data, labels and image
/// export, the shared list infrastructure.
void main() {
  final forbidden = RegExp(
    r"""import\s+'package:mywatchlist/(screens/(MAL|Simkl|Anilist)/|widgets/(MAL|Simkl|Anilist|forum)/|services/api/(MAL|Jikan|Tenrai|SimKl|Anilist|relations)/|user/(MAL|Simkl|Anilist)/|user/user_(mal|simkl|anilist)[^']*|services/api/mwl_api\.dart|pages/(Simkl|Anilist|MAL)/|screens/(explore|user_profile)/)[^']*'""",
  );
  final files = [
    ...Directory('lib/screens/Kitsu/relations').listSync(recursive: true),
    ...Directory('lib/widgets/Kitsu/relations').listSync(recursive: true),
    File('lib/services/api/Kitsu/kitsu_relations_service.dart'),
    File('lib/services/api/Kitsu/kitsu_relations_model.dart'),
  ].whereType<File>().where((f) => f.path.endsWith('.dart')).toList();

  test('the files exist', () => expect(files.length, greaterThanOrEqualTo(8)));

  for (final f in files) {
    test('no other tracker in ${f.path}', () {
      final source = f.readAsStringSync();
      expect([for (final m in forbidden.allMatches(source)) m.group(0)], isEmpty);
      expect(RegExp(r'\bS\.(current|of\(context\))\.Al[a-z]*_|\bs\.Al[a-z]*_').hasMatch(source), isFalse,
          reason: 'Kitsu has its own strings, never an AniList unit\'s');
      for (final host in ['myanimelist.net', 'anilist.co', 'api.simkl', 'jikan']) {
        expect(source.contains(host), isFalse, reason: host);
      }
    });
  }
}
