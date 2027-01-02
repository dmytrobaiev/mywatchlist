import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Simkl title page uses Simkl and TMDB only: none of its files may import MAL, Jikan,
/// Tenrai, AniList or Kitsu code. Only the generic header background of the MAL folder is
/// shared (owner's list of reusable widgets).
void main() {
  const allowed = {'package:mywatchlist/screens/MAL/detail/header/header_background.dart'};
  final forbidden = RegExp(
    r"""import\s+'package:mywatchlist/(screens/MAL/|widgets/MAL/|widgets/relations/|services/api/(MAL|Jikan|Tenrai|Anilist|Kitsu)/|services/api/mwl_api\.dart|pages/(Anilist|Kitsu|MAL)/)[^']*'""",
  );

  final files = [
    ...Directory('lib/screens/Simkl/detail').listSync(recursive: true),
    ...Directory('lib/widgets/Simkl/detail').listSync(recursive: true),
    File('lib/services/api/SimKl/tmdb/simkl_tmdb_title.dart'),
    File('lib/screens/Simkl/seasons/simkl_seasons_routes.dart'),
  ].whereType<File>().where((f) => f.path.endsWith('.dart')).toList();

  test('the page files exist', () => expect(files.length, greaterThan(10)));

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
