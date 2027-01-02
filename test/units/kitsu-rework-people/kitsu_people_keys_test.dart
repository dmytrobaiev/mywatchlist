import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Kitsu people pages use their own strings (`Kpe_`), never another tracker's unit keys:
/// AniList (`Al*_`), Simkl (`Sk*_`), the MyAnimeList units (`Fch_`, `Prof_`).
void main() {
  test('no AniList, Simkl or MyAnimeList unit key in the Kitsu people code', () {
    final files = [
      File('lib/services/api/Kitsu/kitsu_people_service.dart'),
      for (final root in ['lib/widgets/Kitsu/people', 'lib/screens/Kitsu/person'])
        ...Directory(root).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')),
    ];
    expect(files.length, greaterThan(4));
    final foreign = RegExp(r'\b(Al[A-Za-z]*|Sk[A-Za-z]*|Fch|Prof)_[A-Za-z0-9_]+');
    final offenders = [
      for (final f in files)
        for (final (i, line) in f.readAsLinesSync().indexed)
          for (final m in foreign.allMatches(line)) '${f.path}:${i + 1}: ${m.group(0)}',
    ];
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}
