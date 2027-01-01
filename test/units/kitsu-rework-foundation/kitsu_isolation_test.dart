import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Kitsu app is its own app: its code imports nothing of MyAnimeList, AniList, Simkl, the
/// meta server, Jikan, Tenrai or `mwl_api`. Only generic widgets (no tracker logic) are shared.
void main() {
  const roots = [
    'lib/apps/kitsu',
    'lib/pages/Kitsu',
    'lib/screens/Kitsu',
    'lib/widgets/Kitsu',
    'lib/services/api/Kitsu',
    'lib/user/Kitsu',
  ];

  /// Other trackers' data: never, not even temporarily.
  final forbiddenData = RegExp(
    r"^import 'package:mywatchlist/("
    r'services/api/(MAL|Anilist|SimKl|Jikan|Tenrai|meta)/|services/api/(mwl_api|jikan_source)\.dart|'
    r'services/api/relations/mal_relations_service\.dart|apps/(mal|anilist|simkl)/|(pages|screens|widgets|user)/(Anilist|Simkl)/)',
  );

  /// MyAnimeList's UI code: copied into Kitsu folders by the screen units.
  final forbiddenUi = RegExp(
    r"^import 'package:mywatchlist/("
    r'screens/MAL/|widgets/MAL/|user/MAL/|pages/MAL/|widgets/forum/|screens/explore/|screens/user_profile/)',
  );

  /// TEMPORARY: the MyAnimeList UI imports the Kitsu screens still have before the rework. Each
  /// screen unit copies what it needs into a Kitsu folder and deletes its lines here; this list
  /// must end empty. Nothing may be added to it.
  const allowedUi = {
    'lib/pages/Kitsu/kitsu_explore_page.dart widgets/MAL/home/homeappbar.dart',
    'lib/pages/Kitsu/kitsu_explore_page.dart widgets/MAL/home/section_header.dart',
  };

  Iterable<(String file, int line, String import)> imports() sync* {
    for (final root in roots) {
      final dir = Directory(root);
      if (!dir.existsSync()) continue;
      for (final file in dir.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i].trim();
          if (line.startsWith('import ') || line.startsWith('export ')) {
            yield (file.path.replaceAll(r'\', '/'), i + 1, line.replaceFirst(RegExp('^export '), 'import '));
          }
        }
      }
    }
  }

  test('Kitsu code imports no other tracker, meta, Jikan, Tenrai or mwl_api', () {
    final offenders = [
      for (final (file, line, import) in imports())
        if (forbiddenData.hasMatch(import)) '$file:$line: $import',
    ];
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('no MyAnimeList UI import beyond the temporary list', () {
    final offenders = <String>[];
    for (final (file, line, import) in imports()) {
      if (!forbiddenUi.hasMatch(import)) continue;
      final path = RegExp(r"package:mywatchlist/([^']+)'").firstMatch(import)!.group(1)!;
      if (!allowedUi.contains('$file $path')) offenders.add('$file:$line: $import');
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('the foundation itself is clean', () {
    final foundation = [
      'lib/services/api/Kitsu/',
      'lib/user/Kitsu/',
      'lib/widgets/Kitsu/cards/',
      'lib/screens/Kitsu/',
      'lib/pages/Kitsu/kitsu_search_page.dart',
    ];
    final offenders = [
      for (final (file, line, import) in imports())
        if (foundation.any(file.startsWith) && (forbiddenUi.hasMatch(import) || forbiddenData.hasMatch(import)))
          '$file:$line: $import',
    ];
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}
