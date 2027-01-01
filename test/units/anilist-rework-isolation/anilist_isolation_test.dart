import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The AniList app is its own app: its code imports nothing of MyAnimeList, Simkl, Kitsu,
/// Jikan or Tenrai. Only generic widgets (no tracker logic) are shared.
void main() {
  const roots = [
    'lib/apps/anilist',
    'lib/pages/Anilist',
    'lib/screens/Anilist',
    'lib/widgets/Anilist',
    'lib/services/api/Anilist',
    'lib/user/Anilist',
  ];
  final forbidden = RegExp(
    r"^import 'package:mywatchlist/("
    r'screens/MAL/|widgets/MAL/|user/MAL/|services/api/MAL/|pages/MAL/|apps/(mal|simkl|kitsu)/|'
    r'services/api/(SimKl|Kitsu|Jikan|Tenrai)/|(pages|screens|widgets|user)/(Simkl|Kitsu)/|'
    r'services/api/mwl_api|widgets/forum/|screens/explore/|screens/user_profile/)',
  );

  test('AniList code imports no other tracker', () {
    final offenders = <String>[];
    for (final root in roots) {
      final dir = Directory(root);
      if (!dir.existsSync()) continue;
      for (final file in dir.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (forbidden.hasMatch(lines[i].trim())) offenders.add('${file.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}
