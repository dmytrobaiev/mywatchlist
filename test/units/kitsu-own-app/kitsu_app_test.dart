import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/ui/core/shell/adapters/kitsu/kitsu_app_settings_page.dart';
import 'package:mywatchlist/ui/features/settings/views/pages/settings_section.dart';

/// Kitsu runs inside the Catalogue-style UnifiedAppShell while keeping every
/// Kitsu page (Quick update, Search, Library, Feed, Profile) intact.
void main() {
  test('the home shell delegates to UnifiedAppShell with every Kitsu page preserved', () {
    final source = File('lib/ui/core/shell/home_screen.dart').readAsStringSync();
    expect(source, contains('return UnifiedAppShell('));
    final shell = File('lib/ui/core/shell/unified_app_shell.dart').readAsStringSync();
    for (final page in [
      'KitsuFeedTab()',
      'KitsuExplorePage(embedded: true)',
      'KitsuHomePage(embedded: true)',
      'KitsuUserPage(embedded: true)',
      'KitsuProfileTab()',
    ]) {
      expect(shell, contains(page), reason: page);
    }
  });

  test('the Kitsu settings have no MyAnimeList-only page', () {
    const malOnly = {
      // The home layout is per tracker since #348: not MyAnimeList-only any more.
      SettingsSection.animeManga,
      SettingsSection.dub,
      SettingsSection.dataSources,
      SettingsSection.userPreferences,
    };
    expect(KitsuAppSettingsPage.appSections.where(malOnly.contains), isEmpty);
  });
}
