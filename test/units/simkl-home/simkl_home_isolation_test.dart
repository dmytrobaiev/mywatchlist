import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Owner rule: the Simkl home is Simkl's own app. Its files never import MyAnimeList's (or
/// another tracker's) widgets, services, models or preferences.
void main() {
  const files = [
    'lib/user/Simkl/simkl_home_preferences.dart',
    'lib/user/Simkl/simkl_home_preferences_cubit.dart',
    'lib/pages/Simkl/simkl_home_page.dart',
    'lib/pages/Simkl/simkl_home_settings_page.dart',
    'lib/widgets/Simkl/home/simkl_home_card.dart',
    'lib/widgets/Simkl/home/simkl_home_sections.dart',
  ];
  final forbidden = RegExp(r'/(MAL|Jikan|Anilist|Kitsu|Tenrai)/|mal_|jikan|anilist|kitsu|tenrai', caseSensitive: false);

  for (final path in files) {
    test('$path imports nothing of another tracker', () {
      final imports = File(path)
          .readAsLinesSync()
          .where((l) => l.startsWith('import ') || l.startsWith('export '))
          .where(forbidden.hasMatch)
          .toList();
      expect(imports, isEmpty);
    });
  }

  test('the Simkl home no longer reads the shared home preferences', () {
    expect(File('lib/widgets/Simkl/simkl_home_plan.dart').existsSync(), isFalse);
    final page = File('lib/pages/Simkl/simkl_home_page.dart').readAsStringSync();
    expect(page, isNot(contains('HomePreferencesBloc')));
    expect(page, isNot(contains('SimklKindToggle')), reason: 'the home mixes the catalogues');
  });
}
