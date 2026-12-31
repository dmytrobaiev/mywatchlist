import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/ui/core/shell/adapters/anilist/anilist_app_settings_page.dart';
import 'package:mywatchlist/ui/features/settings/views/pages/settings_section.dart';

/// AniList runs inside the Catalogue-style UnifiedAppShell while keeping every
/// AniList page (Activity, Overview, List, Browse, Forum, Profile) intact.
void main() {
  test('the home shell delegates to UnifiedAppShell with every AniList page preserved', () {
    final source = File('lib/ui/core/shell/home_screen.dart').readAsStringSync();
    expect(source, contains('return UnifiedAppShell('));
    final shell = File('lib/ui/core/shell/unified_app_shell.dart').readAsStringSync();
    for (final page in [
      'AnilistHomeTab()',
      'AnilistUserPage(embedded: true)',
      'AnilistExplorePage(embedded: true)',
      'AnilistForumPage(embedded: true)',
      'AnilistProfileTab()',
    ]) {
      expect(shell, contains(page), reason: 'every AniList page is kept: $page');
    }
  });

  test('the AniList settings have no MyAnimeList-only page', () {
    const malOnly = {
      // The home layout is per tracker since #348: not MyAnimeList-only any more.
      SettingsSection.animeManga,
      SettingsSection.dub,
      SettingsSection.dataSources,
      SettingsSection.userPreferences,
    };
    expect(AnilistAppSettingsPage.appSections.where(malOnly.contains), isEmpty);
  });
}
